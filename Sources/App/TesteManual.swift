import AppKit
import AVKit
import EstudioCore
import SwiftUI

/// ESTUDIO_PRODUZ=saida.mp4 (modo de captura): gera as vozes que faltam no projeto, salva e exporta em 1080p.
/// Foi assim que o vídeo do manual saiu: um projeto do Estúdio, narrado e exportado pelo próprio app.
@MainActor func produzir(_ e: Estado, _ saida: String) async {
    func diz(_ s: String) { print(s); fflush(stdout) }
    let faltam = e.projeto.narracoes.filter(\.falta).map(\.id)
    if !faltam.isEmpty {
        let t = Date(); e.narrar(faltam); await e.tarefaNarracao?.value
        diz(String(format: "%d vozes em %.0f s; %@", faltam.count, Date().timeIntervalSince(t), e.mensagem ?? "-"))
        for n in e.projeto.narracoes { if let d = n.duvida { diz("ouvir: \(n.texto.prefix(40))… → \(d)") } }
        e.salvar()
    }
    if saida.hasSuffix(".mp4") {
        await e.remontagem?.value
        e.exportar(.original, para: URL(fileURLWithPath: saida), legenda: nil, mostrar: false)
        while e.exportando != nil { try? await Task.sleep(for: .milliseconds(200)) }
        diz(e.mensagem ?? "-")
    }
    exit(e.projeto.narracoes.contains(where: \.falta) ? 1 : 0)
}

/// ESTUDIO_TELAS=pasta e ESTUDIO_FASE: as telas do manual, tiradas do app de verdade com projetos de exemplo.
@MainActor enum Telas {
    static let ligadas = ProcessInfo.processInfo.environment["ESTUDIO_TELAS"] != nil
    static var vistas: [(AVPlayerView, NSImageView)] = []
    /// O player não sai na captura de uma vista: nas telas do manual, uma imagem do mesmo quadro fica por cima dele.
    static func preparar(_ v: AVPlayerView) {
        guard ligadas, let o = v.contentOverlayView else { return }
        let i = NSImageView(frame: o.bounds); i.autoresizingMask = [.width, .height]; i.imageScaling = .scaleProportionallyUpOrDown
        o.addSubview(i); vistas.append((v, i))
    }
    static func quadro(_ e: Estado) async {
        guard let item = e.player.currentItem else { return }
        let g = AVAssetImageGenerator(asset: item.asset); g.videoComposition = item.videoComposition
        g.requestedTimeToleranceBefore = .zero; g.requestedTimeToleranceAfter = .zero; g.maximumSize = CGSize(width: 1600, height: 900)
        let t = min(e.cabeca, max(0, e.projeto.duracao - 0.05))
        guard let r = try? await g.image(at: CMTime(seconds: t, preferredTimescale: 600)) else { return }
        for (_, i) in vistas { i.image = NSImage(cgImage: r.image, size: .zero) }
    }
    static func gravar(_ v: NSView, _ u: URL) {
        v.layoutSubtreeIfNeeded()
        guard let r = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
        v.cacheDisplay(in: v.bounds, to: r); try? r.representation(using: .png, properties: [:])?.write(to: u)
    }
    static func espera(_ s: Double) async { try? await Task.sleep(for: .seconds(s)) }

