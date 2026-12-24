import AVFoundation
import CoreMedia

/// Predefinição de exportação. "Original" segue o padrão da série: 1080p, H.264 em alta taxa, AAC 192k, 48 kHz.
public struct Predefinicao: Sendable {
    public var nome: String
    public var largura: Int
    public var altura: Int
    public var bitsVideo: Int
    public var bitsAudio: Int
    /// A miniatura cobre os 3 primeiros quadros: o WhatsApp usa o começo do vídeo como prévia. A duração não muda.
    public var capa = false

    public static let original = Predefinicao(nome: "Original 1080p", largura: 1920, altura: 1080, bitsVideo: 16_000_000, bitsAudio: 192_000)
    public static let celular = Predefinicao(nome: "Celular 720p", largura: 1280, altura: 720, bitsVideo: 520_000, bitsAudio: 96_000, capa: true)
    /// Aula gravada (tela, slides, quase sem movimento): 1080p para o YouTube, com um quinto do tamanho do original.
    public static let aula = Predefinicao(nome: "Aula 1080p", largura: 1920, altura: 1080, bitsVideo: 3_000_000, bitsAudio: 160_000)
    public static let todas = [original, aula, celular]
}

public enum ErroExportacao: LocalizedError {
    case falhou(String)
    public var errorDescription: String? { if case .falhou(let m) = self { return m }; return nil }
}

/// Grava a montagem num MP4 (H.264 + AAC) com AVAssetReader/AVAssetWriter, para controlar taxa, cor e som.
public enum Exportador {

    public static func exportar(_ p: Projeto, pasta: URL, para saida: URL, predefinicao pre: Predefinicao = .original,
                                progresso: (@Sendable (Double) -> Void)? = nil) async throws -> ResultadoExportacao {
        var proj = p
        proj.formato.largura = pre.largura; proj.formato.altura = pre.altura
        let m = try await Montador.montar(proj, pasta: pasta)
        // grava numa pasta temporária do mesmo disco e só no fim põe o arquivo pronto no destino:
        // nada pela metade (nem os ".sb-…" do AVAssetWriter) aparece ao lado do vídeo, e uma falha não apaga a versão anterior
        let fm = FileManager.default
        let temp = try fm.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: saida, create: true)
        defer { try? fm.removeItem(at: temp) }
        let parcial = temp.appendingPathComponent(saida.lastPathComponent)

