import EstudioCore
import SwiftUI

/// Painel à direita: propriedades do clipe selecionado, ou da trilha ativa e do projeto.
struct Inspetor: View {
    @EnvironmentObject var e: Estado

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let i = e.tituloSelecionado {
                    PainelTitulo(t: e.projeto.titulos[i])
                } else if let (l, i) = e.legendaSelecionada {
                    PainelLegenda(x: e.projeto.legendas[l].itens[i], lingua: e.projeto.legendas[l].lingua)
                } else if e.selecao == nil, let k = e.narracaoSelecionada {
                    PainelNarracao(k: k, sozinha: true)
                } else if e.grupo.count > 1 {
                    painelGrupo()
                } else if let (i, j) = e.clipeSelecionado {
                    painelClipe(i, j)
                } else {
                    painelProjeto()
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }

    @ViewBuilder func painelClipe(_ i: Int, _ j: Int) -> some View {
        let c = e.projeto.trilhas[i].clipes[j]
        let tr = e.projeto.trilhas[i]
        Text(c.rotulo).font(.headline).lineLimit(2)
        Text(c.arquivo).font(.caption).foregroundStyle(.secondary).lineLimit(3).truncationMode(.middle).textSelection(.enabled)
        Divider()
        Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 8) {
            linha("Início", valor(c.inicio) { v in e.mudar { $0.noClipe(c.id) { $0.inicio = max(0, v) } } })
            linha("Duração", valor(c.duracao) { v in e.mudar { $0.noClipe(c.id) { $0.duracao = max(0.05, v) } } })
            if tipoMidia(c.arquivo) != .imagem { linha("Do arquivo, a partir de", valor(c.de) { v in e.mudar { $0.noClipe(c.id) { $0.de = max(0, v) } } }) }
        }.id(c.id)   // outro clipe, outros campos
        if let k = e.narracaoSelecionada { Divider(); PainelNarracao(k: k).id(e.projeto.narracoes[k].id) }
        else if tr.tipo == .video { Divider(); ConviteNarracao() }
        if tr.tipo == .video {
            Divider()
            PainelPip(c: c)
            if tipoMidia(c.arquivo) == .imagem && c.pip == nil { PainelFoto(c: c) }
            if tipoMidia(c.arquivo) == .imagem { Divider(); Text("Animação").font(.subheadline.bold()); BotaoAnimar(c: c) }
        }
        Divider()
        Text(tr.tipo == .video ? (c.pip == nil ? "Entrada e saída pelo preto" : "Entrada e saída suaves") : "Volume").font(.subheadline.bold())
        if tr.tipo == .audio || (!tr.muda && tipoMidia(c.arquivo) != .imagem) {
            controleDB("Volume do clipe", c.volumeDB) { v in e.arrastar { $0.noClipe(c.id) { $0.volumeDB = v } } }
        }
        controleFade("Entrada", c.fadeEntrada) { v in e.arrastar { $0.noClipe(c.id) { $0.fadeEntrada = v } } }
        controleFade("Saída", c.fadeSaida) { v in e.arrastar { $0.noClipe(c.id) { $0.fadeSaida = v } } }
        if tr.tipo == .video {
            Divider()
            Text("Transição").font(.subheadline.bold())
            let f = Estado.fusao(tr, c)
            Text(Estado.anterior(tr, c) == nil ? "Não há clipe antes deste."
                 : f > 0.01 ? String(format: "Agora: fusão de %.1f s com o clipe anterior.", f) : "Agora: corte seco com o clipe anterior.").font(.caption)
            botoesFusao().disabled(Estado.anterior(tr, c) == nil)
            Text("A fusão estende o clipe anterior por cima do começo deste.").font(.caption).foregroundStyle(.secondary)
        }
        Divider()
        Picker("Trilha", selection: Binding(get: { tr.id }, set: { novo in
            guard let k = e.projeto.trilhas.firstIndex(where: { $0.id == novo }), e.projeto.trilhas[k].tipo == tr.tipo else { return }
            e.mudar { p in for a in p.trilhas.indices { p.trilhas[a].clipes.removeAll { $0.id == c.id } }; if let k = p.trilhas.firstIndex(where: { $0.id == novo }) { p.trilhas[k].clipes.append(c) } }
        })) {
            ForEach(e.projeto.trilhas.filter { $0.tipo == tr.tipo }) { Text($0.nome).tag($0.id) }
        }
        HStack {
            Button("Dividir em dois no cursor") { e.cortarNoCursor() }
            Button("Apagar", role: .destructive) { e.apagarSelecao() }
        }
    }

    func botoesFusao() -> some View {
        HStack {
            Button("Fusão 0,5 s") { e.fusaoComAnterior(0.5) }
            Button("1 s") { e.fusaoComAnterior(1) }
            Button("Corte seco") { e.fusaoComAnterior(0) }
        }
    }

    @ViewBuilder func painelGrupo() -> some View {
        let g = e.grupo
        Text("\(g.count) clipes selecionados").font(.headline)
        Text("De \(relogio(g.first?.clipe.inicio ?? 0)) a \(relogio(g.map(\.clipe.fim).max() ?? 0))").font(.caption).foregroundStyle(.secondary)
        Text("Arraste um deles para mover todos juntos. ⌘clique põe ou tira um clipe do grupo; Esc desfaz a seleção.").font(.caption).foregroundStyle(.secondary)
        if g.contains(where: { $0.trilha.tipo == .video }) {
            Divider()
            Text("Transição de cada um com o anterior").font(.subheadline.bold())
            botoesFusao()
        }
        if !e.fotosSelecionadas.isEmpty { Divider(); PainelGrupoFotos() }
        Divider()
        HStack {
            Button("Duplicar") { e.duplicar() }
            Button("Apagar", role: .destructive) { e.apagarSelecao() }
        }
    }

    @ViewBuilder func painelProjeto() -> some View {
        Text("Projeto").font(.headline)
        TextField("Nome", text: Binding(get: { e.projeto.nome }, set: { v in e.arrastar { $0.nome = v } }))
        Text("\(e.projeto.formato.largura)×\(e.projeto.formato.altura), \(e.projeto.formato.fps) quadros/s · \(relogio(e.projeto.duracao))")
            .font(.caption).foregroundStyle(.secondary)
        if let u = e.url {
            HStack(alignment: .firstTextBaseline) {
                Image(systemName: "folder").foregroundStyle(.secondary)
                Text(Estado.curto(u.deletingLastPathComponent())).font(.caption).lineLimit(2).truncationMode(.middle).textSelection(.enabled)
                Spacer()
                Button("Mostrar") { e.mostrarPasta() }.font(.caption).help("Abrir a pasta do projeto no Finder")
            }
            if !PastaProjeto.eh(u) {
                Button("Juntar tudo numa pasta…") { e.salvar(como: true) }
                    .help("Cria uma pasta com a montagem, as mídias e as legendas. Este projeto e os arquivos originais ficam como estão.")
            }
        } else {
            Text("Ainda não salvo. ⌘S cria a pasta do projeto.").font(.caption).foregroundStyle(.secondary)
        }
        if e.projeto.trilhas.contains(where: { !$0.clipes.isEmpty }) {
            Button("Abertura e fechamento…") { e.folhaCartoes = true }.help("Slide 1 do PowerPoint antes da aula e o último slide depois")
        }
        Divider()
        Text("Trilhas").font(.subheadline.bold())
        ForEach(Array(e.projeto.trilhas.enumerated()), id: \.element.id) { i, t in
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Image(systemName: t.tipo == .video ? "film" : "waveform")
                    TextField("", text: Binding(get: { t.nome }, set: { v in e.arrastar { $0.naTrilha(t.id) { $0.nome = v } } }))
                    Toggle("Muda", isOn: Binding(get: { t.muda }, set: { v in e.mudar { $0.naTrilha(t.id) { $0.muda = v } } }))
                        .toggleStyle(.checkbox).help(t.tipo == .video ? "Esconde a imagem e o som desta trilha" : "Silencia a trilha")
                }
                controleDB("Volume", t.volumeDB) { v in e.arrastar { $0.naTrilha(t.id) { $0.volumeDB = v } } }
            }
            .padding(8)
            .background(RoundedRectangle(cornerRadius: 6).fill(e.trilhaAtiva == t.id ? Color.accentColor.opacity(0.12) : Color.gray.opacity(0.06)))
            .onTapGesture { e.trilhaAtiva = t.id }
        }
        HStack {
            Button("+ Vídeo") { e.adicionarTrilha(.video) }
            Button("+ Áudio") { e.adicionarTrilha(.audio) }
        }
        Divider()
        SecaoNarracoes()
        Divider()
        SecaoLegendasProjeto()
        Divider()
        Text("Importe mídias para a biblioteca (⌘I ou arrastando do Finder) e arraste-as para uma trilha. Um clipe muda de trilha se você o arrastar para cima ou para baixo.")
            .font(.caption).foregroundStyle(.secondary)
    }

    func linha(_ r: String, _ v: some View) -> some View {
        GridRow { Text(r).foregroundStyle(.secondary); v }
    }

    func valor(_ x: Double, _ f: @escaping (Double) -> Void) -> some View {
        CampoSegundos(valor: x, aplicar: f)
    }

    func controleDB(_ r: String, _ v: Double, _ f: @escaping (Double) -> Void) -> some View {
        HStack {
            Text(r).frame(width: 110, alignment: .leading).foregroundStyle(.secondary)
            Slider(value: Binding(get: { max(-40, min(12, v)) }, set: { x in f(x <= -39.9 ? -100 : (abs(x) < 0.4 ? 0 : x)) }), in: -40...12) { ed in if ed { e.comecarArraste() } else { e.terminarArraste() } }
            Text(v <= -40 ? "−∞" : String(format: "%+.1f dB", v)).font(.system(.caption, design: .monospaced)).frame(width: 64, alignment: .trailing)
        }
    }

    func controleFade(_ r: String, _ v: Double, _ f: @escaping (Double) -> Void) -> some View {
        HStack {
            Text(r).frame(width: 110, alignment: .leading).foregroundStyle(.secondary)
            Slider(value: Binding(get: { v }, set: f), in: 0...5, step: 0.1) { ed in if ed { e.comecarArraste() } else { e.terminarArraste() } }
            Text(String(format: "%.1f s", v)).font(.system(.caption, design: .monospaced)).frame(width: 64, alignment: .trailing)
        }
    }
}