    static func tirar(_ e: Estado, _ w: NSWindow, _ pasta: String, _ fase: String) async {
        let d = URL(fileURLWithPath: pasta); func diz(_ s: String) { print(s); fflush(stdout) }
        w.setContentSize(NSSize(width: 1280, height: 720)); e.zoom = 18; await espera(1)
        func foto(_ n: String, _ v: NSView? = nil) async {
            await e.remontagem?.value; await quadro(e); if e.mensagem?.hasPrefix("Salvo") == true { e.mensagem = nil }; await espera(0.6); gravar(v ?? w.contentView!, d.appendingPathComponent(n + ".png")); diz("tela \(n): \(e.mensagem ?? "-")")
        }
        func folha(_ n: String, _ v: some View, esperar s: Double = 1.5) async {
            let h = NSHostingView(rootView: v.environmentObject(e).background(Color(nsColor: .windowBackgroundColor)))
            h.frame = NSRect(origin: .zero, size: h.fittingSize)
            let wf = NSWindow(contentRect: h.frame, styleMask: [.titled], backing: .buffered, defer: false)
            wf.isReleasedWhenClosed = false; wf.contentView = h; wf.makeKeyAndOrderFront(nil); await espera(s)
            let t = h.fittingSize; if t.height > h.frame.height { wf.setContentSize(t); await espera(0.4) }
            gravar(h, d.appendingPathComponent(n + ".png")); diz("folha \(n)"); wf.close()
        }
        switch fase {
        case "geral":
            if let z = ProcessInfo.processInfo.environment["ESTUDIO_ZOOM"].flatMap(Double.init) { e.zoom = z }
            if let c = ProcessInfo.processInfo.environment["ESTUDIO_CURSOR"].flatMap(Double.init) { e.irPara(c) }
            await espera(2); await foto("geral"); await folha("inicio", TelaInicio())
        case "aula":
            e.selecao = nil; e.irPara(20); await espera(1); await foto("aula-bruta")
            await folha("inicio", TelaInicio())
            e.abrirLimpeza(); let l = e.janelaLimpeza!; l.setContentSize(NSSize(width: 1280, height: 720)); await espera(1); await foto("limpar-comeco", l.contentView)
            e.analisar(lingua: "pt", nomes: "XIAOML Kit"); await e.tarefaNarracao?.value; await espera(1)
            for c in e.gravacao?.cortes ?? [] { diz(String(format: "  %.1f–%.1f ", c.inicio, c.fim) + "\(c.motivo) \(c.atencao) \(c.nota)") }
            diz("  " + (e.gravacao?.palavras.map(\.texto).joined(separator: " ") ?? ""))
            e.salvar(); await foto("limpar-lista", l.contentView)
            // os avisos sugeridos pegam aula demais: ficam, e só a frase do trabalho sai, escolhida no texto
            let cs = e.gravacao?.cortes ?? []
            e.decidir(Set(cs.filter { $0.motivo != .avisos }.map(\.id)), true); e.decidir(Set(cs.filter { $0.motivo == .avisos }.map(\.id)), false)
            await espera(0.3); await foto("limpar-decididos", l.contentView)
            if let ps = e.gravacao?.palavras, let a = ps.firstIndex(where: { $0.texto.contains("Lembrando") }), let b = ps.firstIndex(where: { $0.texto.contains("Moodle") }) { e.cortarTexto(a...b) }
            await espera(0.5); await foto("limpar-marcados", l.contentView)
            e.aplicarCortes(); await espera(1.5); await foto("limpar-aplicado", l.contentView); l.close()
            e.irPara(8); await foto("aula-limpa")
            let m = CartoesEmEdicao(); await m.ler(URL(fileURLWithPath: ProcessInfo.processInfo.environment["ESTUDIO_DECK"]!)).value
            var fe = m.fe; fe.passagem = .seco; let ab = m.ab, slides = m.slides, origem = m.origem
            let v = FolhaCartoes(m: m); await folha("cartoes", v.onAppear { DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { m.ab.imagem = ab.imagem; m.fe.imagem = fe.imagem; m.ab.usar = true; m.fe.usar = true; m.slides = slides; m.origem = origem } })
            e.porCartoes(ab, fe, slides: origem); await espera(1); e.selecao = nil; e.irPara(2); await espera(1); await foto("aula-cartoes")
            await folha("fala", FolhaFala())
            e.legendasDaGravacao(); await espera(0.5); e.salvar(); e.irPara(12); await foto("aula-legendas")
            e.abrirNomes(procurar: true); let j = e.janelaNomes!; j.setContentSize(NSSize(width: 1100, height: 560)); await espera(1)
            await e.nomesAbertos?.tarefa?.value; await espera(1); await foto("nomes", j.contentView)
            e.trocarNomes((e.nomesAbertos?.trocas ?? []).filter(\.usar), lingua: "pt"); await espera(0.5); e.salvar(); j.close()
            await folha("traduzir", FolhaTraducao(), esperar: 3)
            if let a = await Assistente.disponiveis().first { e.traduzirLegendas(de: "pt", para: ["en", "es"], nomes: "XIAOML Kit, SenseCraft AI", com: a); await e.tarefaTraducao?.value; await espera(1); e.janelaRevisao?.setContentSize(NSSize(width: 1100, height: 620)); await espera(0.6); await foto("revisar", e.janelaRevisao?.contentView); e.janelaRevisao?.close() }
            e.linguaVista = "pt"; e.salvar(); e.irPara(12); await foto("aula-pronta")
        case "edicao":
            e.zoom = 40; e.selecao = nil; e.irPara(3); await foto("edicao")
            if let c = e.projeto.trilhas.first?.clipes.dropFirst().first { e.selecao = c.id; e.irPara(c.inicio + 1); await foto("edicao-clipe"); await folha("painel", Inspetor().frame(width: 330, height: 900)) }
        case "trocar": e.selecao = nil; e.irPara(12); await foto("trocar-fundo"); await folha("trocar", FolhaTrocarVoz()); await folha("vozes", FolhaVozes(), esperar: 3)
        case "filme": await filmar(e, w, d)
        case "roteiro":
            if e.imagensDoRoteiro.isEmpty { e.lerApresentacao(URL(fileURLWithPath: ProcessInfo.processInfo.environment["ESTUDIO_DECK"]!)); await e.tarefaNarracao?.value }
            e.abrirRoteiro(); let r0 = e.janelaRoteiro!; r0.setContentSize(NSSize(width: 1420, height: 799)); await espera(2.5); await foto("roteiro-texto", r0.contentView); r0.close(); e.janelaRoteiro = nil
            let ns = Array(e.projeto.narracoes.filter(\.falta).prefix(4)); if ns.count == 4 { e.narrar(ns.map(\.id)); await e.tarefaNarracao?.value; diz(e.mensagem ?? "-") }
            e.animar(e.imagensDoRoteiro.prefix(4).map(\.id)); await e.tarefaNarracao?.value; diz(e.mensagem ?? "-"); e.salvar()
            e.selecao = nil; e.irPara(12); await foto("ppt")
            e.abrirRoteiro(); let r = e.janelaRoteiro!; r.setContentSize(NSSize(width: 1420, height: 799)); await espera(2.5); await foto("roteiro", r.contentView); r.setContentSize(NSSize(width: 1280, height: 720)); await foto("roteiro-1280", r.contentView); r.close()
            if e.imagensDoRoteiro.count > 1 { let c = e.imagensDoRoteiro[1]; e.abrirAnimacao(c.id); await espera(2.5); await foto("animacao", e.janelaAnimacao?.contentView) }
        default: break
        }
        exit(0)
    }

