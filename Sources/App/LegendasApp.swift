import AppKit
import EstudioCore
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Estado: legendas

extension Estado {

    /// As legendas da língua que está na linha do tempo e no preview.
    var legendasVistas: Legendas? {
        projeto.legendas.first { $0.lingua == linguaVista } ?? projeto.legendas.first
    }
    var linguaAtual: String? { legendasVistas?.lingua }

    var legendaSelecionada: (l: Int, i: Int)? {
        guard let s = legendaSel, let l = projeto.legendas.firstIndex(where: { $0.lingua == linguaAtual }),
              let i = projeto.legendas[l].itens.firstIndex(where: { $0.id == s }) else { return nil }
        return (l, i)
    }

    /// Muda uma legenda. Edição de texto: várias teclas seguidas viram um só desfazer.
    func mudarLegenda(_ id: String, juntar: Bool = false, _ f: (inout Legenda) -> Void) {
        guard let l = projeto.legendas.firstIndex(where: { $0.lingua == linguaAtual }),
              let i = projeto.legendas[l].itens.firstIndex(where: { $0.id == id }) else { return }
        if !(juntar && edicaoTexto == id) { comecarArraste() }
        edicaoTexto = juntar ? id : nil
        arrastar { p in f(&p.legendas[l].itens[i]); p.legendas[l].ordenar() }
    }

    func importarLegendas() {
        let painel = NSOpenPanel()
        painel.allowsMultipleSelection = true
        painel.allowedContentTypes = [UTType(filenameExtension: "srt") ?? .plainText, UTType(filenameExtension: "vtt") ?? .plainText]
        painel.message = "Legendas (.srt ou .vtt). A língua vem do nome do arquivo, como video.pt.srt"
        guard painel.runModal() == .OK else { return }
        for u in painel.urls { importarLegenda(u) }
    }

    func importarLegenda(_ u: URL) {
        guard let texto = try? String(contentsOf: u, encoding: .utf8) else { mensagem = "Não consegui ler \(u.lastPathComponent)."; return }
        let itens = ArquivoLegenda.lerSRT(texto)
        guard !itens.isEmpty else { mensagem = "\(u.lastPathComponent) não tem legendas que eu reconheça."; return }
        guard let lingua = ArquivoLegenda.lingua(do: u) ?? perguntarLingua(u.lastPathComponent) else { return }
        if projeto.legendas.contains(where: { $0.lingua == lingua }) {
            let a = NSAlert()
            a.messageText = "O projeto já tem legendas em \(lingua). Substituir pelas de \(u.lastPathComponent)?"
            a.addButton(withTitle: "Substituir"); a.addButton(withTitle: "Cancelar")
            guard a.runModal() == .alertFirstButtonReturn else { return }
        }
        mudar { p in
            p.legendas.removeAll { $0.lingua == lingua }
            p.legendas.append(Legendas(lingua: lingua, itens: itens))
        }
        linguaVista = lingua
        mensagem = "\(itens.count) legendas em \(lingua) importadas de \(u.lastPathComponent)."
    }

    func perguntarLingua(_ nome: String) -> String? {
        let a = NSAlert()
        a.messageText = "Em que língua estão as legendas de \(nome)?"
        a.informativeText = "Código curto: pt-BR, en, es…"
        let campo = NSTextField(string: "pt-BR"); campo.frame = NSRect(x: 0, y: 0, width: 120, height: 24)
        a.accessoryView = campo
        a.addButton(withTitle: "Importar"); a.addButton(withTitle: "Cancelar")
        guard a.runModal() == .alertFirstButtonReturn else { return nil }
        let v = campo.stringValue.trimmingCharacters(in: .whitespaces)
        return v.isEmpty ? nil : v
    }

    /// Grava SRT e VTT de cada língua: base.pt.srt, base.pt.vtt…
    @discardableResult func gravarLegendas(base: URL) -> [URL] {
        var feitos: [URL] = []
        for ls in projeto.legendas where !ls.itens.isEmpty {
            let srt = base.appendingPathExtension(ls.lingua).appendingPathExtension("srt")
            let vtt = base.appendingPathExtension(ls.lingua).appendingPathExtension("vtt")
            if (try? ArquivoLegenda.srt(ls.itens).write(to: srt, atomically: true, encoding: .utf8)) != nil { feitos.append(srt) }
            if (try? ArquivoLegenda.vtt(ls.itens).write(to: vtt, atomically: true, encoding: .utf8)) != nil { feitos.append(vtt) }
        }
        return feitos
    }

