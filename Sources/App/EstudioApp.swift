import AppKit
import EstudioCore
import SwiftUI

final class Delegado: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ n: Notification) {
        // rodando fora de um .app (swift run), o processo precisa virar app comum para ter janela e menu
        if Bundle.main.bundleIdentifier == nil { NSApp.setActivationPolicy(.regular) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { Delegado.trazerParaFrente() }
        // teste: ESTUDIO_CAPTURA=arquivo.png abre a interface numa janela AppKit (funciona com a tela bloqueada),
        // grava a imagem dela e fecha o app. ESTUDIO_ZOOM e ESTUDIO_CURSOR ajustam a vista.
        if let destino = ProcessInfo.processInfo.environment["ESTUDIO_CAPTURA"] { capturar(destino) }
    }

    var janelaTeste: NSWindow?
    @MainActor func capturar(_ destino: String) {
        let estado = Estado()
        let amb = ProcessInfo.processInfo.environment
        if let a = CommandLine.arguments.dropFirst().first(where: { $0.hasSuffix(".json") }) { estado.abrir(URL(fileURLWithPath: a)) }
        if let z = amb["ESTUDIO_ZOOM"].flatMap(Double.init) { estado.zoom = z }
        if let c = amb["ESTUDIO_CURSOR"].flatMap(Double.init) { estado.irPara(c) }
        if let s = amb["ESTUDIO_SELECIONA"].flatMap(Int.init), estado.projeto.trilhas.indices.contains(0) {
            let todos = estado.projeto.trilhas.flatMap(\.clipes); if todos.indices.contains(s) { DispatchQueue.main.asyncAfter(deadline: .now() + 2) { estado.selecao = todos[s].id } }
        }
        if let k = amb["ESTUDIO_LEGENDA"].flatMap(Int.init), let ls = estado.legendasVistas, ls.itens.indices.contains(k) { estado.legendaSel = ls.itens[k].id }
        let w = JanelaDeTeste(contentRect: NSRect(x: 0, y: 0, width: 1500, height: 900), styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        w.contentView = VistaDeTeste(rootView: JanelaPrincipal().environmentObject(estado))
        w.makeKeyAndOrderFront(nil); janelaTeste = w
        let espera = amb["ESTUDIO_ESPERA"].flatMap(Double.init) ?? 5
        // ESTUDIO_FALA=arquivo.png: grava a janela "Gerar legendas da fala" e gera com as trilhas sugeridas
        if let f = amb["ESTUDIO_FALA"] {
            let h = NSHostingView(rootView: FolhaFala().environmentObject(estado).background(Color(nsColor: .windowBackgroundColor)))
            h.frame = NSRect(origin: .zero, size: h.fittingSize)
            let wf = NSWindow(contentRect: h.frame, styleMask: [.titled], backing: .buffered, defer: false)
            wf.isReleasedWhenClosed = false; wf.contentView = h; wf.orderFront(nil)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                if let rep = h.bitmapImageRepForCachingDisplay(in: h.bounds) { h.cacheDisplay(in: h.bounds, to: rep); try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: f)) }
                wf.close()
                estado.gerarLegendas(trilhas: estado.trilhasDeFala, lingua: "pt", nomes: "MJRoBot, Saturno V, Eagle, Columbia")
            }
        }
        if let d = amb["ESTUDIO_MINIATURA"] { Task { try? await Task.sleep(for: .seconds(2)); await testarMiniatura(estado, d) } }
        if amb["ESTUDIO_INSERE"] != nil { Task { try? await Task.sleep(for: .seconds(2)); await testarInserir(estado) } }
        if amb["ESTUDIO_DIGITA"] != nil { Task { try? await Task.sleep(for: .seconds(2)); await testarDigitacao(estado, w) } }
        // ESTUDIO_INICIO=arquivo.png: grava a tela de início
        if let d = amb["ESTUDIO_INICIO"] {
            let h = NSHostingView(rootView: TelaInicio().environmentObject(estado).background(Color(nsColor: .windowBackgroundColor)))
            h.frame = NSRect(origin: .zero, size: h.fittingSize)
            let wf = NSWindow(contentRect: h.frame, styleMask: [.titled], backing: .buffered, defer: false)
            wf.isReleasedWhenClosed = false; wf.contentView = h; wf.orderFront(nil)
            Task { @MainActor in try? await Task.sleep(for: .seconds(2)); 
                if let rep = h.bitmapImageRepForCachingDisplay(in: h.bounds) { h.cacheDisplay(in: h.bounds, to: rep); try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: d)) }
                wf.close()
            }
        }
        if let r = amb["ESTUDIO_RASCUNHO"] { Task { try? await Task.sleep(for: .seconds(2)); await testarRascunho(estado, URL(fileURLWithPath: r), lingua: amb["ESTUDIO_LINGUA"] ?? "es") } }
        if let r = amb["ESTUDIO_TRADUZTEXTOS"] { Task { try? await Task.sleep(for: .seconds(2)); await testarTraducaoDosTextos(estado, URL(fileURLWithPath: r)) } }
        if let v = amb["ESTUDIO_ATUALIZA"] { Task { try? await Task.sleep(for: .seconds(2)); await testarAtualizar(estado, v) } }
        if let v = amb["ESTUDIO_COMPARA"] { Task { try? await Task.sleep(for: .seconds(2)); estado.atualizarSlides(URL(fileURLWithPath: v)); await estado.tarefaNarracao?.value
            let p = estado.esperaSlides?.plano; print("compara:", estado.mensagem ?? "-", p.map { "mudados \($0.mudados) novos \($0.novos) saem \($0.saem.count) dúvidas \($0.duvidas) notas \($0.itens.filter { $0.nota != nil }.count)" } ?? "sem plano", "redesenhada:", p?.redesenhada ?? false)
            if let f = amb["ESTUDIO_CAPTURA"], let w = estado.janelaSlides?.contentView { try? await Task.sleep(for: .seconds(1.5)); if let rep = w.bitmapImageRepForCachingDisplay(in: w.bounds) { w.cacheDisplay(in: w.bounds, to: rep); try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: f + ".slides.png")) } }
            estado.fecharSlides() } }
        if let q = amb["ESTUDIO_COPIA"] { Task { try? await Task.sleep(for: .seconds(2)); await testarCopia(estado, q) } }
        if let v = amb["ESTUDIO_CARTOES"] { Task { try? await Task.sleep(for: .seconds(2)); await testarCartoes(estado, URL(fileURLWithPath: v), destino) } }
        if let v = amb["ESTUDIO_NOMES"] { Task { try? await Task.sleep(for: .seconds(2)); await testarNomes(estado, URL(fileURLWithPath: v), destino) } }
        if amb["ESTUDIO_QUEDA"] != nil { Task { try? await Task.sleep(for: .seconds(2)); await testarQueda(estado) } }
        if amb["ESTUDIO_LIMPA"] != nil { Task { try? await Task.sleep(for: .seconds(2)); await testarLimpeza(estado, destino) } }
        if let v = amb["ESTUDIO_ANIMA"] { Task { try? await Task.sleep(for: .seconds(2)); await testarAnimacao(estado, v) } }
        if let l = amb["ESTUDIO_VERSAO"] { Task { try? await Task.sleep(for: .seconds(2)); await testarVersao(estado, l) } }
        if let r = amb["ESTUDIO_ROTEIRO"] { DispatchQueue.main.asyncAfter(deadline: .now() + 2) { let cs = estado.projeto.trilhas.filter { $0.tipo == .video }.flatMap(\.clipes); if let i = Int(r), i > 1, i <= cs.count { estado.selecao = cs[i - 1].id }; estado.abrirRoteiro() } }
        if let f = amb["ESTUDIO_SLIDES"] { Task { try? await Task.sleep(for: .seconds(2)); await testarSlides(estado, URL(fileURLWithPath: f)) } }
        if amb["ESTUDIO_NARRA"] != nil { Task { try? await Task.sleep(for: .seconds(2)); await testarNarracao(estado, w) } }
        if let v = amb["ESTUDIO_TROCA"] { Task { try? await Task.sleep(for: .seconds(2)); await testarTroca(estado, v, destino) } }
        if amb["ESTUDIO_VOZES"] != nil { Task { try? await Task.sleep(for: .seconds(2)); testarVozes(estado) } }
        // ESTUDIO_PIP=1: vídeo pequeno num canto
        if amb["ESTUDIO_PIP"] != nil { Task { try? await Task.sleep(for: .seconds(2)); await testarPip(estado, w) } }
        // ESTUDIO_MOVE=1: movimento das fotos, com o projeto de três imagens
        if amb["ESTUDIO_MOVE"] != nil { Task { try? await Task.sleep(for: .seconds(2)); await testarMovimento(estado, w) } }
        // ESTUDIO_TITULO=1: cria os três modelos, edita, arrasta na tela com o mouse, desfaz e confere
        if amb["ESTUDIO_TITULO"] != nil { Task { try? await Task.sleep(for: .seconds(2)); await testarTitulos(estado, w) } }
        // ESTUDIO_PASTA=pasta nova: salva o projeto numa pasta e confere
        if let d = amb["ESTUDIO_PASTA"] {
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(2))
                let nova = URL(fileURLWithPath: d), antes = estado.projeto.duracao
                estado.mudar { $0.nome += " " }; estado.copiar()
                func inteiro(_ p: Projeto) -> Bool { p.todasAsMidias.allSatisfy { $0.hasPrefix("midias/") && FileManager.default.fileExists(atPath: nova.appendingPathComponent($0).path) } }
                let ok = estado.salvar(naPasta: nova)
                print(ok && inteiro(estado.projeto) && !estado.modificado ? "ok salvar na pasta" : "FALHA salvar", estado.mensagem ?? "-")
                estado.desfazerUltima(); print(inteiro(estado.projeto) ? "ok desfazer depois de salvar" : "FALHA desfazer")
                let de2 = estado.salvar(); print(de2 && estado.mensagem?.contains("copiada") == false ? "ok salvar de novo sem copiar" : "FALHA 2", estado.mensagem ?? "-")
                estado.abrir(nova); print(inteiro(estado.projeto) && estado.projeto.duracao == antes && estado.nomeProjeto == nova.lastPathComponent ? "ok abrir pela pasta" : "FALHA abrir", estado.mensagem ?? "sem avisos")
            }
        }
        // ESTUDIO_TRADUZ=base: grava base-folha.png, traduz para o inglês e o espanhol, edita uma linha na revisão e grava base-revisao.png
        if let b = amb["ESTUDIO_TRADUZ"] {
            func foto(_ v: NSView, _ f: String) {
                if let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) { v.cacheDisplay(in: v.bounds, to: rep); try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: f)) }
            }
            let h = NSHostingView(rootView: FolhaTraducao().environmentObject(estado).background(Color(nsColor: .windowBackgroundColor)))
            h.frame = NSRect(x: 0, y: 0, width: 460, height: 380)
            let wf = NSWindow(contentRect: h.frame, styleMask: [.titled], backing: .buffered, defer: false)
            wf.isReleasedWhenClosed = false; wf.contentView = h; wf.orderFront(nil)
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(2)); foto(h, b + "-folha.png"); wf.close()
                guard let m = await Assistente.disponiveis().first, let de = estado.linguaAtual else { print("sem modelo"); return }
                estado.traduzirLegendas(de: de, para: ["en", "es"], nomes: "MJRoBot", com: m)
                await estado.tarefaTraducao?.value
                print("mensagem: \(estado.mensagem ?? "-") | línguas: \(estado.projeto.legendas.map { "\($0.lingua) \($0.itens.count)" }) | desfazer: \(estado.desfazer.count)")
                guard let x = estado.projeto.legendas.first(where: { $0.lingua == "en" })?.itens.first else { print("FALHA traduzir: \(estado.mensagem ?? "-")"); return }
                let n = estado.desfazer.count
                for t in ["H", "Hi", "Hi!"] { estado.mudarTexto(x.id, lingua: "en", t) }
                let mudou = estado.projeto.legendas.first { $0.lingua == "en" }?.itens.first?.texto == "Hi!" && estado.desfazer.count == n + 1
                estado.desfazerUltima()
                print(mudou && estado.projeto.legendas.first { $0.lingua == "en" }?.itens.first?.texto == x.texto ? "ok editar e desfazer" : "FALHA editar")
                try? await Task.sleep(for: .seconds(1))
                if let v = estado.janelaRevisao?.contentView { foto(v, b + "-revisao.png") }
            }
        }
        if let v = amb["ESTUDIO_TELAS"] { Task { try? await Task.sleep(for: .seconds(2)); await Telas.tirar(estado, w, v, amb["ESTUDIO_FASE"] ?? "") } }
        if let v = amb["ESTUDIO_OUTROMAC"] { Task { try? await Task.sleep(for: .seconds(2)); await testarOutroMac(estado, v) } }
        if let v = amb["ESTUDIO_PRODUZ"] { Task { try? await Task.sleep(for: .seconds(2)); await produzir(estado, v) } }
        if amb["ESTUDIO_CHEIA"] != nil { Task { try? await Task.sleep(for: .seconds(3)); await testarTelaCheia(estado, w, destino) } }
        if amb["ESTUDIO_DURAR"] != nil { Task { try? await Task.sleep(for: .seconds(2)); await testarDurar(estado, w) } }
        if amb["ESTUDIO_TESTE"] != nil { Task { try? await Task.sleep(for: .seconds(2)); await testarEdicao(estado, w) } }
        // ESTUDIO_EXPORTA=saida.mp4,en: escolhe a legenda no menu da janela de exportar e exporta em 720p
        if let x = amb["ESTUDIO_EXPORTA"]?.split(separator: ",").map(String.init), x.count == 2 {
            let (vista, menu) = estado.escolhaLegenda()
            menu.selectItem(withTitle: "Fixa em \(x[1])")
            if let rep = vista.bitmapImageRepForCachingDisplay(in: vista.bounds) {
                vista.cacheDisplay(in: vista.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: destino + ".menu.png"))
            }
            estado.exportar(x[0].contains("aula") ? .aula : .celular, para: URL(fileURLWithPath: x[0]), legenda: menu.selectedItem?.representedObject as? String, mostrar: false)
        }
        // ESTUDIO_PULA=300,0: depois de aberta a janela, leva o cursor a esses tempos, um por segundo (testa a rolagem)
        for (k, t) in (amb["ESTUDIO_PULA"] ?? "").split(separator: ",").compactMap({ Double($0) }).enumerated() {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2 + Double(k)) { estado.irPara(t) }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + espera) {
            if let v = w.contentView, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) {
                v.cacheDisplay(in: v.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: destino))
            }
            if let v = estado.janelaRoteiro?.contentView, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) {
                v.cacheDisplay(in: v.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: destino + ".roteiro.png"))
            }
            FileHandle.standardError.write("captura: \(destino); mensagem: \(estado.mensagem ?? "-"); duração \(estado.projeto.duracao)\n".data(using: .utf8)!)
            exit(0)
        }
    }
    /// Projeto pedido pelo sistema (open -a Estudio projeto.json), também com o app já aberto.
    weak var estado: Estado?
    var pendente: URL?
    func application(_ app: NSApplication, open urls: [URL]) {
        guard let u = urls.first(where: { $0.pathExtension.lowercased() == "json" }) else { return }
        MainActor.assumeIsolated {
            if let e = estado { e.telaInicio = false; if e.url?.standardizedFileURL != u.standardizedFileURL, e.confirmarDescarte() { e.abrir(u) } }
            else { pendente = u }
        }
        Delegado.trazerParaFrente()
    }
    static func trazerParaFrente() {
        NSApp.activate(ignoringOtherApps: true)
        NSApp.windows.first(where: { $0.canBecomeMain })?.makeKeyAndOrderFront(nil)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ app: NSApplication) -> Bool { true }

    /// ⌘Q com mudanças não salvas: pergunta antes de sair.
    func applicationShouldTerminate(_ app: NSApplication) -> NSApplication.TerminateReply {
        MainActor.assumeIsolated {
            guard estado?.confirmarDescarte() ?? true else { return .terminateCancel }
            estado?.apagarCopia()       // já respondeu: não oferecer de novo
            return .terminateNow
        }
    }

    /// Botão vermelho da janela: a mesma pergunta, antes de a janela sumir.
    let guarda = GuardaJanela()
    @MainActor func protegerJanela() {
        guard let w = NSApp.windows.first(where: { $0.canBecomeMain && !($0.delegate is GuardaJanela) }) else { return }
        guarda.original = w.delegate
        guarda.estado = estado
        w.delegate = guarda
    }
}

