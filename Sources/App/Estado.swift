import AppKit
import AVFoundation
import EstudioCore
import SwiftUI
import UniformTypeIdentifiers

/// Tudo o que a janela mostra e muda. Cada mudança no projeto guarda uma cópia para desfazer.
@MainActor
final class Estado: ObservableObject {
    @Published var projeto: Projeto
    @Published var url: URL?
    @Published var selecao: String?            // id do clipe selecionado
    @Published var trilhaAtiva: String?
    @Published var cabeca: Double = 0          // posição do cursor de reprodução, em segundos
    @Published var zoom: Double = 30           // pixels por segundo
    @Published var tocando = false
    @Published var exportando: Double?
    @Published var mensagem: String?
    @Published var modificado = false

    let player = AVPlayer()
    private var desfazer: [Projeto] = []
    private var refazer: [Projeto] = []
    private var remontagem: Task<Void, Never>?
    private var observador: Any?

    init() {
        projeto = Projeto(nome: "Sem título", trilhas: [
            Trilha(nome: "Vídeo", tipo: .video),
            Trilha(nome: "Narração", tipo: .audio),
            Trilha(nome: "Música e efeitos", tipo: .audio),
        ])
        trilhaAtiva = projeto.trilhas.first?.id
        observador = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 30), queue: .main) { [weak self] t in
            MainActor.assumeIsolated {
                guard let self else { return }
                if self.player.rate != 0 { self.cabeca = t.seconds }
                self.tocando = self.player.rate != 0
            }
        }
    }

    /// Tira o foco dos campos de texto, para as teclas voltarem à linha do tempo.
    func soltarFoco() { NSApp.keyWindow?.makeFirstResponder(nil) }

    /// Teclas da linha do tempo. Funcionam sempre, menos enquanto se digita num campo.
    private var monitorTeclas: Any?
    func instalarTeclado() {
        guard monitorTeclas == nil else { return }
        monitorTeclas = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] ev in
            guard let self else { return ev }
            if let r = NSApp.keyWindow?.firstResponder as? NSTextView, r.isEditable { return ev }
            let mods = ev.modifierFlags.intersection([.command, .option, .control])
            guard mods.isEmpty || mods == [.command] && ev.charactersIgnoringModifiers == "b" else { return ev }
            let quadro = 1.0 / Double(self.projeto.formato.fps)
            let passo = ev.modifierFlags.contains(.shift) ? 1.0 : quadro
            switch ev.keyCode {
            case 49: self.tocarPausar()                                   // espaço
            case 123: self.player.pause(); self.irPara(self.cabeca - passo) // ←  (⇧ = 1 s)
            case 124: self.player.pause(); self.irPara(self.cabeca + passo) // →
            case 115: self.irPara(0)                                      // Home
            case 119: self.irPara(self.projeto.duracao)                   // End
            case 51, 117: self.apagarSelecao()                            // Delete
            case 53: self.selecao = nil                                   // Esc
            default:
                switch ev.charactersIgnoringModifiers?.lowercased() {
                case "b": self.cortarNoCursor()
                case "d": self.fusaoComAnterior(0.5)
                case "=", "+": self.zoom = min(self.zoom * 1.5, 400)
                case "-": self.zoom = max(self.zoom / 1.5, 1)
                default: return ev
                }
            }
            return nil
        }
    }

    var pasta: URL { url?.deletingLastPathComponent() ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Movies") }

    var clipeSelecionado: (trilha: Int, clipe: Int)? {
        guard let s = selecao else { return nil }
        for (i, t) in projeto.trilhas.enumerated() { if let j = t.clipes.firstIndex(where: { $0.id == s }) { return (i, j) } }
        return nil
    }

    // MARK: mudanças com desfazer

    func mudar(_ f: (inout Projeto) -> Void) {
        desfazer.append(projeto); refazer.removeAll()
        if desfazer.count > 200 { desfazer.removeFirst() }
        f(&projeto); modificado = true; remontar()
    }

    /// Arrastes: uma cópia para desfazer no começo, remontagem só no fim.
    func comecarArraste() { desfazer.append(projeto); refazer.removeAll() }
    func arrastar(_ f: (inout Projeto) -> Void) { f(&projeto); modificado = true }
    func terminarArraste() { remontar() }

    func desfazerUltima() {
        guard let p = desfazer.popLast() else { return }
        refazer.append(projeto); projeto = p; modificado = true; remontar()
    }
    func refazerUltima() {
        guard let p = refazer.popLast() else { return }
        desfazer.append(projeto); projeto = p; modificado = true; remontar()
    }
    var podeDesfazer: Bool { !desfazer.isEmpty }
    var podeRefazer: Bool { !refazer.isEmpty }

    // MARK: player

    /// Remonta a composição e troca o item do player, mantendo a posição.
    func remontar() {
        remontagem?.cancel()
        let p = projeto, pasta = pasta
        remontagem = Task {
            try? await Task.sleep(for: .milliseconds(120))
            if Task.isCancelled { return }
            do {
                let m = try await Montador.montar(p, pasta: pasta)
                if Task.isCancelled { return }
                let item = AVPlayerItem(asset: m.composicao)
                item.videoComposition = m.video
                item.audioMix = m.audio
                let taxa = player.rate
                player.replaceCurrentItem(with: item)
                await player.seek(to: CMTime(seconds: cabeca, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
                if taxa != 0 { player.rate = taxa }
                mensagem = nil
            } catch {
                mensagem = error.localizedDescription
            }
        }
    }

    func irPara(_ t: Double) {
        cabeca = max(0, min(t, projeto.duracao))
        player.seek(to: CMTime(seconds: cabeca, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    func tocarPausar() {
        if player.rate != 0 { player.pause() }
        else {
            if cabeca >= projeto.duracao - 0.05 { irPara(0) }
            player.play()
        }
        tocando = player.rate != 0
    }

    // MARK: edição

    /// Corta o clipe selecionado (ou todos os clipes da trilha ativa sob o cursor) na posição do cursor.
    func cortarNoCursor() {
        let t = cabeca
        let algum = projeto.trilhas.contains { tr in tr.clipes.contains { c in
            c.inicio + 0.02 < t && t < c.fim - 0.02 && (selecao != nil ? c.id == selecao : tr.id == trilhaAtiva) } }
        guard algum else {
            mensagem = selecao != nil ? "O cursor vermelho não está sobre o clipe selecionado." : "Nada a cortar no cursor nesta trilha."
            return
        }
        mudar { p in
            for i in p.trilhas.indices {
                let alvo = p.trilhas[i].clipes.indices.filter { j in
                    let c = p.trilhas[i].clipes[j]
                    let sob = c.inicio + 0.02 < t && t < c.fim - 0.02
                    return sob && (selecao != nil ? c.id == selecao : p.trilhas[i].id == trilhaAtiva)
                }
                for j in alvo.reversed() {
                    var a = p.trilhas[i].clipes[j], b = a
                    let corte = t - a.inicio
                    a.duracao = corte; a.fadeSaida = 0
                    b.id = UUID().uuidString; b.inicio = t; b.de += corte; b.duracao -= corte; b.fadeEntrada = 0
                    p.trilhas[i].clipes[j] = a
                    p.trilhas[i].clipes.insert(b, at: j + 1)
                }
            }
        }
    }

    func apagarSelecao() {
        guard let (i, j) = clipeSelecionado else { mensagem = "Selecione um clipe para apagar."; return }
        mudar { $0.trilhas[i].clipes.remove(at: j) }
        selecao = nil
    }

    /// Fusão: estende o clipe anterior da mesma trilha por cima do começo deste.
    func fusaoComAnterior(_ d: Double) {
        guard let (i, j) = clipeSelecionado else { return }
        let c = projeto.trilhas[i].clipes[j]
        guard let k = projeto.trilhas[i].clipes.indices.filter({ projeto.trilhas[i].clipes[$0].fim <= c.inicio + 0.01 && $0 != j })
            .max(by: { projeto.trilhas[i].clipes[$0].fim < projeto.trilhas[i].clipes[$1].fim }) else {
            mensagem = "Não há clipe antes deste na trilha."; return
        }
        mudar { p in p.trilhas[i].clipes[k].duracao = c.inicio + d - p.trilhas[i].clipes[k].inicio }
    }

    func adicionarTrilha(_ tipo: TipoTrilha) {
        let n = projeto.trilhas.filter { $0.tipo == tipo }.count + 1
        let t = Trilha(nome: tipo == .video ? "Vídeo \(n)" : "Áudio \(n)", tipo: tipo)
        mudar { p in
            if tipo == .video { p.trilhas.insert(t, at: 0) } else { p.trilhas.append(t) }
        }
        trilhaAtiva = t.id
    }

    func apagarTrilha(_ id: String) {
        mudar { $0.trilhas.removeAll { $0.id == id } }
        if trilhaAtiva == id { trilhaAtiva = projeto.trilhas.first?.id }
    }

    // MARK: arquivos

    /// Caminho guardado no projeto: relativo se o arquivo está dentro da pasta do projeto.
    func caminho(_ u: URL) -> String {
        let base = pasta.standardizedFileURL.path + "/"
        let p = u.standardizedFileURL.path
        return url != nil && p.hasPrefix(base) ? String(p.dropFirst(base.count)) : p
    }

    func importar() {
        let painel = NSOpenPanel()
        painel.allowsMultipleSelection = true
        painel.allowedContentTypes = [.movie, .audio, .mpeg4Movie, .quickTimeMovie, .wav, .mp3]
        painel.message = "Mídia a colocar na trilha ativa, a partir do cursor"
        guard painel.runModal() == .OK else { return }
        let urls = painel.urls
        Task { await importar(urls) }
    }

    func importar(_ urls: [URL]) async {
        var novos: [(TipoTrilha, Clipe)] = []
        var t = cabeca
        for u in urls {
            let a = AVURLAsset(url: u)
            guard let d = try? await a.load(.duration).seconds, d > 0 else { mensagem = "Não consegui abrir \(u.lastPathComponent)."; continue }
            let temImagem = !((try? await a.loadTracks(withMediaType: .video)) ?? []).isEmpty
            novos.append((temImagem ? .video : .audio, Clipe(arquivo: caminho(u), inicio: t, duracao: d)))
            t += d
        }
        guard !novos.isEmpty else { return }
        mudar { p in
            for (tipo, c) in novos {
                let i = p.trilhas.firstIndex { $0.id == trilhaAtiva && $0.tipo == tipo } ?? p.trilhas.firstIndex { $0.tipo == tipo }
                if let i { p.trilhas[i].clipes.append(c) }
                else { p.trilhas.append(Trilha(nome: tipo == .video ? "Vídeo" : "Áudio", tipo: tipo, clipes: [c])) }
            }
        }
        selecao = novos.last?.1.id
    }

    func novo() {
        guard confirmarDescarte() else { return }
        self.projeto = Estado().projeto
        url = nil; selecao = nil; desfazer = []; refazer = []; modificado = false; irPara(0); remontar()
    }

    func abrir() {
        guard confirmarDescarte() else { return }
        let painel = NSOpenPanel()
        painel.allowedContentTypes = [.json]
        painel.message = "Abra o projeto.json de um projeto"
        guard painel.runModal() == .OK, let u = painel.url else { return }
        abrir(u)
    }

    func abrir(_ u: URL) {
        do {
            projeto = try Projeto.abrir(u)
            url = u; selecao = nil; desfazer = []; refazer = []; modificado = false
            trilhaAtiva = projeto.trilhas.first?.id
            cabeca = 0; remontar()
            NSDocumentController.shared.noteNewRecentDocumentURL(u)
        } catch {
            mensagem = "Não consegui abrir: \(error.localizedDescription)"
        }
    }

    @discardableResult
    func salvar(como: Bool = false) -> Bool {
        var destino = url
        if destino == nil || como {
            let painel = NSSavePanel()
            painel.nameFieldStringValue = "projeto.json"
            painel.allowedContentTypes = [.json]
            painel.message = "Guarde o projeto.json na pasta do projeto (as mídias de dentro dela ficam com caminho relativo)"
            guard painel.runModal() == .OK, let u = painel.url else { return false }
            destino = u
        }
        guard let destino else { return false }
        do {
            // caminhos relativos à pasta antiga viram absolutos se a pasta mudou
            var p = projeto
            let antiga = pasta, nova = destino.deletingLastPathComponent()
            if antiga.standardizedFileURL != nova.standardizedFileURL {
                for i in p.trilhas.indices { for j in p.trilhas[i].clipes.indices where !p.trilhas[i].clipes[j].arquivo.hasPrefix("/") {
                    p.trilhas[i].clipes[j].arquivo = antiga.appendingPathComponent(p.trilhas[i].clipes[j].arquivo).standardizedFileURL.path
                } }
            }
            try p.gravar(destino)
            projeto = p; url = destino; modificado = false
            return true
        } catch {
            mensagem = "Não consegui salvar: \(error.localizedDescription)"; return false
        }
    }

    func confirmarDescarte() -> Bool {
        guard modificado else { return true }
        let a = NSAlert()
        a.messageText = "Salvar as mudanças em \(projeto.nome)?"
        a.addButton(withTitle: "Salvar"); a.addButton(withTitle: "Cancelar"); a.addButton(withTitle: "Descartar")
        switch a.runModal() {
        case .alertFirstButtonReturn: return salvar()
        case .alertThirdButtonReturn: return true
        default: return false
        }
    }

    func exportar(_ pre: Predefinicao) {
        let painel = NSSavePanel()
        let base = url == nil ? projeto.nome : (url!.deletingLastPathComponent().lastPathComponent)
        painel.nameFieldStringValue = base + (pre.nome.contains("Celular") ? "-leve" : "") + ".mp4"
        painel.allowedContentTypes = [.mpeg4Movie]
        guard painel.runModal() == .OK, let saida = painel.url else { return }
        if FileManager.default.fileExists(atPath: saida.path) {
            // nunca sobrescrever uma versão anterior sem querer
            let a = NSAlert(); a.messageText = "Já existe \(saida.lastPathComponent). Substituir?"
            a.addButton(withTitle: "Cancelar"); a.addButton(withTitle: "Substituir")
            if a.runModal() != .alertSecondButtonReturn { return }
        }
        let p = projeto, pasta = pasta
        exportando = 0
        Task {
            do {
                let inicio = Date()
                try await Exportador.exportar(p, pasta: pasta, para: saida, predefinicao: pre) { f in
                    Task { @MainActor in self.exportando = f }
                }
                exportando = nil
                mensagem = String(format: "Exportado em %.0f s: %@", Date().timeIntervalSince(inicio), saida.lastPathComponent)
                NSWorkspace.shared.activateFileViewerSelecting([saida])
            } catch {
                exportando = nil
                mensagem = "A exportação falhou: \(error.localizedDescription)"
            }
        }
    }
}

/// Substitui o @State: sem o Xcode falta o plugin das macros do SwiftUI, e o @State virou macro.
final class Guarda<T>: ObservableObject {
    @Published var v: T
    init(_ v: T) { self.v = v }
}