    /// Escolha que aparece dentro da janela de exportar: que legenda vai desenhada na imagem.
    func escolhaLegenda() -> (NSView, NSPopUpButton) {
        let menu = NSPopUpButton()
        menu.addItem(withTitle: "Nenhuma (só arquivos .srt e .vtt)")
        for ls in projeto.legendas {
            menu.addItem(withTitle: "Fixa em \(ls.lingua)")
            menu.lastItem?.representedObject = ls.lingua
            if ls.lingua == projeto.legendaQueimada { menu.select(menu.lastItem) }
        }
        let linha = NSStackView(views: [NSTextField(labelWithString: "Legenda na imagem:"), menu])
        linha.edgeInsets = NSEdgeInsets(top: 12, left: 20, bottom: 12, right: 20)
        linha.frame = NSRect(origin: .zero, size: linha.fittingSize)
        return (linha, menu)
    }

    func exportarLegendas() {
        guard !projeto.legendas.isEmpty else { mensagem = "O projeto não tem legendas."; return }
        let painel = NSSavePanel()
        painel.nameFieldStringValue = nomeProjeto
        painel.message = "Sai um SRT e um VTT por língua, com este nome (ex.: nome.pt.srt)"
        guard painel.runModal() == .OK, let u = painel.url else { return }
        let feitos = gravarLegendas(base: u.deletingPathExtension())
        mensagem = "\(feitos.count) arquivos de legenda gravados."
        if let f = feitos.first { NSWorkspace.shared.activateFileViewerSelecting([f]) }
    }

    /// Nova legenda no cursor: 2 s, ou até a próxima.
    func novaLegenda() {
        let lingua = linguaAtual ?? "pt-BR"
        let t = cabeca
        let lista = projeto.legendas.first { $0.lingua == lingua }?.itens ?? []
        if lista.contains(where: { $0.inicio <= t && t < $0.fim }) { mensagem = "Já há uma legenda no cursor."; return }
        let proxima = lista.first { $0.inicio > t }?.inicio ?? .infinity
        let nova = Legenda(inicio: t, fim: min(t + 2, proxima), texto: "Nova legenda")
        mudar { p in
            if let l = p.legendas.firstIndex(where: { $0.lingua == lingua }) { p.legendas[l].itens.append(nova); p.legendas[l].ordenar() }
            else { p.legendas.append(Legendas(lingua: lingua, itens: [nova])) }
        }
        linguaVista = lingua
        legendaSel = nova.id
    }

    func apagarLegenda() {
        guard let (l, i) = legendaSelecionada else { return }
        mudar { $0.legendas[l].itens.remove(at: i) }
        legendaSel = nil
    }

    func apagarLingua(_ lingua: String) {
        let a = NSAlert()
        a.messageText = "Tirar do projeto as legendas em \(lingua)?"
        a.informativeText = "Dá para desfazer com ⌘Z. Os arquivos .srt já gravados não são apagados."
        a.addButton(withTitle: "Tirar"); a.addButton(withTitle: "Cancelar")
        guard a.runModal() == .alertFirstButtonReturn else { return }
        mudar { p in
            p.legendas.removeAll { $0.lingua == lingua }
            if p.legendaQueimada == lingua { p.legendaQueimada = nil }
        }
        if linguaVista == lingua { linguaVista = projeto.legendas.first?.lingua }
        legendaSel = nil
    }
}

// MARK: - Linha do tempo

let corLegenda = Color(red: 0.85, green: 0.65, blue: 0.20)

