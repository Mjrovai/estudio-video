import CoreGraphics
import Foundation

/// Um texto para ser falado: preso a uma foto ou vídeo, ou solto a partir de um instante.
public struct Narracao: Codable, Equatable, Identifiable, Sendable {
    public var id = UUID().uuidString
    public var texto = ""
    public var voz = "rovai"
    public var lingua = "pt"
    /// Foto ou vídeo que ela acompanha; nil = presa só ao tempo.
    public var clipe: String?
    /// Onde a voz começa (sem clipe).
    public var inicio: Double = 0
    public var comLegenda = true
    public var esticar = true
    /// O que foi gerado: o clipe de som, as legendas e a assinatura do texto usado.
    public var som: String?
    public var legendas: [String] = []
    public var gerado: String?
    /// Começo de cada palavra dentro do som, para as animações.
    public var tempos: [Double]?
    /// Frases em que o Whisper ouviu outra coisa.
    public var duvida: String?
    /// Texto escrito pela IA que ninguém revisou ainda.
    public var rascunho: Bool?
    /// O rascunho é uma tradução do texto da pessoa.
    public var traduzido: Bool?
    /// A nota do PowerPoint de onde o texto veio, para saber depois quem mudou o quê.
    public var nota: String?
    /// A imagem do slide foi trocada e ninguém conferiu o texto ainda.
    public var slideMudou: Bool?
    /// Trecho escrito a partir da fala gravada de um vídeo, para ser dito por outra voz no mesmo lugar.
    public var trecho: Bool?
    /// Trilhas com a fala gravada que este trecho substitui.
    public var calar: [String]?
    /// Aparece no Roteiro: acompanha uma imagem ou é um trecho.
    public var noRoteiro: Bool { clipe != nil || trecho == true }
    /// Lugares da última vez, para o som e as legendas acompanharem a imagem.
    /// Quanto a foto já foi alongada por causa da fala.
    var esticado: Double?
    var lugarClipe: Double?, lugarSom: Double?, lugarLegenda: Double?

    public init(clipe: String? = nil, inicio: Double = 0) { self.clipe = clipe; self.inicio = inicio }
    /// O texto sem as marcas entre colchetes: o que vai para a legenda.
    public var falado: String { Expressao.semMarcas(texto) }
    public var assinatura: String { "\(voz)|\(lingua)|\(texto.trimmingCharacters(in: .whitespacesAndNewlines))" }
    public var vazia: Bool { !falado.contains { $0.isLetter || $0.isNumber } }
    /// Tem texto e ainda não há voz, ou o texto mudou depois.
    public var falta: Bool { !vazia && (som == nil || gerado != assinatura) }
    /// Troca quem fala; se a voz não fala a língua do texto, passa para a primeira que ela fala.
    public mutating func trocarVoz(_ v: String) { voz = v; if let i = Voz.com(v)?.idiomas, !i.contains(lingua) { lingua = i.first ?? "pt" } }
    /// Duração aproximada da fala (cerca de 15 letras por segundo).
    public var estimativa: Double { Double(falado.trimmingCharacters(in: .whitespacesAndNewlines).count) / 15 + Expressao.segundos(texto) }
}

/// Marcas que se escrevem no texto para a voz fazer uma pausa ou um som. A legenda não as mostra.
public struct Expressao: Sendable {
    public let marca: String, nome: String
    public static let pausas = [Expressao(marca: "[pausa]", nome: "Pausa de 1 s"), Expressao(marca: "[pausa 2]", nome: "Pausa de 2 s"), Expressao(marca: "[pausa 0,5]", nome: "Pausa curta")]
    public static let sons = [Expressao(marca: "[risada]", nome: "Risada"), Expressao(marca: "[surpresa]", nome: "Surpresa (oh!)"), Expressao(marca: "[susto]", nome: "Susto (ah!)"),
                              Expressao(marca: "[uau]", nome: "Admiração (uá!)"), Expressao(marca: "[suspiro]", nome: "Suspiro"),
                              Expressao(marca: "[dúvida]", nome: "Dúvida (ah?)"), Expressao(marca: "[desagrado]", nome: "Desagrado (hm)")]
    static let regra = #"\[[^\]\n]{1,80}\]"#
    /// As que o narrador entende (também os nomes em inglês e espanhol).
    static let conhecida = #"(?i)^\[\s*((pausa|pause)\s*[\d.,]*\s*s?|risada|riso|risa|laughter|laugh|suspiro|sigh|surpresa|sorpresa|surprise|susto|startled|uau|guau|wow|d[uú]vida|duda|doubt|desagrado|displeased)\s*\]$"#

