import AVFoundation
import CryptoKit
import Foundation

/// Uma gravação bruta que está sendo limpa: o que se disse nela e os cortes. Todos os tempos são os do arquivo original,
/// para continuarem certos quando os clipes mudam de lugar.
public struct Gravacao: Codable, Equatable, Sendable {
    public var arquivo: String, lingua: String, palavras: [Palavra], cortes: [Corte]
    public init(arquivo: String, lingua: String, palavras: [Palavra], cortes: [Corte]) { self.arquivo = arquivo; self.lingua = lingua; self.palavras = palavras; self.cortes = cortes }
}

public struct Corte: Codable, Equatable, Identifiable, Sendable {
    public enum Motivo: String, Codable, CaseIterable, Sendable { case pessoal, avisos, tecnico, conversa, pausa, repeticao, texto }
    public var id = UUID().uuidString
    public var inicio: Double, fim: Double, motivo: Motivo
    public var nota = ""
    /// Pausa em que a tela muda ou há som: pode ser parte da aula.
    public var atencao = false
    /// true = cortar, false = manter, nil = por decidir.
    public var cortar: Bool?
    public var duracao: Double { fim - inicio }
    public init(_ a: Double, _ b: Double, _ m: Motivo, nota: String = "", atencao: Bool = false, cortar: Bool? = nil) { inicio = a; fim = b; motivo = m; self.nota = nota; self.atencao = atencao; self.cortar = cortar }
}

// Uma palavra por linha no projeto.json: "12.34 12.61 palavra"
extension Palavra: Codable {
    public init(from d: Decoder) throws {
        let s = try d.singleValueContainer().decode(String.self), p = s.split(separator: " ", maxSplits: 2)
        guard p.count == 3, let a = Double(p[0]), let b = Double(p[1]) else { throw DecodingError.dataCorrupted(.init(codingPath: d.codingPath, debugDescription: s)) }
        self.init(String(p[2]), a, b)
    }
    public func encode(to e: Encoder) throws { var c = e.singleValueContainer(); try c.encode(String(format: "%.2f %.2f ", inicio, fim) + texto) }
}

public enum Limpeza {

    // MARK: ouvir e sugerir