struct CabecalhoLegendas: View {
    @EnvironmentObject var e: Estado
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "captions.bubble").foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Menu {
                    ForEach(e.projeto.legendas, id: \.lingua) { ls in
                        Button("\(ls.lingua)  (\(ls.itens.count))") { e.linguaVista = ls.lingua; e.legendaSel = nil }
                    }
                } label: { Text("Legendas " + (e.linguaAtual ?? "")).font(.callout) }
                .menuStyle(.borderlessButton).fixedSize()
                .help("Língua mostrada na linha do tempo e no preview")
                Text(e.projeto.legendaQueimada == e.linguaAtual ? "no vídeo exportado" : "só em arquivo SRT/VTT")
                    .font(.caption2).foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(.horizontal, 8)
        .frame(height: alturaTrilha)
        .background(Color(nsColor: .controlBackgroundColor))
        .overlay(alignment: .bottom) { Divider() }
        .contextMenu { MenuLegendas() }
    }
}

struct MenuLegendas: View {
    @EnvironmentObject var e: Estado
    var body: some View {
        Button("Nova legenda no cursor") { e.novaLegenda() }
        Button("Gerar legendas da fala…") { e.folhaFala = true }.disabled(e.transcrevendo != nil)
        Button("Corrigir nomes…") { e.abrirNomes() }.disabled(e.projeto.legendas.isEmpty)
        Button("Traduzir legendas…") { e.folhaTraducao = true }.disabled(e.projeto.legendas.isEmpty || e.traduzindo != nil)
        Button("Revisar tradução…") { e.abrirRevisao() }.disabled(e.projeto.legendas.count < 2)
        Button("Importar legendas (.srt)…") { e.importarLegendas() }
        Button("Exportar legendas (SRT e VTT)…") { e.exportarLegendas() }.disabled(e.projeto.legendas.isEmpty)
    }
}

struct FaixaLegendas: View {
    @EnvironmentObject var e: Estado
    let largura: CGFloat
    var body: some View {
        ZStack(alignment: .topLeading) {
            Rectangle().fill(Color.clear).contentShape(Rectangle())
                .onTapGesture(coordinateSpace: .named("legendas")) { p in
                    e.soltarFoco(); e.legendaSel = nil; e.player.pause(); e.irPara(Double(p.x) / e.zoom)
                }
            if let ls = e.legendasVistas {
                ForEach(ls.itens) { l in BlocoLegenda(legenda: l) }
            }
        }
        .frame(width: largura, height: alturaTrilha)
        .coordinateSpace(name: "legendas")
        .overlay(alignment: .bottom) { Divider() }
        .contextMenu { MenuLegendas() }
    }
}

struct BlocoLegenda: View {
    @EnvironmentObject var e: Estado
    let legenda: Legenda
    @StateObject private var original = Guarda<Legenda?>(nil)
    @StateObject private var pegada = Guarda<Pegada>(.mover)

