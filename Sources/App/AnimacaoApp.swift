import AppKit
import EstudioCore
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Ações

extension Estado {
    func clipe(_ id: String?) -> Clipe? { id.flatMap { i in projeto.trilhas.lazy.flatMap(\.clipes).first { $0.id == i } } }

    /// O PowerPoint do projeto. Projetos antigos não guardavam o caminho: pergunta uma vez.
    func acharPptx(perguntar: Bool = true) -> URL? {
        if let a = projeto.apresentacao, FileManager.default.fileExists(atPath: a) { return URL(fileURLWithPath: a) }
        guard perguntar else { return nil }
        let painel = NSOpenPanel()
        painel.allowedContentTypes = ["pptx", "ppsx", "pptm"].compactMap { UTType(filenameExtension: $0) }
        painel.message = "Escolha o PowerPoint destes slides, para o app achar as caixas e as setas"
        painel.prompt = "Usar este"
        guard painel.runModal() == .OK, let u = painel.url else { return nil }
        arrastar { $0.apresentacao = u.path }
        return u
    }

    func lerFolhas(_ u: URL) async throws -> [FolhaSlide] {
        let k = u.path + "\((try? FileManager.default.attributesOfItem(atPath: u.path)[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0)"
        if let (a, f) = folhas, a == k { return f }
        let f = try await Animador.ler(u); folhas = (k, f); return f
    }