    static func marcas(_ s: String) -> [Range<String.Index>] {
        var r: [Range<String.Index>] = [], i = s.startIndex
        while let x = s.range(of: regra, options: .regularExpression, range: i..<s.endIndex) { r.append(x); i = x.upperBound }
        return r
    }
    public static func semMarcas(_ s: String) -> String { tirar(s) { _ in true } }
    /// Tira só o que o narrador não entende, como "[clique]".
    static func semDesconhecidas(_ s: String) -> String { tirar(s) { $0.range(of: conhecida, options: .regularExpression) == nil } }
    private static func tirar(_ s: String, _ f: (String) -> Bool) -> String {
        var r = s; for x in marcas(s).reversed() where f(String(s[x])) { r.removeSubrange(x) }
        return r.replacingOccurrences(of: " {2,}", with: " ", options: .regularExpression)
    }
    static func segundos(_ s: String) -> Double {
        marcas(s).map { String(s[$0]) }.filter { $0.range(of: conhecida, options: .regularExpression) != nil }.reduce(0) { a, m in
            guard m.lowercased().contains("pau") else { return a + 1 }
            return a + min(10, Double(m.filter { $0.isNumber || $0 == "," || $0 == "." }.replacingOccurrences(of: ",", with: ".")) ?? 1)
        }
    }
}

/// Uma voz do OmniVoice: amostra (.wav e .txt com o mesmo nome) e ajustes aprovados.
public struct Voz: Identifiable, Sendable {
    public var id: String, nome: String
    var linguas: [String: (ref: String, instruct: String, passos: Int)]
    var perfil: String
    public var idiomas: [String] { ["pt", "en", "es"].filter { linguas[$0] != nil } }

    private static let trava = NSLock()
    nonisolated(unsafe) private static var lidas: [Voz]?
    public static var todas: [Voz] {
        trava.lock(); defer { trava.unlock() }
        if let l = lidas { return l }
        let l = ler(); lidas = l; return l
    }
    static func reler() { trava.lock(); lidas = nil; trava.unlock() }
    /// A primeira voz que fala a língua; sem nenhuma, a de sempre.
    public static func padrao(_ lingua: String) -> String { todas.first { $0.idiomas.contains(lingua) }?.id ?? "rovai" }
    /// Criada no app: a pessoa pode apagá-la.
    public var criada: Bool { FileManager.default.fileExists(atPath: Ferramentas.vozes.appendingPathComponent(id).path) }

