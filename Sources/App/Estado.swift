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
        didSet { if selecao != nil { legendaSel = nil; tituloSel = nil }; selecoes = selecao.map { [$0] } ?? []; narracaoSel = nil }
    }
    @Published var selecoes: Set<String> = []  // todos os clipes selecionados (inclui o principal, `selecao`)
    @Published var laco: CGRect?               // retângulo de seleção sendo desenhado
    @Published var legendaSel: String? {       // id da legenda selecionada
        didSet { if legendaSel != nil { selecao = nil; tituloSel = nil } }
    }
    @Published var tituloSel: String? {        // id do título selecionado
        didSet { if tituloSel != nil { selecao = nil; legendaSel = nil } }
    }
    private var tituloCopiado: Titulo?
    @Published var linguaVista: String?        // língua das legendas na linha do tempo e no preview
    @Published var folhaFala = false           // janela "Gerar legendas da fala" aberta
    @Published var transcrevendo: Double?      // andamento da transcrição
    var tarefaFala: Task<Void, Never>?
    @Published var esperaSlides: EsperaSlides?  // comparação de slides à espera de confirmação
    var janelaSlides: NSWindow?
    @Published var folhaCartoes = false        // janela "Abertura e fechamento" aberta
    @Published var folhaPreparar = false       // Ajuda → Preparar este Mac…
    @Published var folhaVozes = false          // Ajuda → Vozes…
    @Published var folhaTrocarVoz = false      // janela "Trocar a voz do vídeo" aberta
    @Published var folhaVersao = false         // janela "Criar versão em outra língua" aberta
    @Published var folhaTraducao = false       // janela "Traduzir legendas" aberta
    @Published var traduzindo: Double?         // andamento da tradução
    var tarefaTraducao: Task<Void, Never>?
    @Published var narrando: (Double, String)? // andamento da narração e o que está fazendo
    var tarefaNarracao: Task<Void, Never>?
    @Published var narracaoSel: String?        // narração escolhida na lista ou criada no cursor
    @Published var focarNarracao = 0 { didSet { narracaoRecente = true; Task { try? await Task.sleep(for: .seconds(1)); narracaoRecente = false } } }
    var narracaoRecente = false                // acabou de ser criada: o cursor de texto vai para ela
    @Published var revisao = ("", "")          // línguas da janela de revisão: original e tradução
    var janelaRevisao: NSWindow?
    var janelaRoteiro: NSWindow?
    var janelaAnimacao: NSWindow?
    var janelaLimpeza: NSWindow?
    var janelaNomes: NSWindow?
    var nomesAbertos: NomesEmEdicao?
    @Published var limpando: String?           // gravação aberta em Limpar gravação
    var vigia: Any?                            // para o player no fim de um trecho
    @Published var animando: String?         // clipe na janela Animação
    @Published var folhas: (String, [FolhaSlide])?   // partes dos slides do PowerPoint do projeto
    var completando: Task<Void, Never>?
    @Published var telaInicio = false
    @Published var irNoRoteiro: String?      // imagem que o Roteiro deve mostrar
    @Published var semNarrar = Set<String>()   // narrações desmarcadas no Roteiro
    private var soltoAceito: URL?              // projeto sem pasta que a pessoa quis salvar assim mesmo
    var edicaoTexto: String?                   // legenda cujo texto está sendo digitado (um desfazer só)
    @Published var trilhaAtiva: String?
    @Published var cabeca: Double = 0          // posição do cursor de reprodução, em segundos
    @Published var zoom: Double = 30           // pixels por segundo
    @Published var tocando = false
    @Published var telaCheia = false           // assistindo em tela cheia
    var janelaCheia: NSWindow?, antesDaTelaCheia: NSWindow?
    @Published var exportando: Double?
    @Published var mensagem: String?
    var reforcoPlayer: Double = 0
    @Published var arrastandoDe: String?       // trilha do clipe sendo arrastado (fica por cima das outras)
    @Published var modificado = false { didSet { if modificado { agendarCopia() } else { apagarCopia() } } }
    var tarefaCopia: Task<Void, Never>?, arquivoCopia: URL?      // cópia automática do que não foi salvo

    let player = AVPlayer()
    private(set) var desfazer: [Projeto] = []
    private var refazer: [Projeto] = []
    var remontagem: Task<Void, Never>?
    var erroMontagem: String?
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
        NotificationCenter.default.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.tocando = false }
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
            if self.telaCheia, NSApp.keyWindow === self.janelaCheia { return self.teclaNaTelaCheia(ev) ? nil : ev }
            // na revisão da tradução e nas janelas de pergunta, as teclas são delas
            if let k = NSApp.keyWindow, k.identifier?.rawValue.hasPrefix("revisao") == true || k.sheetParent != nil { return ev }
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
            case ([.command], "a"): self.selecionarTudo()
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
                case 53: self.selecao = nil; self.legendaSel = nil; self.tituloSel = nil              // Esc
                default:
                    switch tecla {
                    case "b": self.cortarNoCursor()
                    case "m": self.marcarNoCursor()
                    case "f": self.alternarTelaCheia()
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

    /// Nome para mostrar: o do arquivo, ou o da pasta quando o arquivo se chama só "projeto.json".
    var nomeProjeto: String { url.map(Estado.nome(do:)) ?? projeto.nome }
    static func nome(do u: URL) -> String {
        let n = u.deletingPathExtension().lastPathComponent
        return n == "projeto" ? u.deletingLastPathComponent().lastPathComponent : n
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
        edicaoTexto = nil; mensagem = nil
        f(&projeto); projeto.acompanharNarracoes(); modificado = true; remontar()
    }

    /// Arrastes: uma cópia para desfazer no começo, remontagem só no fim.
    func comecarArraste() { desfazer.append(projeto); refazer.removeAll() }
    func arrastar(_ f: (inout Projeto) -> Void) { f(&projeto); modificado = true }
    func terminarArraste() { projeto.acompanharNarracoes(); remontar() }

    func desfazerUltima() {
        guard let p = desfazer.popLast() else { return }
        refazer.append(projeto); projeto = p; modificado = true; edicaoTexto = nil; remontar()
    }
    func refazerUltima() {
        guard let p = refazer.popLast() else { return }
        desfazer.append(projeto); projeto = p; modificado = true; edicaoTexto = nil; remontar()
    }
    func esquecerPassos() { desfazer = []; refazer = [] }
    var podeDesfazer: Bool { !desfazer.isEmpty }
    var podeRefazer: Bool { !refazer.isEmpty }

    // MARK: player

    /// Remonta a composição e troca o item do player, mantendo a posição.
    func remontar() {
        remontagem?.cancel()
        let p = projeto, pasta = pasta
        conferirAnimacoes()
        remontagem = Task {
            try? await Task.sleep(for: .milliseconds(120))
            if Task.isCancelled { return }
            // preparar uma foto leva um ou dois segundos na primeira vez
            let aviso = "Preparando as fotos…"; var anterior: String?
            let demora = Task { try? await Task.sleep(for: .milliseconds(500)); if !Task.isCancelled { if mensagem != aviso { anterior = mensagem }; mensagem = aviso } }
            defer { demora.cancel(); if mensagem == aviso { mensagem = anterior } }
            do {
                let m = try await Montador.montar(p, pasta: pasta)
                if Task.isCancelled { return }
                let item = AVPlayerItem(asset: m.composicao)
                item.videoComposition = m.video
                item.audioMix = VolumeNoPlayer.mistura(m)
                reforcoPlayer = m.reforcoDB
                let taxa = player.rate
                player.replaceCurrentItem(with: item)
                await player.seek(to: CMTime(seconds: quadroVisto, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
                if taxa != 0 { player.rate = taxa }
                if let m = erroMontagem, mensagem == m { mensagem = nil }   // só tira o erro que já foi resolvido
                erroMontagem = nil
            } catch {
                if Task.isCancelled || error is CancellationError { return }   // outra montagem já tomou o lugar desta
                erroMontagem = error.localizedDescription; mensagem = erroMontagem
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

    /// O instante que o player mostra: no fim, o último quadro (depois dele não há imagem).
    var quadroVisto: Double { min(cabeca, max(0, projeto.duracao - 1 / Double(projeto.formato.fps))) }
    func irPara(_ t: Double) {
        cabeca = max(0, min(t, projeto.duracao))
        player.seek(to: CMTime(seconds: quadroVisto, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    /// Confere se o player está aplicando o volume dos clipes (pelo tap) e avisa na barra se não estiver.
    func conferirReforco() {
        let antes = VolumeNoPlayer.quadros
        VolumeNoPlayer.pico = 0
        guard player.currentItem?.audioMix?.inputParameters.isEmpty == false else { return }   // projeto sem som: nada a conferir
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
                    let (a, b) = p.dividir(p.trilhas[i].clipes[j], em: t, pasta: pasta)
                    p.trilhas[i].clipes[j] = a
                    p.trilhas[i].clipes.insert(b, at: j + 1)
                }
            }
        }
    }

    func apagarSelecao() {
        if legendaSel != nil { apagarLegenda(); return }
        if tituloSel != nil { apagarTitulo(); return }
        let ids = selecoes
        guard !grupo.isEmpty else { mensagem = "Selecione um clipe para apagar."; return }
        mudar { p in p.guardarMidias(); for i in p.trilhas.indices { p.trilhas[i].clipes.removeAll { ids.contains($0.id) } } }
        selecao = nil
    }

    // MARK: seleção em grupo

    /// Os clipes selecionados, com a trilha de cada um, na ordem do tempo.
    var grupo: [(trilha: Trilha, clipe: Clipe)] {
        projeto.trilhas.flatMap { t in t.clipes.filter { selecoes.contains($0.id) }.map { (t, $0) } }.sorted { $0.1.inicio < $1.1.inicio }
    }

    /// Seleciona vários clipes; o principal é o que o inspetor e o cursor usam.
    func selecionar(_ ids: Set<String>, principal: String? = nil) {
        selecao = principal ?? projeto.trilhas.flatMap(\.clipes).filter { ids.contains($0.id) }.min { $0.inicio < $1.inicio }?.id
        selecoes = ids
    }

    /// Torna um clipe o principal sem desfazer o grupo de que ele faz parte.
    func focar(_ id: String) { if selecoes.contains(id) { selecionar(selecoes, principal: id) } else { selecao = id } }

    /// Clique com ⌘ (põe ou tira do grupo) ou ⇧ (do clipe principal até este, na mesma trilha).
    func clicar(_ id: String, trilha: Trilha, comando: Bool, shift: Bool) {
        if shift, let a = trilha.clipes.first(where: { $0.id == selecao }), let b = trilha.clipes.first(where: { $0.id == id }) {
            let r = min(a.inicio, b.inicio)...max(a.inicio, b.inicio)
            selecionar(selecoes.union(trilha.clipes.filter { r.contains($0.inicio) }.map(\.id)), principal: a.id)
        } else if comando || shift {
            var s = selecoes
            if s.contains(id) { s.remove(id); selecionar(s) } else { s.insert(id); selecionar(s, principal: id) }
        } else { selecao = id }
    }

    /// Move clipes a partir dos inícios guardados no começo do arraste.
    static func deslocar(_ p: inout Projeto, _ inicios: [String: Double], _ d: Double) {
        for i in p.trilhas.indices { for j in p.trilhas[i].clipes.indices {
            if let t = inicios[p.trilhas[i].clipes[j].id] { p.trilhas[i].clipes[j].inicio = max(0, t + d) }
        } }
    }

    func selecionarTudo() { selecionar(Set(projeto.trilhas.flatMap(\.clipes).map(\.id))) }

    // MARK: recortar, copiar, colar e afins (como no iMovie)

    private var transferencia: [(trilha: Trilha, clipe: Clipe)] = []

    func copiar() {
        if let i = tituloSelecionado { tituloCopiado = projeto.titulos[i]; transferencia = []; mensagem = "Título copiado. ⌘V cola no cursor."; return }
        let g = grupo
        guard !g.isEmpty else { mensagem = "Selecione um clipe para copiar."; return }
        transferencia = g; tituloCopiado = nil
        mensagem = "Copiado: \(g.count == 1 ? g[0].clipe.rotulo : "\(g.count) clipes"). ⌘V cola no cursor."
    }

    func recortar() {
        guard !grupo.isEmpty || tituloSelecionado != nil else { mensagem = "Selecione um clipe para recortar."; return }
        copiar(); apagarSelecao()
        mensagem = "Recortado. ⌘V cola no cursor."
    }

    /// Cola no cursor, na trilha ativa (ou na primeira trilha do mesmo tipo).
    func colar() {
        if let t = tituloCopiado { porCopiaTitulo(t, em: cabeca); return }
        guard let t0 = transferencia.map(\.clipe.inicio).min() else { mensagem = "Nada copiado ainda."; return }
        porCopias(transferencia, deslocar: cabeca - t0, naTrilhaAtiva: Set(transferencia.map(\.trilha.id)).count == 1)
    }

    /// Cópias dos clipes, mantendo a distância entre eles: na trilha ativa, ou cada um na trilha de onde veio.
    private func porCopias(_ g: [(trilha: Trilha, clipe: Clipe)], deslocar d: Double, naTrilhaAtiva: Bool) {
        var ids = Set<String>()
        mudar { p in
            for (tr, c) in g {
                var novo = c; novo.id = UUID().uuidString; novo.cartao = nil; novo.inicio = max(0, c.inicio + d); ids.insert(novo.id)
                let ativa = naTrilhaAtiva ? p.trilhas.firstIndex { $0.id == trilhaAtiva && $0.tipo == tr.tipo } : nil
                let i = ativa ?? p.trilhas.firstIndex { $0.id == tr.id } ?? p.trilhas.firstIndex { $0.tipo == tr.tipo }
                if let i { p.trilhas[i].clipes.append(novo) }
                else { p.trilhas.append(Trilha(nome: tr.tipo == .video ? "Vídeo" : "Áudio", tipo: tr.tipo, clipes: [novo])) }
            }
        }
        selecionar(ids)
    }

    /// Duplica o clipe selecionado logo depois dele.
    func duplicar() {
        if let i = tituloSelecionado { porCopiaTitulo(projeto.titulos[i], em: projeto.titulos[i].fim); return }
        let g = grupo
        guard let a = g.map(\.clipe.inicio).min(), let b = g.map(\.clipe.fim).max() else { return }
        porCopias(g, deslocar: b - a, naTrilhaAtiva: false)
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

    /// Sobreposição (fusão) de um clipe de vídeo com o anterior da mesma trilha, em segundos.
    static func fusao(_ tr: Trilha, _ c: Clipe) -> Double {
        guard let a = anterior(tr, c) else { return 0 }
        return max(0, min(a.fim, c.fim) - c.inicio)
    }
    /// O clipe que começa logo antes deste (mesmo que já se sobreponha a ele).
    static func anterior(_ tr: Trilha, _ c: Clipe) -> Clipe? {
        tr.clipes.filter { $0.id != c.id && $0.inicio < c.inicio - 0.001 }.max { $0.inicio < $1.inicio }
    }

    /// Fusão de d segundos com o clipe anterior, em cada clipe selecionado (0: corte seco).
    /// O anterior é estendido por cima do começo deste; se o arquivo dele acabou, este é puxado um pouco para trás.
    func fusaoComAnterior(_ d: Double) {
        let g = grupo.filter { $0.trilha.tipo == .video }
        guard !g.isEmpty else { mensagem = "Selecione um clipe de vídeo ou imagem (o segundo dos dois) para fazer a fusão."; return }
        Task {
            // quanto cada arquivo tem para dar
            var total: [String: Double] = [:]
            for (tr, _) in g { for c in tr.clipes where total[c.arquivo] == nil {
                total[c.arquivo] = tipoMidia(c.arquivo) == .imagem ? Imagens.duracaoMaxima : await duracao(c.arquivo)
            } }
            var feitas = 0, semSobra = 0
            mudar { p in
                for (tr, sel) in g {
                    guard let i = p.trilhas.firstIndex(where: { $0.id == tr.id }), let j = p.trilhas[i].clipes.firstIndex(where: { $0.id == sel.id }),
                          let ant = Estado.anterior(p.trilhas[i], p.trilhas[i].clipes[j]),
                          let k = p.trilhas[i].clipes.firstIndex(where: { $0.id == ant.id }) else { continue }
                    var c = p.trilhas[i].clipes[j], a = ant
                    let quer = min(d, c.duracao)
                    a.duracao = min(c.inicio + quer - a.inicio, (total[a.arquivo] ?? .infinity) - a.de)
                    var falta = c.inicio + quer - a.fim
                    if falta > 0.01 {
                        // o arquivo do anterior acabou: usa o que foi aparado do começo deste (imagem: sempre há)
                        let puxa = tipoMidia(c.arquivo) == .imagem ? falta : min(falta, c.de)
                        c.inicio -= puxa; c.duracao += puxa
                        if tipoMidia(c.arquivo) != .imagem { c.de -= puxa }
                        falta -= puxa
                    }
                    p.trilhas[i].clipes[j] = c; p.trilhas[i].clipes[k] = a
                    if falta > 0.01 { semSobra += 1 } else { feitas += 1 }
                }
            }
            if semSobra > 0 { mensagem = "Falta imagem para a fusão: apare um pouco o fim do clipe anterior ou o começo deste, e encoste os dois." }
            else if feitas == 0 { mensagem = "Não há clipe antes deste na trilha." }
            else {
                let nome = d == 0 ? "Corte seco" : String(format: "Fusão de %.1f s", d).replacingOccurrences(of: ".", with: ",")
                mensagem = feitas == 1 ? "\(nome) com o clipe anterior." : "\(nome) em \(feitas) clipes."
            }
        }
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
        mudar { $0.guardarMidias(); $0.trilhas.removeAll { $0.id == id } }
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
        if let a = urls.first(where: Apresentacao.eh) { importarApresentacao(a); return }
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
        var aviso: String?
        if let tr = destino, tr.tipo != precisa {
            if tr.tipo == .audio && tm == .video { aviso = "Vídeo numa trilha de áudio: entrou só o som dele." }
            else { aviso = precisa == .video ? "Imagem e vídeo vão numa trilha de vídeo: criei uma." : "Som vai numa trilha de áudio: criei uma."; destino = nil }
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
        if let aviso { mensagem = aviso }
        trilhaAtiva = ondeID ?? nova.id
        selecao = c.id
    }

    /// Insere mídias em t, empurrando tudo o que vem depois em todas as trilhas. Perto de uma emenda, entra na emenda.
    func inserir(_ arquivos: [String], trilha id: String?, em t: Double, tolerancia: Double = 0.15) async {
        var novos: [Clipe] = [], imagem = false
        for a in arquivos {
            let d = await duracao(a)
            guard d > 0 else { mensagem = "Não consegui abrir \(URL(fileURLWithPath: a).lastPathComponent)."; return }
            let tm = tipoMidia(a)
            if tm != .som && !(tm == .video && temImagemCache[a] == false) { imagem = true }
            novos.append(Clipe(arquivo: a, inicio: 0, duracao: d))
        }
        guard !novos.isEmpty else { return }
        let precisa: TipoTrilha = imagem ? .video : .audio
        // a trilha pedida ou, se ela não serve, a principal: a que tem mais conteúdo
        let certas = projeto.trilhas.filter { $0.tipo == precisa }
        let destino = certas.first { $0.id == id } ?? (precisa == .video ? certas.max { $0.clipes.reduce(0) { $0 + $1.duracao } < $1.clipes.reduce(0) { $0 + $1.duracao } } : nil)
        let nova = Trilha(nome: precisa == .video ? "Vídeo \(certas.count + 1)" : "Áudio \(certas.count + 1)", tipo: precisa)
        var onde = t, cortados: [Clipe] = []
        mudar { p in
            for a in arquivos where !p.midias.contains(a) { p.midias.append(a) }
            if destino == nil { if precisa == .video { p.trilhas.insert(nova, at: 0) } else { p.trilhas.append(nova) } }
            guard let i = p.trilhas.firstIndex(where: { $0.id == destino?.id ?? nova.id }) else { return }
            onde = p.emenda(perto: t, trilha: i, tolerancia: tolerancia)
            cortados = p.inserir(novos, trilha: i, em: onde, pasta: pasta)
        }
        trilhaAtiva = destino?.id ?? nova.id
        selecao = novos[0].id
        player.pause(); irPara(onde)
        mensagem = "Inserido em \(relogio(onde, fps: projeto.formato.fps)); o resto foi para a frente em todas as trilhas."
        if !cortados.isEmpty {
            let n = cortados.map { $0.nome ?? URL(fileURLWithPath: $0.arquivo).deletingPathExtension().lastPathComponent }
            mensagem! += " Dividido em dois: " + n.prefix(3).joined(separator: ", ") + (n.count > 3 ? " e mais \(n.count - 3)" : "") + "."
        }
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

    @discardableResult func novo() -> Bool {
        guard confirmarDescarte() else { return false }
        self.projeto = Estado().projeto
        url = nil; selecao = nil; narracaoSel = nil; legendaSel = nil; tituloSel = nil; linguaVista = nil; desfazer = []; refazer = []; modificado = false; semNarrar = []; irPara(0); remontar()
        return true
    }

    func abrir() {
        guard confirmarDescarte() else { return }
        let painel = NSOpenPanel()
        painel.allowedContentTypes = [.json]
        painel.canChooseDirectories = true
        painel.message = "Escolha a pasta do projeto (ou o projeto.json dentro dela)"
        painel.directoryURL = Estado.pastaDosProjetos()
        guard painel.runModal() == .OK, let u = painel.url else { return }
        abrir(u, perguntar: true)
    }

    /// `perguntar`: só quando a pessoa escolheu este arquivo na janela Abrir. Por comando, Finder ou lista, vai direto ao da pasta.
    func abrir(_ escolhido: URL, perguntar: Bool = false) {
        var u = PastaProjeto.arquivo(escolhido), trocado = false
        // projeto antigo que já ganhou a sua pasta: oferece a pasta, para não trabalhar em dois lugares
        let amb = ProcessInfo.processInfo.environment
        if amb["ESTUDIO_CAPTURA"] == nil || amb["ESTUDIO_ANTIGO"] != nil, let nova = PastaProjeto.versaoEmPasta(de: u, dentro: Estado.pastaDosProjetos()) {
            if perguntar {
            let a = NSAlert()
            a.messageText = "Este projeto já tem uma pasta própria."
            a.informativeText = "Você pediu o antigo, em \(Estado.curto(u.deletingLastPathComponent())). O atual está em \(Estado.curto(nova.deletingLastPathComponent())), com as mídias e as legendas."
            a.addButton(withTitle: "Abrir o da pasta"); a.addButton(withTitle: "Abrir o antigo")
            if a.runModal() == .alertFirstButtonReturn { u = nova }
            } else { esquecer(u); u = nova; trocado = true }
        }
        guard FileManager.default.fileExists(atPath: u.path) else { mensagem = "\(escolhido.lastPathComponent) não é a pasta de um projeto do Video Editor Studio."; return }
        do {
            projeto = try Projeto.abrir(u)
            url = u; selecao = nil; legendaSel = nil; tituloSel = nil; linguaVista = nil; desfazer = []; refazer = []; modificado = false
            trilhaAtiva = projeto.trilhas.first?.id
            cabeca = 0; remontar()
            lembrar(u)
            let faltam = projeto.todasAsMidias.map { Projeto.url($0, pasta: pasta) }.filter { !FileManager.default.fileExists(atPath: $0.path) }
            mensagem = faltam.isEmpty ? (trocado ? "Abri o projeto da pasta \(Estado.curto(u.deletingLastPathComponent())), no lugar do antigo." : nil) : "Não achei \(faltam.count) mídia(s): \(faltam.map(\.lastPathComponent).joined(separator: ", "))"
        } catch {
            mensagem = "Não consegui abrir: \(error.localizedDescription)"
        }
    }

    @discardableResult
    func salvar(como: Bool = false) -> Bool {
        if let u = url, !como {
            // projeto antigo, com um .json solto: continua onde está, com as mídias onde estão
            if !PastaProjeto.eh(u) {
                // pergunta uma vez por projeto: aqui as legendas e as mídias não ficam junto da montagem
                if soltoAceito != u, ProcessInfo.processInfo.environment["ESTUDIO_CAPTURA"] == nil {
                    let a = NSAlert()
                    a.messageText = "Este projeto ainda não tem a sua própria pasta."
                    a.informativeText = "Ele está em \(Estado.curto(u)). Salvando aí, as legendas e as mídias não vão para uma pasta. Quer criar uma pasta com tudo junto?"
                    a.addButton(withTitle: "Criar pasta…"); a.addButton(withTitle: "Cancelar"); a.addButton(withTitle: "Salvar só aí")
                    switch a.runModal() {
                    case .alertFirstButtonReturn: return salvar(como: true)
                    case .alertThirdButtonReturn: soltoAceito = u
                    default: return false
                    }
                }
                do { try projeto.gravar(u) } catch { mensagem = "Não consegui salvar: \(error.localizedDescription)"; return false }
                modificado = false; lembrar(u)
                mensagem = "Salvo: \(Estado.curto(u)). Para ter mídias e legendas juntas: Arquivo → Salvar como…"
                return true
            }
            return salvar(naPasta: u.deletingLastPathComponent())
        }
        let painel = NSSavePanel()
        painel.title = "Salvar projeto"; painel.prompt = "Criar pasta"
        painel.nameFieldLabel = "Nome do projeto:"
        painel.nameFieldStringValue = nomeProjeto == "Sem título" ? "Meu projeto" : nomeProjeto
        painel.message = "Cria uma pasta com este nome, com a montagem, as mídias e as legendas. Os arquivos originais não são mexidos."
        painel.directoryURL = Estado.pastaDosProjetos()
        guard painel.runModal() == .OK, let u = painel.url else { return false }
        if FileManager.default.fileExists(atPath: u.path) {
            let a = NSAlert(); a.messageText = "Já existe \(u.lastPathComponent) nesse lugar."
            a.informativeText = "Para não misturar nem apagar nada, escolha outro nome."; a.runModal()
            return salvar(como: como)
        }
        UserDefaults.standard.set(u.deletingLastPathComponent().path, forKey: "pastaDosProjetos")
        return salvar(naPasta: u)
    }

    /// Salva numa pasta de projeto: traz as mídias que estão fora, grava a montagem e as legendas.
    func salvar(naPasta nova: URL) -> Bool {
        do {
            let r = try PastaProjeto.juntar(projeto, de: pasta, em: nova)
            var p = r.projeto
            if p.nome == "Sem título" { p.nome = nova.lastPathComponent }
            try PastaProjeto.gravar(p, em: nova)
            // o desfazer e o que foi copiado com ⌘C também passam a apontar para as cópias
            for i in desfazer.indices { desfazer[i].trocar(r.troca) }
            for i in refazer.indices { refazer[i].trocar(r.troca) }
            for i in transferencia.indices { if let n = r.troca[transferencia[i].clipe.arquivo] { transferencia[i].clipe.arquivo = n } }
            projeto = p; url = nova.appendingPathComponent("projeto.json"); modificado = false
            lembrar(url!)
            if !r.troca.isEmpty { remontar() }
            mensagem = "Salvo na pasta \(Estado.curto(nova))" + (r.copiadas > 0 ? " · \(r.copiadas) mídia(s) copiada(s) para ela" : "")
                + (r.faltam.isEmpty ? "" : " · NÃO ACHEI: \(r.faltam.joined(separator: ", "))")
            return true
        } catch {
            mensagem = "Não consegui salvar: \(error.localizedDescription)"; return false
        }
    }

    static func curto(_ u: URL) -> String { (u.path as NSString).abbreviatingWithTildeInPath }

    /// Onde os projetos ficam: a última pasta usada, ou ~/video/projetos.
    static func pastaDosProjetos() -> URL {
        if let p = UserDefaults.standard.string(forKey: "pastaDosProjetos"), FileManager.default.fileExists(atPath: p) { return URL(fileURLWithPath: p) }
        let u = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("video/projetos")
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }

    /// Últimos projetos, para o menu Abrir recente.
    static var recentes: [URL] {
        (UserDefaults.standard.stringArray(forKey: "recentes") ?? []).map { URL(fileURLWithPath: $0) }.filter { FileManager.default.fileExists(atPath: $0.path) }
    }
    func esquecer(_ u: URL) {
        if ProcessInfo.processInfo.environment["ESTUDIO_CAPTURA"] != nil { return }
        UserDefaults.standard.set(Estado.recentes.map(\.path).filter { $0 != u.standardizedFileURL.path }, forKey: "recentes")
    }
    func lembrar(_ u: URL) {
        if ProcessInfo.processInfo.environment["ESTUDIO_CAPTURA"] != nil { return }   // testes não entram na lista
        let l = [u.standardizedFileURL.path] + Estado.recentes.map(\.path).filter { $0 != u.standardizedFileURL.path }
        UserDefaults.standard.set(Array(l.prefix(10)), forKey: "recentes")
    }

    func mostrarPasta() { if let u = url { NSWorkspace.shared.open(u.deletingLastPathComponent()) } }

    func confirmarDescarte() -> Bool {
        guard modificado else { return true }
        let a = NSAlert()
        a.messageText = "Salvar as mudanças em \(nomeProjeto)?"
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
        let base = nomeProjeto
        painel.nameFieldStringValue = base + (pre.nome.contains("Celular") ? "-leve" : "") + ".mp4"
        painel.allowedContentTypes = [.mpeg4Movie]
        if PastaProjeto.eh(url) {
            let v = pasta.appendingPathComponent("videos")
            try? FileManager.default.createDirectory(at: v, withIntermediateDirectories: true)
            painel.directoryURL = v
        }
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

    // MARK: miniatura

    /// O quadro do cursor passa a ser a miniatura das próximas exportações (nil: volta a escolha automática).
    func escolherMiniatura(_ t: Double?) {
        mudar { $0.miniatura = t }
        mensagem = t.map { "Miniatura: o quadro de \(relogio($0, fps: projeto.formato.fps)). Sai em JPG com cada exportação." } ?? "Miniatura: o app escolhe um quadro do começo."
    }

    func salvarQuadro() {
        let t = min(cabeca, max(0, projeto.duracao - 0.05)), painel = NSSavePanel()
        painel.nameFieldStringValue = nomeProjeto + "-quadro.png"; painel.allowedContentTypes = [.png, .jpeg]
        if PastaProjeto.eh(url) { painel.directoryURL = pasta }
        guard painel.runModal() == .OK, let u = painel.url else { return }
        let p = projeto, pasta = pasta
        Task {
            do { try FotoDoVideo.gravar(try await FotoDoVideo.imagem(p, pasta: pasta, em: t, largura: 1920, altura: 1080), em: u); mensagem = "Imagem salva: \(u.lastPathComponent)"; NSWorkspace.shared.activateFileViewerSelecting([u]) }
            catch { mensagem = "Não consegui salvar a imagem: \(error.localizedDescription)" }
        }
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
                mensagem = String(format: "Exportado em %.0f s: %@ (pico do som %.1f dBFS)", Date().timeIntervalSince(inicio), saida.lastPathComponent, r.picoDB)
                // legendas de todas as línguas ao lado do vídeo: video.pt.srt, video.pt.vtt…
                let legs = gravarLegendas(base: saida.deletingPathExtension())
                if !legs.isEmpty { mensagem! += " · \(legs.count / 2) língua(s) em SRT e VTT · " + (legenda.map { "legenda \($0) na imagem" } ?? "sem legenda na imagem") }
                var feitos = [saida]
                do { feitos.append(try await FotoDoVideo.gravarMiniatura(p, pasta: pasta, video: saida)); mensagem = (mensagem ?? "") + " · miniatura em JPG" }
                catch { mensagem = (mensagem ?? "") + " · a miniatura falhou: \(error.localizedDescription)" }
                if let a = r.aviso { mensagem = (mensagem ?? "") + " · " + a }
                if mostrar { NSWorkspace.shared.activateFileViewerSelecting(feitos) }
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
