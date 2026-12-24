import CoreGraphics
import CoreText
import CoreVideo
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Um texto na tela: título de abertura, letreiro com nome e cargo, créditos.
public struct Titulo: Codable, Equatable, Identifiable, Sendable {
    public enum Fundo: String, Codable, Sendable, CaseIterable { case nenhum, caixa, tela }
    public enum Entrada: String, Codable, Sendable, CaseIterable { case corte, suave, subir }
    public enum Alinhamento: String, Codable, Sendable, CaseIterable { case esquerda, centro, direita }

    public var id: String = UUID().uuidString
    public var inicio: Double = 0
    public var fim: Double = 4
    /// Linha principal (grande) e texto de apoio (menor, embaixo).
    public var texto: String = "Título"
    public var apoio: String = ""
    public var fonte: String = "Avenir Next"
    /// Altura da letra principal, em % da altura do vídeo.
    public var tamanho: Double = 9
    public var cor: String = "#FFFFFF"
    /// Lugar do bloco dentro das margens: 0 = esquerda ou alto, 1 = direita ou embaixo.
    public var x: Double = 0.5
    public var y: Double = 0.5
    public var alinhamento: Alinhamento = .centro
    public var fundo: Fundo = .nenhum
    public var corFundo: String = "#000000"
    /// Fundo em caixa: 0 a 1.
    public var opacidadeFundo: Double = 0.6
    public var entrada: Entrada = .suave
    /// Segundos para entrar e para sair.
    public var transicao: Double = 0.6

    public var duracao: Double { fim - inicio }

    enum CodingKeys: String, CodingKey { case id, inicio, fim, texto, apoio, fonte, tamanho, cor, x, y, alinhamento, fundo, corFundo = "cor_fundo", opacidadeFundo = "opacidade_fundo", entrada, transicao }
    public init() {}
    public init(from d: Decoder) throws {
        self.init()
        let c = try d.container(keyedBy: CodingKeys.self)
        func l<T: Decodable>(_ k: CodingKeys, _ v: inout T) throws { if let n = try c.decodeIfPresent(T.self, forKey: k) { v = n } }
        try l(.id, &id); try l(.inicio, &inicio); try l(.fim, &fim); try l(.texto, &texto); try l(.apoio, &apoio); try l(.fonte, &fonte)
        try l(.tamanho, &tamanho); try l(.cor, &cor); try l(.x, &x); try l(.y, &y); try l(.alinhamento, &alinhamento); try l(.fundo, &fundo)
        try l(.corFundo, &corFundo); try l(.opacidadeFundo, &opacidadeFundo); try l(.entrada, &entrada); try l(.transicao, &transicao)
    }

    // MARK: modelos

    public static func abertura(em t: Double) -> Titulo {
        var r = Titulo(); r.inicio = t; r.fim = t + 4; r.texto = "Título do vídeo"; r.apoio = "Subtítulo"; r.entrada = .subir; return r
    }
    /// Nome e cargo, embaixo à esquerda, acima do lugar das legendas.
    public static func letreiro(em t: Double) -> Titulo {
        var r = Titulo(); r.inicio = t; r.fim = t + 5; r.texto = "Nome"; r.apoio = "Cargo ou instituição"; r.tamanho = 5
        r.x = 0; r.y = 0.82; r.alinhamento = .esquerda; r.fundo = .caixa; r.corFundo = "#0B2A4A"; r.opacidadeFundo = 0.8; r.entrada = .subir; return r
    }
    public static func creditos(em t: Double) -> Titulo {
        var r = Titulo(); r.inicio = t; r.fim = t + 6; r.texto = "Créditos"; r.apoio = "Roteiro e narração: …\nImagens: …\nMúsica: …"; r.tamanho = 7; r.fundo = .tela; return r
    }

    /// Opacidade (0 a 1) e quanto falta para subir até o lugar (0 a 1) no instante t.
    public func estado(em t: Double) -> (alfa: Double, falta: Double) {
        guard t >= inicio, t < fim else { return (0, 0) }
        if entrada == .corte { return (1, 0) }
        let d = min(max(transicao, 0.01), duracao / 2)
        let e = min(1, (t - inicio) / d), s = min(1, (fim - t) / d)
        let k = 1 - pow(1 - e, 3)       // chega depressa e pousa devagar
        return (min(e, s), entrada == .subir && fundo != .tela ? 1 - k : 0)
    }