    static func identificar(_ nome: String) -> String {
        let s = nome.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "pt")).lowercased()
        return "voz-" + s.replacingOccurrences(of: "[^a-z0-9]+", with: "-", options: .regularExpression).trimmingCharacters(in: CharacterSet(charactersIn: "-"))
    }
    /// Guarda a amostra. Com o mesmo nome e outra língua, a voz passa a falar as duas.
    @discardableResult public static func guardar(_ a: Amostra, nome: String, lingua: String, texto: String) throws -> Voz {
        let id = identificar(nome), d = Ferramentas.vozes.appendingPathComponent(id)
        try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        try Data(contentsOf: a.arquivo).write(to: d.appendingPathComponent(lingua + ".wav"), options: .atomic)
        try texto.trimmingCharacters(in: .whitespacesAndNewlines).write(to: d.appendingPathComponent(lingua + ".txt"), atomically: true, encoding: .utf8)
        try JSONSerialization.data(withJSONObject: ["nome": nome, "perfil": "narracao", "num_step": 32], options: .prettyPrinted).write(to: d.appendingPathComponent("voz.json"), options: .atomic)
        reler()
        guard let v = com(id) else { throw ErroNarracao.semVoz }
        return v
    }
    /// Vai para o Lixo.
    public static func apagar(_ id: String) throws { try FileManager.default.trashItem(at: Ferramentas.vozes.appendingPathComponent(id), resultingItemURL: nil); reler() }

    private static func ler() -> [Voz] {
        let casa = Ferramentas.casa, fm = FileManager.default, soCriadas = Ferramentas.outra != nil
        func tem(_ r: String) -> Bool { fm.fileExists(atPath: r + ".wav") && fm.fileExists(atPath: r + ".txt") }
        func ficha(_ d: String) -> [String: Any]? { fm.contents(atPath: d + "/voz.json").flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } }
        var r: [Voz] = []
        let o = casa + "/video/Omnivoice/"
        let minha = ["pt": (ref: o + "ref-rovai-pt-24k", instruct: "male, middle-aged, low pitch", passos: 16),
                     "en": (ref: o + "ref-rovai-en-24k", instruct: "", passos: 32),
                     "es": (ref: o + "ref-rovai-es-24k-corto", instruct: "", passos: 32)].filter { tem($0.value.ref) && !soCriadas }
        if !minha.isEmpty { r.append(Voz(id: "rovai", nome: "Marcelo Rovai", linguas: minha, perfil: "narracao")) }
        // criadas no app: uma pasta por voz, um par de arquivos por língua
        let c = Ferramentas.vozes.path
        for n in ((try? fm.contentsOfDirectory(atPath: c)) ?? []).sorted() {
            guard let j = ficha("\(c)/\(n)") else { continue }
            var ls: [String: (ref: String, instruct: String, passos: Int)] = [:]
            for l in ["pt", "en", "es"] where tem("\(c)/\(n)/\(l)") { ls[l] = (ref: "\(c)/\(n)/\(l)", instruct: "", passos: j["num_step"] as? Int ?? 32) }
            if !ls.isEmpty { r.append(Voz(id: n, nome: j["nome"] as? String ?? n, linguas: ls, perfil: j["perfil"] as? String ?? "narracao")) }
        }
        // personagens do skill video-voices: uma pasta por voz
        let d = casa + "/.claude/skills/video-voices/voices"
        for n in (soCriadas ? [] : (try? fm.contentsOfDirectory(atPath: d)) ?? []).sorted() where tem("\(d)/\(n)/ref") {
            guard let j = ficha("\(d)/\(n)") else { continue }
            r.append(Voz(id: n, nome: n == "mjrobot" ? "MJRoBot" : (j["nome"] as? String ?? n),
                         linguas: [(j["lingua"] as? String ?? "pt"): (ref: "\(d)/\(n)/ref", instruct: "", passos: j["num_step"] as? Int ?? 32)], perfil: j["perfil"] as? String ?? "limpa"))
        }
        return r
    }
    public static func com(_ id: String) -> Voz? { todas.first { $0.id == id } }
}

public enum ErroNarracao: LocalizedError {
    case semPrograma, semVoz, falhou(String)
    public var errorDescription: String? {
        switch self {
        case .semPrograma: return "Falta o programa de voz. Instale em Ajuda → Preparar este Mac…"
        case .semVoz: return "Falta uma voz nesta língua. Crie em Ajuda → Vozes…"
        case .falhou(let m): return "A narração falhou: \(m)"
        }
    }
}

public struct FalaPronta: Sendable { public var id: String, arquivo: URL, duracao: Double, palavras: [Palavra], duvida: String?, ritmo: Double = 1 }