    public static func analisar(_ u: URL, arquivo: String, lingua: String, nomes: String, com a: Assistente?, progresso: @escaping @Sendable (Double, String) -> Void) async throws -> Gravacao {
        guard let prog = Transcricao.programa() else { throw ErroTranscricao.semPrograma }
        guard Transcricao.temModelo() else { throw ErroTranscricao.semModelo }
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent("estudio-fala-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: temp) }
        progresso(0, "lendo o som")
        let wav = temp.appendingPathComponent("fala.wav")
        let total = try await AVURLAsset(url: u).load(.duration).seconds
        var p = Projeto(nome: "som")
        p.trilhas = [Trilha(id: "g", nome: "g", tipo: tipoMidia(u.path) == .som ? .audio : .video, clipes: [Clipe(arquivo: u.path, inicio: 0, duracao: total)])]
        let dur = try await Transcricao.gravarSom(p, pasta: temp, trilhas: ["g"], em: wav)
        // sem os nomes aqui: com eles o Whisper passa a repetir palavras em gravações compridas; acertarNomes corrige depois
        try await Transcricao.rodar(prog, wav: wav, saida: temp, lingua: lingua, nomes: "") { f in progresso(0.05 + 0.6 * f, "ouvindo a gravação") }
        try Task.checkCancellation()
        let nivel = try Transcricao.nivel(wav)
        try? guardar(nivel, de: u)
        let ps = aparar(Transcricao.acertarNomes(Transcricao.conferirComSom(try Transcricao.palavras(Data(contentsOf: temp.appendingPathComponent("fala.json")), duracao: dur), nivel: nivel), nomes), nivel)
        guard !ps.isEmpty else { return Gravacao(arquivo: arquivo, lingua: lingua, palavras: [], cortes: []) }
        var cs: [Corte] = []
        if let a { cs = try await assuntos(ps, com: a) { progresso(0.65 + 0.25 * $0, "procurando o que não é aula") } }
        cs = cs.map { c in var c = c; (c.inicio, c.fim) = (quieto(c.inicio, nivel), quieto(c.fim, nivel)); return c }
        // o que já está num trecho maior não se repete na lista
        func livre(_ c: Corte) -> Bool { !cs.contains { $0.inicio <= c.inicio + 0.5 && $0.fim >= c.fim - 0.5 } }
        progresso(0.9, "olhando as pausas")
        let pausas = try await comTela(pausas(ps, nivel, dur).filter(livre), u)
        let reps = repeticoes(ps).map { c in var c = c; (c.inicio, c.fim) = (quieto(c.inicio, nivel, 0.06), quieto(c.fim, nivel, 0.06)); return c }.filter(livre)
        progresso(1, "pronto")
        return Gravacao(arquivo: arquivo, lingua: lingua, palavras: ps, cortes: (cs + pausas + reps).sorted { $0.inicio < $1.inicio })
    }

    static func limiar(_ n: [Float]) -> Float { n.isEmpty ? 0 : n.sorted()[Int(Double(n.count - 1) * 0.95)] * 0.05 }

    /// O Whisper estica o fim de algumas palavras por cima do silêncio que vem depois.
    static func aparar(_ ps: [Palavra], _ n: [Float]) -> [Palavra] {
        let l = limiar(n)
        return ps.map { w in
            let a = max(0, Int(w.inicio * 100)), b = min(n.count, Int(w.fim * 100))
            guard b - a > 60 else { return w }
            var x = w, mudo = 0
            for i in a..<b { if n[i] > l { mudo = 0 } else { mudo += 1; if mudo >= 45, i - mudo - a > 8 { x.fim = Double(i - mudo) / 100 + 0.05; break } } }
            return x
        }
    }

    /// Pausas de mais de 2 s, deixando um respiro de cada lado.
    static func pausas(_ ps: [Palavra], _ n: [Float], _ dur: Double) -> [Corte] {
        let l = limiar(n); var r: [Corte] = []
        func por(_ a: Double, _ b: Double) {
            guard b - a >= 2 else { return }
            let i = max(0, Int(a * 100)), j = min(n.count, Int(b * 100)); guard j - i > 150 else { return }
            var s = i, e = j
            for k in i..<min(j, i + 80) where n[k] > l { s = k }
            for k in (max(s + 1, j - 80)..<j).reversed() where n[k] > l { e = k }
            let x = Double(s) / 100 + 0.3, y = Double(e) / 100 - 0.25; guard y - x >= 1 else { return }
            let som = Double(n[Int(x * 100)..<Int(y * 100)].filter { $0 > l }.count) / ((y - x) * 100)
            r.append(Corte(x, y, .pausa, nota: som > 0.3 ? "há som" : "", atencao: som > 0.3))
        }
        if ps[0].inicio > 2 { r.append(Corte(0, ps[0].inicio - 0.4, .pausa, nota: "antes da primeira fala")) }
        for (a, b) in zip(ps, ps.dropFirst()) { por(a.fim, b.inicio) }
        if dur - ps.last!.fim > 2.5 { r.append(Corte(ps.last!.fim + 0.8, dur, .pausa, nota: "depois da última fala")) }
        return r
    }

    /// Marca as pausas em que a tela muda (um programa rodando, uma demonstração). Só a câmera do professor não conta.
    static func comTela(_ cs: [Corte], _ u: URL) async throws -> [Corte] {
        guard tipoMidia(u.path) == .video, !cs.isEmpty else { return cs }
        let g = AVAssetImageGenerator(asset: AVURLAsset(url: u)); g.maximumSize = CGSize(width: 320, height: 180)
        g.requestedTimeToleranceBefore = CMTime(seconds: 0.4, preferredTimescale: 600); g.requestedTimeToleranceAfter = g.requestedTimeToleranceBefore
        var qs: [[UInt8]?] = [] ; let W = 160, H = 90
        let ts = cs.flatMap { c in [c.inicio, (c.inicio + c.fim) / 2, c.fim].map { CMTime(seconds: $0, preferredTimescale: 600) } }
        for await r in g.images(for: ts) {
            try Task.checkCancellation()
            guard let i = try? r.image else { qs.append(nil); continue }
            var d = [UInt8](repeating: 0, count: W * H)
            d.withUnsafeMutableBytes { b in CGContext(data: b.baseAddress, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)?.draw(i, in: CGRect(x: 0, y: 0, width: W, height: H)) }
            qs.append(d)
        }
        guard qs.count == ts.count else { return cs }
        func mudou(_ a: [UInt8]?, _ b: [UInt8]?) -> Double {
            guard let a, let b else { return 0 }
            var n = 0
            for y in 0..<9 { for x in 0..<16 { var s = 0; for j in 0..<10 { for i in 0..<10 { let k = (y * 10 + j) * W + x * 10 + i; s += abs(Int(a[k]) - Int(b[k])) } }; if s > 800 { n += 1 } } }
            return Double(n) / 144
        }
        var r = cs
        let m = cs.indices.map { max(mudou(qs[$0 * 3], qs[$0 * 3 + 1]), mudou(qs[$0 * 3 + 1], qs[$0 * 3 + 2])) > 0.12 }
        // câmera em tela cheia: a imagem muda sempre e isso não diz nada
        if m.filter({ $0 }).count * 10 > cs.count * 7 && cs.count > 5 { return cs }
        for k in cs.indices where m[k] { r[k].atencao = true; r[k].nota = ([r[k].nota, "a tela muda"]).filter { !$0.isEmpty }.joined(separator: ", ") }
        return r
    }

    /// "a gente vai a gente vai": corta a primeira vez. Uma palavra só, apenas se for das pequenas ("o o", "eu eu").
    static func repeticoes(_ ps: [Palavra]) -> [Corte] {
        let k = ps.map { Projeto.chave($0.texto) }; var r: [Corte] = [], i = 0
        let curtas: Set<String> = ["eu", "e", "ele", "ela", "voce", "vou", "vai", "vamos", "ai", "entao", "isso", "se", "mas", "como", "aqui", "esse", "essa", "este", "esta", "i", "we", "you", "it", "is", "so", "es", "yo", "se"]
        while i < ps.count {
            var achou = false
            for n in stride(from: min(7, (ps.count - i) / 2), through: 1, by: -1) {
                let q = Array(k[i..<i + n])
                guard Array(k[i + n..<i + 2 * n]) == q, !q.contains(""), n == 1 ? Transcricao.pequena(ps[i].texto.filter { $0.isLetter }) || curtas.contains(q[0]) : Set(q).count > 1,
                      ps[i + n].inicio - ps[i + n - 1].fim < 2 else { continue }
                var j = i + n
                while j + 2 * n <= ps.count, Array(k[j + n..<j + 2 * n]) == q, ps[j + n].inicio - ps[j + n - 1].fim < 2 { j += n }
                let x = ps[i].inicio - 0.03, y = ps[j].inicio - 0.03, longo = y - x > 4   // "alô, alô, alô": pode ser um teste de microfone
                r.append(Corte(x, y, .repeticao, nota: longo ? "repetição longa" : "", atencao: longo)); i = j + n; achou = true; break
            }
            if !achou { i += 1 }
        }
        return r.filter { $0.duracao > 0.12 }
    }

    /// Frases da transcrição, para numerar e para mostrar em linhas.
    public static func frases(_ ps: [Palavra]) -> [Range<Int>] {
        var r: [Range<Int>] = [], a = 0
        for i in ps.indices { let v = i + 1 < ps.count ? ps[i + 1].inicio - ps[i].fim : .infinity
            if Transcricao.fimDeFrase(ps[i].texto) || v > 1.2 || i - a >= 40 { r.append(a..<i + 1); a = i + 1 } }
        return r
    }

    static let pedido = """
    You help a teacher clean the recording of a live online class before publishing it as a video lesson. You get part of the transcript as numbered sentences. It was made by speech recognition and has errors.
    List only the passages that do not belong in a published lesson:
    - "personal": students are named or addressed while talking about their grades, projects, absences, dropping out, or health, or somebody gives an e-mail address, phone number, or password.
    - "admin": class housekeeping: attendance, deadlines, groups, who has not delivered, picking up material, the recording itself, scheduling.
    - "technical": trouble with the call or the computer that teaches nothing: can you hear me, is my screen visible, waiting for something to load, looking for a window or a cable.
    - "offtopic": small talk unrelated to the subject.
    Everything about the subject stays: examples, demonstrations (including strange words said to test a microphone or a model), mistakes that are explained, student questions about the subject, and their answers. Short fillers such as "ok", "nice", "all right?" stay too. When in doubt, leave it out of the list. Join neighboring sentences of the same kind into one passage, and cover the passage completely.
    Answer only with JSON: [{"from": 12, "to": 18, "kind": "admin", "why": "a few words in Portuguese"}]. Use [] if there is nothing.
    """

    /// Numa passagem só dela: junto com o resto, o modelo às vezes chama de "avisos" o que expõe um aluno.
    static let pedidoPessoal = """
    You protect the privacy of students in the recording of a live online class that will be published. You get part of the transcript as numbered sentences, made by speech recognition, with errors.
    List every passage where:
    - a student or colleague is mentioned or addressed by name (first names count), or
    - the speaker talks about the grades, missing work, absences, dropping out, group, or health of particular students, even without a name, or
    - somebody gives an e-mail address, phone number, or password.
    Names of companies, products, authors, and public figures do not count. The teacher speaking about himself does not count. General deadlines for everybody do not count.
    Start each passage where that subject starts and end it where it ends, including the answers.
    Answer only with JSON: [{"from": 12, "to": 18, "kind": "personal", "why": "a few words in Portuguese, without names"}]. Use [] if there is nothing.
    """

    static func assuntos(_ ps: [Palavra], com a: Assistente, progresso: (Double) -> Void) async throws -> [Corte] {
        let fs = frases(ps); var achados: [(Int, Int, Corte.Motivo, String)] = []
        let tipos: [String: Corte.Motivo] = ["personal": .pessoal, "admin": .avisos, "technical": .tecnico, "offtopic": .conversa]
        let partes = [pedidoPessoal, pedido].flatMap { q in stride(from: 0, to: fs.count, by: 50).map { (q, $0) } }
        for (k, (pedido, i)) in partes.enumerated() {
            try Task.checkCancellation(); progresso(Double(k) / Double(partes.count))
            let t = (i..<min(fs.count, i + 60)).map { k in "\(k + 1). " + ps[fs[k]].map(\.texto).joined(separator: " ") }.joined(separator: "\n")
            let r = try await a.perguntar(pedido, t, temperatura: 0)
            guard let x = r.firstIndex(of: "["), let y = r.lastIndex(of: "]"), x < y, let l = try? JSONSerialization.jsonObject(with: Data(r[x...y].utf8)) as? [[String: Any]] else { continue }
            for o in l { if let d = o["from"] as? Int, let e = o["to"] as? Int, d >= i + 1, e >= d, e <= min(fs.count, i + 60), let m = (o["kind"] as? String).flatMap({ tipos[$0] }) { achados.append((d - 1, e - 1, m, o["why"] as? String ?? "")) } }
        }
        // trechos que se cruzam (as partes têm 10 frases em comum) viram um; o motivo mais sério fica
        var juntos: [(Int, Int, Corte.Motivo, String)] = []
        func peso(_ m: Corte.Motivo) -> Int { Corte.Motivo.allCases.firstIndex(of: m)! }
        for x in achados.sorted(by: { ($0.0, $0.1) < ($1.0, $1.1) }) {
            let vao = juntos.last.map { ps[fs[x.0].lowerBound].inicio - ps[fs[$0.1].upperBound - 1].fim } ?? .infinity
            // numa conversa sobre alunos, o que há entre um nome e outro também é da conversa
            if let u = juntos.last, x.0 <= u.1 || (x.2 == u.2 && vao < (x.2 == .pessoal ? 15 : 3)) {
                let serio = peso(x.2) < peso(u.2)
                juntos[juntos.count - 1] = (u.0, max(u.1, x.1), serio ? x.2 : u.2, serio ? x.3 : u.3)
            } else { juntos.append(x) }
        }
        // técnico e conversa levam aviso: o modelo confunde demonstração com problema
        return juntos.compactMap { d, e, m, n in
            let (x, y) = limites(ps, fs[d].lowerBound, fs[e].upperBound - 1)
            return y - x >= (m == .pessoal ? 0.3 : 4) ? Corte(x, y, m, nota: n, atencao: m == .tecnico || m == .conversa) : nil
        }
    }

    /// Onde cortar para tirar as palavras i…j, deixando só um respiro entre a anterior e a seguinte.
    public static func limites(_ ps: [Palavra], _ i: Int, _ j: Int) -> (Double, Double) {
        let a = i > 0 ? max(ps[i - 1].fim, min(ps[i].inicio, ps[i - 1].fim + 0.2)) : max(0, ps[i].inicio - 0.3)
        let b = j + 1 < ps.count ? max(ps[j].fim, ps[j + 1].inicio - 0.15) : ps[j].fim + 0.3
        return (a, max(a + 0.02, b))
    }

    /// O ponto mais silencioso perto de t, para o corte não pegar meia sílaba.
    public static func quieto(_ t: Double, _ n: [Float], _ alcance: Double = 0.12) -> Double {
        let c = Int(t * 100), r = Int(alcance * 100); guard c - r > 2, c + r + 2 < n.count else { return t }
        func e(_ k: Int) -> Float { n[k - 1] + n[k] + n[k + 1] + Float(abs(k - c)) * 1e-5 }
        return Double((c - r...c + r).min { e($0) < e($1) }!) / 100
    }

    // O nível do som fica guardado, para os cortes feitos no texto também caírem no silêncio.
    static func lugarDoNivel(_ u: URL) -> URL {
        let t = (try? FileManager.default.attributesOfItem(atPath: u.path)[.size] as? Int) ?? 0
        let h = SHA256.hash(data: Data("\(u.lastPathComponent) \(t)".utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()
        return FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("com.mjrovai.estudio/niveis/\(h).bin")
    }
    static func guardar(_ n: [Float], de u: URL) throws {
        let f = lugarDoNivel(u); try FileManager.default.createDirectory(at: f.deletingLastPathComponent(), withIntermediateDirectories: true)
        try n.withUnsafeBytes { Data($0) }.write(to: f)
    }
    public static func nivelGuardado(_ u: URL) -> [Float] {
        guard let d = try? Data(contentsOf: lugarDoNivel(u)) else { return [] }
        return d.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
    }
}

// MARK: - Cortar e trazer de volta

extension Projeto {
    /// Onde um instante do arquivo está na linha do tempo; nil se foi cortado.
    public func naLinha(_ arquivo: String, _ s: Double) -> Double? {
        for t in trilhas { for c in t.clipes where c.arquivo == arquivo && s >= c.de - 0.001 && s < c.de + c.duracao { return c.inicio + s - c.de } }
        return nil
    }
    /// O instante do arquivo que se vê no ponto t da linha do tempo.
    public func naFonte(_ arquivo: String, _ t: Double) -> Double? {
        for x in trilhas { for c in x.clipes where c.arquivo == arquivo && t >= c.inicio - 0.001 && t < c.fim { return c.de + t - c.inicio } }
        return nil
    }
    /// O trecho já não está em nenhum clipe?
    public func cortado(_ arquivo: String, _ c: Corte) -> Bool { resta(arquivo, [c]) <= max(0.05, c.duracao * 0.3) }
    /// Quantos segundos destes trechos ainda estão no vídeo (o que se cruza conta uma vez).
    public func resta(_ arquivo: String, _ cs: [Corte]) -> Double {
        guard let t = trilhas.first(where: { $0.clipes.contains { $0.arquivo == arquivo } }) else { return 0 }
        var r = 0.0, ate = -1.0
        for c in cs.count > 1 ? cs.sorted(by: { $0.inicio < $1.inicio }) : cs {
            let x = max(c.inicio, ate); if c.fim <= x { continue }
            for k in t.clipes where k.arquivo == arquivo { r += max(0, min(c.fim, k.de + k.duracao) - max(x, k.de)) }
            ate = c.fim
        }
        return r
    }

    /// Tira trechos do arquivo da linha do tempo e fecha os espaços em todas as trilhas. Devolve quantos segundos saíram.
    @discardableResult public mutating func cortar(_ arquivo: String, _ trechos: [ClosedRange<Double>], pasta: URL) -> Double {
        guard let t = trilhas.first(where: { $0.clipes.contains { $0.arquivo == arquivo } }) else { return 0 }
        return tirar(t.clipes.filter { $0.arquivo == arquivo }.flatMap { c in
            trechos.compactMap { r in
                let a = max(r.lowerBound, c.de), b = min(r.upperBound, c.de + c.duracao); return b - a > 0.02 ? (c.inicio + a - c.de)...(c.inicio + b - c.de) : nil
            }
        }, pasta: pasta)
    }

    /// Tira trechos da linha do tempo, em todas as trilhas, e puxa o resto para trás.
    @discardableResult public mutating func tirar(_ trechos: [ClosedRange<Double>], pasta: URL) -> Double {
        let q = Double(formato.fps)
        var rs: [(Double, Double)] = []      // juntos, em ordem, em quadros inteiros
        for r in trechos.map({ (($0.lowerBound * q).rounded() / q, ($0.upperBound * q).rounded() / q) }).sorted(by: { $0.0 < $1.0 }) where r.1 > r.0 {
            if let u = rs.last, r.0 <= u.1 + 0.05 { rs[rs.count - 1].1 = max(u.1, r.1) } else { rs.append(r) }
        }
        guard !rs.isEmpty else { return 0 }
        func novo(_ t: Double) -> Double { t - rs.reduce(0) { $0 + max(0, min(t, $1.1) - $1.0) } }
        let sobras = Dictionary(trilhas.flatMap(\.clipes).filter { $0.cartao != nil }.map { ($0.id, sobra($0)) }, uniquingKeysWith: { a, _ in a })
        for i in trilhas.indices {
            var r: [Clipe] = []
            for c0 in trilhas[i].clipes {
                if let k = c0.cartao {      // o cartão não encurta: só acompanha a ponta do vídeo
                    var c = c0; if k.tipo == .fechamento { let s = sobras[c.id, default: 0]; c.inicio = novo(c.inicio + s) - s }
                    r.append(c); continue
                }
                let meus = rs.filter { $0.0 < c0.fim - 0.001 && $0.1 > c0.inicio + 0.001 }
                var c: Clipe? = c0
                if tipoMidia(c0.arquivo) == .imagem {       // uma foto só fica mais curta
                    c!.duracao = novo(c0.fim) - novo(c0.inicio); c!.inicio = novo(c0.inicio)
                    if c!.duracao > 0.05 { r.append(c!) }
                    continue
                }
                for m in meus {
                    guard let x = c else { break }
                    if m.0 > x.inicio + 0.001 { var (a, b) = dividir(x, em: m.0, pasta: pasta); a.inicio = novo(a.inicio); r.append(a); if m.1 < b.fim - 0.001 { b = dividir(b, em: m.1, pasta: pasta).1; c = b } else { c = nil } }
                    else if m.1 < x.fim - 0.001 { var b = dividir(x, em: m.1, pasta: pasta).1; b.id = x.id; c = b } else { c = nil }
                }
                if var x = c, x.duracao > 0.02 { x.inicio = novo(x.inicio); r.append(x) }
            }
            trilhas[i].clipes = r
        }
        for i in titulos.indices { (titulos[i].inicio, titulos[i].fim) = (novo(titulos[i].inicio), novo(titulos[i].fim)) }
        titulos.removeAll { $0.fim - $0.inicio < 0.1 }
        for l in legendas.indices {
            for i in legendas[l].itens.indices { (legendas[l].itens[i].inicio, legendas[l].itens[i].fim) = (novo(legendas[l].itens[i].inicio), novo(legendas[l].itens[i].fim)) }
            legendas[l].itens.removeAll { $0.fim - $0.inicio < 0.25 }
        }
        marcadores = marcadores.filter { m in !rs.contains { $0.0 < m && m < $0.1 } }.map(novo)
        if let m = miniatura { miniatura = rs.contains { $0.0 < m && m < $0.1 } ? nil : novo(m) }
        return rs.reduce(0) { $0 + $1.1 - $1.0 }
    }

    /// Põe de volta um trecho cortado do arquivo, no lugar dele, empurrando o resto.
    @discardableResult public mutating func devolver(_ arquivo: String, _ de: Double, _ ate: Double, pasta: URL) -> Bool {
        let meio = (de + ate) / 2
        guard let t = trilhas.first(where: { $0.clipes.contains { $0.arquivo == arquivo } }) else { return false }
        func vizinhos(_ t: Trilha) -> (Clipe?, Clipe?) {
            let cs = t.clipes.filter { $0.arquivo == arquivo }
            return (cs.filter { $0.de + $0.duracao <= meio }.max { $0.de < $1.de }, cs.filter { $0.de >= meio }.min { $0.de < $1.de })
        }
        let (a, b) = vizinhos(t); guard a != nil || b != nil else { return false }
        // só o que falta entre os vizinhos; perto deles, encosta
        var x = de, y = ate
        if let a { let f = a.de + a.duracao; if x < f + 0.08 { x = f } }
        if let b { if y > b.de - 0.08 { y = b.de } }
        guard y - x > 0.02 else { return false }
        let onde = a?.fim ?? b!.inicio
        abrirEspaco(em: onde, de: y - x, pasta: pasta)
        for i in trilhas.indices {
            let (a, b) = vizinhos(trilhas[i]); guard let m = a ?? b else { continue }
            guard abs((a?.fim ?? (b!.inicio - (y - x))) - onde) < 0.03 else { continue }
            var n = m; n.id = UUID().uuidString; n.de = x; n.duracao = y - x; n.inicio = onde; n.fadeEntrada = 0; n.fadeSaida = 0
            trilhas[i].clipes.append(n); trilhas[i].clipes.sort { $0.inicio < $1.inicio }
            // pedaços seguidos do mesmo arquivo voltam a ser um clipe
            var r: [Clipe] = []
            for c in trilhas[i].clipes {
                if let u = r.last, u.arquivo == arquivo, c.arquivo == arquivo, u.id == n.id || c.id == n.id || u.id == a?.id, abs(u.fim - c.inicio) < 0.002, abs(u.de + u.duracao - c.de) < 0.002, u.volumeDB == c.volumeDB, u.pip == c.pip {
                    r[r.count - 1].duracao += c.duracao; r[r.count - 1].fadeSaida = c.fadeSaida
                } else { r.append(c) }
            }
            trilhas[i].clipes = r
        }
        return true
    }
}

extension Projeto {
    /// Legendas do que ficou da gravação, nos tempos da linha do tempo.
    public func legendasDaFala(_ g: Gravacao, _ arquivo: String) -> [Legenda] {
        Transcricao.montar(g.palavras.compactMap { w in
            guard let t = naLinha(arquivo, (w.inicio + w.fim) / 2) else { return nil }
            let d = (w.fim - w.inicio) / 2; return Palavra(w.texto, max(0, t - d), t + d)
        }.sorted { $0.inicio < $1.inicio })
    }
}
