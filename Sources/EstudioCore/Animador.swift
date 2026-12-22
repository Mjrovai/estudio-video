import CoreGraphics
import CoreText
import CryptoKit
import Foundation
import ImageIO
import NaturalLanguage

/// As partes de um slide: blocos (caixa + ícone + texto) e setas entre eles, lidos do PowerPoint.
public struct FolhaSlide: Decodable, Sendable {
    public struct Bloco: Decodable, Sendable {
        public var ids: [Int], pai: Int?, tipo: String, texto: String, ponto: [Double]?, x: Double, y: Double, w: Double, h: Double
        public var area: Area { Area(x: x, y: y, w: w, h: h) }
    }
    public struct Seta: Decodable, Sendable { public var id: Int, de: Int?, para: Int?, seta: Bool, pontos: [[Double]] }
    public var id: Int, oculto: Bool, blocos: [Bloco], setas: [Seta]
    public var temFiguras: Bool { blocos.contains { $0.texto.isEmpty } }
}

/// Prepara as animações de um slide: descobre as partes, o que há por trás delas e em que palavra cada uma entra.
public enum Animador {

    public static func ler(_ pptx: URL) async throws -> [FolhaSlide] {
        try JSONDecoder().decode([FolhaSlide].self, from: try await Apresentacao.rodar(try Apresentacao.python(), ["-B", try script().path, "ler", pptx.path]))
    }
    static func script() throws -> URL { try Apresentacao.script().deletingLastPathComponent().appendingPathComponent("formas.py") }

    // MARK: Sugestão

    /// Em que palavra da narração se começa a falar de cada bloco. Os que a fala não menciona ficam de fora.
    static func mencoes(_ blocos: [String], _ texto: String, com a: Assistente?, imagem: Data? = nil) async throws -> (onde: [Int: Int], nomes: [Int: String]) {
        let ps = Projeto.palavras(texto)
        guard !ps.isEmpty else { return ([:], [:]) }
        guard let a else { return (porPalavras(blocos, ps), [:]) }
        let lingua = NLLanguageRecognizer.dominantLanguage(for: texto).flatMap { Locale(identifier: "en").localizedString(forLanguageCode: $0.rawValue) } ?? "Portuguese"
        let sistema = """
        You time the animation of a slide to its narration. You get the numbered blocks of the slide and the narration. They may be in different languages: match by meaning.
        For each block, copy the exact 2 to 5 consecutive words of the narration where the speaker STARTS talking about that block. Copy them letter by letter from the narration; never translate them.
        A block may be named in passing first and explained later: choose the place where it is explained. The blocks of one side of a comparison belong to the part of the narration about that side.
        If the narration does not talk about a block, use null. Two blocks may only share the same words if they are mentioned together.
        \(imagem == nil ? "" : "The image is the slide, with a numbered red box around each block. Look at what each picture shows (a photo, a microphone, a chart, a word cloud…) and match it to what the speaker says. A picture the narration never describes gets null; do not guess to fill the list.")
        "name" is what the block shows, in 1 to 4 words, written in \(lingua).
        Answer only with a JSON object like {"1": {"name": "microphone", "words": "words from the narration"}, "2": {"name": "chart", "words": null}}.
        """
        let lista = blocos.enumerated().map { "\($0 + 1). \($1.isEmpty ? "(picture)" : String($1.prefix(220)))" }.joined(separator: "\n")
        let r = try await a.perguntar(sistema, "BLOCKS\n\(lista)\n\nNARRATION\n\(ps.joined(separator: " "))", imagem: imagem, temperatura: 0)
        guard let i = r.firstIndex(of: "{"), let f = r.lastIndex(of: "}"), i < f, let j = try? JSONSerialization.jsonObject(with: Data(r[i...f].utf8)) as? [String: Any] else { return (porPalavras(blocos, ps), [:]) }
        let ks = ps.map(Projeto.chave); var m: [Int: Int] = [:], nomes: [Int: String] = [:]
        for (k, v) in j {
            guard let b = Int(k), blocos.indices.contains(b - 1) else { continue }
            if let n = (v as? [String: Any])?["name"] as? String, !n.isEmpty, !n.hasPrefix("(") { nomes[b - 1] = String(n.prefix(1).uppercased() + n.dropFirst().prefix(39)) }
            guard let s = (v as? String) ?? (v as? [String: Any])?["words"] as? String else { continue }
            let q = Projeto.palavras(s).map(Projeto.chave)
            // as mesmas palavras; se o modelo trocou alguma, o trecho mais parecido
            var onde = 0, n = 0
            for p in ks.indices { let x = zip(q, ks[p...]).filter { $0 == $1 }.count; if x > n { n = x; onde = p } }
            if n > 0, n * 2 >= q.count { m[b - 1] = onde }
        }
        // o modelo às vezes aponta uma frase que nada tem do bloco, quando as palavras dele estão noutro lugar da fala
        let raiz = ps.map { String(Projeto.chave($0).prefix(6)) }, pelas = porPalavras(blocos, ps)
        for (b, w) in m {
            let q = Set(Projeto.palavras(blocos[b]).map { String(Projeto.chave($0).prefix(6)) }.filter { $0.count > 2 })
            if let l = pelas[b], Set(raiz[w..<min(raiz.count, w + 12)]).isDisjoint(with: q) { m[b] = l }
        }
        return (m, nomes)
    }