/// Conversa com Recursos/narrador/narrador.py. O programa fica aberto uns dois minutos depois do último pedido,
/// para a próxima fala não esperar o modelo carregar, e sai sozinho.
public actor Narrador {
    public static let unico = Narrador()
    private var processo: Process?, entrada: FileHandle?
    private var linhas: AsyncStream<String>.Iterator?
    private let fim = Transcricao.Cauda()

    static func script() -> URL? {
        let b = Bundle.main.bundleURL
        return [Bundle.main.resourceURL?.appendingPathComponent("narrador"), b.appendingPathComponent("Video Editor Studio.app/Contents/Resources/narrador"), URL(fileURLWithPath: "/Applications/Video Editor Studio.app/Contents/Resources/narrador")]
            .compactMap { $0?.appendingPathComponent("narrador.py") }.first { FileManager.default.fileExists(atPath: $0.path) }
    }

    private func abrir() throws {
        if let p = processo, p.isRunning { return }
        guard let s = Self.script(), let py = Ferramentas.pythonDaVoz else { throw ErroNarracao.semPrograma }
        signal(SIGPIPE, SIG_IGN)
        let p = Process(), i = Pipe(), o = Pipe(), e = Pipe()
        p.executableURL = py; p.arguments = ["-B", s.path]
        p.standardInput = i; p.standardOutput = o; p.standardError = e
        var amb = ProcessInfo.processInfo.environment
        amb["PATH"] = Ferramentas.caminho
        p.environment = amb
        let cauda = fim
        e.fileHandleForReading.readabilityHandler = { h in
            let d = h.availableData
            if d.isEmpty { h.readabilityHandler = nil } else { cauda.juntar(String(decoding: d, as: UTF8.self)) }
        }
        let (fluxo, c) = AsyncStream<String>.makeStream()
        nonisolated(unsafe) var resto = Data()
        o.fileHandleForReading.readabilityHandler = { h in
            let d = h.availableData
            if d.isEmpty { h.readabilityHandler = nil; c.finish(); return }
            resto.append(d)
            while let k = resto.firstIndex(of: 10) { c.yield(String(decoding: resto[resto.startIndex..<k], as: UTF8.self)); resto = Data(resto[(k + 1)...]) }
        }
        try p.run()
        processo = p; entrada = i.fileHandleForWriting; linhas = fluxo.makeAsyncIterator()
    }

    /// Gera um arquivo por fala na pasta dada. Todas as falas de um pedido são da mesma voz e língua.
    public func gerar(_ ns: [Narracao], pasta: URL, tomadas: Int = 3, trocas: [String: String], semente: Int = 0, cabe: Double? = nil,
                      progresso: @escaping @Sendable (Double, String) -> Void) async throws -> [FalaPronta] {
        guard let n0 = ns.first, let v = Voz.com(n0.voz), let l = v.linguas[n0.lingua] else { throw ErroNarracao.semVoz }
        try abrir()
        let p = processo!
        let pedido: [String: Any] = ["cabe": cabe ?? 0, "saida": pasta.path, "lingua": n0.lingua, "tomadas": tomadas, "trocas": trocas, "semente": semente,
                                     "voz": ["ref": l.ref, "instruct": l.instruct, "passos": l.passos, "perfil": v.perfil] as [String: Any],
                                     "itens": ns.map { ["id": "narracao-" + UUID().uuidString.prefix(8).lowercased(), "texto": $0.texto] }]
        do { try entrada?.write(contentsOf: try JSONSerialization.data(withJSONObject: pedido) + Data([10])) }
        catch { processo = nil; throw ErroNarracao.falhou(fim.ultimaLinha) }
        var it = linhas
        defer { linhas = it }
        return try await withTaskCancellationHandler {
            while let s = await it?.next() {
                guard s.hasPrefix("@@"), let j = try? JSONSerialization.jsonObject(with: Data(s.dropFirst(2).utf8)) as? [String: Any] else { continue }
                if let e = j["erro"] as? String { throw ErroNarracao.falhou(e) }
                if let f = j["p"] as? Double { progresso(f, j["etapa"] as? String ?? "") }
                if let r = j["pronto"] as? [[String: Any]], r.count == ns.count {
                    return zip(ns, r).map { n, x in
                        let ps = (x["palavras"] as? [[Any]] ?? []).compactMap { w -> Palavra? in
                            guard w.count == 3, let t = w[0] as? String, let a = w[1] as? Double, let b = w[2] as? Double else { return nil }
                            return Palavra(t, a, b)
                        }
                        let d = (x["duvidas"] as? [[String: String]] ?? []).map { "“\($0["texto"] ?? "")” soou como “\($0["ouvi"] ?? "")”" }
                        return FalaPronta(id: n.id, arquivo: URL(fileURLWithPath: x["arquivo"] as? String ?? ""), duracao: x["duracao"] as? Double ?? 0,
                                          palavras: ps, duvida: d.isEmpty ? nil : d.joined(separator: "\n"), ritmo: x["ritmo"] as? Double ?? 1)
                    }
                }
            }
            processo = nil
            if Task.isCancelled { throw CancellationError() }
            throw ErroNarracao.falhou(fim.ultimaLinha)
        } onCancel: { p.terminate() }
    }

    /// "IA = iá, MJRoBot = ême jota rôbóti"
    public static func trocas(_ s: String) -> [String: String] {
        var r: [String: String] = [:]
        for x in s.components(separatedBy: CharacterSet(charactersIn: ",;\n")) {
            let p = x.components(separatedBy: "=").map { $0.trimmingCharacters(in: .whitespaces) }
            if p.count == 2, !p[0].isEmpty, !p[1].isEmpty { r[p[0]] = p[1] }
        }
        return r
    }
}

