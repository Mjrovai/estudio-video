import CoreGraphics
import Foundation
import ImageIO

/// O que muda no vídeo quando a apresentação é corrigida. Só compara; `Projeto.atualizar` aplica.
public struct PlanoSlides: Sendable {
    public struct Antigo: Sendable, Identifiable { public var id: String { arquivo }; public var arquivo: String, rotulo: String, posicao: Int }
    public struct Item: Sendable, Identifiable {
        public var id = UUID().uuidString
        public var slide: Slide
        /// Arquivo da imagem antiga; nil = slide novo.
        public var antigo: String?
        public var mudou = false
        /// Nota do PowerPoint diferente do texto que está no projeto, e se é para usá-la.
        public var nota: String?
        public var usarNota = false
        /// Pode ser um dos que não acharam par, muito mudado: a pessoa escolhe.
        public var duvida = false
    }
    public var itens: [Item]
    public var antigos: [Antigo]
    /// Quase nada bate: deve ser outra apresentação.
    public var estranha = false

    public var saem: [Antigo] { let u = Set(itens.compactMap(\.antigo)); return antigos.filter { !u.contains($0.arquivo) } }
    public var duvidas: Int { saem.isEmpty ? 0 : itens.filter(\.duvida).count }
    public var novos: Int { itens.filter { $0.antigo == nil }.count }
    public var mudados: Int { itens.filter { $0.antigo != nil && $0.mudou }.count }
    /// Quase todas as imagens mudaram: deve ser outra forma de desenhar (PDF do PowerPoint ou LibreOffice), não correção.
    public var redesenhada: Bool { let c = itens.filter { $0.antigo != nil }.count; return c >= 4 && Double(mudados) > 0.6 * Double(c) }
    public var foraDeOrdem: Bool {
        let pos = Dictionary(uniqueKeysWithValues: antigos.map { ($0.arquivo, $0.posicao) }), o = itens.compactMap { $0.antigo.flatMap { pos[$0] } }
        return zip(o, o.dropFirst()).contains { $0 > $1 }
    }
    public var nada: Bool { novos == 0 && mudados == 0 && saem.isEmpty && !foraDeOrdem && !itens.contains { $0.nota != nil } }

    // MARK: comparar