    /// O slide de um clipe: pelo número interno ou, em projetos antigos, pelo número no nome da imagem.
    func folha(_ c: Clipe, _ fs: [FolhaSlide]) -> FolhaSlide? {
        if let s = c.slide { return fs.first { $0.id == s } }
        let n = (c.arquivo as NSString).lastPathComponent
        guard let r = n.range(of: #"slide \d+"#, options: .regularExpression), let k = Int(n[r].dropFirst(6)) else { return nil }
        let v = fs.filter { !$0.oculto }
        return v.indices.contains(k - 1) ? v[k - 1] : nil
    }

    /// Sugere e prepara a animação dos slides dados. Cada grupo entra no projeto quando fica pronto.
    func animar(_ ids: [String]) {
        guard tarefaNarracao == nil else { return }
        let alvo = imagensDoRoteiro.filter { ids.contains($0.id) && tipoMidia($0.arquivo) == .imagem }
        guard !alvo.isEmpty else { return }
        guard let u = acharPptx() else { mensagem = "Sem o PowerPoint, marque as partes do slide à mão na janela Animação."; return }
        narrando = (0, "lendo as partes dos slides"); mensagem = nil
        let um = alvo.count == 1
        tarefaNarracao = Task {
            defer { narrando = nil; tarefaNarracao = nil }
            var feitos = 0, vazios = 0, outros = 0, desfazerDepois = -1
            func fim(_ s: String) -> String {
                var r = s.isEmpty ? [] : [s]
                if feitos > 0 { r.append("\(feitos) slide\(feitos > 1 ? "s animados" : " animado"). Confira em Ver; ⌘Z desfaz.") }
                if vazios > 0 { r.append(um ? "Não achei neste slide partes de que a fala trate. Marque-as à mão." : "\(vazios) sem partes para animar.") }
                if outros > 0 { r.append("\(outros) não combina\(outros > 1 ? "m" : "") com o PowerPoint: use Atualizar slides antes.") }
                return r.joined(separator: " ")
            }
            do {
                let fs = try await lerFolhas(u)
                let modelos = await Assistente.disponiveis(), id = UserDefaults.standard.string(forKey: "rascunhoModelo")
                let modelo = modelos.first { $0.id == id } ?? modelos.first
                for i in stride(from: 0, to: alvo.count, by: 8) {
                    let parte = Array(alvo[i..<min(alvo.count, i + 8)]); var pedidos: [Animador.Pedido] = []
                    for (k, c) in parte.enumerated() {
                        if narrando != nil { narrando = (Double(i + k) / Double(alvo.count), um ? "combinando com a fala" : "slide \(i + k + 1) de \(alvo.count)") }
                        guard let c = clipe(c.id), let f = folha(c, fs) else { outros += 1; continue }
                        let olha = f.temFiguras && modelo?.visao == false ? modelos.first(where: \.visao) ?? modelo : modelo
                        let ps = try await Animador.sugerir(f, texto: projeto.narracao(doClipe: c)?.texto ?? "", imagem: projeto.url(de: c, pasta: pasta), com: olha)
                        try Task.checkCancellation()
                        if ps.isEmpty { vazios += 1; continue }
                        pedidos.append(pedido(c, f.id, ps))
                    }
                    guard !pedidos.isEmpty else { continue }
                    if narrando != nil { narrando = (Double(i + parte.count) / Double(alvo.count) * 0.97, "preparando as partes") }
                    let r = try await Animador.preparar(pedidos, pptx: u, folhas: fs, destino: pastaDasVozes, limpar: true) { _ in }
                    try Task.checkCancellation()
                    if desfazer.count != desfazerDepois { comecarArraste() }
                    desfazerDepois = desfazer.count; edicaoTexto = nil
                    arrastar { p in
                        for x in r where !x.semSlide && !x.passos.isEmpty {
                            guard let (a, b) = p.lugar(x.clipe) else { continue }
                            var n = p.trilhas[a].clipes[b].animacao ?? Animacao(); n.passos = relativos(x.passos)
                            p.trilhas[a].clipes[b].animacao = n; p.trilhas[a].clipes[b].slide = pedidos.first { $0.clipe == x.clipe }?.slide
                            feitos += 1
                        }
                    }
                    outros += r.filter(\.semSlide).count; vazios += r.filter { !$0.semSlide && $0.passos.isEmpty }.count
                    terminarArraste()
                }
                mensagem = fim("")
            } catch { mensagem = fim(Task.isCancelled || error is CancellationError ? "Parei de animar." : error.localizedDescription) }
        }
    }

    func pedido(_ c: Clipe, _ slide: Int, _ ps: [PassoAnimado]) -> Animador.Pedido {
        var x = c, a = Animacao(); a.passos = ps; x.animacao = a
        return .init(clipe: c.id, slide: slide, imagem: projeto.url(de: c, pasta: pasta), passos: ps, instantes: projeto.instantes(x))
    }

    /// Se a ordem das partes mudou (outra palavra, outro texto, um desfazer), refaz o que se vê por trás delas.
    func conferirAnimacoes() {
        let v = projeto.trilhas.flatMap(\.clipes).filter { projeto.fundosVelhos($0) }.map(\.id)
        if !v.isEmpty { completarAnimacoes(v) }
    }

    func relativos(_ ps: [PassoAnimado]) -> [PassoAnimado] {
        ps.map { p in var p = p; if let f = p.fundo, f.hasPrefix("/") { p.fundo = caminho(URL(fileURLWithPath: f)) }; return p }
    }

    func mudarAnimacao(_ id: String, _ f: (inout Animacao) -> Void) {
        mudar { p in
            guard let (i, j) = p.lugar(id) else { return }
            var a = p.trilhas[i].clipes[j].animacao ?? Animacao(); f(&a)
            p.trilhas[i].clipes[j].animacao = a.passos.isEmpty ? nil : a
        }
    }

    /// Refaz os fundos dos slides dados. Não conta como uma mudança para desfazer.
    func completarAnimacoes(_ ids: [String]) {
        completando?.cancel()
        completando = Task {
            repeat { try? await Task.sleep(for: .milliseconds(250)); if Task.isCancelled { return } } while tarefaNarracao != nil
            do {
                let u = acharPptx(perguntar: false), fs = u == nil ? [] : try await lerFolhas(u!)
                var ps: [Animador.Pedido] = []
                for id in ids {
                    guard let c = clipe(id), let a = c.animacao, projeto.fundosVelhos(c) else { continue }
                    // sem o PowerPoint por perto, fica o que já estava pronto
                    if u == nil && a.passos.contains(where: { !$0.formas.isEmpty && $0.fundo != nil }) { continue }
                    ps.append(.init(clipe: id, slide: folha(c, fs)?.id, imagem: projeto.url(de: c, pasta: pasta), passos: a.passos, instantes: projeto.instantes(c)))
                }
                guard !ps.isEmpty else { return }
                let r = try await Animador.preparar(ps, pptx: u, folhas: fs, destino: pastaDasVozes) { _ in }
                guard !Task.isCancelled else { return }
                arrastar { p in
                    for x in r {
                        guard let (i, j) = p.lugar(x.clipe), let agora = p.trilhas[i].clipes[j].animacao else { continue }
                        let novos = Dictionary(relativos(x.passos).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
                        for k in agora.passos.indices { if let n = novos[agora.passos[k].id] {
                            p.trilhas[i].clipes[j].animacao!.passos[k].fundo = n.fundo; p.trilhas[i].clipes[j].animacao!.passos[k].lugarFundo = n.lugarFundo; p.trilhas[i].clipes[j].animacao!.passos[k].escondidos = n.escondidos
                        } }
                    }
                }
            } catch { if !(error is CancellationError), !Task.isCancelled { mensagem = error.localizedDescription } }
        }
    }

    /// Depois de trocar a imagem de um slide: procura as mesmas formas no PowerPoint novo e refaz os lugares.
    func reverAnimacoes(_ ids: [String], _ u: URL) async {
        guard !ids.isEmpty, let fs = try? await lerFolhas(u) else { return }
        var pedidos: [Animador.Pedido] = []
        for id in ids {
            guard let c = clipe(id), let a = c.animacao, let f = folha(c, fs) else { continue }
            let ps = a.passos.compactMap { p -> PassoAnimado? in
                var p = p; p.fundo = nil; p.lugarFundo = nil
                if p.formas.isEmpty { return p }
                let bs = f.blocos.filter { b in b.ids.contains { p.formas.contains($0) } }
                guard let b0 = bs.first else { return nil }
                let r = bs.dropFirst().reduce(b0.area.rect) { $0.union($1.area.rect) }
                p.area = Area(x: r.minX, y: r.minY, w: r.width, h: r.height); return p
            }
            pedidos.append(pedido(c, f.id, ps))
        }
        guard let r = try? await Animador.preparar(pedidos, pptx: u, folhas: fs, destino: pastaDasVozes, progresso: { _ in }) else { return }
        arrastar { p in
            for x in r { guard let (i, j) = p.lugar(x.clipe) else { continue }; if x.passos.isEmpty { p.trilhas[i].clipes[j].animacao = nil } else { p.trilhas[i].clipes[j].animacao?.passos = relativos(x.passos) } }
        }
    }

    func abrirAnimacao(_ id: String) {
        animando = id; selecao = id
        if let c = clipe(id), !(c.inicio...c.fim).contains(cabeca) { irPara(c.inicio) }
        if let w = janelaAnimacao { w.makeKeyAndOrderFront(nil); return }
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1120, height: 720), styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
        w.title = "Animação do slide"; w.isReleasedWhenClosed = false
        w.contentView = NSHostingView(rootView: EditorAnimacao().environmentObject(self))
        w.center(); w.makeKeyAndOrderFront(nil); janelaAnimacao = w
    }

    func verAnimacao(_ c: Clipe) { irPara(c.inicio); player.play() }
}

extension Projeto {
    func lugar(_ id: String) -> (Int, Int)? {
        for i in trilhas.indices { if let j = trilhas[i].clipes.firstIndex(where: { $0.id == id }) { return (i, j) } }
        return nil
    }
}

// MARK: - Botões

/// Animar um slide só: no Roteiro e no painel da direita.
struct BotaoAnimar: View {
    @EnvironmentObject var e: Estado
    let c: Clipe
    var body: some View {
        if let a = c.animacao, !a.passos.isEmpty {
            Button { e.abrirAnimacao(c.id) } label: { Label("Animação (\(a.passos.count))", systemImage: "wand.and.stars") }.help("Ver e ajustar o que aparece, em que palavra, e a bolinha")
        } else {
            Menu {
                Button("Animar com a fala") { e.animar([c.id]) }
                Button("Marcar as partes à mão…") { e.abrirAnimacao(c.id) }
            } label: { Label("Animar", systemImage: "wand.and.stars") } primaryAction: { e.animar([c.id]) }
                .fixedSize().disabled(e.narrando != nil).help("As caixas deste slide aparecem quando a fala chega nelas")
        }
    }
}

struct BotaoAnimarTodos: View {
    @EnvironmentObject var e: Estado
    var body: some View {
        let imagens = e.imagensDoRoteiro.filter { tipoMidia($0.arquivo) == .imagem }, faltam = imagens.filter { $0.animacao == nil }
        Menu {
            Button("Animar os que faltam (\(faltam.count))") { e.animar(faltam.map(\.id)) }.disabled(faltam.isEmpty)
            Button("Refazer todos…") {
                let a = NSAlert(); a.messageText = "Refazer a animação de todos os slides?"; a.informativeText = "Os ajustes que você fez nas animações serão trocados. ⌘Z desfaz."
                a.addButton(withTitle: "Refazer"); a.addButton(withTitle: "Cancelar")
                if a.runModal() == .alertFirstButtonReturn { e.animar(imagens.map(\.id)) }
            }.disabled(faltam.count == imagens.count)
            Divider()
            Button("Tirar todas as animações") { e.mudar { p in for i in p.trilhas.indices { for j in p.trilhas[i].clipes.indices { p.trilhas[i].clipes[j].animacao = nil } } } }.disabled(faltam.count == imagens.count)
        } label: { Label("Animar todos…", systemImage: "wand.and.stars") }
            .fixedSize().disabled(e.narrando != nil).help("As caixas aparecem e a bolinha anda conforme a fala, em todos os slides")
    }
}

// MARK: - Janela

struct EditorAnimacao: View {
    @EnvironmentObject var e: Estado
    @StateObject private var sel = Guarda<String?>(nil)
    @StateObject private var folha = Guarda<FolhaSlide?>(nil)
    @StateObject private var imagem = Guarda<(String, NSImage)?>(nil)

