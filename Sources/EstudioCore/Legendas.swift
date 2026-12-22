import CoreGraphics
import CoreText
import CoreVideo
import Foundation

public enum PosicaoLegenda: String, Codable, Sendable { case baixo, alto }

/// Uma legenda: texto (até duas linhas) entre dois tempos da linha do tempo.
public struct Legenda: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var inicio: Double
    public var fim: Double
    public var texto: String
    /// Embaixo (o normal) ou no alto da tela, para não cobrir um texto da imagem.
    public var posicao: PosicaoLegenda = .baixo
    public var duracao: Double { fim - inicio }
    public init(id: String = UUID().uuidString, inicio: Double, fim: Double, texto: String, posicao: PosicaoLegenda = .baixo) {
        self.id = id; self.inicio = inicio; self.fim = fim; self.texto = texto; self.posicao = posicao
    }
    enum CodingKeys: String, CodingKey { case id, inicio, fim, texto, posicao }
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        inicio = try c.decode(Double.self, forKey: .inicio)
        fim = try c.decode(Double.self, forKey: .fim)
        texto = try c.decode(String.self, forKey: .texto)
        posicao = try c.decodeIfPresent(PosicaoLegenda.self, forKey: .posicao) ?? .baixo
    }
}

/// As legendas de uma língua (código como "pt-BR", "en", "es").
public struct Legendas: Codable, Equatable, Sendable {
    public var lingua: String
    public var itens: [Legenda]
    public init(lingua: String, itens: [Legenda] = []) { self.lingua = lingua; self.itens = itens }

    /// A legenda que aparece no tempo t.
    public func legenda(em t: Double) -> Legenda? { itens.first { $0.inicio <= t && t < $0.fim } }

    public mutating func ordenar() { itens.sort { $0.inicio < $1.inicio } }
}

/// Ler e gravar SRT e VTT.
public enum ArquivoLegenda {

    public static func lerSRT(_ texto: String) -> [Legenda] {
        let normal = texto.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\u{feff}", with: "")
        var r: [Legenda] = []
        for bloco in normal.components(separatedBy: "\n\n") {
            let linhas = bloco.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
            guard let k = linhas.firstIndex(where: { $0.contains("-->") }) else { continue }
            let partes = linhas[k].components(separatedBy: "-->")
            guard partes.count == 2, let a = tempo(partes[0]), let b = tempo(partes[1]) else { continue }
            let txt = linhas[(k + 1)...].joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            // VTT: "line:5%" depois dos tempos é a posição na tela
            let linha = partes[1].components(separatedBy: "line:").dropFirst().first.flatMap { Double($0.prefix { $0.isNumber || $0 == "." }) }
            let noAlto = partes[1].contains("%") && (linha ?? 100) < 50
            if !txt.isEmpty { r.append(Legenda(inicio: a, fim: b, texto: txt, posicao: noAlto ? .alto : .baixo)) }
        }
        return r.sorted { $0.inicio < $1.inicio }
    }

    /// "00:01:02,345" ou "01:02.345" em segundos.
    static func tempo(_ s: String) -> Double? {
        let limpo = s.trimmingCharacters(in: .whitespaces).components(separatedBy: " ").first ?? ""
        let p = limpo.replacingOccurrences(of: ",", with: ".").split(separator: ":").map(String.init)
        guard (2...3).contains(p.count) else { return nil }
        var t = 0.0
        for x in p { guard let v = Double(x) else { return nil }; t = t * 60 + v }
        return t
    }

    static func carimbo(_ t: Double, virgula: Bool) -> String {
        let ms = Int((max(0, t) * 1000).rounded())
        return String(format: "%02d:%02d:%02d%@%03d", ms / 3_600_000, ms / 60_000 % 60, ms / 1000 % 60, virgula ? "," : ".", ms % 1000)
    }

    public static func srt(_ itens: [Legenda]) -> String {
        itens.sorted { $0.inicio < $1.inicio }.enumerated().map { i, l in
            "\(i + 1)\n\(carimbo(l.inicio, virgula: true)) --> \(carimbo(l.fim, virgula: true))\n\(l.texto)\n"
        }.joined(separator: "\n")
    }