extension Projeto {
    static let folgaAntes = 0.3, folgaDepois = 0.6

    func clipe(_ id: String?) -> Clipe? { id.flatMap { id in trilhas.lazy.flatMap(\.clipes).first { $0.id == id } } }

    /// Onde a voz começa.
    public func comeco(_ n: Narracao) -> Double {
        if let s = clipe(n.som) { return s.inicio }
        if let c = clipe(n.clipe) { return c.inicio + Projeto.folgaAntes }
        return n.inicio
    }

    /// Quanto tempo um trecho tem até o próximo (ou até o fim do vídeo).
    public func cabe(_ n: Narracao) -> Double? {
        guard n.trecho == true else { return nil }
        let t = comeco(n), fim = trilhas.filter { $0.tipo == .video }.flatMap(\.clipes).map(\.fim).max() ?? .infinity
        let prox = narracoes.filter { $0.trecho == true && $0.id != n.id }.map { comeco($0) }.filter { $0 > t + 0.01 }.min().map { $0 - 0.08 } ?? fim
        return prox > t + 0.2 && prox.isFinite ? prox - t : nil
    }
    /// Segundos que a voz pronta passa do trecho.
    public func passa(_ n: Narracao) -> Double { guard let c = cabe(n), let s = clipe(n.som) else { return 0 }; return max(0, s.duracao - c - 0.05) }