    /// Só o que muda o desenho (sem tempos): chave para guardar a imagem pronta.
    public var desenho: Titulo { var r = self; r.id = ""; r.inicio = 0; r.fim = 0; r.entrada = .corte; r.transicao = 0; return r }
}

public enum DesenhoTitulo {
    /// Nome para mostrar, letra da linha principal, letra do apoio.
    public static let fontes: [(nome: String, forte: String, leve: String)] = [
        ("Avenir Next", "AvenirNext-DemiBold", "AvenirNext-Medium"),
        ("Helvetica Neue", "HelveticaNeue-Bold", "HelveticaNeue"),
        ("Futura", "Futura-Bold", "Futura-Medium"),
        ("Georgia", "Georgia-Bold", "Georgia"),
        ("Marker Felt", "MarkerFelt-Wide", "MarkerFelt-Thin"),
        ("Menlo", "Menlo-Bold", "Menlo-Regular"),
    ]
    static let margemX = 0.06, margemY = 0.07
    /// Quanto o bloco sobe na entrada, em fração da altura.
    public static let subida = 0.05

    public static func cor(_ hex: String, _ alfa: Double = 1) -> CGColor {
        let v = Int(hex.trimmingCharacters(in: CharacterSet(charactersIn: "# ")), radix: 16) ?? 0xFFFFFF
        return CGColor(colorSpace: CGColorSpaceCreateDeviceRGB(), components: [Double(v >> 16 & 255) / 255, Double(v >> 8 & 255) / 255, Double(v & 255) / 255, alfa].map { CGFloat($0) })!
    }