    /// Sem modelo: o ponto da fala com mais palavras do bloco.
    static func porPalavras(_ blocos: [String], _ ps: [String]) -> [Int: Int] {
        let ks = ps.map { String(Projeto.chave($0).prefix(6)) }; var m: [Int: Int] = [:]
        for (b, t) in blocos.enumerated() {
            let q = Set(Projeto.palavras(t).map { String(Projeto.chave($0).prefix(6)) }.filter { $0.count > 3 })
            var n = 0
            for i in ks.indices where q.contains(ks[i]) { let x = Set(ks[i..<min(ks.count, i + 10)]).intersection(q).count; if x > n { n = x; m[b] = i } }
        }
        return m
    }

    /// Os passos sugeridos para um slide, na ordem da fala (ou de leitura, se não há narração).
    public static func sugerir(_ f: FolhaSlide, texto: String, imagem: URL? = nil, com a: Assistente?) async throws -> [PassoAnimado] {
        let ps = Projeto.palavras(texto), bs = f.blocos
        guard !bs.isEmpty else { return [] }
        // figuras não têm texto: o modelo precisa vê-las
        let ver = a?.visao == true && !ps.isEmpty && f.temFiguras ? imagem.flatMap { numerada($0, bs) } : nil
        var (m, nomes) = try await mencoes(bs.map(\.texto), texto, com: a, imagem: ver)
        if ps.isEmpty { for b in bs.indices { m[b] = b } }
        else {
            guard !m.isEmpty else { return [] }
            // o que a fala não menciona entra com quem lhe aponta uma seta, ou com o vizinho mais próximo. Uma frase larga logo abaixo do título fica sempre à vista.
            func longe(_ a: Int, _ b: Int) -> Double {
                let p = bs[a].area.rect, q = bs[b].area.rect
                return hypot(max(p.minX - q.maxX, q.minX - p.maxX, 0) * 16 / 9, max(p.minY - q.maxY, q.minY - p.maxY, 0)) + 0.1 * hypot((p.midX - q.midX) * 16 / 9, p.midY - q.midY)
            }
            let citados = Set(m.keys)
            var soltos = bs.indices.filter { b in m[b] == nil && bs[b].pai == nil && !(bs[b].y < 0.27 && bs[b].w > 0.6 && bs[b].h < 0.1) }
            while let b = soltos.first(where: { b in f.setas.contains { $0.para == b && $0.de.map { m[$0] != nil } ?? false } }) {
                m[b] = f.setas.filter { $0.para == b }.compactMap { $0.de.flatMap { m[$0] } }.max(); soltos.removeAll { $0 == b }
            }
            for b in soltos { if let v = citados.min(by: { longe($0, b) < longe($1, b) }) { m[b] = m[v] } }
        }
        // uma caixa entra antes do que está dentro dela
        for b in bs.indices { if let w = m[b] { var p = bs[b].pai; while let x = p { m[x] = min(m[x] ?? w, w); p = bs[x].pai } } }
        func antes(_ a: Int, _ b: Int) -> Bool {
            if m[a]! != m[b]! { return m[a]! < m[b]! }
            if bs[b].pai == a { return true }; if bs[a].pai == b { return false }
            if f.setas.contains(where: { $0.de == a && $0.para == b }) { return true }; if f.setas.contains(where: { $0.de == b && $0.para == a }) { return false }
            return a < b
        }
        let ordem = m.keys.sorted(by: antes)
        var r: [PassoAnimado] = [], donos: [Int] = []
        let pontos = bs.filter { $0.ponto != nil }.count
        for b in ordem {
            var p = PassoAnimado(area: bs[b].area)
            p.nome = String((bs[b].texto.isEmpty ? nomes[b] ?? (bs[b].tipo == "imagem" ? "Imagem" : "Desenho") : bs[b].texto).prefix(80)); p.formas = bs[b].ids
            if !ps.isEmpty { Projeto.prender(&p, m[b]!, ps) }
            // o que entra junto com outro, sem ser citado, não rouba o destaque
            if let u = r.last, u.palavra == p.palavra, !ps.isEmpty { p.destaque = false }
            // linha do tempo: a bolinha vai de marco em marco
            if pontos >= 3, let q = bs[b].ponto { p.bolinha = true; p.alvo = Ponto(q[0], q[1]) }
            r.append(p); donos.append(b)
        }
        // setas: aparecem com a ponta que entra por último, e a bolinha anda por elas
        for s in f.setas {
            // a linha de uma linha do tempo fica sempre à vista
            guard pontos < 3, let d = s.de, let p = s.para else { continue }
            let i = donos.firstIndex(of: d), j = donos.firstIndex(of: p)
            guard let k = [i, j].compactMap({ $0 }).max(), i != nil || j != nil else { continue }
            r[k].formas.append(s.id)
            guard s.seta, let j else { continue }
            let a = Ponto(s.pontos[0][0], s.pontos[0][1]), z = Ponto(s.pontos[1][0], s.pontos[1][1])
            if let i, i < j { r[j].bolinha = true; r[j].alvo = z; r[j].caminho = [a, z]; if r[i].alvo == nil { r[i].alvo = a; r[i].bolinha = true } }
        }
        return r
    }