        // um leitor para a imagem e outro para o som: com um só, o leitor e o gravador podem esperar um pelo outro para sempre
        let faixaTempo = CMTimeRange(start: .zero, duration: tempo(m.duracao))
        let leitorV = try AVAssetReader(asset: m.composicao); leitorV.timeRange = faixaTempo
        let leitorA = try AVAssetReader(asset: m.composicao); leitorA.timeRange = faixaTempo
        var leitores: [AVAssetReader] = []
        let escritor = try AVAssetWriter(outputURL: parcial, fileType: .mp4)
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
            leitorV.add(saidaV); leitores.append(leitorV); escritor.add(entradaV); pares.append((saidaV, entradaV))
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
            leitorA.add(saidaA); leitores.append(leitorA); escritor.add(entradaA); pares.append((saidaA, entradaA))
        }
        guard !pares.isEmpty else { throw ErroExportacao.falhou("O projeto não tem nada para exportar.") }

        // legendas queimadas: cada uma desenhada uma vez, no tamanho da exportação
        var queimar: [(Double, Double, DesenhoLegenda.Mancha)] = []
        if let lg = proj.legendaQueimada, let ls = proj.legendas.first(where: { $0.lingua == lg }) {
            for l in ls.itens {
                if let img = DesenhoLegenda.imagem(l.texto, posicao: l.posicao, largura: pre.largura, altura: pre.altura), let m = DesenhoLegenda.Mancha(img) {
                    queimar.append((l.inicio, l.fim, m))
                }
            }
        }

        let camadas = proj.titulos.sorted { $0.inicio < $1.inicio }.compactMap { DesenhoTitulo.Camada($0, largura: pre.largura, altura: pre.altura) }

        var capa: DesenhoTitulo.Camada?
        if pre.capa, !fv.isEmpty, let i = try? await FotoDoVideo.miniatura(p, pasta: pasta, largura: pre.largura, altura: pre.altura).imagem {
            var t = Titulo(); t.inicio = 0; t.fim = 2.5 / Double(proj.formato.fps); t.entrada = .corte
            capa = DesenhoTitulo.Camada(i, como: t)
        }

        for leitor in leitores {
            guard leitor.startReading() else { throw ErroExportacao.falhou("Leitura: \(leitor.error?.localizedDescription ?? "?")") }
        }
        guard escritor.startWriting() else { throw ErroExportacao.falhou("Gravação: \(escritor.error?.localizedDescription ?? "?")") }
        escritor.startSession(atSourceTime: .zero)

        let total = max(m.duracao, 0.001)
        var contador: Caixa?
        try await withThrowingTaskGroup(of: Void.self) { grupo in
            for (i, (saida, entrada)) in pares.enumerated() {
                let caixa = Caixa(saida: saida, entrada: entrada)
                if entrada.mediaType == .audio { caixa.ganho = Float(pow(10, m.reforcoDB / 20)); contador = caixa }
                if entrada.mediaType == .video { caixa.legendas = queimar; caixa.titulos = camadas; caixa.capa = capa; caixa.fps = proj.formato.fps; caixa.quadros = Int((m.duracao * Double(proj.formato.fps)).rounded()) }
                grupo.addTask {
                    try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
                        let fila = DispatchQueue(label: "exporta.\(i)")
                        caixa.entrada.requestMediaDataWhenReady(on: fila) {
                            while caixa.entrada.isReadyForMoreMediaData {
                                guard let amostra = caixa.proxima() else {
                                    caixa.entrada.markAsFinished(); cont.resume(); return
                                }
                                if i == 0, let progresso {
                                    progresso(min(1, CMSampleBufferGetPresentationTimeStamp(amostra).seconds / total))
                                }
                                // títulos primeiro, legendas por cima
                                if !caixa.titulos.isEmpty, let pb = CMSampleBufferGetImageBuffer(amostra) {
                                    let t = CMSampleBufferGetPresentationTimeStamp(amostra).seconds
                                    for c in caixa.titulos { c.queimar(em: pb, t: t) }
                                }
                                if !caixa.legendas.isEmpty, let pb = CMSampleBufferGetImageBuffer(amostra) {
                                    let t = CMSampleBufferGetPresentationTimeStamp(amostra).seconds
                                    if let l = caixa.legendas.first(where: { $0.0 <= t && t < $0.1 }) { l.2.queimar(em: pb) }
                                }
                                if let c = caixa.capa, let pb = CMSampleBufferGetImageBuffer(amostra) { c.queimar(em: pb, t: CMSampleBufferGetPresentationTimeStamp(amostra).seconds) }
                                let final = caixa.ganho != 1 || caixa.entrada.mediaType == .audio ? (caixa.processar(amostra) ?? amostra) : amostra
                                if !caixa.entrada.append(final) {
                                    caixa.entrada.markAsFinished(); cont.resume(throwing: ErroExportacao.falhou("Falha ao gravar amostra.")); return
                                }
                            }
                        }
                    }
                }
            }
            try await grupo.waitForAll()
        }
        if let ruim = leitores.first(where: { $0.status == .failed }) { escritor.cancelWriting(); throw ErroExportacao.falhou("Leitura: \(ruim.error?.localizedDescription ?? "?")") }
        await escritor.finishWriting()
        if escritor.status != .completed { throw ErroExportacao.falhou("Gravação: \(escritor.error?.localizedDescription ?? "?")") }
        if fm.fileExists(atPath: saida.path) { _ = try fm.replaceItemAt(saida, withItemAt: parcial) }
        else { try fm.moveItem(at: parcial, to: saida) }
        progresso?(1)
        return ResultadoExportacao(picoDB: 20 * log10(Double(max(contador?.pico ?? 0, 1e-9))), amostrasLimitadas: contador?.limitadas ?? 0, reforcoDB: m.reforcoDB)
    }
}

public struct ResultadoExportacao: Sendable {
    /// Pico do som antes da proteção (dBFS).
    public let picoDB: Double
    /// Amostras que passaram do máximo e foram seguradas em −0,2 dBFS (som estourado).
    public let amostrasLimitadas: Int
    public let reforcoDB: Double
    public var aviso: String? {
        amostrasLimitadas > 0 ? String(format: "Atenção: o som passou do máximo (pico %+.1f dBFS) e foi segurado em %d amostras. Abaixe o volume do trecho mais alto.", picoDB, amostrasLimitadas) : nil
    }
}

final class Caixa: @unchecked Sendable {
    let saida: AVAssetReaderOutput
    let entrada: AVAssetWriterInput
    var ganho: Float = 1
    var pico: Float = 0
    var limitadas = 0
    var legendas: [(Double, Double, DesenhoLegenda.Mancha)] = []
    var titulos: [DesenhoTitulo.Camada] = []
    var capa: DesenhoTitulo.Camada?
    /// Vídeo: taxa e total de quadros a gravar.
    var fps = 0, quadros = 0
    private var k = 0
    private var atual: CMSampleBuffer?, seguinte: CMSampleBuffer?
    init(saida: AVAssetReaderOutput, entrada: AVAssetWriterInput) { self.saida = saida; self.entrada = entrada }

