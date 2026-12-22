import AVFoundation
import CoreImage
import CoreText
import CryptoKit
import Foundation
import ImageIO

/// Um retângulo da imagem, em frações da largura e da altura, a partir do alto à esquerda.
public struct Area: Codable, Equatable, Sendable {
    public var x: Double, y: Double, w: Double, h: Double
    public init(x: Double, y: Double, w: Double, h: Double) { self.x = x; self.y = y; self.w = w; self.h = h }
    public var rect: CGRect { CGRect(x: x, y: y, width: w, height: h) }
    init(_ r: CGRect) { self.init(x: r.minX, y: r.minY, w: r.width, h: r.height) }
}
public struct Ponto: Codable, Equatable, Sendable {
    public var x: Double, y: Double
    public init(_ x: Double, _ y: Double) { self.x = x; self.y = y }
}

/// Uma parte do slide que entra, ganha destaque ou recebe a bolinha quando a fala chega numa palavra.
public struct PassoAnimado: Codable, Equatable, Identifiable, Sendable {
    public var id = UUID().uuidString
    public var nome = ""
    public var area: Area
    /// Formas do PowerPoint que fazem parte dele, para saber o que há por trás.
    public var formas: [Int] = []
    public var aparece = true, destaque = true, bolinha = false
    /// A palavra da narração (posição), as palavras escritas ali e a posição relativa, para achar o lugar de novo se o texto mudar.
    public var palavra: Int?
    public var frase = ""
    public var fracao = 0.0
    /// Segundos a partir do começo do slide, quando não há narração ou a pessoa preferiu assim.
    public var segundo: Double?
    /// Onde a bolinha para, e a seta por onde ela vem.
    public var alvo: Ponto?
    public var caminho: [Ponto]?
    /// O que se vê no lugar enquanto ele não aparece: uma imagem transparente e o lugar dela.
    public var fundo: String?
    public var lugarFundo: Area?
    /// O que ainda estava escondido quando `fundo` foi feito; se a ordem mudar, é preciso refazê-lo.
    public var escondidos: String?
    public init(area: Area) { self.area = area }
}

public struct Animacao: Codable, Equatable, Sendable {
    public var passos: [PassoAnimado] = []
    public var cor = Animacao.cores[0]
    public static let cores = ["#E8554E", "#2A86C2", "#38A05B", "#F2A900"]
    public init() {}
}

// MARK: - Quando cada passo acontece