    /// O slide com um número em cada bloco, para o modelo ver do que se trata.
    static func numerada(_ u: URL, _ bs: [FolhaSlide.Bloco]) -> Data? {
        guard let s = CGImageSourceCreateWithURL(u as CFURL, nil), let i = Imagens.ler(s) else { return nil }
        let w = 1280, h = Int(1280.0 * Double(i.height) / Double(i.width)), t = Tela(w, h), c = t.c, H = Double(h), W = Double(w)
        c.draw(i, in: CGRect(x: 0, y: 0, width: w, height: h))
        for (k, b) in bs.enumerated() {
            let r = CGRect(x: b.x * W, y: H - (b.y + b.h) * H, width: b.w * W, height: b.h * H)
            c.setStrokeColor(CGColor(srgbRed: 0.9, green: 0, blue: 0, alpha: 1)); c.setLineWidth(3); c.stroke(r)
            let n = CTLineCreateWithAttributedString(NSAttributedString(string: "\(k + 1)", attributes: [.init(kCTFontAttributeName as String): CTFontCreateWithName("Helvetica-Bold" as CFString, 24, nil), .init(kCTForegroundColorAttributeName as String): CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)]))
            let q = CGRect(x: min(max(0, r.minX), W - 36), y: min(max(0, r.maxY - 30), H - 30), width: k > 8 ? 36 : 26, height: 30)
            c.setFillColor(CGColor(srgbRed: 0.9, green: 0, blue: 0, alpha: 1)); c.fill(q)
            c.textPosition = CGPoint(x: q.minX + 5, y: q.minY + 6); CTLineDraw(n, c)
        }
        guard let m = c.makeImage() else { return nil }
        let d = NSMutableData()
        guard let o = CGImageDestinationCreateWithData(d, "public.jpeg" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(o, m, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        return CGImageDestinationFinalize(o) ? d as Data : nil
    }

    // MARK: O que há por trás de cada bloco

    public struct Pedido: Sendable {
        public var clipe: String, slide: Int?, imagem: URL, passos: [PassoAnimado], instantes: [Double]
        public init(clipe: String, slide: Int?, imagem: URL, passos: [PassoAnimado], instantes: [Double]) { self.clipe = clipe; self.slide = slide; self.imagem = imagem; self.passos = passos; self.instantes = instantes }
        /// Os passos que aparecem, do primeiro ao último.
        var ordem: [Int] { passos.indices.filter { passos[$0].aparece }.sorted { (instantes[$0], $0) < (instantes[$1], $1) } }
    }
    public struct Pronto: Sendable { public var clipe: String, passos: [PassoAnimado], semSlide: Bool }

    static let L = 1920

    /// Desenha o slide como está antes de cada passo (sem ele e sem os que vêm depois), e guarda só o pedaço que muda. Com `limpar`, tira os passos em que nada muda. `folhas` vazio = imagem sem PowerPoint: o lugar é pintado com a cor em volta.
    public static func preparar(_ pedidos: [Pedido], pptx: URL?, folhas: [FolhaSlide], destino: URL, limpar: Bool = false, progresso: @escaping @Sendable (Double) -> Void) async throws -> [Pronto] {
        let fm = FileManager.default
        try fm.createDirectory(at: destino, withIntermediateDirectories: true)
        let temp = fm.temporaryDirectory.appendingPathComponent("estudio-animar-" + UUID().uuidString)
        try fm.createDirectory(at: temp, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: temp) }
        var prontos: [Pronto] = []
        let lo = URL(fileURLWithPath: "/Applications/LibreOffice.app/Contents/MacOS/soffice"), temLO = fm.isExecutableFile(atPath: lo.path)
        let lote = 8
        for i in stride(from: 0, to: pedidos.count, by: lote) {
            let ps = Array(pedidos[i..<min(pedidos.count, i + lote)])
            var paginas: [[Any]] = [], onde: [[Int]] = []       // por pedido: página do slide inteiro e uma por passo (-1 = sem forma)
            for p in ps {
                guard let s = p.slide, pptx != nil, temLO, let f = folhas.first(where: { $0.id == s }), p.passos.contains(where: { $0.aparece && !$0.formas.isEmpty }) else { onde.append([]); continue }
                // filhos que não têm passo próprio vão com o recipiente
                let comPasso = Set(p.passos.filter(\.aparece).flatMap(\.formas))
                var some = Set<Int>(), o = [Int](repeating: 0, count: p.ordem.count + 1)
                paginas.append([s, [Int]()]); o[p.ordem.count] = paginas.count - 1
                for (n, k) in p.ordem.enumerated().reversed() {
                    let a = p.passos[k]
                    if !a.formas.isEmpty {
                        let blocos = Set(f.blocos.indices.filter { b in f.blocos[b].ids.contains { a.formas.contains($0) } })
                        some.formUnion(a.formas)
                        for b in f.blocos where b.pai.map(blocos.contains) ?? false && !b.ids.contains(where: comPasso.contains) { some.formUnion(b.ids) }
                        paginas.append([s, some.sorted()])
                    }
                    o[n] = paginas.count - 1
                }
                onde.append(o)
            }
            var pdf: CGPDFDocument?
            if !paginas.isEmpty, let pptx {
                let base = temp.appendingPathComponent("l\(i)"), pj = base.appendingPathExtension("json"), pp = base.appendingPathExtension("pptx")
                try JSONSerialization.data(withJSONObject: paginas).write(to: pj)
                _ = try await Apresentacao.rodar(try Apresentacao.python(), ["-B", try script().path, "etapas", pptx.path, pj.path, pp.path])
                _ = try await Apresentacao.rodar(lo, ["-env:UserInstallation=\(temp.appendingPathComponent("perfil").absoluteString)", "--headless", "--convert-to", "pdf", "--outdir", temp.path, pp.path])
                pdf = CGPDFDocument(base.appendingPathExtension("pdf") as CFURL)
                guard pdf?.numberOfPages == paginas.count else { throw ErroApresentacao.falhou("o LibreOffice não desenhou as etapas do slide") }
            }
            for (k, p) in ps.enumerated() {
                try Task.checkCancellation()
                let doc = pdf, o = onde[k]
                prontos.append(try await Task.detached { try pedacos(p, doc, o, destino, limpar) }.value)
                progresso(Double(i + k + 1) / Double(pedidos.count))
            }
        }
        return prontos
    }