    /// Põe a fala pronta na trilha de narração, com as legendas nos tempos das palavras. Uma foto curta
    /// demais fica mais longa, e o que vem depois dela anda junto. Devolve avisos para a pessoa.
    public mutating func por(_ f: FalaPronta, assinatura: String, arquivo: String) -> [String] {
        guard let k = narracoes.firstIndex(where: { $0.id == f.id }) else { return [] }
        var n = narracoes[k], avisos: [String] = []
        let velho = clipe(n.som), t = comeco(n)
        let t0 = velho.flatMap { v in trilhas.firstIndex { $0.clipes.contains { $0.id == v.id } } }
        tirarVoz(&n)
        // a foto espera a fala terminar
        if let c = clipe(n.clipe), t < c.fim {
            let falta = t + f.duracao + Projeto.folgaDepois - c.fim
            if n.esticar && tipoMidia(c.arquivo) == .imagem {
                // alonga o que falta; se a fala nova é mais curta, devolve o que a anterior tinha alongado
                let d = max(falta, -min(n.esticado ?? 0, max(0, c.duracao - 1)))
                if abs(d) > 0.01 { alongar(c.id, d); n.esticado = (n.esticado ?? 0) + d }
            } else if falta > 0.01 {
                if falta > Projeto.folgaDepois + 0.05 { avisos.append("A fala passa \(String(format: "%.1f", falta - Projeto.folgaDepois).replacingOccurrences(of: ".", with: ",")) s do fim da imagem.") }
            }
        }
        if let c = cabe(n), f.duracao > c + 0.05 { avisos.append("Há fala que não coube no trecho: encurte os textos marcados no Roteiro.") }
        var i = t0 ?? trilhas.firstIndex { $0.tipo == .audio && $0.nome.lowercased().folding(options: .diacriticInsensitive, locale: nil).contains("narra") }
        if i == nil { trilhas.append(Trilha(nome: "Narração", tipo: .audio)); i = trilhas.count - 1 }
        var s = Clipe(arquivo: arquivo, inicio: t, duracao: f.duracao, volumeDB: velho?.volumeDB ?? 0, nome: String(n.falado.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40)))
        if let v = velho { s.id = v.id }
        if trilhas[i!].clipes.contains(where: { $0.inicio < s.fim - 0.02 && $0.fim > s.inicio + 0.02 }) { avisos.append("A fala ficou por cima de outra na trilha \(trilhas[i!].nome).") }
        if trilhas[i!].muda { avisos.append("A trilha \(trilhas[i!].nome) está muda.") }
        if n.trecho == true { calarOriginal(n, ate: s.fim) }
        trilhas[i!].clipes.append(s)
        n.som = s.id; n.gerado = assinatura; n.duvida = f.duvida; n.inicio = t; n.tempos = Projeto.alinhar(Projeto.palavras(n.texto), f.palavras)
        if n.comLegenda {
            var ls = Transcricao.montar(f.palavras)
            for j in ls.indices { ls[j].inicio += t; ls[j].fim += t }
            let l: Int
            if let x = legendas.firstIndex(where: { $0.lingua == n.lingua }) ?? legendas.firstIndex(where: { $0.lingua.hasPrefix(n.lingua) }) { l = x }
            else { legendas.append(Legendas(lingua: n.lingua)); l = legendas.count - 1 }
            // não encosta na legenda seguinte
            if let u = ls.indices.last, let prox = legendas[l].itens.map(\.inicio).filter({ $0 > ls[u].inicio }).min(), prox < ls[u].fim, prox >= t + f.duracao - 0.3 { ls[u].fim = prox }
            if legendas[l].itens.contains(where: { o in ls.contains { $0.inicio < o.fim - 0.01 && o.inicio < $0.fim - 0.01 } }) { avisos.append("Já havia outra legenda neste trecho.") }
            legendas[l].itens += ls; legendas[l].ordenar()
            n.legendas = ls.map(\.id)
        }
        narracoes[k] = n; guardarLugares(k)
        return avisos
    }

    /// O começo de cada palavra do texto. O que a voz diz pode vir partido de outro jeito ("44%" e "44", "%").
    static func alinhar(_ ps: [String], _ f: [Palavra]) -> [Double]? {
        let q = f.filter { !chave($0.texto).isEmpty }
        guard !ps.isEmpty, !q.isEmpty else { return nil }
        if q.count == ps.count { return q.map(\.inicio) }
        // pela quantidade de letras já ditas
        let total = Double(q.reduce(0) { $0 + chave($1.texto).count }), meu = Double(ps.reduce(0) { $0 + chave($1).count })
        var r: [Double] = [], x = 0.0, j = 0, y = 0.0
        for p in ps {
            let alvo = x / meu * total
            while j + 1 < q.count, y + Double(chave(q[j].texto).count) <= alvo + 0.5 { y += Double(chave(q[j].texto).count); j += 1 }
            r.append(q[j].inicio); x += Double(chave(p).count)
        }
        return r
    }

    /// Tira o som e as legendas de uma narração.
    public mutating func tirarVoz(_ n: inout Narracao) {
        let som = n.som, ls = Set(n.legendas)
        if som != nil { for i in trilhas.indices { trilhas[i].clipes.removeAll { $0.id == som } } }
        if !ls.isEmpty { for l in legendas.indices { legendas[l].itens.removeAll { ls.contains($0.id) } } }
        n.som = nil; n.legendas = []; n.gerado = nil; n.duvida = nil; n.tempos = nil
    }

    /// Aumenta um clipe e empurra o que começa depois dele, em todas as trilhas. O que já estava tocando (uma música) continua sem corte.
    mutating func alongar(_ id: String, _ d: Double) {
        guard let i = trilhas.firstIndex(where: { $0.clipes.contains { $0.id == id } }), let j = trilhas[i].clipes.firstIndex(where: { $0.id == id }) else { return }
        let c = trilhas[i].clipes[j]
        // com fusão, o clipe seguinte começa antes do fim deste
        let t = min(c.fim, trilhas[i].clipes.filter { $0.inicio > c.inicio + 0.001 }.map(\.inicio).min() ?? c.fim)
        trilhas[i].clipes[j].duracao += d
        for a in trilhas.indices { for b in trilhas[a].clipes.indices where trilhas[a].clipes[b].inicio >= t - 0.02 && trilhas[a].clipes[b].id != id { trilhas[a].clipes[b].inicio += d } }
        for k in narracoes.indices where narracoes[k].clipe == nil && narracoes[k].som == nil && narracoes[k].inicio >= t - 0.02 { narracoes[k].inicio += d }
        mover(depoisDe: t, d)
        for k in narracoes.indices { guardarLugares(k) }
    }

    private func primeiraLegenda(_ n: Narracao) -> Double? {
        let s = Set(n.legendas); return s.isEmpty ? nil : legendas.lazy.flatMap(\.itens).filter { s.contains($0.id) }.map(\.inicio).min()
    }
    private mutating func guardarLugares(_ k: Int) {
        narracoes[k].lugarClipe = clipe(narracoes[k].clipe)?.inicio
        narracoes[k].lugarSom = clipe(narracoes[k].som)?.inicio
        narracoes[k].lugarLegenda = primeiraLegenda(narracoes[k])
    }

    /// Depois de qualquer mudança: a voz acompanha a imagem e as legendas acompanham a voz, se ainda não foram junto.
    public mutating func acompanharNarracoes() {
        for k in narracoes.indices {
            var n = narracoes[k]
            if n.clipe != nil && clipe(n.clipe) == nil { n.inicio = clipe(n.som)?.inicio ?? n.lugarClipe ?? n.inicio; n.clipe = nil }   // imagem apagada: a fala fica no tempo
            if n.som != nil && clipe(n.som) == nil { tirarVoz(&n) }                                                               // voz apagada: as legendas dela também
            narracoes[k] = n
            func parado(_ a: Double?, _ b: Double?) -> Bool { a != nil && b != nil && abs(a! - b!) < 0.001 }
            if let c = clipe(n.clipe)?.inicio, let c0 = n.lugarClipe, abs(c - c0) > 0.001, parado(clipe(n.som)?.inicio, n.lugarSom) {
                for i in trilhas.indices { for j in trilhas[i].clipes.indices where trilhas[i].clipes[j].id == n.som { trilhas[i].clipes[j].inicio = max(0, trilhas[i].clipes[j].inicio + c - c0) } }
            }
            if let s = clipe(n.som)?.inicio, let s0 = n.lugarSom, abs(s - s0) > 0.001, parado(primeiraLegenda(n), n.lugarLegenda) {
                let ids = Set(n.legendas)
                for l in legendas.indices {
                    for i in legendas[l].itens.indices where ids.contains(legendas[l].itens[i].id) { legendas[l].itens[i].inicio = max(0, legendas[l].itens[i].inicio + s - s0); legendas[l].itens[i].fim += s - s0 }
                    legendas[l].ordenar()
                }
            }
            if let s = clipe(n.som)?.inicio { narracoes[k].inicio = s }
            guardarLugares(k)
        }
        narracoes.removeAll { $0.vazia && $0.som == nil && !$0.noRoteiro }
    }
}
