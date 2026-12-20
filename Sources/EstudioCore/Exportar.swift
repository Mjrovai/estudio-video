import AVFoundation
import CoreMedia

/// Predefinição de exportação. "Original" segue o padrão da série: 1080p, H.264 em alta taxa, AAC 192k, 48 kHz.
public struct Predefinicao: Sendable {
    public var nome: String
    public var largura: Int
    public var altura: Int
    public var bitsVideo: Int
    public var bitsAudio: Int

    public static let original = Predefinicao(nome: "Original 1080p", largura: 1920, altura: 1080, bitsVideo: 16_000_000, bitsAudio: 192_000)
    public static let celular = Predefinicao(nome: "Celular 720p", largura: 1280, altura: 720, bitsVideo: 520_000, bitsAudio: 96_000)
    public static let todas = [original, celular]
}

public enum ErroExportacao: LocalizedError {
    case falhou(String)
    public var errorDescription: String? { if case .falhou(let m) = self { return m }; return nil }
}

/// Grava a montagem num MP4 (H.264 + AAC) com AVAssetReader/AVAssetWriter, para controlar taxa, cor e som.
public enum Exportador {

    public static func exportar(_ p: Projeto, pasta: URL, para saida: URL, predefinicao pre: Predefinicao = .original,
                                progresso: (@Sendable (Double) -> Void)? = nil) async throws {
        var proj = p
        proj.formato.largura = pre.largura; proj.formato.altura = pre.altura
        let m = try await Montador.montar(proj, pasta: pasta)
        try? FileManager.default.removeItem(at: saida)

        let leitor = try AVAssetReader(asset: m.composicao)
        leitor.timeRange = CMTimeRange(start: .zero, duration: tempo(m.duracao))
        let escritor = try AVAssetWriter(outputURL: saida, fileType: .mp4)
        escritor.shouldOptimizeForNetworkUse = true

        var pares: [(AVAssetReaderOutput, AVAssetWriterInput)] = []
        let fv = try await m.composicao.loadTracks(withMediaType: .video)
        if !fv.isEmpty, let vc = m.video {
            let saidaV = AVAssetReaderVideoCompositionOutput(videoTracks: fv, videoSettings: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange])
            saidaV.videoComposition = vc
            saidaV.alwaysCopiesSampleData = false
            let cor: [String: Any] = [AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                                      AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                                      AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2]
            let entradaV = AVAssetWriterInput(mediaType: .video, outputSettings: [
                AVVideoCodecKey: AVVideoCodecType.h264,
                AVVideoWidthKey: pre.largura, AVVideoHeightKey: pre.altura,
                AVVideoColorPropertiesKey: cor,
                AVVideoCompressionPropertiesKey: [
                    AVVideoAverageBitRateKey: pre.bitsVideo,
                    AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
                    AVVideoExpectedSourceFrameRateKey: proj.formato.fps,
                    AVVideoMaxKeyFrameIntervalKey: proj.formato.fps * 2,
                ] as [String: Any],
            ])
            entradaV.expectsMediaDataInRealTime = false
            leitor.add(saidaV); escritor.add(entradaV); pares.append((saidaV, entradaV))
        }
        let fa = try await m.composicao.loadTracks(withMediaType: .audio)
        if !fa.isEmpty {
            let saidaA = AVAssetReaderAudioMixOutput(audioTracks: fa, audioSettings: [
                AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 48_000, AVNumberOfChannelsKey: 2,
                AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true, AVLinearPCMIsNonInterleaved: false, AVLinearPCMIsBigEndianKey: false])
            saidaA.audioMix = m.audio
            let entradaA = AVAssetWriterInput(mediaType: .audio, outputSettings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 48_000, AVNumberOfChannelsKey: 2, AVEncoderBitRateKey: pre.bitsAudio])
            entradaA.expectsMediaDataInRealTime = false
            leitor.add(saidaA); escritor.add(entradaA); pares.append((saidaA, entradaA))
        }
        guard !pares.isEmpty else { throw ErroExportacao.falhou("O projeto não tem nada para exportar.") }

        guard leitor.startReading() else { throw ErroExportacao.falhou("Leitura: \(leitor.error?.localizedDescription ?? "?")") }
        guard escritor.startWriting() else { throw ErroExportacao.falhou("Gravação: \(escritor.error?.localizedDescription ?? "?")") }
        escritor.startSession(atSourceTime: .zero)

        let total = max(m.duracao, 0.001)
        try await withThrowingTaskGroup(of: Void.self) { grupo in
            for (i, (saida, entrada)) in pares.enumerated() {
                let caixa = Caixa(saida: saida, entrada: entrada)
                grupo.addTask {
                    try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
                        let fila = DispatchQueue(label: "exporta.\(i)")
                        caixa.entrada.requestMediaDataWhenReady(on: fila) {
                            while caixa.entrada.isReadyForMoreMediaData {
                                guard let amostra = caixa.saida.copyNextSampleBuffer() else {
                                    caixa.entrada.markAsFinished(); cont.resume(); return
                                }
                                if i == 0, let progresso {
                                    progresso(min(1, CMSampleBufferGetPresentationTimeStamp(amostra).seconds / total))
                                }
                                if !caixa.entrada.append(amostra) {
                                    caixa.entrada.markAsFinished(); cont.resume(throwing: ErroExportacao.falhou("Falha ao gravar amostra.")); return
                                }
                            }
                        }
                    }
                }
            }
            try await grupo.waitForAll()
        }
        if leitor.status == .failed { escritor.cancelWriting(); throw ErroExportacao.falhou("Leitura: \(leitor.error?.localizedDescription ?? "?")") }
        await escritor.finishWriting()
        if escritor.status != .completed { throw ErroExportacao.falhou("Gravação: \(escritor.error?.localizedDescription ?? "?")") }
        progresso?(1)
    }
}

final class Caixa: @unchecked Sendable {
    let saida: AVAssetReaderOutput
    let entrada: AVAssetWriterInput
    init(saida: AVAssetReaderOutput, entrada: AVAssetWriterInput) { self.saida = saida; self.entrada = entrada }
}