    static let padrao = #" - slide \d+\.png$"#
    static func deck(_ a: String) -> String? {
        let n = (a as NSString).lastPathComponent
        guard let r = n.range(of: padrao, options: .regularExpression) else { return nil }
        return n[..<r.lowerBound].replacingOccurrences(of: #" \(\d+\)$"#, with: "", options: .regularExpression)
    }

    /// Os slides que já estão no projeto, na ordem do vídeo.
    public static func noProjeto(_ p: Projeto, nome: String? = nil) -> [Antigo] {
        let cs = p.trilhas.filter { $0.tipo == .video }.flatMap(\.clipes).filter { deck($0.arquivo) != nil }.sorted { $0.inicio < $1.inicio }
        let grupos = Dictionary(grouping: cs) { deck($0.arquivo)! }
        let guardado = p.apresentacao.map { (($0 as NSString).lastPathComponent as NSString).deletingPathExtension }
        let qual = [nome, guardado].compactMap { $0 }.first { grupos[$0] != nil } ?? grupos.max { $0.value.count < $1.value.count }?.key
        var vistos = Set<String>(), r: [Antigo] = []
        for c in qual.flatMap({ grupos[$0] }) ?? [] where vistos.insert(c.arquivo).inserted { r.append(Antigo(arquivo: c.arquivo, rotulo: c.nome ?? "\(r.count + 1). Slide", posicao: r.count)) }
        return r
    }

    static func titulo(_ rotulo: String) -> String {
        let t = rotulo.replacingOccurrences(of: #"^\d+\. "#, with: "", options: .regularExpression)
        return t == "Slide" ? "" : t
    }

    public static func comparar(_ p: Projeto, pasta: URL, com slides: [Slide], nome: String, lingua: String) -> PlanoSlides {
        let antigos = noProjeto(p, nome: nome)
        let clipes = Dictionary(p.trilhas.flatMap(\.clipes).map { ($0.arquivo, $0) }, uniquingKeysWith: { a, _ in a })
        // imagens pequenas (parecença) e médias (o que mudou)
        let urls = antigos.map { Projeto.url($0.arquivo, pasta: pasta) } + slides.map(\.imagem)
        var medias = [[UInt8]?](repeating: nil, count: urls.count)
        medias.withUnsafeMutableBufferPointer { b in
            nonisolated(unsafe) let b = b
            DispatchQueue.concurrentPerform(iterations: urls.count) { i in b[i] = cinza(urls[i]) }
        }
        let residuos = semFundo(medias.map { $0.map(reduzir) })
        let n = antigos.count, m = slides.count
        func par(_ i: Int, _ j: Int) -> Double { guard let a = residuos[i], let b = residuos[n + j] else { return 0 }; return zip(a, b).reduce(0) { $0 + $1.0 * $1.1 } }
        func diferentes(_ i: Int, _ j: Int) -> Int { guard let a = medias[i], let b = medias[n + j] else { return .max }; var k = 0; for q in a.indices where abs(Int(a[q]) - Int(b[q])) > 40 { k += 1 }; return k }
        let ta = antigos.map { titulo($0.rotulo) }, tn = slides.map { String($0.titulo.prefix(50)) }

        var deJ = [Int?](repeating: nil, count: m), usado = Set<Int>()
        func casar(_ i: Int, _ j: Int) { deJ[j] = i; usado.insert(i) }
        // entre candidatos, o que guarda melhor a ordem
        func perto(_ cs: [Int], _ j: Int) -> Int? {
            let antes = (0..<j).reversed().lazy.compactMap { deJ[$0] }.first
            return cs.min { abs($0 - (antes.map { $0 + 1 } ?? j)) < abs($1 - (antes.map { $0 + 1 } ?? j)) }
        }
        var confia = false
        // com números confiáveis dos dois lados, números diferentes são slides diferentes
        func livre(_ i: Int, _ j: Int) -> Bool { !usado.contains(i) && !(confia && slides[j].id != nil && clipes[antigos[i].arquivo]?.slide != nil) }
        // 1. o número interno do PowerPoint, se os slides que ele junta se parecem (toda apresentação começa a contar do mesmo número)
        let porId = Dictionary(antigos.indices.compactMap { i in clipes[antigos[i].arquivo]?.slide.map { ($0, i) } }, uniquingKeysWith: { a, _ in a })
        let pares = slides.indices.compactMap { j in slides[j].id.flatMap { porId[$0] }.map { ($0, j) } }
        let bons = pares.filter { (!ta[$0].isEmpty && ta[$0] == tn[$1]) || diferentes($0, $1) < 6 || diferentes($0, $1) < L * A / 66 }.count
        if !pares.isEmpty, Double(bons) >= 0.4 * Double(pares.count) { confia = true; for (i, j) in pares where !usado.contains(i) { casar(i, j) } }
        // 2. imagem igual  3. mesmo título
        for j in 0..<m where deJ[j] == nil { if let i = perto((0..<n).filter { !usado.contains($0) && diferentes($0, j) < 6 }, j) { casar(i, j) } }
        for j in 0..<m where deJ[j] == nil && !tn[j].isEmpty { if let i = perto((0..<n).filter { livre($0, j) && ta[$0] == tn[j] }, j) { casar(i, j) } }
        // 4. a nota é o texto que está no projeto
        let limpo = { (t: String) in t.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
        let textos = Dictionary(p.narracoes.compactMap { x in x.clipe.map { ($0, limpo(x.texto)) } }, uniquingKeysWith: { a, _ in a })
        let deI = antigos.map { clipes[$0.arquivo].flatMap { textos[$0.id] } ?? "" }
        for j in 0..<m where deJ[j] == nil && slides[j].notas.count > 20 { let t = limpo(slides[j].notas); if let i = perto((0..<n).filter { livre($0, j) && deI[$0] == t }, j) { casar(i, j) } }
        // 5. quase a mesma imagem: slides diferentes do mesmo modelo chegam a mudar só 2% dos pontos
        var resto: [(Int, Int, Int)] = []
        for j in 0..<m where deJ[j] == nil { for i in 0..<n where livre(i, j) { let d = diferentes(i, j); if d < L * A / 66 { resto.append((d, i, j)) } } }
        for (_, i, j) in resto.sorted(by: { $0.0 < $1.0 }) where deJ[j] == nil && !usado.contains(i) { casar(i, j) }
        // 6. o resto não se adivinha: se há um antigo sem par no mesmo intervalo, ou parecido, a pessoa diz
        var duvida = Set<Int>()
        for j in 0..<m where deJ[j] == nil {
            let a = (0..<j).reversed().lazy.compactMap { deJ[$0] }.first ?? -1, b = (j..<m).lazy.compactMap { deJ[$0] }.first ?? n
            if (0..<n).contains(where: { livre($0, j) && (($0 > a && $0 < b) || par($0, j) > 0.5) }) { duvida.insert(j) }
        }

        var plano = PlanoSlides(itens: [], antigos: antigos)
        for j in 0..<m { plano.itens.append(plano.item(slides[j], deJ[j].map { antigos[$0].arquivo }, mudou: deJ[j].map { diferentes($0, j) >= 6 } ?? false, p, lingua)); plano.itens[j].duvida = duvida.contains(j) }
        plano.estranha = Double(usado.count) < 0.3 * Double(max(1, min(n, m)))
        return plano
    }

    func item(_ s: Slide, _ antigo: String?, mudou: Bool, _ p: Projeto, _ lingua: String) -> Item {
        var it = Item(slide: s, antigo: antigo, mudou: mudou)
        guard let antigo, !s.notas.isEmpty else { return it }
        let ids = Set(p.trilhas.flatMap(\.clipes).filter { $0.arquivo == antigo }.map(\.id))
        let limpo = { (t: String) in t.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
        if let n = p.narracoes.first(where: { $0.clipe.map(ids.contains) ?? false }), !n.vazia {
            // numa versão traduzida, a nota está noutra língua: não serve
            guard n.lingua == lingua, limpo(s.notas) != limpo(n.texto), n.nota.map(limpo) != limpo(s.notas) else { return it }
            it.nota = s.notas; it.usarNota = n.nota.map(limpo) == limpo(n.texto)
        } else { it.nota = s.notas; it.usarNota = true }
        return it
    }

    /// A pessoa diz qual é o slide antigo (nil: é novo).
    public mutating func trocar(_ id: String, para antigo: String?, _ p: Projeto, lingua: String) {
        guard let k = itens.firstIndex(where: { $0.id == id }) else { return }
        if let antigo, let o = itens.firstIndex(where: { $0.antigo == antigo && $0.id != id }) { itens[o].antigo = nil; itens[o].nota = nil }
        var novo = item(itens[k].slide, antigo, mudou: antigo != nil, p, lingua); novo.id = id; itens[k] = novo
    }

    static let L = 480, A = 270
    static func cinza(_ u: URL) -> [UInt8]? {
        guard let s = CGImageSourceCreateWithURL(u as CFURL, nil), let i = CGImageSourceCreateImageAtIndex(s, 0, nil) else { return nil }
        var px = [UInt8](repeating: 0, count: L * A)
        guard px.withUnsafeMutableBytes({ b -> Bool in
            guard let c = CGContext(data: b.baseAddress, width: L, height: A, bitsPerComponent: 8, bytesPerRow: L, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            c.interpolationQuality = .medium; c.draw(i, in: CGRect(x: 0, y: 0, width: L, height: A)); return true
        }) else { return nil }
        return px
    }
    static func reduzir(_ p: [UInt8]) -> [Double] {
        let e = 10, w = L / e, h = A / e
        var r = [Double](repeating: 0, count: w * h)
        for y in 0..<h * e { for x in 0..<w * e { r[(y / e) * w + x / e] += Double(p[y * L + x]) } }
        return r
    }
    /// Tira o que todos os slides têm em comum (o modelo) e normaliza: o produto de dois é a parecença, de -1 a 1.
    static func semFundo(_ v: [[Double]?]) -> [[Double]?] {
        let c = v.compactMap { $0 }; guard let t = c.first?.count else { return v }
        var media = [Double](repeating: 0, count: t); for x in c { for i in 0..<t { media[i] += x[i] / Double(c.count) } }
        return v.map { $0.map { x in
            let d = zip(x, media).map { $0 - $1 }, s = d.reduce(0) { $0 + $1 * $1 }.squareRoot()
            return s > 0 ? d.map { $0 / s } : d
        } }
    }
}

extension Projeto {
    public struct Atualizado: Sendable { public init() {}; public var trocadas = 0, novos = 0, tirados = 0, textos = 0, porConferir = 0, conferirSons = false }

    /// Aplica o plano. `imagem`: caminho, já dentro do projeto, da imagem de cada slide que mudou ou é novo (por id do item).
    public mutating func atualizar(_ plano: PlanoSlides, imagem: [String: String], tirar: Bool, voz: String, lingua l: String) -> Atualizado {
        var r = Atualizado()
        let doPlano = Set(plano.antigos.map(\.arquivo))
        guard let t = trilhas.indices.filter({ trilhas[$0].tipo == .video }).max(by: { a, b in
            trilhas[a].clipes.filter { doPlano.contains($0.arquivo) }.count < trilhas[b].clipes.filter { doPlano.contains($0.arquivo) }.count }) else { return r }

        // 1. a trilha dos slides em blocos: um slide (inteiro ou dividido), ou o que a pessoa pôs entre eles
        struct Bloco { var arquivo: String?; var ini: Double; var fim: Double; var ids: Set<String>; var ultimo: Double }
        var blocos: [Bloco] = [], vistos = Set<String>()
        for c in trilhas[t].clipes.sorted(by: { $0.inicio < $1.inicio }) {
            let eh = doPlano.contains(c.arquivo)
            if let u = blocos.last, eh ? u.arquivo == c.arquivo : (u.arquivo == nil) { blocos[blocos.count - 1].ids.insert(c.id); blocos[blocos.count - 1].ultimo = max(u.ultimo, c.fim); continue }
            // o mesmo slide outra vez, mais adiante: fica preso ao que vem antes
            let a = eh && vistos.insert(c.arquivo).inserted ? c.arquivo : nil
            blocos.append(Bloco(arquivo: a, ini: c.inicio, fim: 0, ids: [c.id], ultimo: c.fim))
        }
        for k in blocos.indices { blocos[k].fim = k + 1 < blocos.count ? blocos[k + 1].ini : blocos[k].ultimo }

        // 2. a ordem nova: o que não é slide segue o que vinha antes dele
        let saem = Set(plano.saem.map(\.arquivo)), fica = Set(plano.itens.compactMap(\.antigo))
        enum Peca { case velha(Int), nova(PlanoSlides.Item) }
        var pecas: [Peca] = [], seguem: [String: [Int]] = [:], comeco: [Int] = [], cauda: [Int] = [], atual: String?
        let ultimoSlide = blocos.lastIndex { $0.arquivo != nil } ?? -1
        var fora: [Int] = []
        for (k, b) in blocos.enumerated() {
            if let a = b.arquivo, fica.contains(a) { atual = a; continue }
            if let a = b.arquivo, saem.contains(a), tirar { fora.append(k); continue }
            if k > ultimoSlide { cauda.append(k) } else if let a = atual { seguem[a, default: []].append(k) } else { comeco.append(k) }
        }
        pecas += comeco.map { .velha($0) }
        for it in plano.itens {
            guard let a = it.antigo else { pecas.append(.nova(it)); continue }
            if let k = blocos.firstIndex(where: { $0.arquivo == a }) { pecas.append(.velha(k)) }
            pecas += (seguem[a] ?? []).map { .velha($0) }
        }
        pecas += cauda.map { .velha($0) }

        // 3. os que saem levam a narração, e o que estava só por cima deles
        for k in fora {
            let b = blocos[k]
            for n in narracoes.indices where narracoes[n].clipe.map(b.ids.contains) ?? false { var x = narracoes[n]; tirarVoz(&x); narracoes[n] = x }
            narracoes.removeAll { $0.clipe.map(b.ids.contains) ?? false }
            func dentro(_ i: Double, _ f: Double) -> Bool { i >= b.ini - 0.02 && f <= b.fim + 0.02 }
            let vozes = Set(narracoes.compactMap(\.som)), presas = Set(narracoes.flatMap(\.legendas))
            for i in trilhas.indices { trilhas[i].clipes.removeAll { b.ids.contains($0.id) || (i != t && !vozes.contains($0.id) && dentro($0.inicio, $0.fim)) } }
            titulos.removeAll { dentro($0.inicio, $0.fim) }
            for i in legendas.indices { legendas[i].itens.removeAll { !presas.contains($0.id) && dentro($0.inicio, $0.fim) } }
            marcadores.removeAll { $0 > 0.001 && $0 >= b.ini && $0 < b.fim }
            if let m = miniatura, m >= b.ini, m < b.fim { miniatura = nil }
            r.tirados += 1
        }

        // 4. os lugares novos
        let mexe = r.tirados > 0 || pecas.contains { if case .nova = $0 { return true }; return false }
            || { let o = pecas.compactMap { p -> Int? in if case .velha(let k) = p { return k }; return nil }; return zip(o, o.dropFirst()).contains { $0 > $1 } }()
        var novosClipes: [(Clipe, PlanoSlides.Item)] = []
        if mexe, let zero = blocos.first?.ini {
            var x = zero, delta = [Double](repeating: 0, count: blocos.count)
            for p in pecas {
                switch p {
                case .velha(let k): delta[k] = x - blocos[k].ini; x += blocos[k].fim - blocos[k].ini
                case .nova(let it):
                    var c = Clipe(arquivo: imagem[it.id] ?? it.slide.imagem.path, inicio: x, duracao: Imagens.duracaoPadrao, nome: nil)
                    c.slide = it.slide.id; novosClipes.append((c, it)); x = c.fim
                }
            }
            let fimVelho = blocos.last!.fim, fimNovo = x
            func passo(_ s: Double) -> Double {
                if s < zero - 0.02 { return 0 }
                if s >= fimVelho - 0.02 { return fimNovo - fimVelho }
                return blocos.lastIndex { $0.ini <= s + 0.02 }.map { delta[$0] } ?? 0
            }
            var dono: [String: Double] = [:]      // vozes e legendas vão com o seu slide, mesmo que comecem fora dele
            for n in narracoes { if let c = n.clipe, let k = blocos.firstIndex(where: { $0.ids.contains(c) }) { for i in [n.som].compactMap({ $0 }) + n.legendas { dono[i] = delta[k] } } }
            let primeiro = blocos[0].fim
            for i in trilhas.indices { for j in trilhas[i].clipes.indices {
                let c = trilhas[i].clipes[j]
                if i == t { if let k = blocos.firstIndex(where: { $0.ids.contains(c.id) }) { trilhas[i].clipes[j].inicio += delta[k] }; continue }
                if let d = dono[c.id] { trilhas[i].clipes[j].inicio += d; continue }
                if trilhas[i].tipo != .video { r.conferirSons = true }
                if c.inicio <= zero + 0.05 && c.fim > primeiro + 0.5 { continue }      // a música de fundo começa sempre no começo
                trilhas[i].clipes[j].inicio = max(0, c.inicio + passo(c.inicio))
            } }
            for i in titulos.indices { let d = passo(titulos[i].inicio); titulos[i].inicio += d; titulos[i].fim += d }
            for i in legendas.indices {
                for j in legendas[i].itens.indices { let q = legendas[i].itens[j], d = dono[q.id] ?? passo(q.inicio); legendas[i].itens[j].inicio += d; legendas[i].itens[j].fim += d }
                legendas[i].ordenar()
            }
            marcadores = marcadores.map { $0 > 0.001 ? $0 + passo($0) : $0 }.sorted()
            if let m = miniatura { miniatura = max(0, m + passo(m)) }
            for n in narracoes.indices where narracoes[n].clipe == nil && narracoes[n].som == nil { narracoes[n].inicio += passo(narracoes[n].inicio) }
            trilhas[t].clipes += novosClipes.map(\.0)
            trilhas[t].clipes.sort { $0.inicio < $1.inicio }
        }

        // 5. imagens, nomes e textos
        let modelo = narracoes.first { $0.clipe != nil }
        func nova(_ c: Clipe, _ it: PlanoSlides.Item, _ texto: String) {
            var n = Narracao(clipe: c.id, inicio: c.inicio); n.texto = texto; n.nota = it.slide.notas
            n.voz = modelo?.voz ?? voz; n.lingua = modelo?.lingua ?? l; n.lugarClipe = c.inicio; narracoes.append(n)
        }
        for (k, it) in plano.itens.enumerated() {
            let nome = "\(k + 1). \(it.slide.titulo.isEmpty ? "Slide" : String(it.slide.titulo.prefix(50)))"
            guard let a = it.antigo else {
                guard let c = novosClipes.first(where: { $0.1.id == it.id })?.0 else { continue }
                for i in trilhas.indices { for j in trilhas[i].clipes.indices where trilhas[i].clipes[j].id == c.id { trilhas[i].clipes[j].nome = nome } }
                if !it.slide.notas.isEmpty { nova(c, it, it.slide.notas) }
                r.novos += 1; continue
            }
            var ids: [String] = []
            for i in trilhas.indices { for j in trilhas[i].clipes.indices where trilhas[i].clipes[j].arquivo == a && !ids.contains(trilhas[i].clipes[j].id) {
                ids.append(trilhas[i].clipes[j].id)
                if it.mudou, let u = imagem[it.id] { trilhas[i].clipes[j].arquivo = u }
                trilhas[i].clipes[j].slide = it.slide.id
                if trilhas[i].clipes[j].nome?.range(of: #"^\d+\. "#, options: .regularExpression) != nil { trilhas[i].clipes[j].nome = nome }
            } }
            if it.mudou { r.trocadas += 1 }
            let q = narracoes.firstIndex { $0.clipe.map(ids.contains) ?? false }
            if it.usarNota, let nota = it.nota {
                if let q { narracoes[q].texto = nota; narracoes[q].nota = nota; narracoes[q].rascunho = nil; narracoes[q].traduzido = nil; narracoes[q].slideMudou = nil; r.textos += 1 }
                else if let c = trilhas.flatMap(\.clipes).first(where: { ids.contains($0.id) }) { nova(c, it, nota); r.textos += 1 }
            } else if let q {
                if it.nota != nil { narracoes[q].nota = it.slide.notas }      // já respondeu: não pergunta de novo pela mesma nota
                if it.mudou && !narracoes[q].vazia { narracoes[q].slideMudou = true; r.porConferir += 1 }
            }
        }
        let usados = Set(trilhas.flatMap { $0.clipes.map(\.arquivo) })
        midias.removeAll { doPlano.contains($0) && !usados.contains($0) }
        return r
    }
}