    /// A próxima amostra. Com imagem parada (foto, fundo preto) o leitor entrega só 1 quadro por segundo;
    /// aqui os que faltam são repetidos, para títulos e legendas entrarem e saírem na hora certa.
    func proxima() -> CMSampleBuffer? {
        guard fps > 0 else { return saida.copyNextSampleBuffer() }
        guard k < quadros else { return nil }
        let passo = 1 / Double(fps), t = Double(k) * passo
        if k == 0 { atual = saida.copyNextSampleBuffer(); seguinte = atual == nil ? nil : saida.copyNextSampleBuffer() }
        while let s = seguinte, CMSampleBufferGetPresentationTimeStamp(s).seconds <= t + passo / 2 { atual = s; seguinte = saida.copyNextSampleBuffer() }
        guard let a = atual else { return nil }
        let quando = CMTime(value: CMTimeValue(k), timescale: CMTimeScale(fps))
        k += 1
        // vai ser usado de novo? então o que se desenha por cima vai numa cópia
        let repete = k < quadros && (seguinte.map { CMSampleBufferGetPresentationTimeStamp($0).seconds > Double(k) * passo + passo / 2 } ?? true)
        guard let pb = CMSampleBufferGetImageBuffer(a), let usar = repete ? Caixa.copia(pb) : pb else { return a }
        var fmt: CMVideoFormatDescription?, r: CMSampleBuffer?
        CMVideoFormatDescriptionCreateForImageBuffer(allocator: nil, imageBuffer: usar, formatDescriptionOut: &fmt)
        guard let fmt else { return a }
        var tempo = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: CMTimeScale(fps)), presentationTimeStamp: quando, decodeTimeStamp: .invalid)
        CMSampleBufferCreateReadyWithImageBuffer(allocator: nil, imageBuffer: usar, formatDescription: fmt, sampleTiming: &tempo, sampleBufferOut: &r)
        return r ?? a
    }

    static func copia(_ o: CVPixelBuffer) -> CVPixelBuffer? {
        var n: CVPixelBuffer?
        CVPixelBufferCreate(nil, CVPixelBufferGetWidth(o), CVPixelBufferGetHeight(o), CVPixelBufferGetPixelFormatType(o),
                            [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &n)
        guard let n else { return nil }
        CVBufferPropagateAttachments(o, n)
        CVPixelBufferLockBaseAddress(o, .readOnly); CVPixelBufferLockBaseAddress(n, [])
        defer { CVPixelBufferUnlockBaseAddress(n, []); CVPixelBufferUnlockBaseAddress(o, .readOnly) }
        for p in 0..<CVPixelBufferGetPlaneCount(o) {
            guard let de = CVPixelBufferGetBaseAddressOfPlane(o, p), let para = CVPixelBufferGetBaseAddressOfPlane(n, p) else { return nil }
            let a = CVPixelBufferGetBytesPerRowOfPlane(o, p), b = CVPixelBufferGetBytesPerRowOfPlane(n, p)
            for y in 0..<CVPixelBufferGetHeightOfPlane(o, p) { memcpy(para + y * b, de + y * a, min(a, b)) }
        }
        return n
    }

    /// Som (PCM float): aplica o ganho de reforço, mede o pico e segura o que passaria do máximo.
    func processar(_ sb: CMSampleBuffer) -> CMSampleBuffer? {
        guard let bloco = CMSampleBufferGetDataBuffer(sb), let fmt = CMSampleBufferGetFormatDescription(sb) else { return nil }
        let n = CMBlockBufferGetDataLength(bloco)
        var novo: CMBlockBuffer?
        guard CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: n, blockAllocator: nil, customBlockSource: nil,
                                                 offsetToData: 0, dataLength: n, flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &novo) == noErr,
              let novo else { return nil }
        var ptr: UnsafeMutablePointer<CChar>?
        CMBlockBufferGetDataPointer(novo, atOffset: 0, lengthAtOffsetOut: nil, totalLengthOut: nil, dataPointerOut: &ptr)
        guard let ptr else { return nil }
        CMBlockBufferCopyDataBytes(bloco, atOffset: 0, dataLength: n, destination: ptr)
        let limite: Float = 0.977   // −0,2 dBFS
        ptr.withMemoryRebound(to: Float.self, capacity: n / 4) { f in
            for i in 0..<(n / 4) {
                var x = f[i] * ganho
                let a = abs(x)
                if a > pico { pico = a }
                if a > limite { x = x > 0 ? limite : -limite; limitadas += 1 }
                f[i] = x
            }
        }
        var saida: CMSampleBuffer?
        CMAudioSampleBufferCreateReadyWithPacketDescriptions(allocator: nil, dataBuffer: novo, formatDescription: fmt,
            sampleCount: CMSampleBufferGetNumSamples(sb), presentationTimeStamp: CMSampleBufferGetPresentationTimeStamp(sb),
            packetDescriptions: nil, sampleBufferOut: &saida)
        return saida
    }
}

