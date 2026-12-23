import AVFoundation
import CoreImage
import CoreImage.CIFilterBuiltins

/// Vídeo ou foto pequena por cima do resto (picture in picture).
public struct Pip: Codable, Equatable, Sendable {
    public enum Forma: String, Codable, Sendable, CaseIterable { case retangulo, arredondado, circulo }
    /// Altura, em fração da altura da tela.
    public var tamanho = 0.32
    /// Lugar dentro das margens: 0,0 = alto à esquerda; 1,1 = embaixo à direita.
    public var x = 1.0, y = 1.0
    public var forma = Forma.arredondado
    /// Grossura da borda, em % da altura da tela (0 = sem borda).
    public var borda = 0.0
    public var corBorda = "#FFFFFF"
    public static let margem = 0.04

    public init() {}
    enum CodingKeys: String, CodingKey { case tamanho, x, y, forma, borda, corBorda = "cor_borda" }

    /// Onde fica na tela (a partir do alto à esquerda).
    public func quadro(midia: CGSize, tela: CGSize) -> CGRect {
        let prop = forma == .circulo || midia.height <= 0 ? 1 : midia.width / midia.height
        var h = tela.height * min(0.9, max(0.08, tamanho)), w = h * prop
        if w > tela.width * 0.92 { h *= tela.width * 0.92 / w; w = tela.width * 0.92 }
        let m = tela.height * Pip.margem
        return CGRect(x: m + (tela.width - 2 * m - w) * x, y: m + (tela.height - 2 * m - h) * y, width: w, height: h)
    }
    func raio(_ q: CGRect) -> CGFloat { forma == .circulo ? q.width / 2 : forma == .arredondado ? min(q.width, q.height) * 0.08 : 0 }
}

/// Uma camada da imagem num trecho, com lugar e opacidade no começo e no fim dele.
struct CamadaVideo {
    let faixa: CMPersistentTrackID
    let ta: CGAffineTransform, tb: CGAffineTransform
    let oa: Float, ob: Float
    var pip: (Pip, CGRect)?
    var animacao: AnimacaoPronta? = nil
    var zoom: ZoomBorrado? = nil
}

/// A passagem entre um cartão e o vídeo: um avança e se desfaz em riscos, o outro chega e assenta.
struct ZoomBorrado {
    let entra: Bool, de: Double, ate: Double
    func aplicar(_ img: CIImage, _ t: Double, _ tela: CGRect) -> CIImage {
        let p = min(1, max(0, (t - de) / max(0.001, ate - de)))
        let forca = entra ? (1 - p) * (1 - p) : p * p           // 0 = parada e nítida
        let z = 1 + (entra ? 0.35 : 0.8) * forca, c = CGPoint(x: tela.midX, y: tela.midY)
        var r = img.clampedToExtent().transformed(by: CGAffineTransform(translationX: -c.x, y: -c.y).concatenating(CGAffineTransform(scaleX: z, y: z)).concatenating(CGAffineTransform(translationX: c.x, y: c.y)))
        if forca > 0.002 { r = r.applyingFilter("CIZoomBlur", parameters: [kCIInputCenterKey: CIVector(x: c.x, y: c.y), "inputAmount": 60 * forca * tela.height / 1080]) }
        r = r.cropped(to: tela)
        guard entra else { return r }
        let k = min(1, max(0, (p - 0.35) / 0.3)), o = k * k * (3 - 2 * k)
        return o > 0.999 ? r : r.applyingFilter("CIColorMatrix", parameters: ["inputAVector": CIVector(x: 0, y: 0, z: 0, w: o)])
    }
}

final class InstrucaoComposta: NSObject, AVVideoCompositionInstructionProtocol, @unchecked Sendable {
    let timeRange: CMTimeRange
    let enablePostProcessing = false
    let containsTweening: Bool
    let requiredSourceTrackIDs: [NSValue]?
    let passthroughTrackID = kCMPersistentTrackID_Invalid
    let camadas: [CamadaVideo]
    init(_ tr: CMTimeRange, _ c: [CamadaVideo]) {
        timeRange = tr; camadas = c
        containsTweening = c.contains { $0.ta != $0.tb || $0.oa != $0.ob || $0.animacao != nil || $0.zoom != nil }
        requiredSourceTrackIDs = c.map { NSNumber(value: $0.faixa) }
    }
}