    static func composto(_ t: Titulo, _ H: CGFloat) -> (NSAttributedString, CGFloat) {
        let f = fontes.first { $0.nome == t.fonte } ?? fontes[0]
        let s = H * t.tamanho / 100
        var al: CTTextAlignment = t.alinhamento == .centro ? .center : (t.alinhamento == .direita ? .right : .left)
        func pedaco(_ txt: String, _ fonte: String, _ tam: CGFloat, antes: CGFloat) -> NSAttributedString {
            var espaco = antes
            let par = withUnsafeBytes(of: &al) { a in withUnsafeBytes(of: &espaco) { b in
                CTParagraphStyleCreate([CTParagraphStyleSetting(spec: .alignment, valueSize: MemoryLayout<CTTextAlignment>.size, value: a.baseAddress!),
                                        CTParagraphStyleSetting(spec: .paragraphSpacingBefore, valueSize: MemoryLayout<CGFloat>.size, value: b.baseAddress!)], 2) } }
            return NSAttributedString(string: txt, attributes: [
                NSAttributedString.Key(kCTFontAttributeName as String): CTFontCreateWithName(fonte as CFString, tam, nil),
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): cor(t.cor),
                NSAttributedString.Key(kCTParagraphStyleAttributeName as String): par])
        }
        let r = NSMutableAttributedString()
        if !t.texto.isEmpty { r.append(pedaco(t.texto + (t.apoio.isEmpty ? "" : "\n"), f.forte, s, antes: 0)) }
        if !t.apoio.isEmpty { r.append(pedaco(t.apoio, f.leve, s * 0.55, antes: s * 0.12)) }
        return (r, s)
    }

    /// O retângulo do bloco (com a folga da caixa), em pixels a partir do alto do quadro.
    public static func bloco(_ t: Titulo, largura: Int, altura: Int) -> CGRect {
        let W = CGFloat(largura), H = CGFloat(altura)
        let (txt, s) = composto(t, H)
        guard txt.length > 0 else { return .zero }
        let folga = t.fundo == .caixa ? s * 0.45 : 0
        let maxW = W * (1 - 2 * margemX) - 2 * folga
        let m = CTFramesetterSuggestFrameSizeWithConstraints(CTFramesetterCreateWithAttributedString(txt), CFRange(location: 0, length: 0), nil, CGSize(width: maxW, height: H * 3), nil)
        let w = min(maxW, ceil(m.width) + 2) + 2 * folga, h = ceil(m.height) + 2 + 1.3 * folga
        return CGRect(x: W * margemX + (W * (1 - 2 * margemX) - w) * t.x, y: H * margemY + (H * (1 - 2 * margemY) - h) * t.y, width: w, height: h)
    }

    /// Quadro inteiro, transparente, com o título no lugar.
    public static func imagem(_ t: Titulo, largura: Int, altura: Int) -> CGImage? {
        guard let ctx = CGContext(data: nil, width: largura, height: altura, bitsPerComponent: 8, bytesPerRow: largura * 4,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let H = CGFloat(altura), (txt, s) = composto(t, H)
        if t.fundo == .tela { ctx.setFillColor(cor(t.corFundo)); ctx.fill(CGRect(x: 0, y: 0, width: largura, height: altura)) }
        guard txt.length > 0 else { return ctx.makeImage() }
        var b = bloco(t, largura: largura, altura: altura); b.origin.y = H - b.maxY      // o CoreGraphics conta de baixo para cima
        var area = b
        if t.fundo == .caixa {
            let folga = s * 0.45
            ctx.addPath(CGPath(roundedRect: b, cornerWidth: s * 0.18, cornerHeight: s * 0.18, transform: nil))
            ctx.setFillColor(cor(t.corFundo, t.opacidadeFundo)); ctx.fillPath()
            area = b.insetBy(dx: folga, dy: folga * 0.65)
        }
        if t.fundo == .nenhum { ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.04), blur: s * 0.22, color: CGColor(gray: 0, alpha: 0.75)) }
        let fr = CTFramesetterCreateFrame(CTFramesetterCreateWithAttributedString(txt), CFRange(location: 0, length: 0), CGPath(rect: area.insetBy(dx: 0, dy: -2), transform: nil), nil)
        ctx.beginTransparencyLayer(auxiliaryInfo: nil)       // a sombra é do bloco, não de cada letra
        CTFrameDraw(fr, ctx)
        ctx.endTransparencyLayer()
        return ctx.makeImage()
    }

    /// O título convertido para as cores do vídeo (BT.709, faixa 16–235), pronto para misturar em cada quadro.
    public final class Camada: @unchecked Sendable {
        let titulo: Titulo
        let x0: Int, y0: Int, w: Int, h: Int
        let luma: [Int16], alfa: [UInt8]        // luma já multiplicada pela transparência
        let cb: [Int16], cr: [Int16], alfaC: [UInt8]

        public convenience init?(_ t: Titulo, largura W: Int, altura H: Int) {
            guard let img = imagem(t, largura: W, altura: H) else { return nil }
            self.init(img, como: t)
        }

        /// Uma imagem pronta, do tamanho do quadro, com os tempos do título t.
        init?(_ img: CGImage, como t: Titulo) {
            let W = img.width, H = img.height
            var px = [UInt8](repeating: 0, count: W * H * 4)
            guard let ctx = CGContext(data: &px, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W * 4,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            ctx.draw(img, in: CGRect(x: 0, y: 0, width: W, height: H))
            var a0 = W, a1 = -1, b0 = H, b1 = -1
            for y in 0..<H { for x in 0..<W where px[(y * W + x) * 4 + 3] > 0 { a0 = min(a0, x); a1 = max(a1, x); b0 = min(b0, y); b1 = max(b1, y) } }
            guard a1 >= 0 else { return nil }
            titulo = t
            let X0 = a0 & ~1, Y0 = b0 & ~1, w = ((a1 - X0) | 1) + 1, h = ((b1 - Y0) | 1) + 1
            x0 = X0; y0 = Y0; self.w = w; self.h = h
            var l = [Int16](repeating: 0, count: w * h), a = [UInt8](repeating: 0, count: w * h)
            let n = (w / 2) * (h / 2)
            var u = [Int16](repeating: 0, count: n), v = u, ac = [UInt8](repeating: 0, count: n)
            func p(_ x: Int, _ y: Int) -> (Double, Double, Double, Double) {
                guard X0 + x < W, Y0 + y < H else { return (0, 0, 0, 0) }
                let k = ((Y0 + y) * W + X0 + x) * 4
                return (Double(px[k]) / 255, Double(px[k + 1]) / 255, Double(px[k + 2]) / 255, Double(px[k + 3]) / 255)
            }
            for y in 0..<h { for x in 0..<w {
                let (r, g, b, o) = p(x, y)
                l[y * w + x] = Int16((16 * o + 219 * (0.2126 * r + 0.7152 * g + 0.0722 * b)).rounded()); a[y * w + x] = UInt8((o * 255).rounded())
            } }
            for y in 0..<(h / 2) { for x in 0..<(w / 2) {
                var s = (0.0, 0.0, 0.0, 0.0)
                for (i, j) in [(0, 0), (1, 0), (0, 1), (1, 1)] { let q = p(2 * x + i, 2 * y + j); s = (s.0 + q.0 / 4, s.1 + q.1 / 4, s.2 + q.2 / 4, s.3 + q.3 / 4) }
                let Y = 0.2126 * s.0 + 0.7152 * s.1 + 0.0722 * s.2, k = y * (w / 2) + x
                u[k] = Int16((128 * s.3 + 224 * (s.2 - Y) / 1.8556).rounded()); v[k] = Int16((128 * s.3 + 224 * (s.0 - Y) / 1.5748).rounded()); ac[k] = UInt8((s.3 * 255).rounded())
            } }
            luma = l; alfa = a; cb = u; cr = v; alfaC = ac
        }

        /// Mistura no quadro do instante t.
        public func queimar(em pb: CVPixelBuffer, t: Double) {
            let e = titulo.estado(em: t)
            let k = Int((e.alfa * 256).rounded())
            guard k > 0 else { return }
            CVPixelBufferLockBaseAddress(pb, [])
            defer { CVPixelBufferUnlockBaseAddress(pb, []) }
            guard CVPixelBufferGetPlaneCount(pb) == 2,
                  let pY = CVPixelBufferGetBaseAddressOfPlane(pb, 0)?.assumingMemoryBound(to: UInt8.self),
                  let pC = CVPixelBufferGetBaseAddressOfPlane(pb, 1)?.assumingMemoryBound(to: UInt8.self) else { return }
            let bY = CVPixelBufferGetBytesPerRowOfPlane(pb, 0), bC = CVPixelBufferGetBytesPerRowOfPlane(pb, 1)
            let W = CVPixelBufferGetWidthOfPlane(pb, 0), H = CVPixelBufferGetHeightOfPlane(pb, 0)
            let desce = Int((e.falta * subida * Double(H) / 2).rounded()) * 2      // em pares, por causa da cor em blocos de 2×2
            let lw = min(w, W - x0)
            luma.withUnsafeBufferPointer { L in alfa.withUnsafeBufferPointer { A in
                for y in 0..<h where y0 + y + desce < H {
                    let d = pY + (y0 + y + desce) * bY + x0, i = y * w
                    for x in 0..<lw {
                        let a = Int(A[i + x]) * k; if a == 0 { continue }           // 0…255·256
                        d[x] = UInt8(clamping: (Int(d[x]) * (65280 - a) + Int(L[i + x]) * k * 255 + 32640) / 65280)
                    }
                }
            } }
            let hw = w / 2
            for y in 0..<(h / 2) where (y0 + desce) / 2 + y < H / 2 {
                let d = pC + ((y0 + desce) / 2 + y) * bC + x0, i = y * hw
                for x in 0..<min(hw, (W - x0) / 2) {
                    let a = Int(alfaC[i + x]) * k; if a == 0 { continue }
                    d[2 * x] = UInt8(clamping: (Int(d[2 * x]) * (65280 - a) + Int(cb[i + x]) * k * 255 + 32640) / 65280)
                    d[2 * x + 1] = UInt8(clamping: (Int(d[2 * x + 1]) * (65280 - a) + Int(cr[i + x]) * k * 255 + 32640) / 65280)
                }
            }
        }
    }
}