    var body: some View {
        let w = max(2, CGFloat(legenda.duracao * e.zoom))
        let sel = e.legendaSel == legenda.id
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 4).fill(corLegenda.opacity(0.85))
            if w > 20 {
                Text(legenda.texto.replacingOccurrences(of: "\n", with: " / "))
                    .font(.system(size: 10)).foregroundStyle(.black.opacity(0.85))
                    .lineLimit(3).padding(.horizontal, 4).padding(.vertical, 3)
            }
            RoundedRectangle(cornerRadius: 4).strokeBorder(sel ? Color.white : Color.black.opacity(0.35), lineWidth: sel ? 2.5 : 1)
        }
        .frame(width: w, height: alturaTrilha - 6)
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .contentShape(Rectangle())
        .offset(x: CGFloat(legenda.inicio * e.zoom), y: 3)
        .gesture(arraste(w))
        .onTapGesture(coordinateSpace: .named("legendas")) { p in
            e.soltarFoco(); e.legendaSel = legenda.id; e.player.pause(); e.irPara(Double(p.x) / e.zoom)
        }
        .help("\(legenda.texto)\n\(relogio(legenda.inicio)) – \(relogio(legenda.fim))")
        .overlay(alignment: .topLeading) {
            if legenda.posicao == .alto, w > 16 {
                Image(systemName: "arrow.up.to.line").font(.system(size: 9, weight: .bold)).foregroundStyle(.white)
                    .padding(2).background(Color.black.opacity(0.6)).clipShape(RoundedRectangle(cornerRadius: 3))
                    .offset(x: CGFloat(legenda.fim * e.zoom) - 17, y: alturaTrilha - 19).allowsHitTesting(false)
            }
        }
        .contextMenu {
            Button(legenda.posicao == .alto ? "Pôr embaixo da tela" : "Pôr no alto da tela") {
                e.mudarLegenda(legenda.id) { $0.posicao = $0.posicao == .alto ? .baixo : .alto }
            }
            Button("Apagar legenda") { e.legendaSel = legenda.id; e.apagarLegenda() }
            Divider()
            MenuLegendas()
        }
    }

    func arraste(_ w: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: .named("legendas"))
            .onChanged { g in
                if original.v == nil {
                    original.v = legenda
                    let local = g.startLocation.x - CGFloat(legenda.inicio * e.zoom)
                    pegada.v = local < 6 ? .pontaEsquerda : (local > w - 6 ? .pontaDireita : .mover)
                    e.soltarFoco(); e.legendaSel = legenda.id
                    e.comecarArraste()
                }
                guard let o = original.v, let l = e.projeto.legendas.firstIndex(where: { $0.lingua == e.linguaAtual }),
                      let i = e.projeto.legendas[l].itens.firstIndex(where: { $0.id == legenda.id }) else { return }
                let dt = Double(g.translation.width) / e.zoom
                e.arrastar { p in
                    var x = p.legendas[l].itens[i]
                    switch pegada.v {
                    case .mover: x.inicio = max(0, ima(o.inicio + dt)); x.fim = x.inicio + o.duracao
                    case .pontaEsquerda: x.inicio = min(o.fim - 0.2, max(0, ima(o.inicio + dt)))
                    case .pontaDireita: x.fim = max(o.inicio + 0.2, ima(o.fim + dt))
                    }
                    p.legendas[l].itens[i] = x
                }
            }
            .onEnded { _ in
                original.v = nil
                if let l = e.projeto.legendas.firstIndex(where: { $0.lingua == e.linguaAtual }) { e.arrastar { $0.legendas[l].ordenar() } }
            }
    }

    /// Gruda no cursor, nos marcadores e nas pontas das outras legendas.
    func ima(_ t: Double) -> Double {
        var alvos = [e.cabeca] + e.projeto.marcadores
        for x in e.legendasVistas?.itens ?? [] where x.id != legenda.id { alvos.append(x.inicio); alvos.append(x.fim) }
        let tol = 6 / e.zoom
        return alvos.first { abs($0 - t) < tol } ?? t
    }
}

// MARK: - Preview

/// A legenda do cursor desenhada por cima do player, igual à do vídeo exportado.
struct SobreLegenda: View {
    @EnvironmentObject var e: Estado
    @StateObject private var cache = Guarda<(String, PosicaoLegenda, CGImage)?>(nil)

    var body: some View {
        let atual = e.legendasVistas?.legenda(em: e.cabeca)
        GeometryReader { g in
            if let atual, let img = imagem(atual.texto, atual.posicao) {
                let f = e.projeto.formato
                let escala = min(g.size.width / CGFloat(f.largura), g.size.height / CGFloat(f.altura))
                let w = CGFloat(f.largura) * escala, h = CGFloat(f.altura) * escala
                Image(decorative: img, scale: 1).resizable().frame(width: w, height: h)
                    .position(x: g.size.width / 2, y: g.size.height / 2)
            }
        }
        .allowsHitTesting(false)
    }

    func imagem(_ texto: String, _ pos: PosicaoLegenda) -> CGImage? {
        if let c = cache.v, c.0 == texto, c.1 == pos { return c.2 }
        guard let img = DesenhoLegenda.imagem(texto, posicao: pos, largura: e.projeto.formato.largura, altura: e.projeto.formato.altura) else { return nil }
        DispatchQueue.main.async { cache.v = (texto, pos, img) }
        return img
    }
}

// MARK: - Inspetor

struct PainelLegenda: View {
    @EnvironmentObject var e: Estado
    let x: Legenda, lingua: String

