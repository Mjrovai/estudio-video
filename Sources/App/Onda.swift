import AVFoundation
import EstudioCore
import SwiftUI

/// Forma de onda de cada arquivo, calculada uma vez (picos a cada 1/100 s) e guardada em memória.
actor Ondas {
    static let compartilhado = Ondas()
    private var cache: [URL: [Float]] = [:]
    private var calculando: [URL: Task<[Float], Never>] = [:]

    func picos(_ u: URL) async -> [Float] {
        if let p = cache[u] { return p }
        if let t = calculando[u] { return await t.value }
        let t = Task.detached(priority: .utility) { await Ondas.ler(u) }
        calculando[u] = t
        let p = await t.value
        cache[u] = p; calculando[u] = nil
        return p
    }

    nonisolated static func ler(_ u: URL) async -> [Float] {
        let a = AVURLAsset(url: u)
        guard let faixa = try? await a.loadTracks(withMediaType: .audio).first else { return [] }
        // a leitura é síncrona: fica numa fila própria, fora do pool de concorrência (lá ela travava com várias ao mesmo tempo)
        return await withCheckedContinuation { c in
            fila.async { c.resume(returning: lerPicos(a, faixa)) }
        }
    }

    nonisolated static let fila = DispatchQueue(label: "estudio.ondas", qos: .utility)

    nonisolated static func lerPicos(_ a: AVURLAsset, _ faixa: AVAssetTrack) -> [Float] {
        guard let leitor = try? AVAssetReader(asset: a) else { return [] }
        let saida = AVAssetReaderTrackOutput(track: faixa, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 8000, AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true, AVLinearPCMIsNonInterleaved: false, AVLinearPCMIsBigEndianKey: false])
        leitor.add(saida)
        guard leitor.startReading() else { return [] }
        var picos: [Float] = [], atual: Float = 0, n = 0
        while let b = saida.copyNextSampleBuffer(), let bloco = CMSampleBufferGetDataBuffer(b) {
            let len = CMBlockBufferGetDataLength(bloco)
            var d = [Float](repeating: 0, count: len / 4)
            d.withUnsafeMutableBytes { _ = CMBlockBufferCopyDataBytes(bloco, atOffset: 0, dataLength: len, destination: $0.baseAddress!) }
            for x in d {
                atual = max(atual, abs(x)); n += 1
                if n == 80 { picos.append(atual); atual = 0; n = 0 }   // 80 amostras a 8 kHz = 1/100 s (o mínimo aceito é 8 kHz)
            }
        }
        return picos
    }
}

struct OndaVista: View {
    let clipe: Clipe
    let pasta: URL
    @StateObject private var picos = Guarda<[Float]>([])

    var url: URL { clipe.arquivo.hasPrefix("/") ? URL(fileURLWithPath: clipe.arquivo) : pasta.appendingPathComponent(clipe.arquivo) }

    var body: some View {
        Canvas { ctx, s in
            let picos = self.picos.v
            guard !picos.isEmpty, s.width > 1 else { return }
            let i0 = clipe.de * 100, i1 = (clipe.de + clipe.duracao) * 100
            let meio = s.height / 2
            let g = Float(clipe.volumeDB <= -80 ? 0 : pow(10, clipe.volumeDB / 20))   // a onda acompanha o volume do clipe
            var p = Path()
            let passo: CGFloat = 1
            var x: CGFloat = 0
            while x < s.width {
                let a = Int(i0 + (i1 - i0) * Double(x / s.width)), b = Int(i0 + (i1 - i0) * Double((x + passo) / s.width))
                var m: Float = 0
                if a < picos.count { for k in a...min(max(a, b), picos.count - 1) { m = max(m, picos[k]) } }
                let h = CGFloat(sqrt(min(m * g, 1))) * meio   // raiz: mostra melhor os trechos baixos
                p.addRect(CGRect(x: x, y: meio - h, width: passo, height: max(0.5, 2 * h)))
                x += passo
            }
            ctx.fill(p, with: .color(.white.opacity(0.8)))
        }
        .task(id: url) { picos.v = await Ondas.compartilhado.picos(url) }
    }
}

/// Forma de onda de um arquivo inteiro (miniatura da biblioteca).
struct OndaArquivo: View {
    let url: URL
    @StateObject private var picos = Guarda<[Float]>([])

    var body: some View {
        Canvas { ctx, s in
            let picos = self.picos.v
            guard !picos.isEmpty, s.width > 1 else { return }
            let meio = s.height / 2
            var p = Path()
            var x: CGFloat = 0
            while x < s.width {
                let a = Int(Double(picos.count) * Double(x / s.width)), b = Int(Double(picos.count) * Double((x + 1) / s.width))
                var m: Float = 0
                for k in a...min(max(a, b), picos.count - 1) { m = max(m, picos[k]) }
                let h = CGFloat(min(m, 1)) * meio * 0.95   // linear: na miniatura mostra melhor o desenho das frases
                p.addRect(CGRect(x: x, y: meio - h, width: 1, height: max(0.5, 2 * h)))
                x += 1
            }
            ctx.fill(p, with: .color(.white.opacity(0.85)))
        }
        .task(id: url) { picos.v = await Ondas.compartilhado.picos(url) }
    }
}