extension Projeto {
    /// Títulos fora do vídeo (créditos depois do fim, ou projeto sem imagem) precisam de um fundo preto para aparecer.
    func comFundoParaTitulos() throws -> Projeto {
        guard !titulos.isEmpty else { return self }
        let v = trilhas.filter { $0.tipo == .video && !$0.muda }.flatMap(\.clipes)
        let de = v.isEmpty ? 0 : trilhas.flatMap(\.clipes).map(\.fim).max() ?? 0
        guard duracao > de + 0.001 else { return self }
        let u = Imagens.pastaCache.appendingPathComponent("preto.png")
        if !FileManager.default.fileExists(atPath: u.path) {
            guard let c = CGContext(data: nil, width: 320, height: 180, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return self }
            c.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: 320, height: 180))
            guard let i = c.makeImage(), let d = CGImageDestinationCreateWithURL(u as CFURL, UTType.png.identifier as CFString, 1, nil) else { return self }
            CGImageDestinationAddImage(d, i, nil); CGImageDestinationFinalize(d)
        }
        var p = self, fundo = Trilha(nome: "fundo", tipo: .video)
        for t in stride(from: de, to: duracao, by: Imagens.duracaoMaxima) {
            fundo.clipes.append(Clipe(arquivo: u.path, inicio: t, duracao: min(Imagens.duracaoMaxima, duracao - t)))
        }
        p.trilhas.append(fundo)
        return p
    }
}
