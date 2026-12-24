import AVKit
import EstudioCore
import SwiftUI

struct JanelaPrincipal: View {
    @EnvironmentObject var e: Estado

    var body: some View {
        VSplitView {
            HSplitView {
                Biblioteca()
                    .frame(minWidth: 180, idealWidth: 240, maxWidth: 420)
                VStack(spacing: 0) {
                    Player(player: e.telaCheia ? nil : e.player)
                        .background(Color.black)
                        .overlay { SobrePip() }
                        .overlay { SobreTitulos() }
                        .overlay { SobreLegenda() }
                    Transporte()
                }
                .frame(minWidth: 560, minHeight: 300)
                Inspetor()
                    .frame(minWidth: 260, idealWidth: 300, maxWidth: 380)
            }
            .frame(minHeight: 320)
            LinhaDoTempo()
                .frame(minHeight: 200, idealHeight: 300)
        }
        .sheet(isPresented: $e.telaInicio) { TelaInicio().environmentObject(e) }
        .sheet(isPresented: $e.folhaFala) { FolhaFala().environmentObject(e) }
        .sheet(isPresented: $e.folhaCartoes) { FolhaCartoes().environmentObject(e) }
        .sheet(isPresented: $e.folhaPreparar) { FolhaPreparar().environmentObject(e) }
        .sheet(isPresented: $e.folhaVozes) { FolhaVozes().environmentObject(e) }
        .sheet(isPresented: $e.folhaTrocarVoz) { FolhaTrocarVoz().environmentObject(e) }
        .sheet(isPresented: $e.folhaVersao) { FolhaVersao().environmentObject(e) }
        .sheet(isPresented: $e.folhaTraducao) { FolhaTraducao().environmentObject(e) }
        .navigationTitle(e.nomeProjeto + (e.modificado ? " — editado" : ""))
        .onDrop(of: [.fileURL], isTargeted: nil) { itens in
            Task {
                var urls: [URL] = []
                for i in itens {
                    if let u = try? await i.loadItem(forTypeIdentifier: "public.file-url") as? Data, let url = URL(dataRepresentation: u, relativeTo: nil) { urls.append(url) }
                }
                // projeto.json abre o projeto; outras mídias vão para a biblioteca
                if let j = urls.first(where: { $0.pathExtension == "json" || FileManager.default.fileExists(atPath: $0.appendingPathComponent("projeto.json").path) }) { if e.confirmarDescarte() { e.abrir(j) } } else { await e.importar(urls) }
            }
            return true
        }
    }
}

struct Player: NSViewRepresentable {
    let player: AVPlayer?
    func makeNSView(context: Context) -> AVPlayerView {
        let v = AVPlayerView()
        v.player = player
        v.controlsStyle = .none
        v.videoGravity = .resizeAspect
        v.allowsVideoFrameAnalysis = false      // sem o botão de texto ao vivo por cima dos títulos
        Telas.preparar(v)
        return v
    }
    func updateNSView(_ v: AVPlayerView, context: Context) { if v.player !== player { v.player = player } }
}

/// Tempo como m:ss.qq (qq = quadro dentro do segundo).
func relogio(_ t: Double, fps: Int = 30) -> String {
    let t = max(0, t)
    let m = Int(t) / 60, s = Int(t) % 60, q = Int((t - floor(t)) * Double(fps))
    return String(format: "%d:%02d.%02d", m, s, q)
}

struct Transporte: View {
    @EnvironmentObject var e: Estado