extension Projeto {
    public static func palavras(_ s: String) -> [String] { Expressao.semMarcas(s).split(whereSeparator: \.isWhitespace).map(String.init).filter { $0.contains { $0.isLetter || $0.isNumber } } }
    static func chave(_ s: String) -> String { s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).filter { $0.isLetter || $0.isNumber } }

    /// A narração que se ouve num clipe: a dele, ou a da primeira metade quando o slide foi dividido.
    public func narracao(doClipe c: Clipe) -> Narracao? {
        if let n = narracoes.first(where: { $0.clipe == c.id }) { return n }
        return narracoes.first { n in guard !n.vazia, let o = clipe(n.clipe), o.arquivo == c.arquivo, let s = clipe(n.som) else { return false }; return s.inicio < c.inicio && s.fim > c.inicio }
    }

    /// Começo de cada palavra da narração na linha do tempo.
    public func tempos(_ n: Narracao) -> [Double] {
        let ps = Projeto.palavras(n.texto), t0 = comeco(n)
        guard !ps.isEmpty else { return [] }
        let s = clipe(n.som)
        if let s, !n.falta, let t = n.tempos, t.count == ps.count { return t.map { s.inicio + $0 - s.de } }
        func repartir(_ a: Double, _ b: Double, _ q: [String]) -> [Double] {
            let total = q.reduce(0) { $0 + Double($1.count + 1) }; var x = 0.0
            return q.map { p in defer { x += Double(p.count + 1) }; return a + (b - a) * x / max(1, total) }
        }
        // vozes de antes desta função: as legendas dizem onde está cada frase
        if s != nil, !n.falta {
            let ids = Set(n.legendas), ls = legendas.flatMap(\.itens).filter { ids.contains($0.id) }.sorted { $0.inicio < $1.inicio }
            let t = ls.flatMap { l in repartir(l.inicio, l.fim, Projeto.palavras(l.texto)) }
            if t.count == ps.count { return t }
            if !t.isEmpty { return ps.indices.map { t[min(t.count - 1, $0 * t.count / ps.count)] } }
        }
        return repartir(t0, t0 + (s?.duracao ?? n.estimativa), ps)
    }

    /// Em que palavra um passo está agora; o texto pode ter mudado depois que ela foi escolhida. `certo` = achou as mesmas palavras.
    public static func achar(_ p: PassoAnimado, _ ps: [String]) -> (palavra: Int, certo: Bool)? {
        guard let i = p.palavra, !ps.isEmpty else { return nil }
        let f = palavras(p.frase).map(chave), ks = ps.map(chave)
        func bate(_ k: Int, _ n: Int) -> Bool { k >= 0 && k + n <= ks.count && (0..<n).allSatisfy { ks[k + $0] == f[$0] } }
        if !f.isEmpty {
            if bate(i, min(f.count, max(1, ks.count - i))) { return (i, true) }
            let meta = p.fracao * Double(ks.count)
            for n in stride(from: f.count, through: 1, by: -1) where n > 1 || (f[0].count > 3 || f.count == 1) {
                if let k = ks.indices.filter({ bate($0, n) }).min(by: { abs(Double($0) - meta) < abs(Double($1) - meta) }) { return (k, true) }
            }
        }
        return (min(ks.count - 1, max(0, Int((p.fracao * Double(ks.count)).rounded()))), false)
    }

    /// O instante de cada passo de um clipe, na linha do tempo.
    public func instantes(_ c: Clipe) -> [Double] {
        guard let a = c.animacao else { return [] }
        let n = narracao(doClipe: c), ps = n.map { Projeto.palavras($0.texto) } ?? [], ts0 = n.map(tempos) ?? []
        // sem voz ainda, os tempos são só uma estimativa: tudo tem de caber no slide
        let aperto = n?.falta == true ? min(1, max(0.5, c.duracao - 1) / max(0.1, (ts0.last ?? 0) - c.inicio)) : 1
        let ts = ts0.map { c.inicio + ($0 - c.inicio) * aperto }
        var r = a.passos.enumerated().map { k, p -> Double in
            if let s = p.segundo { return c.inicio + s }
            if let (w, _) = Projeto.achar(p, ps), w < ts.count { return w == 0 ? max(c.inicio + 0.05, ts[0]) : ts[w] }
            return c.inicio + 0.4 + max(0, c.duracao - 1.2) * Double(k) / Double(max(1, a.passos.count))
        }
        // os que caem na mesma palavra entram um depois do outro
        for k in r.indices { let antes = r[..<k]; while antes.contains(where: { abs($0 - r[k]) < 0.05 }) { r[k] += a.passos[k].bolinha ? 0.8 : 0.3 } }
        return r
    }

    /// Para cada passo, o que ainda não apareceu quando chega a vez dele (com ele).
    static func escondidos(_ ps: [PassoAnimado], _ ts: [Double]) -> [String] {
        ps.indices.map { k in
            let v = ps.indices.filter { ps[$0].aparece && (ts[$0], $0) >= (ts[k], k) }.map { j -> String in
                let p = ps[j]; return p.formas.isEmpty ? String(format: "%.4f,%.4f,%.4f,%.4f", p.area.x, p.area.y, p.area.w, p.area.h) : p.formas.sorted().map(String.init).joined(separator: ",")
            }
            return SHA256.hash(data: Data(v.sorted().joined(separator: ";").utf8)).prefix(6).map { String(format: "%02x", $0) }.joined()
        }
    }
    /// A ordem ou as partes mudaram desde que os fundos foram feitos?
    public func fundosVelhos(_ c: Clipe) -> Bool {
        guard let a = c.animacao, a.passos.contains(where: \.aparece) else { return false }
        return zip(a.passos, Projeto.escondidos(a.passos, instantes(c))).contains { $0.aparece && $0.escondidos != $1 }
    }

    /// Prende um passo a uma palavra do texto.
    public static func prender(_ p: inout PassoAnimado, _ w: Int, _ ps: [String]) {
        guard ps.indices.contains(w) else { return }
        p.palavra = w; p.segundo = nil; p.frase = ps[w..<min(ps.count, w + 3)].joined(separator: " "); p.fracao = Double(w) / Double(ps.count)
    }

    /// Imagens que as animações usam (não aparecem na biblioteca).
    public var fundosDeAnimacao: [String] {
        var v = Set<String>(); return trilhas.flatMap(\.clipes).flatMap { $0.animacao?.passos.compactMap(\.fundo) ?? [] }.filter { v.insert($0).inserted }
    }
}

// MARK: - O desenho, quadro a quadro

/// A animação de um clipe pronta para desenhar sobre a imagem dele. Usada pelo preview e pela exportação.
final class AnimacaoPronta: @unchecked Sendable {
    struct Passo { let t: Double, p: PassoAnimado, fundo: URL?; let anel: CIImage? }
    let passos: [Passo], q: CGRect, H: CGFloat
    let viagens: [(t: Double, dur: Double, via: [Ponto], salto: Bool)]
    let bola: CIImage, halo: CIImage, ponto: CIImage
    static let entra = 0.45, antes = 0.15
    nonisolated(unsafe) static let guardadas = NSCache<NSString, CIImage>()

