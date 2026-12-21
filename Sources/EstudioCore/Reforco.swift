import AVFoundation
import MediaToolbox

/// O mixer do AVFoundation só abaixa o volume. Quando há clipes acima de 0 dB, a montagem abaixa tudo
/// pelo reforço. A exportação devolve esse ganho depois; no player, um "tap" em cada faixa devolve o
/// mesmo ganho, para que o trecho aumentado soe de fato mais alto.
public enum ReforcoNoPlayer {

    final class Ganho { var fator: Float; init(_ f: Float) { fator = f } }

    /// Põe o tap em todas as faixas da mistura. Só para o player: a exportação aplica o ganho ela mesma.
    public static func aplicar(_ mix: AVMutableAudioMix?, db: Double) {
        guard let mix, db > 0.01 else { return }
        let fator = Float(pow(10, db / 20))
        mix.inputParameters = mix.inputParameters.map { p in
            let m = p.mutableCopy() as! AVMutableAudioMixInputParameters
            m.audioTapProcessor = criarTap(fator)
            return m
        }
    }

    static func criarTap(_ fator: Float) -> MTAudioProcessingTap? {
        var cb = MTAudioProcessingTapCallbacks(
            version: kMTAudioProcessingTapCallbacksVersion_0,
            clientInfo: Unmanaged.passRetained(Ganho(fator)).toOpaque(),
            init: { _, info, storage in storage.pointee = info },
            finalize: { tap in
                Unmanaged<Ganho>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).release()
            },
            prepare: nil,
            unprepare: nil,
            process: { tap, frames, _, buffers, framesOut, flagsOut in
                guard MTAudioProcessingTapGetSourceAudio(tap, frames, buffers, flagsOut, nil, framesOut) == noErr else { return }
                let g = Unmanaged<Ganho>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue().fator
                for b in UnsafeMutableAudioBufferListPointer(buffers) {
                    guard let d = b.mData else { continue }
                    let n = Int(b.mDataByteSize) / MemoryLayout<Float>.size
                    let p = d.assumingMemoryBound(to: Float.self)
                    for i in 0..<n { p[i] *= g }
                }
            })
        var tap: MTAudioProcessingTap?
        let r = MTAudioProcessingTapCreate(kCFAllocatorDefault, &cb, kMTAudioProcessingTapCreationFlag_PostEffects, &tap)
        return r == noErr ? tap : nil
    }
}