    /// Uma imagem em RGBA, com L pontos de largura.
    final class Tela {
        let w: Int, h: Int, c: CGContext
        var d: UnsafeMutablePointer<UInt8> { c.data!.assumingMemoryBound(to: UInt8.self) }
        init(_ w: Int, _ h: Int) {
            self.w = w; self.h = h
            c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            c.interpolationQuality = .high
        }
        func pdf(_ p: CGPDFPage) {
            let b = p.getBoxRect(.cropBox)
            c.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: w, height: h))
            c.saveGState(); c.scaleBy(x: CGFloat(w) / b.width, y: CGFloat(h) / b.height); c.translateBy(x: -b.minX, y: -b.minY); c.drawPDFPage(p); c.restoreGState()
        }
    }

    private static func pedacos(_ p: Pedido, _ pdf: CGPDFDocument?, _ onde: [Int], _ destino: URL, _ limpar: Bool) throws -> Pronto {
        guard let fonte = CGImageSourceCreateWithURL(p.imagem as CFURL, nil), let img = Imagens.ler(fonte) else { throw ErroMontagem.arquivoFaltando(p.imagem.lastPathComponent) }
        let W = L, H = max(1, Int((Double(L) * Double(img.height) / Double(img.width)).rounded()))
        let orig = Tela(W, H); orig.c.draw(img, in: CGRect(x: 0, y: 0, width: W, height: H))
        var cheia: Tela?, semSlide = false
        if let pdf, let n = onde.last, let pg = pdf.page(at: n + 1) {
            let t = Tela(W, H); t.pdf(pg)
            // é mesmo este slide? compara as duas imagens em quadradinhos
            var ruins = 0, total = 0
            for y in stride(from: 8, to: H - 8, by: 24) { for x in stride(from: 8, to: W - 8, by: 24) {
                var a = 0, b = 0
                for j in stride(from: -8, to: 8, by: 4) { for i in stride(from: -8, to: 8, by: 4) { let q = ((y + j) * W + x + i) * 4; a += Int(orig.d[q]) + Int(orig.d[q + 1]) + Int(orig.d[q + 2]); b += Int(t.d[q]) + Int(t.d[q + 1]) + Int(t.d[q + 2]) } }
                total += 1; if abs(a - b) > 16 * 3 * 40 { ruins += 1 }
            } }
            if ruins * 100 > total * 14 { semSlide = true } else { cheia = t }
        }
        var passos = p.passos, nada = Set<String>()
        let ordem = p.ordem, tudo = CGRect(x: 0, y: 0, width: W, height: H)
        for k in passos.indices { passos[k].fundo = nil; passos[k].lugarFundo = Area(x: 0, y: 0, w: 0, h: 0) }
        func lugar(_ a: Area) -> CGRect { CGRect(x: a.x * Double(W) - 3, y: a.y * Double(H) - 3, width: a.w * Double(W) + 6, height: a.h * Double(H) + 6).integral.intersection(tudo) }
        /// Pinta uma área com a cor mais comum em volta dela.
        func pintar(_ t: Tela, _ r0: CGRect) {
            guard r0.width > 2, r0.height > 2 else { return }
            var cs: [[Int]] = [[], [], []]
            func pega(_ x: Int, _ y: Int) { if x >= 0, x < W, y >= 0, y < H { let q = (y * W + x) * 4; for c in 0..<3 { cs[c].append(Int(t.d[q + c])) } } }
            for x in stride(from: Int(r0.minX), to: Int(r0.maxX), by: 3) { pega(x, Int(r0.minY) - 2); pega(x, Int(r0.maxY) + 2) }
            for y in stride(from: Int(r0.minY), to: Int(r0.maxY), by: 3) { pega(Int(r0.minX) - 2, y); pega(Int(r0.maxX) + 2, y) }
            let m = cs.map { c in c.isEmpty ? 0 : c.sorted()[c.count / 2] }
            for y in Int(r0.minY)..<Int(r0.maxY) { for x in Int(r0.minX)..<Int(r0.maxX) { let q = (y * W + x) * 4; for c in 0..<3 { t.d[q + c] = UInt8(m[c]) } } }
        }
        /// O slide antes do passo `n` da ordem: sem ele e sem os seguintes.
        func estado(_ n: Int) -> Tela {
            let t = Tela(W, H)
            if cheia != nil, let pg = pdf?.page(at: onde[n] + 1) { t.pdf(pg) } else { t.c.draw(img, in: tudo) }
            for k in ordem[n...] where cheia == nil || passos[k].formas.isEmpty { pintar(t, lugar(passos[k].area)) }
            return t
        }
        var depois = cheia ?? orig
        for (n, k) in ordem.enumerated().reversed() {
            let tela = estado(n), r0 = lugar(passos[k].area), d = tela.d, e = depois.d, o = orig.d
            defer { depois = tela }
            guard r0.width > 2, r0.height > 2 else { continue }
            func dif(_ a: UnsafeMutablePointer<UInt8>, _ b: UnsafeMutablePointer<UInt8>, _ q: Int) -> Int { max(abs(Int(a[q]) - Int(b[q])), abs(Int(a[q + 1]) - Int(b[q + 1])), abs(Int(a[q + 2]) - Int(b[q + 2]))) }
            var alfa = [UInt8](repeating: 0, count: W * H), x0 = W, y0 = H, x1 = 0, y1 = 0
            func marca(_ xa: Int, _ ya: Int, _ xb: Int, _ yb: Int) {
                let xa = max(0, xa), ya = max(0, ya), xb = min(W, xb), yb = min(H, yb)
                for y in ya..<yb { for x in xa..<xb { alfa[y * W + x] = 1 } }
                x0 = min(x0, xa); y0 = min(y0, ya); x1 = max(x1, xb); y1 = max(y1, yb)
            }
            // tudo o que muda quando ele entra: sombra, texto que passa da caixa, as setas dele
            for y in 0..<H { for x in 0..<W where dif(d, e, (y * W + x) * 4) > 3 { marca(x - 4, y - 4, x + 5, y + 5) } }
            guard x1 > x0 else { nada.insert(passos[k].id); continue }
            marca(Int(r0.minX), Int(r0.minY), Int(r0.maxX), Int(r0.maxY))
            if cheia != nil {
                // a imagem do PowerPoint não é igual à do LibreOffice: o texto pode sobrar um pouco para fora. Segue o que sobrou onde o fundo é liso.
                let g = 8, cw = W / g, ch = H / g
                var sujo = [Bool](repeating: false, count: cw * ch), meu = sujo
                for y in 0..<ch { for x in 0..<cw {
                    var lo = 255, hi = 0, m = 0, dentro = false
                    for j in 0..<g { for i in 0..<g { let z = (y * g + j) * W + x * g + i, q = z * 4; if alfa[z] == 1 { dentro = true }; m = max(m, dif(o, d, q)); lo = min(lo, Int(d[q + 1])); hi = max(hi, Int(d[q + 1])) } }
                    meu[y * cw + x] = dentro; sujo[y * cw + x] = m > 40 && hi - lo < 40
                } }
                var frente = meu.indices.filter { meu[$0] }
                for _ in 0..<40 where !frente.isEmpty {
                    var nova: [Int] = []
                    for z in frente { let x = z % cw, y = z / cw
                        for j in max(0, y - 1)...min(ch - 1, y + 1) { for i in max(0, x - 2)...min(cw - 1, x + 2) where sujo[j * cw + i] && !meu[j * cw + i] {
                            meu[j * cw + i] = true; nova.append(j * cw + i); marca(i * g - 3, j * g - 3, i * g + g + 3, j * g + g + 3)
                        } }
                    }
                    frente = nova
                }
            }
            let caixa = CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
            let cw = Int(caixa.width), ch = Int(caixa.height), rec = Tela(cw, ch)
            for y in 0..<ch { for x in 0..<cw {
                let q = ((y + Int(caixa.minY)) * W + x + Int(caixa.minX)), z = (y * cw + x) * 4
                if alfa[q] == 1 { for c in 0..<3 { rec.d[z + c] = tela.d[q * 4 + c] }; rec.d[z + 3] = 255 } else { for c in 0..<4 { rec.d[z + c] = 0 } }
            } }
            let hash = SHA256.hash(data: Data(bytes: rec.d, count: cw * ch * 4)).prefix(8).map { String(format: "%02x", $0) }.joined()
            let u = destino.appendingPathComponent("animacao-\(hash).png")
            if !FileManager.default.fileExists(atPath: u.path) {
                guard let i = rec.c.makeImage(), let d = CGImageDestinationCreateWithURL(u as CFURL, "public.png" as CFString, 1, nil) else { continue }
                CGImageDestinationAddImage(d, i, nil); guard CGImageDestinationFinalize(d) else { continue }
            }
            passos[k].fundo = u.path
            passos[k].lugarFundo = Area(x: caixa.minX / Double(W), y: caixa.minY / Double(H), w: caixa.width / Double(W), h: caixa.height / Double(H))
        }
        var ts = p.instantes
        if limpar { ts = passos.indices.filter { !nada.contains(passos[$0].id) }.map { ts[$0] }; passos.removeAll { nada.contains($0.id) } }
        for (k, x) in Projeto.escondidos(passos, ts).enumerated() { passos[k].escondidos = x }
        return Pronto(clipe: p.clipe, passos: passos, semSlide: semSlide)
    }
}
