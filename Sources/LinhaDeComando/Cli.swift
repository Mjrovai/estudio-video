import Foundation
import EstudioCore
import AVFoundation
import ImageIO

// Linha de comando do Video Editor Studio: conferir e exportar um projeto sem abrir o app.
//   estudio info projeto.json
//   estudio exporta projeto.json saida.mp4 [--celular] [--capa]

func uso() -> Never {
    print("Uso:\n  estudio info projeto.json\n  estudio exporta projeto.json saida.mp4 [--celular] [--capa]\n  estudio quadro projeto.json imagem.jpg [segundos]\n  estudio narra projeto.json [\"IA = iá\"] [--refaz id,id] [--tomadas 3]")
    exit(2)
}

final class Contador: @unchecked Sendable { var v = -1 }

@main struct CLI {
    static func main() async {
        let args = Array(CommandLine.arguments.dropFirst())
        guard args.count >= 2 else { uso() }
        if args[0] == "rascunha" {   // imagem, língua, parte do nome do modelo
            let ms = await Assistente.disponiveis().filter(\.visao); print("leem imagens:", ms.map(\.nome).joined(separator: ", "))
            guard let m = ms.first(where: { args.count < 4 || $0.id.contains(args[3]) }) else { print("sem modelo"); exit(1) }
            do { print(m.nome + ":", try await Rascunho.escrever(imagem: URL(fileURLWithPath: args[1]), numero: 1, titulos: ["1."], antes: [], lingua: args.count > 2 ? args[2] : "pt", tamanho: .media, orientacao: "", com: m)) }
            catch { print("erro:", error.localizedDescription); exit(1) }
            return
        }
        let url = URL(fileURLWithPath: args[1]).standardizedFileURL
        let pasta = url.deletingLastPathComponent()

        do {
            let p = try Projeto.abrir(url)
            switch args[0] {
            case "info":
                print("\(p.nome): \(p.formato.largura)×\(p.formato.altura), \(p.formato.fps) fps, \(String(format: "%.2f", p.duracao)) s")
                for t in p.trilhas {
                    print(String(format: "  %-6@ %-22@ %3d clipes  volume %+.1f dB%@", t.tipo.rawValue as NSString, t.nome as NSString, t.clipes.count, t.volumeDB, t.muda ? "  (muda)" : ""))
                }
                let m = try await Montador.montar(p, pasta: pasta)
                print("montagem ok: \(m.composicao.tracks.count) faixas, \(m.video?.instructions.count ?? 0) instruções de imagem")
            case "exporta":
                guard args.count >= 3 else { uso() }
                let saida = URL(fileURLWithPath: args[2]).standardizedFileURL
                var pre: Predefinicao = args.contains("--celular") ? .celular : args.contains("--aula") ? .aula : .original
                if args.contains("--capa") { pre.capa = true }   // a miniatura nos primeiros quadros, também em 1080p
                let t0 = Date()
                let ultimo = Contador()
                let r = try await Exportador.exportar(p, pasta: pasta, para: saida, predefinicao: pre) { f in
                    let pct = Int(f * 100)
                    if pct / 10 != ultimo.v / 10 { ultimo.v = pct; FileHandle.standardError.write("  \(pct)%\n".data(using: .utf8)!) }
                }
                print(String(format: "exportado: %@ (%@) em %.0f s; pico do som %.1f dBFS, reforço %.1f dB", saida.path, pre.nome, Date().timeIntervalSince(t0), r.picoDB, r.reforcoDB))
                if let a = r.aviso { print(a) }
                print("miniatura:", try await FotoDoVideo.gravarMiniatura(p, pasta: pasta, video: saida).path)
            case "quadro":   // imagem do instante pedido, em 1080p; sem instante, a miniatura
                guard args.count >= 3 else { uso() }
                let u = URL(fileURLWithPath: args[2]).standardizedFileURL
                if let t = args.dropFirst(3).first.flatMap(Double.init) { try FotoDoVideo.gravar(try await FotoDoVideo.imagem(p, pasta: pasta, em: t, largura: 1920, altura: 1080), em: u); print(u.path) }
                else { let m = try await FotoDoVideo.miniatura(p, pasta: pasta); try FotoDoVideo.gravar(m.imagem, em: u); print(u.path, String(format: "em %.2f s", m.em)) }
            case "narra":
                // gera as vozes que faltam e grava o próprio projeto.json, sem abrir o app: narra projeto.json ["IA = iá, …"] [--refaz id,id] [--tomadas 3]
                func opcao(_ n: String) -> String? { args.firstIndex(of: n).flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil } }
                var q = p; let refaz = Set((opcao("--refaz") ?? "").components(separatedBy: ",")), tomadas = max(1, opcao("--tomadas").flatMap(Int.init) ?? 3)
                // as pronúncias da pessoa, guardadas pelo app, e as deste projeto
                var trocas = Narrador.trocas(UserDefaults(suiteName: "com.mjrovai.estudio")?.string(forKey: "pronuncia") ?? "IA = iá, MJRoBot = ême jota rôbóti")
                if args.count > 2, !args[2].hasPrefix("--") { trocas.merge(Narrador.trocas(args[2])) { $1 } }
                let fila = q.narracoes.filter { $0.falta || (refaz.contains($0.id) && !$0.vazia) }.sorted { q.comeco($0) < q.comeco($1) }
                let destino = pasta.appendingPathComponent("midias"), t0 = Date()
                try FileManager.default.createDirectory(at: destino, withIntermediateDirectories: true)
                for (k, n) in fila.enumerated() {
                    print("\(k + 1) de \(fila.count): \(n.id)"); fflush(stdout)
                    let r = try await Narrador.unico.gerar([n], pasta: destino, tomadas: tomadas, trocas: n.lingua == "pt" ? trocas : [:], semente: refaz.contains(n.id) ? .random(in: 1...900_000) : 0, cabe: q.cabe(n)) { _, _ in }
                    guard let f = r.first else { continue }
                    for a in q.por(f, assinatura: n.assinatura, arquivo: "midias/" + f.arquivo.lastPathComponent) { print("  aviso:", a) }
                    if let d = f.duvida { print("  ouvir:", d.replacingOccurrences(of: "\n", with: " / ")) }
                    try q.gravar(url)   // a cada fala: parar no meio não perde o que já foi feito
                }
                print(String(format: "%d vozes em %.0f s; %.1f s de vídeo", fila.count, Date().timeIntervalSince(t0), q.duracao))
            case "legendas-aula":   // teste: as legendas da primeira gravação analisada, em SRT
                guard args.count >= 3, let g = p.gravacoes.first else { uso() }
                let itens = p.legendasDaFala(g, g.arquivo)
                try ArquivoLegenda.srt(itens).write(to: URL(fileURLWithPath: args[2]), atomically: true, encoding: .utf8)
                print("\(itens.count) legendas; com aviso de leitura: \(itens.filter { Traducao.aviso($0) != nil }.count)")
            case "legendas":
                // grava SRT e VTT de cada língua do projeto: base.pt.srt, base.pt.vtt…
                guard args.count >= 3 else { uso() }
                let base = URL(fileURLWithPath: args[2]).standardizedFileURL
                if args.count >= 4 {
                    // teste do leitor: legendas projeto.json saida entrada.srt → saida.srt relido pelo app
                    let itens = ArquivoLegenda.lerSRT(try String(contentsOf: URL(fileURLWithPath: args[3]), encoding: .utf8))
                    try ArquivoLegenda.srt(itens).write(to: base.appendingPathExtension("srt"), atomically: true, encoding: .utf8)
                    print("lidas \(itens.count); língua pelo nome: \(ArquivoLegenda.lingua(do: URL(fileURLWithPath: args[3])) ?? "?")")
                    break
                }
                for ls in p.legendas {
                    try ArquivoLegenda.srt(ls.itens).write(to: base.appendingPathExtension(ls.lingua).appendingPathExtension("srt"), atomically: true, encoding: .utf8)
                    try ArquivoLegenda.vtt(ls.itens).write(to: base.appendingPathExtension(ls.lingua).appendingPathExtension("vtt"), atomically: true, encoding: .utf8)
                    print("\(ls.lingua): \(ls.itens.count) legendas")
                }
            case "grava-legendas":
                // regrava os .srt da pasta do projeto a partir do projeto.json dela
                guard PastaProjeto.eh(url) else { print("não é uma pasta de projeto"); exit(1) }
                try PastaProjeto.gravar(p, em: pasta); print(p.legendas.map { "\($0.lingua) (\($0.itens.count))" }.joined(separator: ", "))
            case "titulo-png":
                // desenha o título n como no preview: titulo-png projeto.json n saida.png
                guard args.count >= 4, let n = Int(args[2]), p.titulos.indices.contains(n),
                      let img = DesenhoTitulo.imagem(p.titulos[n], largura: p.formato.largura, altura: p.formato.altura),
                      let d = CGImageDestinationCreateWithURL(URL(fileURLWithPath: args[3]) as CFURL, "public.png" as CFString, 1, nil) else { uso() }
                CGImageDestinationAddImage(d, img, nil); CGImageDestinationFinalize(d)
            case "pasta-de":
                print(PastaProjeto.versaoEmPasta(de: url, dentro: URL(fileURLWithPath: args.count > 2 ? args[2] : "."))?.path ?? "nenhuma")
            case "junta":
                // cria a pasta do projeto, com mídias e legendas: junta projeto.json pasta-nova [legenda.pt.srt …]
                guard args.count >= 3 else { uso() }
                let nova = URL(fileURLWithPath: args[2]).standardizedFileURL
                guard !FileManager.default.fileExists(atPath: nova.path) else { print("já existe: \(nova.path)"); exit(1) }
                var q = p
                for f in args.dropFirst(3) {
                    let u = URL(fileURLWithPath: f)
                    guard let l = ArquivoLegenda.lingua(do: u) else { print("língua? \(f)"); exit(1) }
                    q.legendas.removeAll { $0.lingua == l }
                    q.legendas.append(Legendas(lingua: l, itens: ArquivoLegenda.lerSRT(try String(contentsOf: u, encoding: .utf8))))
                }
                if q.nome == "Sem título" { q.nome = nova.lastPathComponent }
                let j = try PastaProjeto.juntar(q, de: pasta, em: nova)
                try PastaProjeto.gravar(j.projeto, em: nova)
                print("\(nova.path): \(j.copiadas) mídias, legendas \(j.projeto.legendas.map { "\($0.lingua) (\($0.itens.count))" }.joined(separator: ", ")); faltam: \(j.faltam)")
            case "traduz":
                // traduz projeto.json entrada.srt saida.srt de para [modelo] ["nomes"]
                guard args.count >= 6 else { uso() }
                let ms = await Assistente.disponiveis()
                for m in ms { print("  ", m.nome) }
                let pedido = args.count > 6 ? args[6] : ""
                guard let m = pedido.isEmpty ? ms.first : ms.first(where: { $0.id.contains(pedido) }) else { print("modelo não achado"); exit(1) }
                let entrada = ArquivoLegenda.lerSRT(try String(contentsOf: URL(fileURLWithPath: args[2]), encoding: .utf8))
                let inicioT = Date()
                let m2 = ProcessInfo.processInfo.environment["MODELO_ERRADO"].map { Assistente(servico: m.servico, modelo: $0, detalhe: "") } ?? m   // teste do erro
                let tarefa = Task { try await Traducao.traduzir(entrada, de: args[4], para: args[5], nomes: args.count > 7 ? args[7] : "", com: m2, semTraducao: { print("sem tradução:", $0.map { "\($0 + 1) " + entrada[$0].texto }) }) }
                if let c = ProcessInfo.processInfo.environment["CANCELA"].flatMap(Double.init) { Task { try? await Task.sleep(for: .seconds(c)); tarefa.cancel() } }
                let saida = try await tarefa.value
                try ArquivoLegenda.srt(saida).write(to: URL(fileURLWithPath: args[3]), atomically: true, encoding: .utf8)
                print(String(format: "%@: %d de %d legendas em %.1f s; avisos: %d; tempos iguais: %@", m.nome, saida.count, entrada.count, Date().timeIntervalSince(inicioT),
                             saida.filter { Traducao.aviso($0) != nil }.count, zip(saida, entrada).allSatisfy { $0.inicio == $1.inicio && $0.fim == $1.fim } ? "sim" : "NÃO"))
            case "corta-limpo":
                // corta-limpo projeto.json saida.json de ate: só esse trecho da gravação, com todas as sugestões sem aviso cortadas
                guard args.count >= 5, let x = Double(args[3]), let y = Double(args[4]), let g = p.gravacoes.first else { uso() }
                var q = p; for i in q.trilhas.indices { q.trilhas[i].clipes = q.trilhas[i].clipes.prefix(1).map { c in var c = c; c.inicio = 0; c.de = x; c.duracao = y - x; return c } }
                let s = q.cortar(g.arquivo, g.cortes.filter { !$0.atencao }.map { $0.inicio...$0.fim }, pasta: pasta)
                q.legendas = [Legendas(lingua: g.lingua, itens: q.legendasDaFala(g, g.arquivo))]
                try q.gravar(URL(fileURLWithPath: args[2])); print(String(format: "saíram %.2f s; ficam %.2f s em %d clipes", s, q.duracao, q.trilhas[0].clipes.count))
            case "limpa":
                // limpa projeto.json saida.json pt: analisa a primeira mídia da linha do tempo e mostra as sugestões
                guard args.count >= 4, let c0 = p.trilhas.flatMap(\.clipes).first else { uso() }
                let as_ = await Assistente.disponiveis(), t0 = Date()
                let g = try await Limpeza.analisar(p.url(de: c0, pasta: pasta), arquivo: c0.arquivo, lingua: args[3], nomes: args.count > 4 ? args[4] : "", com: as_.first) { _, _ in }
                var q = p; q.gravacoes = [g]; try q.gravar(URL(fileURLWithPath: args[2]))
                print(String(format: "%.0f s; %d palavras; %d cortes", Date().timeIntervalSince(t0), g.palavras.count, g.cortes.count))
                for m in Corte.Motivo.allCases { let v = g.cortes.filter { $0.motivo == m }; if !v.isEmpty { print("  \(m.rawValue): \(v.count), \(String(format: "%.1f", v.reduce(0) { $0 + $1.duracao } / 60)) min, atenção \(v.filter(\.atencao).count)") } }
                for c in g.cortes where args.count > 5 || c.motivo != .pausa { print(String(format: "%5d:%02d %5.1f s ", Int(c.inicio) / 60, Int(c.inicio) % 60, c.duracao), c.motivo.rawValue, "|", c.nota, "|", g.palavras.filter { $0.inicio >= c.inicio - 0.05 && $0.inicio < c.fim }.prefix(12).map(\.texto).joined(separator: " ")) }
            case "transcreve":
                // legendas da fala: transcreve projeto.json saida.srt pt "Narração,MJRoBot" ["nomes"]
                guard args.count >= 5 else { uso() }
                let nomesT = Set(args[4].components(separatedBy: ","))
                let ids = Set(p.trilhas.filter { nomesT.contains($0.nome) }.map(\.id))
                let tarefa = Task { try await Transcricao.legendas(p, pasta: pasta, trilhas: ids, lingua: args[3], nomes: args.count > 5 ? args[5] : "") }
                if let c = ProcessInfo.processInfo.environment["CANCELA"].flatMap(Double.init) { Task { try? await Task.sleep(for: .seconds(c)); tarefa.cancel() } }   // teste do Cancelar
                let ls = try await tarefa.value
                try ArquivoLegenda.srt(ls).write(to: URL(fileURLWithPath: args[2]), atomically: true, encoding: .utf8)
                print("\(ls.count) legendas")
            case "ouve-player":
                // Mede o som como o player o toca (com o reforço do player), sem tocar nada: nível em janelas de 5 s.
                let m = try await Montador.montar(p, pasta: pasta)
                let r = try AVAssetReader(asset: m.composicao)
                let faixas = try await m.composicao.loadTracks(withMediaType: .audio)
                let o = AVAssetReaderAudioMixOutput(audioTracks: faixas, audioSettings: [AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true, AVLinearPCMIsNonInterleaved: false, AVSampleRateKey: 48000, AVNumberOfChannelsKey: 2])
                o.audioMix = VolumeNoPlayer.mistura(m); r.add(o); r.startReading()
                var soma = [Double](repeating: 0, count: 1000), n = [Int](repeating: 0, count: 1000)
                var i = 0
                while let sb = o.copyNextSampleBuffer(), let bb = CMSampleBufferGetDataBuffer(sb) {
                    var len = 0; var ptr: UnsafeMutablePointer<CChar>?
                    CMBlockBufferGetDataPointer(bb, atOffset: 0, lengthAtOffsetOut: nil, totalLengthOut: &len, dataPointerOut: &ptr)
                    let f = UnsafeRawPointer(ptr!).assumingMemoryBound(to: Float.self)
                    for k in 0..<(len / 8) { let j = min(999, i / 240000); soma[j] += Double(f[2*k] * f[2*k]); n[j] += 1; i += 1 }
                }
                print(String(format: "reforço %.1f dB", m.reforcoDB))
                for j in 0..<1000 where n[j] > 0 { print(String(format: "%3d-%3d s  %6.1f dB", j*5, j*5+5, 10*log10(soma[j]/Double(n[j]) + 1e-12))) }
            case "ve-player":
                // toca de verdade (mudo) a partir de T e mostra a cor do centro da imagem a cada 0,25 s, para conferir fusões no player
                guard args.count >= 3, let t0 = Double(args[2]) else { uso() }
                let m = try await Montador.montar(p, pasta: pasta)
                let item = AVPlayerItem(asset: m.composicao); item.videoComposition = m.video
                let vo = AVPlayerItemVideoOutput(pixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
                item.add(vo)
                let pl = AVPlayer(playerItem: item); pl.isMuted = true
                await pl.seek(to: CMTime(seconds: t0, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
                pl.play()
                for _ in 0..<16 {
                    try await Task.sleep(for: .milliseconds(250))
                    let t = item.currentTime(); var real = CMTime.zero
                    guard let pb = vo.copyPixelBuffer(forItemTime: t, itemTimeForDisplay: &real) else { print(String(format: "%.2f  sem quadro novo", t.seconds)); continue }
                    CVPixelBufferLockBaseAddress(pb, .readOnly)
                    let b = CVPixelBufferGetBaseAddress(pb)!.assumingMemoryBound(to: UInt8.self)
                    let k = CVPixelBufferGetHeight(pb) / 2 * CVPixelBufferGetBytesPerRow(pb) + CVPixelBufferGetWidth(pb) / 2 * 4
                    print(String(format: "%.2f  quadro %.2f  r%d g%d b%d", t.seconds, real.seconds, b[k + 2], b[k + 1], b[k]))
                    CVPixelBufferUnlockBaseAddress(pb, .readOnly)
                }
                pl.pause()
            case "toca-mudo":
                // Toca no AVPlayer com o som desligado e diz se o tap do reforço rodou.
                let m = try await Montador.montar(p, pasta: pasta)
                let item = AVPlayerItem(asset: m.composicao); item.audioMix = VolumeNoPlayer.mistura(m)
                let pl = AVPlayer(playerItem: item); pl.isMuted = true
                let t = Double(args.count > 2 ? args[2] : "0") ?? 0
                await pl.seek(to: CMTime(seconds: t, preferredTimescale: 600))
                pl.play()
                for _ in 0..<6 { try await Task.sleep(for: .seconds(1)); print(String(format: "t=%.1f  quadros no tap %d  pico %.3f", pl.currentTime().seconds, VolumeNoPlayer.quadros, VolumeNoPlayer.pico)) }
                pl.pause()
                let t0 = Int(t)
                for k in t0..<(t0 + 6) { print(String(format: "%3d s  %6.1f dB", k, 10 * log10(VolumeNoPlayer.porSegundo[k] / 96000 + 1e-12))) }
            default: uso()
            }
        } catch {
            FileHandle.standardError.write("erro: \(error.localizedDescription)\n".data(using: .utf8)!)
            exit(1)
        }
    }
}
