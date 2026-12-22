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
    @Published var selecao: String? {          // id do clipe selecionado
        didSet { if selecao != nil { legendaSel = nil } }
    }
    @Published var legendaSel: String? {       // id da legenda selecionada
        didSet { if legendaSel != nil { selecao = nil } }
    }
    @Published var linguaVista: String?        // língua das legendas na linha do tempo e no preview
    var edicaoTexto: String?                   // legenda cujo texto está sendo digitado (um desfazer só)
    @Published var trilhaAtiva: String?
    @Published var cabeca: Double = 0          // posição do cursor de reprodução, em segundos
    @Published var zoom: Double = 30           // pixels por segundo
    @Published var tocando = false
    @Published var exportando: Double?
    @Published var mensagem: String?
    var reforcoPlayer: Double = 0
    @Published var arrastandoDe: String?       // trilha do clipe sendo arrastado (fica por cima das outras)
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

    /// Teclas da linha do tempo, com os atalhos do iMovie. Funcionam sempre, menos enquanto se digita num campo
    /// (aí ⌘X, ⌘C e ⌘V voltam a ser do campo).
    private var monitorTeclas: Any?
    func instalarTeclado() {
        guard monitorTeclas == nil else { return }
        monitorTeclas = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] ev in
            guard let self else { return ev }
            if let r = NSApp.keyWindow?.firstResponder as? NSTextView, r.isEditable { return ev }
            let mods = ev.modifierFlags.intersection([.command, .option, .control])
            let tecla = ev.charactersIgnoringModifiers?.lowercased() ?? ""
            let quadro = 1.0 / Double(self.projeto.formato.fps)
            let passo = ev.modifierFlags.contains(.shift) ? 1.0 : quadro
            switch (mods, tecla) {
            case ([.command], "x"): self.recortar()
            case ([.command], "c"): self.copiar()
            case ([.command], "v"): self.colar()
            case ([.command], "b"): self.cortarNoCursor()
            case ([.command, .option], "b"): self.separarSom()
            case ([.command], "t"): self.fusaoComAnterior(0.5)
            case ([.command], "d"): self.duplicar()
            case ([.option], "/"), ([.option], "÷"): self.aparar()
            case ([.option], _) where ev.keyCode == 123: self.irMarcador(proximo: false)   // ⌥←
            case ([.option], _) where ev.keyCode == 124: self.irMarcador(proximo: true)    // ⌥→
            case ([], _):
                switch ev.keyCode {
                case 49: self.tocarPausar()                                     // espaço
                case 123: self.player.pause(); self.irPara(self.cabeca - passo)   // ←  (⇧ = 1 s)
                case 124: self.player.pause(); self.irPara(self.cabeca + passo)   // →
                case 115: self.irPara(0)                                        // Home
                case 119: self.irPara(self.projeto.duracao)                     // End
                case 51, 117: self.apagarSelecao()                              // Delete
                case 53: self.selecao = nil; self.legendaSel = nil              // Esc
                default:
                    switch tecla {
                    case "b": self.cortarNoCursor()
                    case "m": self.marcarNoCursor()
                    case "=", "+": self.zoom = min(self.zoom * 1.5, 400)
                    case "-": self.zoom = max(self.zoom / 1.5, 1)
                    default: return ev
                    }
                }
            default: return ev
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
        edicaoTexto = nil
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
                item.audioMix = VolumeNoPlayer.mistura(m)
                reforcoPlayer = m.reforcoDB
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

    // MARK: marcadores

    /// Liga ou desliga um marcador no cursor (M).
    func marcarNoCursor() {
        let tol = 1.0 / Double(projeto.formato.fps)
        if let m = projeto.marcadores.first(where: { abs($0 - cabeca) < tol }) { tirarMarcador(m) } else { marcar(cabeca) }
    }

    func marcar(_ t: Double) {
        let t = max(0, t)
        mudar { p in p.marcadores.append(t); p.marcadores.sort() }
        mensagem = "Marcador em \(relogio(t, fps: projeto.formato.fps)). ⌥← e ⌥→ pulam de um marcador a outro."
    }

    func tirarMarcador(_ t: Double) {
        mudar { p in p.marcadores.removeAll { abs($0 - t) < 0.0001 } }
    }

    func tirarTodosMarcadores() {
        guard !projeto.marcadores.isEmpty else { return }
        mudar { p in p.marcadores.removeAll() }
    }

    func irMarcador(proximo: Bool) {
        let tol = 0.5 / Double(projeto.formato.fps)
        let alvo = proximo ? projeto.marcadores.first { $0 > cabeca + tol } : projeto.marcadores.last { $0 < cabeca - tol }
        guard let t = alvo else { mensagem = proximo ? "Não há marcador depois do cursor." : "Não há marcador antes do cursor."; return }
        player.pause(); irPara(t)
    }

    func irPara(_ t: Double) {
        cabeca = max(0, min(t, projeto.duracao))
        player.seek(to: CMTime(seconds: cabeca, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    /// Confere se o player está aplicando o volume dos clipes (pelo tap) e avisa na barra se não estiver.
    func conferirReforco() {
        let antes = VolumeNoPlayer.quadros
        VolumeNoPlayer.pico = 0
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            guard player.rate != 0 else { return }
            if VolumeNoPlayer.quadros == antes {
                mensagem = "Atenção: o player não está aplicando o volume dos clipes (a exportação aplica)."
            } else if VolumeNoPlayer.pico > 1 {
                mensagem = "O som está passando do máximo aqui: no player pode distorcer; na exportação o app segura o pico."
            }
        }
    }

    func tocarPausar() {
        if player.rate != 0 { player.pause() }
        else {
            if cabeca >= projeto.duracao - 0.05 { irPara(0) }
            player.play()
            conferirReforco()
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
        if legendaSel != nil { apagarLegenda(); return }
        guard let (i, j) = clipeSelecionado else { mensagem = "Selecione um clipe para apagar."; return }
        mudar { $0.trilhas[i].clipes.remove(at: j) }
        selecao = nil
    }

    // MARK: recortar, copiar, colar e afins (como no iMovie)

    private var transferencia: (tipo: TipoTrilha, clipe: Clipe)?

    func copiar() {
        guard let (i, j) = clipeSelecionado else { mensagem = "Selecione um clipe para copiar."; return }
        transferencia = (projeto.trilhas[i].tipo, projeto.trilhas[i].clipes[j])
        mensagem = "Copiado: \(projeto.trilhas[i].clipes[j].rotulo). ⌘V cola no cursor."
    }

    func recortar() {
        guard clipeSelecionado != nil else { mensagem = "Selecione um clipe para recortar."; return }
        copiar(); apagarSelecao()
        mensagem = "Recortado. ⌘V cola no cursor."
    }

    /// Cola no cursor, na trilha ativa (ou na primeira trilha do mesmo tipo).
    func colar() {
        guard let (tipo, c) = transferencia else { mensagem = "Nada copiado ainda."; return }
        var novo = c; novo.id = UUID().uuidString; novo.inicio = cabeca
        mudar { p in
            let i = p.trilhas.firstIndex { $0.id == trilhaAtiva && $0.tipo == tipo } ?? p.trilhas.firstIndex { $0.tipo == tipo }
            if let i { p.trilhas[i].clipes.append(novo) } else { p.trilhas.append(Trilha(nome: tipo == .video ? "Vídeo" : "Áudio", tipo: tipo, clipes: [novo])) }
        }
        selecao = novo.id
    }

    /// Duplica o clipe selecionado logo depois dele.
    func duplicar() {
        guard let (i, j) = clipeSelecionado else { return }
        var novo = projeto.trilhas[i].clipes[j]; novo.id = UUID().uuidString; novo.inicio = novo.fim
        mudar { $0.trilhas[i].clipes.append(novo) }
        selecao = novo.id
    }

    /// Aparar até o cursor: tira do clipe o lado mais curto até o cursor (o começo ou o fim).
    func aparar() {
        guard let (i, j) = clipeSelecionado else { mensagem = "Selecione um clipe para aparar."; return }
        let c = projeto.trilhas[i].clipes[j], t = cabeca
        guard c.inicio + 0.02 < t && t < c.fim - 0.02 else { mensagem = "O cursor vermelho não está sobre o clipe selecionado."; return }
        mudar { p in
            var d = p.trilhas[i].clipes[j]
            if t - d.inicio < d.fim - t { d.de += t - d.inicio; d.duracao = d.fim - t; d.inicio = t } else { d.duracao = t - d.inicio }
            p.trilhas[i].clipes[j] = d
        }
    }

    /// Separar o som: o som de um clipe de vídeo vira um clipe próprio numa trilha de áudio, e o vídeo fica mudo.
    func separarSom() {
        guard let (i, j) = clipeSelecionado, projeto.trilhas[i].tipo == .video else { mensagem = "Selecione um clipe de vídeo para separar o som."; return }
        let c = projeto.trilhas[i].clipes[j]
        var som = c; som.id = UUID().uuidString; som.fadeEntrada = 0; som.fadeSaida = 0
        som.nome = "Som de " + c.rotulo
        mudar { p in
            p.trilhas[i].clipes[j].volumeDB = -100
            if let k = p.trilhas.firstIndex(where: { $0.tipo == .audio && $0.nome == "Som do vídeo" }) { p.trilhas[k].clipes.append(som) }
            else {
                let k = p.trilhas.firstIndex { $0.tipo == .audio } ?? p.trilhas.count
                p.trilhas.insert(Trilha(nome: "Som do vídeo", tipo: .audio, clipes: [som]), at: k)
            }
        }
        selecao = som.id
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
        painel.allowedContentTypes = [.movie, .audio, .image, .mpeg4Movie, .quickTimeMovie, .wav, .mp3]
        painel.message = "Mídias para a biblioteca (depois arraste para uma trilha)"
        guard painel.runModal() == .OK else { return }
        let urls = painel.urls
        Task { await importar(urls) }
    }

    /// Põe as mídias na biblioteca (não na linha do tempo).
    func importar(_ urls: [URL]) async {
        // legendas vão para o projeto, não para a biblioteca
        let legs = urls.filter { ["srt", "vtt"].contains($0.pathExtension.lowercased()) }
        for u in legs { importarLegenda(u) }
        let urls = urls.filter { !["srt", "vtt"].contains($0.pathExtension.lowercased()) }
        if urls.isEmpty { return }
        var novos: [String] = []
        for u in urls {
            let a = caminho(u)
            if projeto.todasAsMidias.contains(a) || novos.contains(a) { continue }
            if tipoMidia(a) != .imagem {
                let d = await duracao(a)
                guard d > 0 else { mensagem = "Não consegui abrir \(u.lastPathComponent)."; continue }
            }
            novos.append(a)
        }
        guard !novos.isEmpty else { return }
        mudar { $0.midias += novos }
        mensagem = novos.count == 1 ? "Na biblioteca: \(URL(fileURLWithPath: novos[0]).lastPathComponent). Arraste para uma trilha."
                                    : "\(novos.count) mídias na biblioteca. Arraste para uma trilha."
    }

    /// Duração de uma mídia (imagens: a duração padrão do clipe). Guardada para não abrir o arquivo de novo.
    @Published var duracoes: [String: Double] = [:]
    var temImagemCache: [String: Bool] = [:]
    func duracao(_ arquivo: String) async -> Double {
        if tipoMidia(arquivo) == .imagem { return Imagens.duracaoPadrao }
        if let d = duracoes[arquivo] { return d }
        let a = AVURLAsset(url: Projeto.url(arquivo, pasta: pasta))
        let d = (try? await a.load(.duration).seconds) ?? 0
        temImagemCache[arquivo] = !((try? await a.loadTracks(withMediaType: .video)) ?? []).isEmpty
        duracoes[arquivo] = d
        return d
    }

    /// Coloca uma mídia na linha do tempo: na trilha dada (ou numa trilha nova, se nil), a partir de t.
    func colocar(_ arquivo: String, trilha id: String?, em t: Double) async {
        let d = await duracao(arquivo)
        guard d > 0 else { mensagem = "Não consegui abrir \(URL(fileURLWithPath: arquivo).lastPathComponent)."; return }
        let tm = tipoMidia(arquivo)
        let precisa: TipoTrilha = tm == .som || (tm == .video && temImagemCache[arquivo] == false) ? .audio : .video
        var destino = id.flatMap { i in projeto.trilhas.first { $0.id == i } }
        if let tr = destino, tr.tipo != precisa {
            if tr.tipo == .audio && tm == .video { mensagem = "Vídeo numa trilha de áudio: entrou só o som dele." }
            else { mensagem = precisa == .video ? "Imagem e vídeo vão numa trilha de vídeo: criei uma." : "Som vai numa trilha de áudio: criei uma."; destino = nil }
        }
        let c = Clipe(arquivo: arquivo, inicio: max(0, t), duracao: d)
        let ondeID = destino?.id
        let n = projeto.trilhas.filter { $0.tipo == precisa }.count + 1
        let nova = Trilha(nome: precisa == .video ? "Vídeo \(n)" : "Áudio \(n)", tipo: precisa)
        mudar { p in
            if !p.midias.contains(arquivo) { p.midias.append(arquivo) }   // fica na biblioteca mesmo se o clipe sair
            if let ondeID, let i = p.trilhas.firstIndex(where: { $0.id == ondeID }) { p.trilhas[i].clipes.append(c) }
            else {
                var tr = nova; tr.clipes = [c]
                if precisa == .video { p.trilhas.insert(tr, at: 0) } else { p.trilhas.append(tr) }
            }
        }
        trilhaAtiva = ondeID ?? nova.id
        selecao = c.id
    }

    /// Tira da biblioteca uma mídia que não está em uso.
    func tirarDaBiblioteca(_ arquivo: String) {
        mudar { $0.midias.removeAll { $0 == arquivo } }
    }
    func emUso(_ arquivo: String) -> Bool { projeto.trilhas.contains { $0.clipes.contains { $0.arquivo == arquivo } } }

    /// Trilha nova ao lado de outra (vídeo: logo acima; áudio: logo abaixo).
    func novaTrilha(_ tipo: TipoTrilha, perto de: String? = nil) {
        let n = projeto.trilhas.filter { $0.tipo == tipo }.count + 1
        let t = Trilha(nome: tipo == .video ? "Vídeo \(n)" : "Áudio \(n)", tipo: tipo)
        mudar { p in
            if let de, let i = p.trilhas.firstIndex(where: { $0.id == de }), p.trilhas[i].tipo == tipo {
                p.trilhas.insert(t, at: tipo == .video ? i : i + 1)
            } else if tipo == .video {
                p.trilhas.insert(t, at: 0)
            } else { p.trilhas.append(t) }
        }
        trilhaAtiva = t.id
    }

    /// Passa um clipe para outra trilha do mesmo tipo (dentro de um arraste ou de um mudar).
    static func passar(_ p: inout Projeto, clipe id: String, de: String, para: String) {
        guard let i = p.trilhas.firstIndex(where: { $0.id == de }), let k = p.trilhas.firstIndex(where: { $0.id == para }),
              let j = p.trilhas[i].clipes.firstIndex(where: { $0.id == id }) else { return }
        let c = p.trilhas[i].clipes.remove(at: j)
        p.trilhas[k].clipes.append(c)
    }

    /// Menu: leva o clipe para uma trilha nova do mesmo tipo, no mesmo tempo.
    func moverParaTrilhaNova(_ id: String, de: String) {
        guard let tr = projeto.trilhas.first(where: { $0.id == de }) else { return }
        let n = projeto.trilhas.filter { $0.tipo == tr.tipo }.count + 1
        let t = Trilha(nome: tr.tipo == .video ? "Vídeo \(n)" : "Áudio \(n)", tipo: tr.tipo)
        mudar { p in
            guard let i = p.trilhas.firstIndex(where: { $0.id == de }) else { return }
            p.trilhas.insert(t, at: tr.tipo == .video ? i : i + 1)
            Estado.passar(&p, clipe: id, de: de, para: t.id)
        }
        trilhaAtiva = t.id; selecao = id
    }

    func novo() {
        guard confirmarDescarte() else { return }
        self.projeto = Estado().projeto
        url = nil; selecao = nil; legendaSel = nil; linguaVista = nil; desfazer = []; refazer = []; modificado = false; irPara(0); remontar()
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
            url = u; selecao = nil; legendaSel = nil; linguaVista = nil; desfazer = []; refazer = []; modificado = false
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
                p.midias = p.midias.map { $0.hasPrefix("/") ? $0 : antiga.appendingPathComponent($0).standardizedFileURL.path }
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
        a.messageText = "Salvar as mudanças em \(url?.deletingLastPathComponent().lastPathComponent ?? projeto.nome)?"
        a.informativeText = "Se não salvar, as mudanças feitas desde a última vez que salvou se perdem."
        a.addButton(withTitle: "Salvar"); a.addButton(withTitle: "Cancelar"); a.addButton(withTitle: "Não salvar")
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
        let (vista, menu) = escolhaLegenda()
        if !projeto.legendas.isEmpty { painel.accessoryView = vista }
        guard painel.runModal() == .OK, let saida = painel.url else { return }
        if FileManager.default.fileExists(atPath: saida.path) {
            // nunca sobrescrever uma versão anterior sem querer
            let a = NSAlert(); a.messageText = "Já existe \(saida.lastPathComponent). Substituir?"
            a.addButton(withTitle: "Cancelar"); a.addButton(withTitle: "Substituir")
            if a.runModal() != .alertSecondButtonReturn { return }
        }
        exportar(pre, para: saida, legenda: menu.selectedItem?.representedObject as? String)
    }

    /// Exporta com a legenda escolhida desenhada na imagem (nil: nenhuma).
    func exportar(_ pre: Predefinicao, para saida: URL, legenda: String?, mostrar: Bool = true) {
        if projeto.legendaQueimada != legenda { mudar { $0.legendaQueimada = legenda } }
        let p = projeto, pasta = pasta
        exportando = 0
        Task {
            do {
                let inicio = Date()
                let r = try await Exportador.exportar(p, pasta: pasta, para: saida, predefinicao: pre) { f in
                    Task { @MainActor in self.exportando = f }
                }
                exportando = nil
                mensagem = r.aviso ?? String(format: "Exportado em %.0f s: %@ (pico do som %.1f dBFS)", Date().timeIntervalSince(inicio), saida.lastPathComponent, r.picoDB)
                // legendas de todas as línguas ao lado do vídeo: video.pt.srt, video.pt.vtt…
                let legs = gravarLegendas(base: saida.deletingPathExtension())
                if !legs.isEmpty, r.aviso == nil { mensagem! += " · \(legs.count / 2) língua(s) em SRT e VTT · " + (legenda.map { "legenda \($0) na imagem" } ?? "sem legenda na imagem") }
                if mostrar { NSWorkspace.shared.activateFileViewerSelecting([saida]) }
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