/// Junta as camadas com Core Image. Só entra em cena quando o projeto tem um PIP, um slide animado ou um cartão com zoom.
final class Compositor: NSObject, AVVideoCompositing, @unchecked Sendable {
    // sem conversão de cor: as camadas se misturam como no montador do sistema
    private let ctx = CIContext(options: [.workingColorSpace: NSNull(), .outputColorSpace: NSNull(), .cacheIntermediates: false])
    private let fila = DispatchQueue(label: "compositor")
    let sourcePixelBufferAttributes: [String: any Sendable]? = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange]
    let requiredPixelBufferAttributesForRenderContext: [String: any Sendable] = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange]
    func renderContextChanged(_ n: AVVideoCompositionRenderContext) {}
    func cancelAllPendingVideoCompositionRequests() {}

    func startRequest(_ p: AVAsynchronousVideoCompositionRequest) {
        fila.async { [self] in
            guard let ins = p.videoCompositionInstruction as? InstrucaoComposta, let saida = p.renderContext.newPixelBuffer() else {
                p.finish(with: ErroMontagem.semFaixa("projeto", "imagem")); return
            }
            for (k, v) in [(kCVImageBufferColorPrimariesKey, kCVImageBufferColorPrimaries_ITU_R_709_2), (kCVImageBufferTransferFunctionKey, kCVImageBufferTransferFunction_ITU_R_709_2),
                           (kCVImageBufferYCbCrMatrixKey, kCVImageBufferYCbCrMatrix_ITU_R_709_2)] { CVBufferSetAttachment(saida, k, v, .shouldPropagate) }
            let W = CGFloat(CVPixelBufferGetWidth(saida)), H = CGFloat(CVPixelBufferGetHeight(saida)), tela = CGRect(x: 0, y: 0, width: W, height: H)
            let k = min(1, max(0, (p.compositionTime - ins.timeRange.start).seconds / max(0.0001, ins.timeRange.duration.seconds)))
            var img = CIImage(color: CIColor(red: 0, green: 0, blue: 0)).cropped(to: tela)
            for c in ins.camadas.reversed() {
                guard let pb = p.sourceFrame(byTrackID: c.faixa) else { continue }
                let t = CGAffineTransform(a: c.ta.a + (c.tb.a - c.ta.a) * k, b: c.ta.b + (c.tb.b - c.ta.b) * k, c: c.ta.c + (c.tb.c - c.ta.c) * k,
                                          d: c.ta.d + (c.tb.d - c.ta.d) * k, tx: c.ta.tx + (c.tb.tx - c.ta.tx) * k, ty: c.ta.ty + (c.tb.ty - c.ta.ty) * k)
                // o AVFoundation conta do alto; o Core Image, de baixo
                let hs = CGFloat(CVPixelBufferGetHeight(pb))
                let m = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: hs).concatenating(t).concatenating(CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: H))
                var fonte = CIImage(cvPixelBuffer: pb, options: [.colorSpace: NSNull()])
                if let a = c.animacao { fonte = a.desenhar(sobre: fonte, p.compositionTime.seconds).cropped(to: fonte.extent) }
                var camada: CIImage
                if let (pip, q) = c.pip {
                    let r = CGRect(x: q.minX, y: H - q.maxY, width: q.width, height: q.height), raio = pip.raio(q)
                    camada = fonte.clampedToExtent().transformed(by: m, highQualityDownsample: true).cropped(to: r.insetBy(dx: -1, dy: -1))
                    camada = camada.applyingFilter("CIBlendWithAlphaMask", parameters: [kCIInputBackgroundImageKey: CIImage.empty(), kCIInputMaskImageKey: forma(r, raio, CIColor.white)])
                    let b = pip.borda / 100 * H
                    if b > 0.1 {
                        let cor = DesenhoTitulo.cor(pip.corBorda).components ?? [1, 1, 1]
                        camada = camada.composited(over: forma(r.insetBy(dx: -b, dy: -b), raio > 0 ? raio + b : 0, CIColor(red: cor[0], green: cor[1], blue: cor[2])))
                    }
                } else { camada = fonte.transformed(by: m).cropped(to: tela) }
                if let z = c.zoom { camada = z.aplicar(camada, p.compositionTime.seconds, tela) }
                let o = c.zoom?.entra == true ? 1 : CGFloat(c.oa + (c.ob - c.oa) * Float(k))
                // só o alfa: o CIColorMatrix já cuida das cores pré-multiplicadas
                if o < 0.999 { camada = camada.applyingFilter("CIColorMatrix", parameters: ["inputAVector": CIVector(x: 0, y: 0, z: 0, w: o)]) }
                img = camada.composited(over: img)
            }
            ctx.render(img, to: saida, bounds: tela, colorSpace: nil)
            p.finish(withComposedVideoFrame: saida)
        }
    }

    private func forma(_ r: CGRect, _ raio: CGFloat, _ cor: CIColor) -> CIImage {
        guard raio > 0 else { return CIImage(color: cor).cropped(to: r) }
        let f = CIFilter.roundedRectangleGenerator(); f.extent = r; f.radius = Float(raio); f.color = cor
        return f.outputImage ?? CIImage.empty()
    }
}
