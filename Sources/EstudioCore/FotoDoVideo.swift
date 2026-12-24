import AVFoundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

/// Um quadro do vídeo como imagem: a miniatura que sai com cada exportação, ou uma foto do que está no cursor.
/// Tem os títulos da tela, mas nunca as legendas.
public enum FotoDoVideo {
    public static func nomeMiniatura(_ video: URL) -> URL {
        video.deletingLastPathComponent().appendingPathComponent(video.deletingPathExtension().lastPathComponent + "-miniatura.jpg")
    }

    /// O quadro do instante t, no tamanho pedido.
    public static func imagem(_ p: Projeto, pasta: URL, em t: Double, largura: Int, altura: Int) async throws -> CGImage {
        try await imagens(p, pasta: pasta, em: [t], largura: largura, altura: altura, serve: { _ in true }).0
    }

    /// A miniatura (1280×720): o quadro escolhido na edição ou, sem escolha, um do começo do vídeo.
    public static func miniatura(_ p: Projeto, pasta: URL, largura: Int = 1280, altura: Int = 720) async throws -> (imagem: CGImage, em: Double) {
        let fim = max(0, p.duracao - 0.1)
        let tempos = p.miniatura.map { [min($0, fim)] } ?? candidatos(p)
        return try await imagens(p, pasta: pasta, em: tempos, largura: largura, altura: altura, serve: temDesenho)
    }

    /// Sem escolha: a primeira cena, já montada na tela (70% dela, até 12 s). Se for lisa ou preta, mais adiante.
    static func candidatos(_ p: Projeto) -> [Double] {
        let d = p.duracao
        let cenas = p.trilhas.filter { $0.tipo == .video && !$0.muda }.flatMap(\.clipes)
        let primeiro = cenas.min { $0.inicio < $1.inicio }.map { $0.inicio + min(12, $0.duracao * 0.7) } ?? d * 0.1
        return ([primeiro] + [0.05, 0.1, 0.2, 0.35, 0.5].map { $0 * d }).map { min($0, max(0, d - 0.1)) }
    }

    /// O primeiro quadro que serve; se nenhum serve, o primeiro que deu para ler.
    private static func imagens(_ p: Projeto, pasta: URL, em tempos: [Double], largura: Int, altura: Int, serve: (CGImage) -> Bool) async throws -> (CGImage, Double) {
        var q = p; q.formato.largura = 1920; q.formato.altura = 1080
        let m = try await Montador.montar(q, pasta: pasta)
        let g = AVAssetImageGenerator(asset: m.composicao); g.videoComposition = m.video
        g.requestedTimeToleranceBefore = .zero; g.requestedTimeToleranceAfter = .zero
        var reserva: (CGImage, Double)?, erro: Error?
        for t in tempos {
            do {
                let base = try await g.image(at: CMTime(seconds: t, preferredTimescale: 600)).image
                guard let i = desenhar(base, p.titulos, t: t, largura: largura, altura: altura) else { continue }
                if serve(i) { return (i, t) }
                if reserva == nil { reserva = (i, t) }
            } catch let e { erro = e }
        }
        if let reserva { return reserva }
        throw erro ?? ErroExportacao.falhou("Não consegui ler o quadro.")
    }

    private static func desenhar(_ base: CGImage, _ titulos: [Titulo], t: Double, largura W: Int, altura H: Int) -> CGImage? {
        guard let ctx = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        let r = CGRect(x: 0, y: 0, width: W, height: H)
        // as cores como estão gravadas no vídeo: a conversão de BT.709 para sRGB clarearia a imagem
        ctx.interpolationQuality = .high; ctx.draw(base.copy(colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!) ?? base, in: r)
        for x in titulos.sorted(by: { $0.inicio < $1.inicio }) {
            let e = x.estado(em: t)
            guard e.alfa > 0, let i = DesenhoTitulo.imagem(x, largura: W, altura: H) else { continue }
            ctx.saveGState(); ctx.setAlpha(e.alfa)
            ctx.draw(i, in: r.offsetBy(dx: 0, dy: -CGFloat(e.falta) * DesenhoTitulo.subida * CGFloat(H))); ctx.restoreGState()
        }
        return ctx.makeImage()
    }

    /// Falso para um quadro liso (preto, branco, começo de uma fusão).
    static func temDesenho(_ i: CGImage) -> Bool {
        let w = 64, h = 36
        var px = [UInt8](repeating: 0, count: w * h)
        guard let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return true }
        ctx.interpolationQuality = .medium; ctx.draw(i, in: CGRect(x: 0, y: 0, width: w, height: h))
        let n = Double(w * h), media = px.reduce(0.0) { $0 + Double($1) } / n
        return (px.reduce(0.0) { $0 + pow(Double($1) - media, 2) } / n).squareRoot() > 8
    }

    /// PNG ou JPEG, conforme a extensão. O YouTube aceita miniaturas de até 2 MB: o JPEG baixa a qualidade até caber.
    public static func gravar(_ i: CGImage, em u: URL) throws {
        let png = u.pathExtension.lowercased() == "png"
        for q in png ? [1] : [0.92, 0.8, 0.65, 0.5] {
            let d = NSMutableData()
            guard let s = CGImageDestinationCreateWithData(d, (png ? UTType.png : .jpeg).identifier as CFString, 1, nil) else { break }
            CGImageDestinationAddImage(s, i, [kCGImageDestinationLossyCompressionQuality: q] as CFDictionary)
            guard CGImageDestinationFinalize(s) else { break }
            if png || d.length < 2_000_000 || q == 0.5 { try d.write(to: u, options: .atomic); return }
        }
        throw ErroExportacao.falhou("Não consegui gravar \(u.lastPathComponent).")
    }

    /// Grava a miniatura ao lado do vídeo. Uma que já esteja lá (talvez retocada à mão) vai para o Lixo.
    @discardableResult public static func gravarMiniatura(_ p: Projeto, pasta: URL, video: URL) async throws -> URL {
        let i = try await miniatura(p, pasta: pasta).imagem, u = nomeMiniatura(video)
        if FileManager.default.fileExists(atPath: u.path) { try FileManager.default.trashItem(at: u, resultingItemURL: nil) }
        try gravar(i, em: u)
        return u
    }
}