/// Fica no lugar do delegado da janela (o do SwiftUI): pergunta se salva ao fechar e repassa todo o resto ao original.
final class GuardaJanela: NSObject, NSWindowDelegate {
    weak var original: NSWindowDelegate?
    weak var estado: Estado?
    override func responds(to s: Selector!) -> Bool { super.responds(to: s) || (original?.responds(to: s) ?? false) }
    override func forwardingTarget(for s: Selector!) -> Any? { original }
    func windowShouldClose(_ w: NSWindow) -> Bool {
        let ok = MainActor.assumeIsolated { () -> Bool in
            guard let e = estado else { return true }
            if !e.confirmarDescarte() { return false }
            e.modificado = false        // já perguntou: não pergunta de novo ao sair
            return true
        }
        return ok && (original?.windowShouldClose?(w) ?? true)
    }
}

@main
struct EstudioApp: App {
    @NSApplicationDelegateAdaptor(Delegado.self) var delegado
    @StateObject private var estado = Estado()

    var body: some Scene {
        WindowGroup("Video Editor Studio") {
            JanelaPrincipal()
                .environmentObject(estado)
                .frame(minWidth: 1000, minHeight: 640)
                .onAppear {
                    estado.instalarTeclado()
                    delegado.estado = estado
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { delegado.protegerJanela() }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { estado.oferecerCopia() }
                    // Estudio caminho/projeto.json abre direto
                    if let u = delegado.pendente { delegado.pendente = nil; estado.abrir(u) }
                    else if let a = CommandLine.arguments.dropFirst().first(where: { $0.hasSuffix(".json") }) {
                        estado.abrir(URL(fileURLWithPath: a))
                    } else {
                        estado.remontar()
                        // um projeto pedido pelo Finder ou pelo comando open pode chegar logo depois
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { if estado.url == nil && !estado.modificado && !estado.telaInicio { estado.telaInicio = true } }
                    }
                }
        }
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Novo projeto…") { estado.novoComPasta() }.keyboardShortcut("n")
                Button("Novo a partir de um PowerPoint…") { estado.importarApresentacao() }.keyboardShortcut("n", modifiers: [.command, .shift])
                Button("Abrir…") { estado.abrir() }.keyboardShortcut("o")
                Menu("Abrir recente") {
                    ForEach(Estado.recentes, id: \.path) { u in
                        Button("\(Estado.nome(do: u))  (\(Estado.curto(u.deletingLastPathComponent())))") { if estado.confirmarDescarte() { estado.abrir(u) } }
                    }
                }
                Button("Mostrar a pasta do projeto") { estado.mostrarPasta() }.disabled(estado.url == nil)
                Divider()
                Button("Importar mídia…") { estado.importar() }.keyboardShortcut("i")
                Button("Importar apresentação (.pptx)…") { estado.importarApresentacao() }
                Button("Atualizar slides da apresentação…") { estado.atualizarSlides() }.disabled(!estado.temSlides || estado.narrando != nil)
                Button("Importar legendas (.srt)…") { estado.importarLegendas() }
                Button("Exportar legendas (SRT e VTT)…") { estado.exportarLegendas() }.disabled(estado.projeto.legendas.isEmpty)
            }
            CommandGroup(replacing: .saveItem) {
                Button("Salvar") { estado.salvar() }.keyboardShortcut("s")
                Button("Salvar como…") { estado.salvar(como: true) }.keyboardShortcut("s", modifiers: [.command, .shift])
                Button("Criar versão em outra língua…") { estado.folhaVersao = true }.disabled(estado.projeto.duracao == 0 || estado.narrando != nil)
                Divider()
                ForEach(Predefinicao.todas, id: \.nome) { pre in
                    Button("Exportar \(pre.nome)\(pre.nome.contains("Aula") ? " (YouTube, tela e slides)" : pre.nome.contains("Original") ? " (YouTube, filmes)" : "")…") { estado.exportar(pre) }.disabled(estado.exportando != nil)
                }
                Divider()
                Button("Usar o quadro do cursor como miniatura") { estado.escolherMiniatura(estado.cabeca) }.disabled(estado.projeto.duracao == 0)
                Button("Miniatura automática") { estado.escolherMiniatura(nil) }.disabled(estado.projeto.miniatura == nil)
                Button("Salvar o quadro do cursor como imagem…") { estado.salvarQuadro() }.disabled(estado.projeto.duracao == 0)
            }
            CommandGroup(replacing: .undoRedo) {
                Button("Desfazer") { estado.desfazerUltima() }.keyboardShortcut("z").disabled(!estado.podeDesfazer)
                Button("Refazer") { estado.refazerUltima() }.keyboardShortcut("z", modifiers: [.command, .shift]).disabled(!estado.podeRefazer)
            }
            CommandMenu("Linha do tempo") {
                Button(estado.tocando ? "Pausar  (espaço)" : "Tocar  (espaço)") { estado.tocarPausar() }
                Button("Assistir em tela cheia  (F)") { estado.alternarTelaCheia() }.disabled(estado.projeto.duracao == 0)
                Button("Voltar ao início  (Home)") { estado.irPara(0) }
                Button("Ir para o fim  (End)") { estado.irPara(estado.projeto.duracao) }
                Button("Recuar 1 quadro  (←, com ⇧ 1 s)") { estado.irPara(estado.cabeca - 1.0 / Double(estado.projeto.formato.fps)) }
                Button("Avançar 1 quadro  (→, com ⇧ 1 s)") { estado.irPara(estado.cabeca + 1.0 / Double(estado.projeto.formato.fps)) }
                Divider()
                Button("Dividir clipe em dois no cursor  (⌘B)") { estado.cortarNoCursor() }
                Button("Separar o som  (⌥⌘B)") { estado.separarSom() }
                Button("Aparar até o cursor  (⌥/)") { estado.aparar() }
                Button("Duplicar  (⌘D)") { estado.duplicar() }
                Button("Selecionar todos os clipes  (⌘A)") { estado.selecionarTudo() }
                Button("Apagar clipe  (Delete)") { estado.apagarSelecao() }.disabled(estado.selecao == nil)
                Button("Fusão com o clipe anterior, 0,5 s  (⌘T)") { estado.fusaoComAnterior(0.5) }.disabled(estado.selecao == nil)
                Divider()
                Button("Marcador no cursor  (M)") { estado.marcarNoCursor() }
                Button("Marcador anterior  (⌥←)") { estado.irMarcador(proximo: false) }
                Button("Próximo marcador  (⌥→)") { estado.irMarcador(proximo: true) }
                Button("Tirar todos os marcadores") { estado.tirarTodosMarcadores() }.disabled(estado.projeto.marcadores.isEmpty)
                Divider()
                Menu("Novo título") { MenuTitulos().environmentObject(estado) }
                Button("Escrever narração…") { estado.novaNarracao() }
                Button("Roteiro: todos os slides e textos…") { estado.abrirRoteiro() }.keyboardShortcut("r")
                MenuEspaco(e: estado)
                MenuMovimento(e: estado)
                Button("Pequeno num canto (PIP)") { estado.porPip(true) }
                Divider()
                Button("Trocar a voz do vídeo…") { estado.folhaTrocarVoz = true }.disabled(estado.trilhasGravadas.isEmpty || estado.transcrevendo != nil || estado.narrando != nil)
                Button("Limpar gravação…") { estado.abrirLimpeza() }.disabled(estado.gravaveis.isEmpty)
                Button("Abertura e fechamento…") { estado.folhaCartoes = true }.disabled(estado.projeto.trilhas.allSatisfy { $0.clipes.isEmpty })
                Button("Gerar legendas da fala…") { estado.folhaFala = true }.disabled(estado.transcrevendo != nil)
                Button("Corrigir nomes nas legendas…") { estado.abrirNomes() }.disabled(estado.projeto.legendas.isEmpty)
                Button("Traduzir legendas…") { estado.folhaTraducao = true }.disabled(estado.projeto.legendas.isEmpty || estado.traduzindo != nil)
                Button("Revisar tradução…") { estado.abrirRevisao() }.disabled(estado.projeto.legendas.count < 2)
                Button("Nova legenda no cursor") { estado.novaLegenda() }
                Divider()
                Button("Nova trilha de vídeo") { estado.adicionarTrilha(.video) }
                Button("Nova trilha de áudio") { estado.adicionarTrilha(.audio) }
                Divider()
                Button("Aproximar") { estado.zoom = min(estado.zoom * 1.5, 400) }.keyboardShortcut("=")
                Button("Afastar") { estado.zoom = max(estado.zoom / 1.5, 1) }.keyboardShortcut("-")
            }
            CommandGroup(replacing: .help) {
                Button("Manual do Video Editor Studio") { if let u = Ajuda.manual { NSWorkspace.shared.open(u) } }.disabled(Ajuda.manual == nil)
                Button("Manual em PDF") { if let u = Ajuda.pdf { NSWorkspace.shared.open(u) } }.disabled(Ajuda.pdf == nil)
                Button("Vídeo de apresentação") { if let u = Ajuda.video { NSWorkspace.shared.open(u) } }.disabled(Ajuda.video == nil)
                Divider()
                Button("Preparar este Mac…") { estado.folhaPreparar = true }
                Button("Vozes…") { estado.folhaVozes = true }
            }
        }
    }
}

/// O manual vai dentro do app. O vídeo fica no projeto que o montou; o pacote para outro Mac leva uma cópia pequena.
enum Ajuda {
    static var manual: URL? { Bundle.main.url(forResource: "Manual", withExtension: "html") }
    static var pdf: URL? { Bundle.main.url(forResource: "Manual do Video Editor Studio", withExtension: "pdf") }
    static var video: URL? {
        let u = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("video/projetos/Manual do Video Editor Studio/videos/Manual do Video Editor Studio.mp4")
        return FileManager.default.fileExists(atPath: u.path) ? u : Bundle.main.url(forResource: "Apresentacao", withExtension: "mp4")
    }
}
