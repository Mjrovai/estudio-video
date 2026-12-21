import AVFoundation
import MediaToolbox

/// Volume no player. Medido em 21/12/2026: o AVPlayer não aplicou as rampas de volume do AVAudioMix
/// (clipe a −30 dB e a +12 dB tocavam igual). Por isso o player não usa rampas: cada faixa ganha um "tap"
/// que aplica, amostra por amostra, o volume de cada clipe (com entradas e saídas suaves), inclusive acima
/// de 0 dB. A exportação continua com as rampas, que o leitor de exportação aplica corretamente.
public enum VolumeNoPlayer {

    /// Trechos (início, fim, volume no início, volume no fim), em ordem, já com o ganho verdadeiro.
    final class Envelope {
        let trechos: [(Double, Double, Float, Float)]
        init(_ t: [(Double, Double, Float, Float)]) { trechos = t.sorted { $0.0 < $1.0 } }
        func ganho(_ t: Double, _ k: inout Int) -> Float {
            if k >= trechos.count || (k > 0 && trechos[k].0 > t) { k = 0 }
            while k < trechos.count && trechos[k].1 <= t { k += 1 }
            guard k < trechos.count, trechos[k].0 <= t else { return 0 }
            let (a, b, v0, v1) = trechos[k]
            return v0 + (v1 - v0) * Float((t - a) / max(1e-9, b - a))
        }
    }

    /// Para testes: quadros processados, pico, e energia por segundo da linha do tempo.
    nonisolated(unsafe) public static var quadros = 0
    nonisolated(unsafe) public static var pico: Float = 0
    nonisolated(unsafe) public static var porSegundo = [Double](repeating: 0, count: 4000)

    /// A mistura para o player: sem rampas, um tap com o envelope de cada faixa.
    public static func mistura(_ m: Montagem) -> AVMutableAudioMix? {
        guard !m.envelopes.isEmpty else { return nil }
        let fator = Float(pow(10, m.reforcoDB / 20))   // os trechos guardados estão abaixados pelo reforço
        let mix = AVMutableAudioMix()
        mix.inputParameters = m.envelopes.map { (faixa, trechos) in
            let p = AVMutableAudioMixInputParameters(track: faixa)
            p.audioTapProcessor = criarTap(Envelope(trechos.map { ($0.0, $0.1, $0.2 * fator, $0.3 * fator) }))
            return p
        }
        return mix
    }

    static func criarTap(_ env: Envelope) -> MTAudioProcessingTap? {
        var cb = MTAudioProcessingTapCallbacks(
            version: kMTAudioProcessingTapCallbacksVersion_0,
            clientInfo: Unmanaged.passRetained(env).toOpaque(),
            init: { _, info, storage in storage.pointee = info },
            finalize: { tap in Unmanaged<Envelope>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).release() },
            prepare: nil,
            unprepare: nil,
            process: { tap, frames, _, buffers, framesOut, flagsOut in
                var tr = CMTimeRange()
                guard MTAudioProcessingTapGetSourceAudio(tap, frames, buffers, flagsOut, &tr, framesOut) == noErr else { return }
                let env = Unmanaged<Envelope>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue()
                let n = Int(framesOut.pointee)
                let t0 = tr.start.seconds, dur = tr.duration.seconds
                guard n > 0, t0.isFinite, dur.isFinite, dur > 0 else { return }
                let passo = dur / Double(n)
                // ganho por quadro
                var g = [Float](repeating: 0, count: n)
                var k = 0
                for i in 0..<n { g[i] = env.ganho(t0 + Double(i) * passo, &k) }
                var e = 0.0
                for b in UnsafeMutableAudioBufferListPointer(buffers) {
                    guard let d = b.mData else { continue }
                    let canais = max(1, Int(b.mNumberChannels))
                    let total = min(Int(b.mDataByteSize) / MemoryLayout<Float>.size, n * canais)
                    let p = d.assumingMemoryBound(to: Float.self)
                    for j in 0..<total {
                        p[j] *= g[j / canais]
                        let a = abs(p[j]); if a > VolumeNoPlayer.pico { VolumeNoPlayer.pico = a }
                        e += Double(p[j] * p[j])
                    }
                }
                VolumeNoPlayer.quadros += n
                VolumeNoPlayer.porSegundo[min(3999, max(0, Int(t0)))] += e
            })
        var tap: MTAudioProcessingTap?
        let r = MTAudioProcessingTapCreate(kCFAllocatorDefault, &cb, kMTAudioProcessingTapCreationFlag_PreEffects, &tap)
        return r == noErr ? tap : nil
    }
}