    var body: some View {
        Text("Legenda · \(lingua)").font(.headline)
        CampoTexto(ler: { e.projeto.legendas.lazy.flatMap(\.itens).first { $0.id == x.id }?.texto ?? "" }, gravar: { v in e.mudarLegenda(x.id, juntar: true) { $0.texto = v } })
            .id(x.id)
            .frame(height: 70)
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.secondary.opacity(0.3)))
        Text("Até duas linhas. Enter quebra a linha.").font(.caption).foregroundStyle(.secondary)
        Picker("Posição", selection: Binding(get: { x.posicao }, set: { v in e.mudarLegenda(x.id) { $0.posicao = v } })) {
            Text("Embaixo").tag(PosicaoLegenda.baixo)
            Text("No alto").tag(PosicaoLegenda.alto)
        }.pickerStyle(.segmented)
        Divider()
        Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 8) {
            GridRow { Text("Início").foregroundStyle(.secondary); CampoSegundos(valor: x.inicio) { v in e.mudarLegenda(x.id) { $0.inicio = max(0, min(v, $0.fim - 0.2)) } } }
            GridRow { Text("Fim").foregroundStyle(.secondary); CampoSegundos(valor: x.fim) { v in e.mudarLegenda(x.id) { $0.fim = max(v, $0.inicio + 0.2) } } }
            GridRow { Text("Duração").foregroundStyle(.secondary); Text(String(format: "%.2f s", x.duracao)).font(.system(.body, design: .monospaced)) }
        }.id(x.id)
        HStack {
            Button("Início no cursor") { e.mudarLegenda(x.id) { $0.inicio = min(e.cabeca, $0.fim - 0.2) } }
            Button("Fim no cursor") { e.mudarLegenda(x.id) { $0.fim = max(e.cabeca, $0.inicio + 0.2) } }
        }
        Button("Apagar legenda", role: .destructive) { e.apagarLegenda() }
    }
}

struct SecaoLegendasProjeto: View {
    @EnvironmentObject var e: Estado
    var body: some View {
        Text("Legendas").font(.subheadline.bold())
        if e.projeto.legendas.isEmpty {
            Text("Nenhuma. Gere a partir da fala, importe um .srt ou crie uma no cursor.").font(.caption).foregroundStyle(.secondary)
        }
        ForEach(e.projeto.legendas, id: \.lingua) { ls in
            HStack {
                Button { e.linguaVista = ls.lingua } label: {
                    Image(systemName: e.linguaAtual == ls.lingua ? "eye.fill" : "eye").foregroundStyle(e.linguaAtual == ls.lingua ? Color.accentColor : .secondary)
                }.buttonStyle(.borderless).help("Mostrar esta língua na linha do tempo e no preview")
                Text(ls.lingua).font(.system(.body, design: .monospaced))
                Text("\(ls.itens.count) legendas").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button { e.apagarLingua(ls.lingua) } label: { Image(systemName: "trash") }.buttonStyle(.borderless).help("Tirar esta língua do projeto")
            }
        }
        if !e.projeto.legendas.isEmpty {
            Picker("No vídeo", selection: Binding(get: { e.projeto.legendaQueimada ?? "" }, set: { v in e.mudar { $0.legendaQueimada = v.isEmpty ? nil : v } })) {
                Text("Nenhuma (só arquivos)").tag("")
                ForEach(e.projeto.legendas, id: \.lingua) { Text($0.lingua).tag($0.lingua) }
            }
            .help("Língua desenhada na imagem do vídeo exportado. Os arquivos SRT e VTT de todas as línguas saem junto com o vídeo.")
        }
        Button { e.folhaFala = true } label: { Label("Gerar da fala…", systemImage: "waveform.badge.mic") }.disabled(e.transcrevendo != nil)
        if !e.projeto.legendas.isEmpty {
            Button { e.abrirNomes() } label: { Label("Corrigir nomes…", systemImage: "textformat.abc.dottedunderline") }.help("Nomes e siglas que saíram escritos pelo som")
            HStack {
                Button { e.folhaTraducao = true } label: { Label("Traduzir…", systemImage: "character.bubble") }.disabled(e.traduzindo != nil)
                Button("Revisar…") { e.abrirRevisao() }.disabled(e.projeto.legendas.count < 2).help("Original e tradução lado a lado")
            }
        }
        HStack {
            Button("Importar .srt…") { e.importarLegendas() }
            Button("Nova no cursor") { e.novaLegenda() }
            Button("Exportar…") { e.exportarLegendas() }.disabled(e.projeto.legendas.isEmpty)
        }
    }
}
