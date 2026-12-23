import AVFoundation
import CoreMedia

public enum ErroMontagem: LocalizedError {
    case arquivoFaltando(String)
    case semFaixa(String, String)

    public var errorDescription: String? {
        switch self {
        case .arquivoFaltando(let c): return "Arquivo não encontrado: \(c)"
        case .semFaixa(let c, let t): return "O arquivo \(c) não tem \(t)."
        }
    }
}

/// O resultado da montagem: o que o player toca e o que a exportação grava.
public struct Montagem: @unchecked Sendable {
    public let composicao: AVMutableComposition
    public let video: AVMutableVideoComposition?
    public let audio: AVMutableAudioMix?
    public let duracao: Double
    /// O mixer só abaixa o volume: com clipes acima de 0 dB, a mistura sai abaixada por este tanto
    /// e a exportação devolve o ganho depois (no player, tudo soa mais baixo por igual).
    public let reforcoDB: Double
    /// Para o player: cada faixa de som com seus trechos de volume (abaixados pelo reforço, como na mistura).
    public let envelopes: [(AVMutableCompositionTrack, [(Double, Double, Float, Float)])]
}

func tempo(_ s: Double) -> CMTime { CMTime(seconds: s, preferredTimescale: 48_000) }

/// Monta o projeto com AVFoundation.
/// Cada trilha vira uma ou mais faixas da composição ("raias"): clipes que se sobrepõem na mesma trilha
/// vão para raias diferentes, e no vídeo essa sobreposição vira uma fusão.
public enum Montador {

    struct ClipeNaRaia {
        let clipe: Clipe
        let ordem: Int          // menor = por cima
        let faixa: AVMutableCompositionTrack
        let tamanho: CGSize
        let transformacao: CGAffineTransform
        let foto: FotoNaTela?       // foto que se move ou preenche a tela
        var animacao: AnimacaoPronta? = nil
        let entraPorFusao: Double   // sobreposição com o clipe anterior da mesma trilha (vídeo)
        var zoom = (entra: false, sai: 0.0)     // passagem com zoom borrado: esta entra assim; esta sai assim nos últimos s segundos
    }

