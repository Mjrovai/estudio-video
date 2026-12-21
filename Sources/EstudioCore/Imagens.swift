import AVFoundation
import CoreGraphics
import CryptoKit
import ImageIO

/// Imagens paradas na linha do tempo. O AVFoundation só monta vídeo e som, então cada imagem vira,
/// uma vez só, um vídeo parado (1 quadro por segundo, 10 minutos, encaixado no quadro com barras pretas)
/// guardado no cache. O clipe continua apontando para a imagem original.
public enum Imagens {
    public static let duracaoMaxima: Double = 600
    public static let duracaoPadrao: Double = 5

    static var pastaCache: URL {
        let u = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("com.mjrovai.estudio/imagens")
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }

    /// O vídeo parado de uma imagem, criado na primeira vez.
    public static func video(de imagem: URL, largura: Int, altura: Int) async throws -> URL {
        let atr = try FileManager.default.attributesOfItem(atPath: imagem.path)
        let data = (atr[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
        let chave = "\(imagem.standardizedFileURL.path)|\(data)|\(largura)x\(altura)"
        let nome = SHA256.hash(data: Data(chave.utf8)).prefix(12).map { String(format: "%02x", $0) }.joined()
        let destino = pastaCache.appendingPathComponent(nome + ".mov")
        if FileManager.default.fileExists(atPath: destino.path) { return destino }

        guard let fonte = CGImageSourceCreateWithURL(imagem as CFURL, nil),
              let img = CGImageSourceCreateImageAtIndex(fonte, 0, [kCGImageSourceShouldAllowFloat: false] as CFDictionary)
        else { throw ErroMontagem.arquivoFaltando(imagem.lastPathComponent) }

        let temp = pastaCache.appendingPathComponent(nome + "-\(UUID().uuidString).mov")
        let w = try AVAssetWriter(outputURL: temp, fileType: .mov)
        let entrada = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: largura, AVVideoHeightKey: altura,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 4_000_000, AVVideoMaxKeyFrameIntervalKey: 30],
        ])
        let adaptador = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: entrada, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: largura, kCVPixelBufferHeightKey as String: altura,
        ])
        w.add(entrada)
        guard w.startWriting() else { throw w.error ?? ErroMontagem.arquivoFaltando(imagem.lastPathComponent) }
        w.startSession(atSourceTime: .zero)

        // um quadro com a imagem encaixada
        var pb: CVPixelBuffer?
        CVPixelBufferCreate(nil, largura, altura, kCVPixelFormatType_32BGRA, nil, &pb)
        guard let pb else { throw ErroMontagem.arquivoFaltando(imagem.lastPathComponent) }
        CVPixelBufferLockBaseAddress(pb, [])
        if let ctx = CGContext(data: CVPixelBufferGetBaseAddress(pb), width: largura, height: altura, bitsPerComponent: 8,
                               bytesPerRow: CVPixelBufferGetBytesPerRow(pb), space: CGColorSpaceCreateDeviceRGB(),
                               bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) {
            ctx.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
            ctx.fill(CGRect(x: 0, y: 0, width: largura, height: altura))
            let s = min(Double(largura) / Double(img.width), Double(altura) / Double(img.height))
            let iw = Double(img.width) * s, ih = Double(img.height) * s
            ctx.interpolationQuality = .high
            ctx.draw(img, in: CGRect(x: (Double(largura) - iw) / 2, y: (Double(altura) - ih) / 2, width: iw, height: ih))
        }
        CVPixelBufferUnlockBaseAddress(pb, [])

        let n = Int(duracaoMaxima)
        for k in 0..<n {
            while !entrada.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(5)) }
            adaptador.append(pb, withPresentationTime: CMTime(value: CMTimeValue(k), timescale: 1))
        }
        entrada.markAsFinished()
        w.endSession(atSourceTime: CMTime(value: CMTimeValue(n), timescale: 1))
        await w.finishWriting()
        guard w.status == .completed else { throw w.error ?? ErroMontagem.arquivoFaltando(imagem.lastPathComponent) }
        try? FileManager.default.removeItem(at: destino)
        try FileManager.default.moveItem(at: temp, to: destino)
        return destino
    }
}