    var body: some View {
        if let c = e.clipe(e.animando) { corpo(c) } else { Text("Este slide não está mais no projeto.").foregroundStyle(.secondary).frame(minWidth: 600, minHeight: 300) }
    }

    func corpo(_ c: Clipe) -> some View {
        let n = e.projeto.narracao(doClipe: c), ps = n.map { Projeto.palavras($0.texto) } ?? []
        let passos = c.animacao?.passos ?? [], ts = e.projeto.instantes(c)
        let ordem = passos.indices.sorted { ts[$0] < ts[$1] }
        let numero = Dictionary(ordem.enumerated().map { (passos[$1].id, $0 + 1) }, uniquingKeysWith: { a, _ in a })
        let p = passos.first { $0.id == sel.v }
        return VStack(spacing: 0) {
            HStack(spacing: 12) {
                let v = e.imagensDoRoteiro.filter { tipoMidia($0.arquivo) == .imagem }, i = v.firstIndex { $0.id == c.id }
                Button { if let i, i > 0 { e.abrirAnimacao(v[i - 1].id) } } label: { Image(systemName: "chevron.left") }.disabled((i ?? 0) == 0).help("Slide anterior")
                Button { if let i, i + 1 < v.count { e.abrirAnimacao(v[i + 1].id) } } label: { Image(systemName: "chevron.right") }.disabled(i.map { $0 + 1 >= v.count } ?? true).help("Próximo slide")
                Text(c.rotulo).font(.headline).lineLimit(1)
                Spacer()
                Button { e.desfazerUltima() } label: { Image(systemName: "arrow.uturn.backward") }.disabled(!e.podeDesfazer || e.narrando != nil).help("Desfazer (⌘Z)")
                Button { e.refazerUltima() } label: { Image(systemName: "arrow.uturn.forward") }.disabled(!e.podeRefazer || e.narrando != nil).help("Refazer (⇧⌘Z)")
                Button { e.animar([c.id]) } label: { Label(passos.isEmpty ? "Animar com a fala" : "Refazer com a fala", systemImage: "wand.and.stars") }.disabled(e.narrando != nil)
                if !passos.isEmpty { Button("Tirar") { sel.v = nil; e.mudarAnimacao(c.id) { $0.passos = [] } }.help("Tirar toda a animação deste slide") }
            }.padding(12)
            Divider()
            HStack(alignment: .top, spacing: 14) {
                VStack(alignment: .leading, spacing: 10) {
                    Quadro(c: c, passos: passos, numero: numero, folha: folha.v, imagem: imagem.v?.0 == c.arquivo ? imagem.v?.1 : nil, sel: sel)
                    HStack {
                        Button { if e.tocando { e.player.pause() } else { e.verAnimacao(c) } } label: { Label(e.tocando ? "Parar" : "Ver", systemImage: e.tocando ? "stop.fill" : "play.fill") }.buttonStyle(.borderedProminent)
                        Text("Clique numa parte para animá-la, ou arraste para marcar uma área. Arraste a bolinha para mudar o lugar dela.").font(.caption).foregroundStyle(.secondary)
                    }
                    if ps.isEmpty { Text("Sem narração: as partes entram uma depois da outra ao longo do slide. Dá para escolher o segundo de cada uma.").font(.caption).foregroundStyle(.secondary) }
                    else {
                        Text(p == nil ? "Fala — para mudar a hora ou a ordem, escolha uma parte e clique na palavra em que ela deve entrar" : "Clique na palavra em que “\(p!.nome.prefix(30))” deve entrar").font(.subheadline.bold()).foregroundStyle(p == nil ? Color.primary : cor(c))
                        ScrollView {
                            let marcas = Dictionary(grouping: passos.filter { $0.segundo == nil }.compactMap { q in Projeto.achar(q, ps).map { ($0.palavra, q.id) } }, by: { $0.0 })
                            Fluxo(espaco: 3) {
                                ForEach(Array(ps.enumerated()), id: \.offset) { k, w in
                                    let ids = marcas[k]?.map(\.1) ?? [], minha = sel.v.map(ids.contains) ?? false
                                    HStack(spacing: 2) {
                                        if !ids.isEmpty { Text(ids.compactMap { numero[$0] }.sorted().map(String.init).joined(separator: ",")).font(.system(size: 9, weight: .bold)).foregroundStyle(.white).padding(.horizontal, 4).background(Capsule().fill(cor(c))) }
                                        Text(w)
                                    }
                                    .padding(.horizontal, 3).padding(.vertical, 1)
                                    .background(RoundedRectangle(cornerRadius: 4).fill(minha ? cor(c).opacity(0.35) : ids.isEmpty ? .clear : cor(c).opacity(0.12)))
                                    .contentShape(Rectangle())
                                    .onTapGesture {
                                        if let s = sel.v { e.mudarAnimacao(c.id) { a in if let i = a.passos.firstIndex(where: { $0.id == s }) { Projeto.prender(&a.passos[i], k, ps) } } }
                                        else if let i = ids.first { sel.v = i }
                                    }
                                }
                            }.frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }.frame(minWidth: 660)
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Partes").font(.subheadline.bold()); Spacer()
                        ForEach(Animacao.cores, id: \.self) { x in
                            Circle().fill(Color(cgColor: DesenhoTitulo.cor(x))).frame(width: 15, height: 15).overlay(Circle().stroke(Color.primary, lineWidth: c.animacao?.cor == x ? 2 : 0))
                                .onTapGesture { if c.animacao != nil { e.mudarAnimacao(c.id) { $0.cor = x } } }.help("Cor do contorno e da bolinha")
                        }
                    }
                    if passos.isEmpty { Text("Nenhuma ainda.").foregroundStyle(.secondary) }
                    ScrollView {
                        VStack(spacing: 5) {
                            ForEach(ordem.map { passos[$0] }) { q in
                                let i = passos.firstIndex { $0.id == q.id }!
                                linha(c, q, numero[q.id] ?? 0, ts[i], ps)
                            }
                        }
                    }
                }.frame(width: 390)
            }.padding(12)
            Divider()
            HStack {
                if let (f, et) = e.narrando { ProgressView(value: f).frame(width: 160); Text(et).font(.caption); Button("Parar") { e.tarefaNarracao?.cancel() } }
                else if let m = e.mensagem { Text(m).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
                Spacer()
            }.frame(height: 24).padding(.horizontal, 12).padding(.vertical, 6)
        }
        .frame(minWidth: 1090, minHeight: 640)
        .background(Color(nsColor: .windowBackgroundColor))
        .onChange(of: c.id) { sel.v = nil }
        .task(id: c.arquivo + (e.projeto.apresentacao ?? "")) {
            folha.v = nil
            let u = e.projeto.url(de: c, pasta: e.pasta)
            if let m = await Task.detached(operation: { () -> CGImage? in
                guard let s = CGImageSourceCreateWithURL(u as CFURL, nil) else { return nil }
                return CGImageSourceCreateThumbnailAtIndex(s, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 1600] as CFDictionary)
            }).value { imagem.v = (c.arquivo, NSImage(cgImage: m, size: .zero)) }
            if let x = e.acharPptx(perguntar: false), let fs = try? await e.lerFolhas(x) { folha.v = e.folha(c, fs) }
        }
    }