    public static func montar(_ original: Projeto, pasta: URL) async throws -> Montagem {
        let p = try original.comFundoParaTitulos()
        let comp = AVMutableComposition()
        let maior = p.trilhas.filter { $0.tipo == .audio || !$0.muda }.flatMap { t in t.clipes.map { $0.volumeDB + t.volumeDB } }.max() ?? 0
        let reforco = min(24, max(0, maior))
        var ativos: [URL: AVURLAsset] = [:]
        func ativo(_ c: Clipe) async throws -> AVURLAsset {
            var u = p.url(de: c, pasta: pasta)
            if !c.fotoSolta, c.pip == nil || tipoMidia(c.arquivo) != .imagem, let a = ativos[u] { return a }
            guard FileManager.default.fileExists(atPath: u.path) else { throw ErroMontagem.arquivoFaltando(c.arquivo) }
            let chave = u
            // foto pequena: preparada inteira, sem barras pretas, perto do tamanho em que aparece
            if let pip = c.pip, tipoMidia(c.arquivo) == .imagem, let s = Imagens.tamanho(u) {
                let h = Double(p.formato.altura) * min(1, (pip.tamanho * 4).rounded(.up) / 4), k = min(1, 4096 / (h * s.width / s.height))
                u = try await Imagens.video(de: u, largura: max(2, Int(h * k * s.width / s.height / 2) * 2), altura: max(2, Int(h * k / 2) * 2))
                if let a = ativos[u] { return a }
                let a = AVURLAsset(url: u, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
                ativos[u] = a; return a
            }
            if let f = foto(c, u) {
                let (w, h) = Imagens.tamanhoSolta(f, c.movimento)
                u = try await Imagens.video(de: u, largura: w, altura: h)
                if let a = ativos[u] { return a }
                let a = AVURLAsset(url: u, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
                ativos[u] = a; return a
            }
            if tipoMidia(c.arquivo) == .imagem { u = try await Imagens.video(de: u, largura: p.formato.largura, altura: p.formato.altura) }
            let a = AVURLAsset(url: u, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
            ativos[chave] = a; return a
        }

        func foto(_ c: Clipe, _ u: URL) -> FotoNaTela? {
            c.fotoSolta ? Imagens.tamanho(u).map { FotoNaTela(foto: $0, tela: CGSize(width: p.formato.largura, height: p.formato.altura), preencher: c.preencher) } : nil
        }

        func animacao(_ c: Clipe, _ tam: CGSize) -> AnimacaoPronta? {
            guard tipoMidia(c.arquivo) == .imagem, c.animacao?.passos.isEmpty == false else { return nil }
            var q = CGRect(origin: .zero, size: tam)
            if !c.fotoSolta, c.pip == nil, let s = Imagens.tamanho(p.url(de: c, pasta: pasta)) {
                let k = min(tam.width / s.width, tam.height / s.height)
                q = CGRect(x: (tam.width - s.width * k) / 2, y: (tam.height - s.height * k) / 2, width: s.width * k, height: s.height * k)
            }
            return AnimacaoPronta(c, instantes: p.instantes(c), quadro: q, altura: tam.height, pasta: pasta)
        }

        var naImagem: [ClipeNaRaia] = []
        var rampas: [(AVMutableAudioMixInputParameters, [(Double, Double, Float, Float)])] = []
        var faixasSom: [AVMutableCompositionTrack] = []
        let render = CGSize(width: p.formato.largura, height: p.formato.altura)

        for (ti, tr) in p.trilhas.enumerated() {
            let clipes = tr.clipes.filter { $0.duracao > 0.001 }.sorted { $0.inicio < $1.inicio }
            var raiasV: [(AVMutableCompositionTrack, Double)] = []   // faixa e fim do último clipe
            var raiasA: [(AVMutableCompositionTrack, Double, Int)] = []
            var fimAnterior = -Double.infinity, anterior: Int?
            // corte seco dentro da mesma gravação: o som desce e sobe em 8 ms, para não estalar
            func salto(_ a: Clipe?, _ b: Clipe?) -> Bool { a != nil && b != nil && a!.arquivo == b!.arquivo && abs(a!.fim - b!.inicio) < 0.002 && abs(a!.de + a!.duracao - b!.de) > 0.002 }

            for (ci, c) in clipes.enumerated() {
                let a = try await ativo(c)
                let faixa = CMTimeRange(start: tempo(c.de), duration: tempo(c.duracao))
                let onde = tempo(c.inicio)

                if tr.tipo == .video {
                    guard let fv = try await a.loadTracks(withMediaType: .video).first else { throw ErroMontagem.semFaixa(c.arquivo, "imagem") }
                    var raia = raiasV.firstIndex { $0.1 <= c.inicio + 1e-6 }
                    if raia == nil {
                        guard let nova = comp.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else { continue }
                        raiasV.append((nova, -.infinity)); raia = raiasV.count - 1
                    }
                    try raiasV[raia!].0.insertTimeRange(faixa, of: fv, at: onde)
                    raiasV[raia!].1 = c.fim
                    let (tam, tf) = try await fv.load(.naturalSize, .preferredTransform)
                    naImagem.append(ClipeNaRaia(clipe: c, ordem: ti, faixa: raiasV[raia!].0, tamanho: tam, transformacao: tf, foto: foto(c, p.url(de: c, pasta: pasta)), animacao: animacao(c, tam),
                                                entraPorFusao: max(0, fimAnterior - c.inicio)))
                    let eu = naImagem.count - 1, s = naImagem[eu].entraPorFusao
                    if let k = anterior, s > 0.05, s <= 1.5, (naImagem[k].clipe.cartao.map { $0.tipo == .abertura && $0.passagem == .zoom } ?? false) || (c.cartao.map { $0.tipo == .fechamento && $0.passagem == .zoom } ?? false) {
                        naImagem[eu].zoom.entra = true; naImagem[k].zoom.sai = s
                    }
                    if c.fim > fimAnterior { anterior = eu }
                    fimAnterior = max(fimAnterior, c.fim)
                    if tr.muda { continue }
                }

                // som: o clipe de áudio, ou o som do clipe de vídeo
                guard let fa = try await a.loadTracks(withMediaType: .audio).first else {
                    if tr.tipo == .audio { throw ErroMontagem.semFaixa(c.arquivo, "som") }
                    continue
                }
                var raia = raiasA.firstIndex { $0.1 <= c.inicio + 1e-6 }
                if raia == nil {
                    guard let nova = comp.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else { continue }
                    rampas.append((AVMutableAudioMixInputParameters(track: nova), [])); faixasSom.append(nova)
                    raiasA.append((nova, -.infinity, rampas.count - 1)); raia = raiasA.count - 1
                }
                try raiasA[raia!].0.insertTimeRange(faixa, of: fa, at: onde)
                raiasA[raia!].1 = c.fim
                var s = c
                if s.fadeEntrada == 0, salto(ci > 0 ? clipes[ci - 1] : nil, c) { s.fadeEntrada = 0.008 }
                if s.fadeSaida == 0, salto(c, ci + 1 < clipes.count ? clipes[ci + 1] : nil) { s.fadeSaida = 0.008 }
                rampas[raiasA[raia!].2].1 += pontos(s, ganho(c.volumeDB + tr.volumeDB - reforco) * (tr.muda ? 0 : 1))
            }
        }

        let dur = p.duracao
        let parametros = rampas.map { aplicar($0.0, $0.1, duracao: dur) }
        var vc: AVMutableVideoComposition? = nil
        if !naImagem.isEmpty {
            let v = AVMutableVideoComposition()
            v.renderSize = render
            v.frameDuration = CMTime(value: 1, timescale: CMTimeScale(p.formato.fps))
            v.instructions = instrucoes(naImagem, ocultas: Set(p.trilhas.enumerated().filter { $0.element.tipo == .video && $0.element.muda }.map(\.offset)),
                                        render: render, duracao: dur)
            if v.instructions.contains(where: { $0 is InstrucaoComposta }) { v.customVideoCompositorClass = Compositor.self }
            vc = v
        }
        let mix = AVMutableAudioMix(); mix.inputParameters = parametros
        return Montagem(composicao: comp, video: vc, audio: parametros.isEmpty ? nil : mix, duracao: dur, reforcoDB: reforco,
                        envelopes: Array(zip(faixasSom, rampas.map(\.1))))
    }

    /// Trechos de volume de um clipe: (início, fim, volume no início, volume no fim), com as rampas de entrada e saída.
    static func pontos(_ c: Clipe, _ g: Float) -> [(Double, Double, Float, Float)] {
        let fe = min(c.fadeEntrada, c.duracao / 2), fs = min(c.fadeSaida, c.duracao / 2)
        var r: [(Double, Double, Float, Float)] = []
        if fe > 0.001 { r.append((c.inicio, c.inicio + fe, 0, g)) }
        r.append((c.inicio + max(fe, 0), c.fim - max(fs, 0), g, g))
        if fs > 0.001 { r.append((c.fim - fs, c.fim, g, 0)) }
        return r.filter { $0.1 > $0.0 + 1e-6 }
    }

    /// O AVAudioMix só se comporta bem com rampas explícitas e contíguas: o volume fica definido do zero ao fim,
    /// com 0 entre os clipes. (Pontos soltos com setVolume deixaram o som atenuado no teste.)
    static func aplicar(_ par: AVMutableAudioMixInputParameters, _ trechos: [(Double, Double, Float, Float)], duracao: Double) -> AVMutableAudioMixInputParameters {
        var t = CMTime.zero
        let fim = tempo(duracao)
        func rampa(_ ate: CMTime, _ v0: Float, _ v1: Float) {
            guard ate > t else { return }
            par.setVolumeRamp(fromStartVolume: v0, toEndVolume: v1, timeRange: CMTimeRange(start: t, end: ate)); t = ate
        }
        for (a, b, v0, v1) in trechos.sorted(by: { $0.0 < $1.0 }) {
            rampa(tempo(a), 0, 0)
            rampa(min(tempo(b), fim), v0, v1)
        }
        rampa(fim, 0, 0)
        return par
    }

    /// Opacidade de um clipe no instante t: fusão de entrada sobre o anterior e entradas/saídas pelo preto.
    static func opacidade(_ r: ClipeNaRaia, _ t: Double) -> Float {
        let c = r.clipe; var o = 1.0
        if r.entraPorFusao > 0.001 { o *= min(1, max(0, (t - c.inicio) / r.entraPorFusao)) }
        if c.fadeEntrada > 0.001 { o *= min(1, max(0, (t - c.inicio) / c.fadeEntrada)) }
        if c.fadeSaida > 0.001 { o *= min(1, max(0, (c.fim - t) / c.fadeSaida)) }
        return Float(o)
    }

    /// Encaixa a imagem no quadro inteiro, sem cortar (barras pretas se a proporção for outra).
    static func encaixe(_ r: ClipeNaRaia, _ render: CGSize) -> CGAffineTransform {
        let caixa = CGRect(origin: .zero, size: r.tamanho).applying(r.transformacao)
        let w = abs(caixa.width), h = abs(caixa.height)
        guard w > 0, h > 0 else { return r.transformacao }
        let s = min(render.width / w, render.height / h)
        let dx = (render.width - w * s) / 2, dy = (render.height - h * s) / 2
        return r.transformacao
            .concatenating(CGAffineTransform(translationX: -caixa.minX, y: -caixa.minY))
            .concatenating(CGAffineTransform(scaleX: s, y: s))
            .concatenating(CGAffineTransform(translationX: dx, y: dy))
    }

    /// Onde o clipe fica na tela nos instantes a e b; no PIP, também o quadro que ele ocupa.
    static func lugares(_ r: ClipeNaRaia, _ render: CGSize, _ a: Double, _ b: Double) -> (CGAffineTransform, CGAffineTransform, CGRect?) {
        if let pip = r.clipe.pip {
            let caixa = CGRect(origin: .zero, size: r.tamanho).applying(r.transformacao), w = abs(caixa.width), h = abs(caixa.height)
            let q = pip.quadro(midia: CGSize(width: w, height: h), tela: render), s = max(q.width / max(1, w), q.height / max(1, h))
            let t = r.transformacao.concatenating(CGAffineTransform(translationX: -caixa.minX, y: -caixa.minY)).concatenating(CGAffineTransform(scaleX: s, y: s))
                .concatenating(CGAffineTransform(translationX: q.midX - w * s / 2, y: q.midY - h * s / 2))
            return (t, t, q)
        }
        if let f = r.foto {
            let (q0, q1) = f.pontas(r.clipe.movimento), d = max(0.001, r.clipe.duracao)
            return (f.transformacao(f.entre(q0, q1, (a - r.clipe.inicio) / d), fonte: r.tamanho), f.transformacao(f.entre(q0, q1, (b - r.clipe.inicio) / d), fonte: r.tamanho), nil)
        }
        let t = encaixe(r, render); return (t, t, nil)
    }

    /// Uma instrução por trecho entre dois pontos de mudança (início, fim, fusões e fades de cada clipe).
    static func instrucoes(_ clipes: [ClipeNaRaia], ocultas: Set<Int>, render: CGSize, duracao: Double) -> [AVVideoCompositionInstructionProtocol] {
        var pontos = Set<Double>([0, duracao])
        for r in clipes {
            let c = r.clipe
            for x in [c.inicio, c.fim, c.inicio + r.entraPorFusao, c.inicio + c.fadeEntrada, c.fim - c.fadeSaida] where x >= 0 && x <= duracao { pontos.insert(x) }
        }
        let ps = pontos.sorted()
        var lista: [AVVideoCompositionInstructionProtocol] = []
        var cursor = CMTime.zero
        let comPip = clipes.contains { $0.clipe.pip != nil || $0.animacao != nil || $0.zoom.entra }
        for i in 0..<(ps.count - 1) {
            let a = ps[i], b = ps[i + 1]
            let fimT = i == ps.count - 2 ? tempo(duracao) : tempo(b)
            guard fimT > cursor else { continue }
            let trecho = CMTimeRange(start: cursor, end: fimT)
            let ins = AVMutableVideoCompositionInstruction()
            ins.timeRange = trecho
            ins.backgroundColor = CGColor(red: 0, green: 0, blue: 0, alpha: 1)
            let meio = (a + b) / 2
            let ativos = clipes.filter { !ocultas.contains($0.ordem) && $0.clipe.inicio <= meio && $0.clipe.fim > meio }
                // por cima: trilha mais alta na lista; dentro da trilha, o clipe que começa depois (o que entra na fusão)
                .sorted { $0.ordem != $1.ordem ? $0.ordem < $1.ordem : $0.clipe.inicio > $1.clipe.inicio }
            var vistas = Set<CMPersistentTrackID>()
            let visiveis = ativos.filter { vistas.insert($0.faixa.trackID).inserted }
            // com um PIP em qualquer ponto, o projeto inteiro passa pelo compositor próprio (o sistema não mistura os dois)
            if comPip {
                lista.append(InstrucaoComposta(trecho, visiveis.map { r in
                    let (ta, tb, quadro) = lugares(r, render, a, b)
                    return CamadaVideo(faixa: r.faixa.trackID, ta: ta, tb: tb, oa: opacidade(r, a), ob: opacidade(r, b), pip: quadro.map { (r.clipe.pip!, $0) }, animacao: r.animacao,
                                       zoom: r.zoom.entra && b <= r.clipe.inicio + r.entraPorFusao + 1e-6 ? ZoomBorrado(entra: true, de: r.clipe.inicio, ate: r.clipe.inicio + r.entraPorFusao)
                                           : r.zoom.sai > 0 && a >= r.clipe.fim - r.zoom.sai - 1e-6 ? ZoomBorrado(entra: false, de: r.clipe.fim - r.zoom.sai, ate: r.clipe.fim) : nil)
                }))
                cursor = fimT; continue
            }
            ins.layerInstructions = visiveis.map { r in
                let li = AVMutableVideoCompositionLayerInstruction(assetTrack: r.faixa)
                let (ta, tb, _) = lugares(r, render, a, b)
                if ta == tb { li.setTransform(ta, at: ins.timeRange.start) }
                else { li.setTransformRamp(fromStart: ta, toEnd: tb, timeRange: ins.timeRange) }
                let oa = opacidade(r, a), ob = opacidade(r, b)
                if abs(oa - ob) > 0.001 { li.setOpacityRamp(fromStartOpacity: oa, toEndOpacity: ob, timeRange: ins.timeRange) }
                else { li.setOpacity(oa, at: ins.timeRange.start) }
                return li
            }
            lista.append(ins); cursor = fimT
        }
        return lista
    }
}