    /// `curto`: os que têm tecla conhecida ficam só com o ícone, para sobrar lugar para os nomes dos outros.
    func botoes(curto: Bool = false) -> some View {
        HStack(spacing: 9) {
            Button { e.irPara(0) } label: { Image(systemName: "backward.end.fill") }.help("Início (Home)")
            Button { e.tocarPausar() } label: { Image(systemName: e.tocando ? "pause.fill" : "play.fill").frame(width: 18) }.help("Tocar ou pausar (espaço)")
            Button { e.player.pause(); e.irPara(e.projeto.duracao) } label: { Image(systemName: "forward.end.fill") }.help("Fim (End)")
            Text(relogio(e.cabeca, fps: e.projeto.formato.fps) + "  /  " + relogio(e.projeto.duracao, fps: e.projeto.formato.fps))
                .font(.system(.body, design: .monospaced)).lineLimit(1).fixedSize()
            Divider().frame(height: 16)
            Button { e.cortarNoCursor() } label: { if curto { Image(systemName: "scissors") } else { Label("Dividir", systemImage: "scissors") } }.help("Dividir o clipe em dois, no ponto do cursor vermelho (⌘B)")
            Button { e.marcarNoCursor() } label: { if curto { Image(systemName: "flag") } else { Label("Marcar", systemImage: "flag") } }.help("Pôr ou tirar um marcador no cursor (M). ⌥← e ⌥→ pulam entre marcadores")
            Button { e.apagarSelecao() } label: { if curto { Image(systemName: "trash") } else { Label("Apagar", systemImage: "trash") } }.help("Apagar o clipe selecionado (Delete)").disabled(e.selecao == nil && e.tituloSel == nil && e.legendaSel == nil)
            Button { e.fusaoComAnterior(0.5) } label: { if curto { Image(systemName: "square.on.square") } else { Label("Fusão", systemImage: "square.on.square") } }.help("Fusão de 0,5 s com o clipe anterior (⌘T)").disabled(e.selecao == nil)
            Menu { MenuTitulos() } label: { Label("Título", systemImage: "textformat") }.menuStyle(.borderlessButton).fixedSize().help("Pôr um texto na tela")
            Button { e.novaNarracao() } label: { Label("Narração", systemImage: "text.bubble") }.help("Escrever um texto para ser falado: na imagem selecionada ou a partir do cursor")
            Button { e.abrirRoteiro() } label: { Label("Roteiro", systemImage: "list.bullet.rectangle") }.help("Todos os slides e imagens lado a lado com a narração (⌘R)")
            Button { e.desfazerUltima() } label: { Image(systemName: "arrow.uturn.backward") }.help("Desfazer (⌘Z)").disabled(!e.podeDesfazer)
            Button { e.alternarTelaCheia() } label: { Image(systemName: "arrow.up.left.and.arrow.down.right") }.help("Assistir em tela cheia (F)").disabled(e.projeto.duracao == 0)
            Button { e.zoom = max(e.zoom / 1.5, 1) } label: { Image(systemName: "minus.magnifyingglass") }.help("Afastar (−)")
            Button { e.zoom = min(e.zoom * 1.5, 400) } label: { Image(systemName: "plus.magnifyingglass") }.help("Aproximar (+)")
        }
    }

    var body: some View {
        VStack(spacing: 4) {
        // com pouco espaço, os botões ficam só com o ícone (o nome aparece ao parar o mouse)
        ViewThatFits(in: .horizontal) {
            botoes().labelStyle(.titleAndIcon).fixedSize()
            botoes(curto: true).labelStyle(.titleAndIcon).fixedSize()
            botoes().labelStyle(.iconOnly).fixedSize()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // linha própria para o aviso: não espreme os botões nem corta o texto
        HStack(spacing: 8) {
            if let f = e.exportando {
                ProgressView(value: f).frame(width: 160)
                Text("exportando \(Int(f * 100))%").font(.caption)
            } else if let f = e.transcrevendo {
                ProgressView(value: f).frame(width: 160)
                Text("ouvindo a fala \(Int(f * 100))%").font(.caption)
                Button("Cancelar") { e.tarefaFala?.cancel() }.font(.caption)
            } else if let (f, etapa) = e.narrando {
                ProgressView(value: f).frame(width: 160)
                Text("\(etapa) \(Int(f * 100))%").font(.caption)
                Button("Cancelar") { e.tarefaNarracao?.cancel() }.font(.caption)
            } else if let f = e.traduzindo {
                ProgressView(value: f).frame(width: 160)
                Text("traduzindo \(Int(f * 100))%").font(.caption)
                Button("Cancelar") { e.tarefaTraducao?.cancel() }.font(.caption)
            } else if let m = e.mensagem {
                Text(m).font(.caption).foregroundStyle(.secondary).lineLimit(2).help(m)
                Button { e.mensagem = nil } label: { Image(systemName: "xmark.circle.fill") }.buttonStyle(.plain).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .frame(minHeight: 18)
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, 12).padding(.vertical, 6)
        .background(Color(nsColor: .windowBackgroundColor))
    }
}