    /// filme.json: ações com hora marcada, uma imagem por quadro (só quando algo muda). O mouse é desenhado depois.
    struct Filme: Decodable { struct Acao: Decodable { var t: Double, ate: Double?, op: String, a: Double?, b: Double?, k: Int? }; var dur: Double, zoom: Double, acoes: [Acao] }
    static func filmar(_ e: Estado, _ w: NSWindow, _ d: URL) async {
        guard let f = try? JSONDecoder().decode(Filme.self, from: Data(contentsOf: d.appendingPathComponent("filme.json"))) else { print("filme.json?"); return }
        e.zoom = f.zoom; e.selecao = nil; e.irPara(0); e.mensagem = nil; await espera(1)
        func clipes() -> [Clipe] { e.projeto.trilhas.first { $0.tipo == .video }!.clipes.sorted { $0.inicio < $1.inicio } }
        var feitas = Set<Int>(), arrastando: String?, ultimo = -1
        for q in 0..<Int((f.dur * 30).rounded()) {
            let t = Double(q) / 30; var mudou = q == 0
            for (i, a) in f.acoes.enumerated() where t >= a.t && !feitas.contains(i) {
                let x = a.ate.map { min(1, (t - a.t) / max(0.01, $0 - a.t)) } ?? 1; mudou = true
                let v = (a.a ?? 0) + ((a.b ?? 0) - (a.a ?? 0)) * (a.op == "arrasta" ? x * x * (3 - 2 * x) : x)
                switch a.op {
                case "cursor": e.irPara(v)
                case "seleciona": e.selecao = clipes()[a.k ?? 0].id
                case "solta": e.selecao = nil
                case "poe": if let m = e.projeto.midias.dropFirst(a.k ?? 0).first ?? e.projeto.todasAsMidias.dropFirst(a.k ?? 0).first { await e.colocar(m, trilha: e.projeto.trilhas.first { $0.tipo == .video }?.id, em: a.a ?? 0); e.selecao = nil; e.irPara(0) }
                case "divide": e.cortarNoCursor()
                case "apaga": e.apagarSelecao()
                case "fusao": e.fusaoComAnterior(1)
                case "insere": if let m = e.projeto.todasAsMidias.dropFirst(a.k ?? 0).first { await e.inserir([m], trilha: nil, em: a.a ?? 0) }
                case "desfaz": e.desfazerUltima()
                case "arrasta":
                    if arrastando == nil { arrastando = clipes()[a.k ?? 0].id; e.comecarArraste() }
                    let id = arrastando!; e.arrastar { $0.noClipe(id) { $0.inicio = v } }
                    if x >= 1 { e.terminarArraste(); arrastando = nil }
                default: break
                }
                if x >= 1 { feitas.insert(i) }
            }
            if mudou {
                if arrastando == nil { await e.remontagem?.value; await quadro(e) }
                e.mensagem = nil; try? await Task.sleep(for: .milliseconds(25)); gravar(w.contentView!, d.appendingPathComponent(String(format: "q%05d.png", q))); ultimo = q
            }
        }
        print("filme: último quadro novo \(ultimo)")
    }
}