    func cor(_ c: Clipe) -> Color { Color(cgColor: DesenhoTitulo.cor(c.animacao?.cor ?? Animacao.cores[0])) }

    func linha(_ c: Clipe, _ q: PassoAnimado, _ n: Int, _ t: Double, _ ps: [String]) -> some View {
        let meu = sel.v == q.id
        func muda(_ f: @escaping (inout PassoAnimado) -> Void) { e.mudarAnimacao(c.id) { a in if let i = a.passos.firstIndex(where: { $0.id == q.id }) { f(&a.passos[i]) } } }
        func liga(_ k: WritableKeyPath<PassoAnimado, Bool>) -> Binding<Bool> { Binding(get: { q[keyPath: k] }, set: { v in muda { $0[keyPath: k] = v } }) }
        let onde = Projeto.achar(q, ps)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 7) {
                Text("\(n)").font(.system(size: 11, weight: .bold)).foregroundStyle(.white).frame(width: 20, height: 20).background(Circle().fill(cor(c)))
                Text(q.nome.isEmpty ? "Área marcada" : q.nome).lineLimit(1)
                Spacer(minLength: 4)
                Text(q.segundo == nil && onde != nil ? "“\(ps[onde!.palavra..<min(ps.count, onde!.palavra + 3)].joined(separator: " "))”" : "").font(.caption).foregroundStyle(onde?.certo == false ? .orange : .secondary).lineLimit(1)
                Text(String(format: "%.1f s", max(0, t - c.inicio)).replacingOccurrences(of: ".", with: ",")).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
            if meu {
                HStack(spacing: 12) {
                    Toggle("Aparece", isOn: liga(\.aparece)).help("Fica escondida até a fala chegar nela")
                    Toggle("Destaque", isOn: liga(\.destaque)).help("Contorno brilhante até o próximo destaque")
                    Toggle("Bolinha", isOn: Binding(get: { q.bolinha }, set: { v in muda { $0.bolinha = v; if v && $0.alvo == nil { $0.alvo = Ponto($0.area.x + $0.area.w / 2, $0.area.y) } } })).help("A bolinha vem do lugar anterior até aqui")
                    Spacer()
                    Button(role: .destructive) { sel.v = nil; e.mudarAnimacao(c.id) { $0.passos.removeAll { $0.id == q.id } } } label: { Image(systemName: "trash") }.help("Não animar esta parte")
                }.toggleStyle(.checkbox).font(.caption)
                HStack {
                    Text("Entra no segundo").font(.caption)
                    TextField("", value: Binding(get: { ((t - c.inicio) * 10).rounded() / 10 }, set: { v in muda { $0.segundo = min(max(0, v), max(0, c.duracao - 0.2)) } }), format: .number).frame(width: 60)
                    if q.segundo != nil && !ps.isEmpty { Text("fixo: clique numa palavra para voltar a seguir a fala").font(.caption2).foregroundStyle(.secondary) }
                    else if onde?.certo == false { Text("o texto mudou: confira a palavra").font(.caption2).foregroundStyle(.orange) }
                }
            }
        }
        .padding(7).background(RoundedRectangle(cornerRadius: 7).fill(meu ? cor(c).opacity(0.14) : Color.gray.opacity(0.08)))
        .contentShape(Rectangle()).onTapGesture { sel.v = meu ? nil : q.id }
    }