/// Campo numérico em segundos que só aplica ao confirmar (Enter ou sair do campo).
/// Precisa de um `.id` do item que mostra: assim o que foi digitado e não confirmado vai para o item antigo, nunca para o seguinte.
struct CampoSegundos: View {
    let valor: Double
    let aplicar: (Double) -> Void
    @StateObject private var texto = Guarda("")
    @StateObject private var pendente = Guarda<String?>(nil)   // digitado e ainda não aplicado
    @FocusState private var foco: Bool

    var body: some View {
        TextField("", text: $texto.v)
            .font(.system(.body, design: .monospaced))
            .frame(width: 100)
            .focused($foco)
            .onAppear { texto.v = String(format: "%.3f", valor) }
            .onChange(of: valor) { _, v in if !foco { texto.v = String(format: "%.3f", v) } }
            .onSubmit { confirmar() }
            .onChange(of: foco) { _, f in if !f { confirmar() } }
            .onChange(of: texto.v) { _, t in if foco { pendente.v = t } }
            .onDisappear { if pendente.v != nil { let c = confirmar; DispatchQueue.main.async { c() } } }   // clicou noutro item com o cursor ainda aqui
    }

    func confirmar() {
        let t = pendente.v; pendente.v = nil
        if let t, let v = Double(t.replacingOccurrences(of: ",", with: ".")), abs(v - valor) > 0.0005 { aplicar(v) }
        else { texto.v = String(format: "%.3f", valor) }
    }
}