    /// `quadro`: onde a imagem está dentro do vídeo dela (o resto são barras pretas), contado do alto.
    init?(_ c: Clipe, instantes: [Double], quadro: CGRect, altura: CGFloat, pasta: URL) {
        guard let a = c.animacao, !a.passos.isEmpty, instantes.count == a.passos.count else { return nil }
        q = quadro; H = altura
        let e = quadro.height / 1080, cor = DesenhoTitulo.cor(a.cor)
        passos = zip(a.passos, instantes).map { p, t in
            Passo(t: t - Self.antes, p: p, fundo: p.fundo.map { Projeto.url($0, pasta: pasta) }, anel: p.destaque ? Self.anel(p.area, quadro, altura, e, cor) : nil)
        }.sorted { $0.t < $1.t }
        // uma viagem só começa quando a anterior chegou: a bolinha nunca pula
        var vs: [(t: Double, dur: Double, via: [Ponto], salto: Bool)] = []
        for b in passos where b.p.bolinha {
            guard let fim = b.p.alvo else { continue }
            let de = vs.last?.via.last; var via: [Ponto] = [], salto = de == nil
            if let c = b.p.caminho, let c0 = c.first {
                // vem pela seta; se a seta começa longe de onde a bolinha está, ela reaparece no começo da seta
                if let de, Self.longe(de, c0) < 0.22 { if Self.longe(de, c0) > 0.01 { via.append(de) } } else { salto = true }
                via += c
            } else if let de { via.append(de) }
            if via.last.map({ Self.longe($0, fim) > 0.004 }) ?? true { via.append(fim) }
            let total = zip(via, via.dropFirst()).reduce(0) { $0 + Self.longe($1.0, $1.1) }
            vs.append((max(b.t, vs.last.map { $0.t + $0.dur } ?? b.t), total < 0.01 ? 0.3 : min(1.4, max(0.7, total * 1.6)), via, salto))
        }
        viagens = vs
        func disco(_ r: CGFloat, _ f: (CGContext, CGFloat) -> Void) -> CIImage {
            let l = Int(ceil(r)) * 2 + 4, g = Self.folha(l, l); f(g, CGFloat(l) / 2)
            return CIImage(cgImage: g.makeImage()!, options: [.colorSpace: NSNull()]).transformed(by: CGAffineTransform(translationX: -CGFloat(l) / 2, y: -CGFloat(l) / 2))
        }
        func circulo(_ g: CGContext, _ m: CGFloat, _ r: CGFloat, _ c: CGColor) { g.setFillColor(c); g.fillEllipse(in: CGRect(x: m - r, y: m - r, width: 2 * r, height: 2 * r)) }
        bola = disco(17 * e) { g, m in
            circulo(g, m, 16 * e, cor); circulo(g, m, 11 * e, CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
        }
        halo = disco(34 * e) { g, m in circulo(g, m, 33 * e, cor.copy(alpha: 0.28)!) }
        ponto = disco(11 * e) { g, m in circulo(g, m, 10 * e, cor) }
    }

    static func folha(_ w: Int, _ h: Int) -> CGContext {
        CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    }

    /// Contorno arredondado com brilho em volta de uma área.
    static func anel(_ a: Area, _ q: CGRect, _ H: CGFloat, _ e: CGFloat, _ cor: CGColor) -> CIImage {
        let folga = 12 * e, brilho = 26 * e
        var r = CGRect(x: q.minX + a.x * q.width, y: q.minY + a.y * q.height, width: a.w * q.width, height: a.h * q.height).insetBy(dx: -folga, dy: -folga)
        r = r.intersection(q.insetBy(dx: 5 * e, dy: 5 * e))
        let f = r.insetBy(dx: -brilho, dy: -brilho).integral
        let g = folha(max(1, Int(f.width)), max(1, Int(f.height)))
        g.translateBy(x: -f.minX, y: f.maxY); g.scaleBy(x: 1, y: -1)
        let raio = min(16 * e, r.width / 2, r.height / 2), cam = CGPath(roundedRect: r, cornerWidth: raio, cornerHeight: raio, transform: nil)
        g.setStrokeColor(cor); g.setLineWidth(6 * e); g.setShadow(offset: .zero, blur: brilho * 0.8, color: cor.copy(alpha: 0.9))
        g.addPath(cam); g.strokePath()
        return CIImage(cgImage: g.makeImage()!, options: [.colorSpace: NSNull()]).transformed(by: CGAffineTransform(translationX: f.minX, y: H - f.maxY))
    }

    static func longe(_ a: Ponto, _ b: Ponto) -> Double { hypot((a.x - b.x) * 16 / 9, a.y - b.y) }
    static func suave(_ x: Double) -> Double { let u = min(1, max(0, x)); return u * u * (3 - 2 * u) }
    static func apagar(_ i: CIImage, _ o: Double) -> CIImage {
        o > 0.997 ? i : i.applyingFilter("CIColorMatrix", parameters: ["inputAVector": CIVector(x: 0, y: 0, z: 0, w: o)])
    }

    /// Onde está a bolinha: posição, opacidade e o rastro.
    func bolinha(_ t: Double) -> (Ponto, Double, [Ponto])? {
        guard let k = viagens.lastIndex(where: { $0.t <= t }) else { return nil }
        let (t0, dur, via, salto) = viagens[k], fim = via.last!
        let trechos = zip(via, via.dropFirst()).map { Self.longe($0, $1) }, total = trechos.reduce(0, +), u = (t - t0) / dur
        func onde(_ v: Double) -> Ponto {
            var s = Self.suave(v) * total
            for (i, l) in trechos.enumerated() where l > 0 { if s <= l || i == trechos.count - 1 { let k = min(1, s / l); return Ponto(via[i].x + (via[i + 1].x - via[i].x) * k, via[i].y + (via[i + 1].y - via[i].y) * k) }; s -= l }
            return fim
        }
        let op = salto ? min(1, max(0, (t - t0) / 0.2)) : 1
        let rastro = total < 0.01 || u > 1.25 ? [] : (1...14).map { onde(u - Double($0) * 0.018 / dur * 1.0) }
        return (onde(u), op, rastro)
    }

    func desenhar(sobre fonte: CIImage, _ t: Double) -> CIImage {
        var img = fonte
        func lugar(_ p: Ponto) -> CGAffineTransform { CGAffineTransform(translationX: q.minX + p.x * q.width, y: H - q.minY - p.y * q.height) }
        // de baixo para cima: o que aparece por último primeiro, para um bloco esconder também o que está dentro dele
        for s in passos.reversed() where s.p.aparece {
            let o = 1 - Self.suave((t - s.t) / Self.entra)
            guard o > 0.003, let u = s.fundo, let l = s.p.lugarFundo, let f = Self.imagem(u) else { continue }
            let r = CGRect(x: q.minX + l.x * q.width, y: H - q.minY - (l.y + l.h) * q.height, width: l.w * q.width, height: l.h * q.height)
            var x = f.transformed(by: CGAffineTransform(scaleX: r.width / f.extent.width, y: r.height / f.extent.height))
            x = x.transformed(by: CGAffineTransform(translationX: r.minX, y: r.minY))
            img = Self.apagar(x, o).composited(over: img)
        }
        let aneis = passos.filter { $0.anel != nil }
        if let k = aneis.lastIndex(where: { $0.t <= t }) {
            let o = Self.suave((t - aneis[k].t) / 0.35)
            if k > 0, o < 1, let a = aneis[k - 1].anel { img = Self.apagar(a, 1 - o).composited(over: img) }
            img = Self.apagar(aneis[k].anel!, o).composited(over: img)
        }
        if let (p, o, rastro) = bolinha(t) {
            for (i, r) in rastro.enumerated().reversed() {
                let k = 1 - Double(i) / 15
                img = Self.apagar(ponto.transformed(by: CGAffineTransform(scaleX: 0.45 + 0.55 * k, y: 0.45 + 0.55 * k)).transformed(by: lugar(r)), 0.5 * k * k * o).composited(over: img)
            }
            let pulso = 1 + 0.14 * sin(t * 2 * .pi / 1.2)
            img = Self.apagar(halo.transformed(by: CGAffineTransform(scaleX: pulso, y: pulso)).transformed(by: lugar(p)), o).composited(over: img)
            img = Self.apagar(bola.transformed(by: lugar(p)), o).composited(over: img)
        }
        return img
    }

    static func imagem(_ u: URL) -> CIImage? {
        let k = u.path as NSString
        if let i = guardadas.object(forKey: k) { return i }
        guard let s = CGImageSourceCreateWithURL(u as CFURL, nil), let c = CGImageSourceCreateImageAtIndex(s, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary) else { return nil }
        // o PNG vem com as cores sem o alfa; assim as bordas ficariam escuras ao reduzir
        let g = folha(c.width, c.height); g.draw(c, in: CGRect(x: 0, y: 0, width: c.width, height: c.height))
        guard let pre = g.makeImage() else { return nil }
        let i = CIImage(cgImage: pre, options: [.colorSpace: NSNull()]); guardadas.setObject(i, forKey: k); return i
    }
}