    public static func vtt(_ itens: [Legenda]) -> String {
        "WEBVTT\n\n" + itens.sorted { $0.inicio < $1.inicio }.map { l in
            "\(carimbo(l.inicio, virgula: false)) --> \(carimbo(l.fim, virgula: false))\(l.posicao == .alto ? " line:5%" : "")\n\(l.texto)\n"
        }.joined(separator: "\n")
    }

    /// Língua pelo nome do arquivo: "video.pt.srt" → "pt", "x.pt-BR.srt" → "pt-BR".
    public static func lingua(do arquivo: URL) -> String? {
        let base = arquivo.deletingPathExtension()
        let ext = base.pathExtension
        return (2...6).contains(ext.count) && ext.allSatisfy({ $0.isLetter || $0 == "-" || $0 == "_" }) ? ext : nil
    }
}

/// Desenho da legenda: o mesmo no preview e no vídeo exportado.
/// Texto branco em negrito com contorno preto, centrado, a 7% da borda de baixo (ou de cima), até 80% da largura.
public enum DesenhoLegenda {

    /// Imagem do quadro inteiro (fundo transparente) com a legenda desenhada.
    public static func imagem(_ texto: String, posicao: PosicaoLegenda = .baixo, largura: Int, altura: Int) -> CGImage? {
        guard let ctx = CGContext(data: nil, width: largura, height: altura, bitsPerComponent: 8, bytesPerRow: largura * 4,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        desenhar(texto, posicao: posicao, em: ctx, largura: CGFloat(largura), altura: CGFloat(altura))
        return ctx.makeImage()
    }

    static func desenhar(_ texto: String, posicao: PosicaoLegenda, em ctx: CGContext, largura W: CGFloat, altura H: CGFloat) {
        let tamanho = H * 0.046
        let fonte = CTFontCreateWithName("Helvetica Neue Bold" as CFString, tamanho, nil)
        let estilo = NSMutableParagraphStyleCompat.centrado()
        func texto_(_ cor: CGColor, contorno: CGFloat) -> NSAttributedString {
            var a: [NSAttributedString.Key: Any] = [
                NSAttributedString.Key(kCTFontAttributeName as String): fonte,
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): cor,
                NSAttributedString.Key(kCTParagraphStyleAttributeName as String): estilo,
            ]
            if contorno > 0 {
                a[NSAttributedString.Key(kCTStrokeWidthAttributeName as String)] = contorno
                a[NSAttributedString.Key(kCTStrokeColorAttributeName as String)] = CGColor(gray: 0, alpha: 1)
            }
            return NSAttributedString(string: texto, attributes: a)
        }
        let larguraMax = W * 0.8
        let corpo = texto_(CGColor(gray: 1, alpha: 1), contorno: 0)
        let fs = CTFramesetterCreateWithAttributedString(corpo)
        let medida = CTFramesetterSuggestFrameSizeWithConstraints(fs, CFRange(location: 0, length: 0), nil, CGSize(width: larguraMax, height: H), nil)
        let alt = ceil(medida.height) + 2
        let caixa = CGRect(x: (W - larguraMax) / 2, y: posicao == .alto ? H * 0.93 - alt : H * 0.07, width: larguraMax, height: alt)
        let caminho = CGPath(rect: caixa, transform: nil)
        // sombra suave, depois o contorno grosso preto, e o texto branco por cima
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -tamanho * 0.06), blur: tamanho * 0.25, color: CGColor(gray: 0, alpha: 0.8))
        let contorno = texto_(CGColor(gray: 0, alpha: 1), contorno: 22)   // em % do tamanho da fonte
        CTFrameDraw(CTFramesetterCreateFrame(CTFramesetterCreateWithAttributedString(contorno), CFRange(location: 0, length: 0), caminho, nil), ctx)
        ctx.restoreGState()
        CTFrameDraw(CTFramesetterCreateFrame(fs, CFRange(location: 0, length: 0), caminho, nil), ctx)
    }

    /// Recorte já pronto para queimar: a parte do quadro onde há legenda, em cinza e alfa.
    public final class Mancha: @unchecked Sendable {
        let x0: Int, y0: Int, w: Int, h: Int
        let cinza: [UInt8], alfa: [UInt8]      // valores 0–255, linha a linha a partir do topo
        init?(_ img: CGImage) {
            let W = img.width, H = img.height
            var px = [UInt8](repeating: 0, count: W * H * 4)
            guard let ctx = CGContext(data: &px, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W * 4,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            ctx.draw(img, in: CGRect(x: 0, y: 0, width: W, height: H))
            var minX = W, maxX = -1, minY = H, maxY = -1
            for y in 0..<H { for x in 0..<W where px[(y * W + x) * 4 + 3] > 0 {
                minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y) } }
            guard maxX >= 0 else { return nil }
            // alinhado em pares (o croma vem em blocos de 2×2)
            x0 = minX & ~1; y0 = minY & ~1
            w = min(W - x0, ((maxX - x0) | 1) + 1); h = min(H - y0, ((maxY - y0) | 1) + 1)
            var c = [UInt8](repeating: 0, count: w * h), a = [UInt8](repeating: 0, count: w * h)
            for y in 0..<h { for x in 0..<w {
                let k = ((y0 + y) * W + (x0 + x)) * 4
                a[y * w + x] = px[k + 3]
                c[y * w + x] = px[k]                // pré-multiplicado: já é cor × alfa
            } }
            cinza = c; alfa = a
        }

        /// Mistura no quadro 4:2:0 bi-planar (faixa de vídeo, BT.709). A legenda é só branco, preto e cinza: o croma vai a neutro.
        public func queimar(em pb: CVPixelBuffer) {
            CVPixelBufferLockBaseAddress(pb, [])
            defer { CVPixelBufferUnlockBaseAddress(pb, []) }
            guard CVPixelBufferGetPlaneCount(pb) == 2,
                  let pY = CVPixelBufferGetBaseAddressOfPlane(pb, 0)?.assumingMemoryBound(to: UInt8.self),
                  let pC = CVPixelBufferGetBaseAddressOfPlane(pb, 1)?.assumingMemoryBound(to: UInt8.self) else { return }
            let bY = CVPixelBufferGetBytesPerRowOfPlane(pb, 0), bC = CVPixelBufferGetBytesPerRowOfPlane(pb, 1)
            let W = CVPixelBufferGetWidthOfPlane(pb, 0), H = CVPixelBufferGetHeightOfPlane(pb, 0)
            guard x0 + w <= W, y0 + h <= H else { return }
            for y in 0..<h {
                let linha = pY + (y0 + y) * bY + x0
                for x in 0..<w {
                    let a = Int(alfa[y * w + x]); if a == 0 { continue }
                    // pré-multiplicado: Y' = Y·(1−a) + (16·a + cor·219)   (faixa de vídeo 16–235)
                    let ant = Int(linha[x])
                    linha[x] = UInt8(clamping: (ant * (255 - a) + 16 * a + Int(cinza[y * w + x]) * 219 + 127) / 255)
                }
            }
            for y in stride(from: 0, to: h, by: 2) {
                let linha = pC + ((y0 + y) / 2) * bC + x0
                for x in stride(from: 0, to: w, by: 2) {
                    let a = max(alfa[y * w + x], alfa[y * w + x + 1], alfa[(y + 1) * w + x], alfa[(y + 1) * w + x + 1])
                    if a == 0 { continue }
                    for k in 0..<2 {
                        let ant = Int(linha[x + k])
                        linha[x + k] = UInt8(clamping: (ant * (255 - Int(a)) + 128 * Int(a)) / 255)
                    }
                }
            }
        }
    }
}

/// Estilo de parágrafo centrado em CoreText, sem depender do AppKit.
enum NSMutableParagraphStyleCompat {
    static func centrado() -> CTParagraphStyle {
        var alin = CTTextAlignment.center
        return withUnsafeBytes(of: &alin) { p in
            var s = [CTParagraphStyleSetting(spec: .alignment, valueSize: MemoryLayout<CTTextAlignment>.size, value: p.baseAddress!)]
            return CTParagraphStyleCreate(&s, 1)
        }
    }
}