    /// O slide com as partes numeradas; durante a reprodução, o próprio vídeo.
    struct Quadro: View {
        @EnvironmentObject var e: Estado
        let c: Clipe, passos: [PassoAnimado], numero: [String: Int], folha: FolhaSlide?, imagem: NSImage?
        @ObservedObject var sel: Guarda<String?>
        @StateObject private var novo = Guarda<CGRect?>(nil)
        @StateObject private var bola = Guarda<(String, CGPoint)?>(nil)
        static let w: CGFloat = 660

        var body: some View {
            let W = Self.w, H = imagem.map { W * $0.size.height / max(1, $0.size.width) } ?? W * 9 / 16
            let cor = Color(cgColor: DesenhoTitulo.cor(c.animacao?.cor ?? Animacao.cores[0]))
            func r(_ a: Area) -> CGRect { CGRect(x: a.x * W, y: a.y * H, width: a.w * W, height: a.h * H) }
            return ZStack(alignment: .topLeading) {
                Color.black
                if let imagem { Image(nsImage: imagem).resizable().frame(width: W, height: H) }
                // partes que ainda não são animadas
                ForEach(Array((folha?.blocos ?? []).enumerated()), id: \.offset) { _, b in
                    if !passos.contains(where: { p in p.formas.contains { b.ids.contains($0) } }) {
                        Rectangle().strokeBorder(Color.gray.opacity(0.7), style: StrokeStyle(lineWidth: 1, dash: [4, 3])).frame(width: r(b.area).width, height: r(b.area).height).offset(x: r(b.area).minX, y: r(b.area).minY)
                    }
                }
                ForEach(passos) { p in
                    let q = r(p.area), meu = sel.v == p.id
                    RoundedRectangle(cornerRadius: 4).strokeBorder(cor, lineWidth: meu ? 3 : 1.5).background(cor.opacity(meu ? 0.15 : 0.001))
                        .overlay(alignment: .topLeading) { Text("\(numero[p.id] ?? 0)").font(.system(size: 11, weight: .bold)).foregroundStyle(.white).frame(width: 18, height: 18).background(Circle().fill(cor)).offset(x: -5, y: -5) }
                        .frame(width: q.width, height: q.height).offset(x: q.minX, y: q.minY)
                }
                ForEach(passos.filter { $0.bolinha && $0.alvo != nil }) { p in
                    let z = bola.v?.0 == p.id ? bola.v!.1 : CGPoint(x: p.alvo!.x * W, y: p.alvo!.y * H)
                    if let k = p.caminho, k.count > 1 { Path { t in t.move(to: CGPoint(x: k[0].x * W, y: k[0].y * H)); t.addLine(to: z) }.stroke(cor, style: StrokeStyle(lineWidth: 2, dash: [2, 4])) }
                    Circle().fill(.white).overlay(Circle().stroke(cor, lineWidth: 3)).frame(width: 13, height: 13).offset(x: z.x - 6.5, y: z.y - 6.5)
                }
                if let n = novo.v { Rectangle().fill(cor.opacity(0.2)).overlay(Rectangle().stroke(cor)).frame(width: n.width, height: n.height).offset(x: n.minX, y: n.minY) }
                if e.tocando { Player(player: e.player).frame(width: W, height: H) }
            }
            .frame(width: W, height: H).clipped().contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 4).onChanged { g in
                if e.tocando { return }
                if bola.v == nil && novo.v == nil, let p = passos.first(where: { $0.bolinha && $0.alvo.map { hypot($0.x * W - g.startLocation.x, $0.y * H - g.startLocation.y) < 12 } ?? false }) { bola.v = (p.id, g.location) }
                let l = CGPoint(x: min(W, max(0, g.location.x)), y: min(H, max(0, g.location.y)))
                if let b = bola.v { bola.v = (b.0, l) }
                else { novo.v = CGRect(x: min(g.startLocation.x, l.x), y: min(g.startLocation.y, l.y), width: abs(l.x - g.startLocation.x), height: abs(l.y - g.startLocation.y)) }
            }.onEnded { _ in
                if let (id, z) = bola.v { bola.v = nil; e.mudarAnimacao(c.id) { a in if let i = a.passos.firstIndex(where: { $0.id == id }) { a.passos[i].alvo = Ponto(z.x / W, z.y / H); a.passos[i].caminho = a.passos[i].caminho.map { Array($0.dropLast()) + [a.passos[i].alvo!] } } } }
                if let n = novo.v { novo.v = nil; if n.width > 12, n.height > 8 { marcar(Area(x: n.minX / W, y: n.minY / H, w: n.width / W, h: n.height / H)) } }
            })
            .simultaneousGesture(SpatialTapGesture().onEnded { g in
                if e.tocando { e.player.pause(); return }
                clicar(CGPoint(x: g.location.x / W, y: g.location.y / H))
            })
        }

        /// A menor parte sob o clique: escolhe-a, ou começa a animá-la.
        func clicar(_ z: CGPoint) {
            func menor(_ a: Area) -> Double { a.w * a.h }
            let p = passos.filter { $0.area.rect.contains(z) }.min { menor($0.area) < menor($1.area) }
            let b = (folha?.blocos ?? []).filter { b in b.area.rect.contains(z) && !passos.contains { p in p.formas.contains { b.ids.contains($0) } } }.min { menor($0.area) < menor($1.area) }
            if let b, p == nil || menor(b.area) < menor(p!.area) {
                var n = PassoAnimado(area: b.area); n.formas = b.ids; n.nome = String((b.texto.isEmpty ? "Imagem" : b.texto).prefix(80)); por(n)
            } else { sel.v = p?.id == sel.v ? nil : p?.id }
        }

        /// Área marcada à mão: leva as formas que couberem nela.
        func marcar(_ a: Area) {
            let livres = (folha?.blocos ?? []).filter { b in a.rect.insetBy(dx: -0.01, dy: -0.01).contains(b.area.rect) }
            var n = PassoAnimado(area: a)
            if let b0 = livres.first {
                let r = livres.dropFirst().reduce(b0.area.rect) { $0.union($1.area.rect) }
                n.area = Area(x: r.minX, y: r.minY, w: r.width, h: r.height); n.formas = livres.flatMap(\.ids); n.nome = String(livres.map(\.texto).filter { !$0.isEmpty }.joined(separator: " / ").prefix(80))
            }
            // junta as que já eram animadas em separado
            let some = Set(passos.filter { p in !p.formas.isEmpty && p.formas.allSatisfy { x in n.formas.contains(x) } }.map(\.id))
            if let v = passos.first(where: { some.contains($0.id) }) { n.palavra = v.palavra; n.frase = v.frase; n.fracao = v.fracao; n.segundo = v.segundo; n.alvo = v.alvo; n.bolinha = v.bolinha; n.caminho = v.caminho }
            por(n, tirar: some)
        }

        func por(_ n: PassoAnimado, tirar: Set<String> = []) {
            var n = n
            let ps = e.projeto.narracao(doClipe: c).map { Projeto.palavras($0.texto) } ?? []
            if n.palavra == nil && n.segundo == nil, !ps.isEmpty {
                // depois do último passo; a pessoa escolhe a palavra em seguida
                let u = passos.filter { !tirar.contains($0.id) }.compactMap { Projeto.achar($0, ps)?.palavra }.max()
                Projeto.prender(&n, min(ps.count - 1, u.map { $0 + 4 } ?? 0), ps)
            }
            e.mudarAnimacao(c.id) { a in a.passos.removeAll { tirar.contains($0.id) }; a.passos.append(n) }
            sel.v = n.id
        }
    }
}

/// Palavras em linhas, como num parágrafo.
struct Fluxo: Layout {
    var espaco: CGFloat = 4
    func lugares(_ largura: CGFloat, _ s: Subviews) -> ([CGPoint], CGSize) {
        var x: CGFloat = 0, y: CGFloat = 0, alto: CGFloat = 0, r: [CGPoint] = []
        for v in s { let t = v.sizeThatFits(.unspecified); if x > 0, x + t.width > largura { x = 0; y += alto + espaco; alto = 0 }; r.append(CGPoint(x: x, y: y)); x += t.width + espaco; alto = max(alto, t.height) }
        return (r, CGSize(width: largura, height: y + alto))
    }
    func sizeThatFits(proposal p: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { lugares(p.width ?? 600, subviews).1 }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (v, p) in zip(subviews, lugares(b.width, subviews).0) { v.place(at: CGPoint(x: b.minX + p.x, y: b.minY + p.y), proposal: .unspecified) }
    }
}
