import AppKit
import EstudioCore
import SwiftUI
import UniformTypeIdentifiers

extension Estado {
    /// A gravação já transcrita que está na linha do tempo.
    var transcrita: Gravacao? { projeto.gravacoes.first { g in !g.palavras.isEmpty && projeto.trilhas.contains { $0.clipes.contains { $0.arquivo == g.arquivo } } } }

    /// Janela para corrigir nomes nas legendas da língua que está à vista.
    func abrirNomes(procurar: Bool = false) {
        guard let l = linguaAtual else { mensagem = "Gere primeiro as legendas."; return }
        janelaNomes?.close()
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 860, height: 620), styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
        w.title = "Corrigir nomes nas legendas"; w.isReleasedWhenClosed = false
        w.identifier = NSUserInterfaceItemIdentifier("revisao-nomes")
        let m = NomesEmEdicao(l, projeto.slidesDaAula)
        w.contentView = NSHostingView(rootView: JanelaNomes(m: m).environmentObject(self))
        w.center(); w.makeKeyAndOrderFront(nil); janelaNomes = w; nomesAbertos = m
        if procurar { m.procurar(self) }
    }

    func trocarNomes(_ ts: [TrocaNome], lingua: String) {
        guard let l = projeto.legendas.firstIndex(where: { $0.lingua == lingua }) else { return }
        var itens = projeto.legendas[l].itens; let n = Nomes.trocar(ts, em: &itens)
        guard n > 0 else { mensagem = "Nenhuma legenda mudou."; return }
        mudar { $0.legendas[l].itens = itens }
        mensagem = "Nomes corrigidos em \(n) legenda\(n == 1 ? "" : "s"). ⌘Z desfaz."
    }
}

@MainActor final class NomesEmEdicao: ObservableObject {
    /// Nomes das aulas dele, para começar; a pessoa edita e fica lembrado.
    static var padrao: String { Voz.com("rovai") == nil ? "" : "XIAOML Kit, XIAO ESP32S3 Sense, Seeed Studio, SenseCraft AI, Edge Impulse, Arduino Nano 33 BLE Sense, TinyML, UNIFEI, IMU, Espressif, Xtensa, MNIST, MobileNet, Google Colab" }
    let lingua: String
    @Published var trocas: [TrocaNome] = []
    @Published var nomes: String { didSet { UserDefaults.standard.set(nomes, forKey: "nomesDasLegendas") } }
    @Published var slides: URL?
    @Published var andamento: Double?
    @Published var aviso: String?
    @Published var errado = ""
    @Published var certo = ""
    var tarefa: Task<Void, Never>?

    init(_ l: String, _ s: String?) {
        lingua = l; nomes = UserDefaults.standard.string(forKey: "nomesDasLegendas") ?? Self.padrao
        slides = s.flatMap { FileManager.default.fileExists(atPath: $0) ? URL(fileURLWithPath: $0) : nil }
    }

    func procurar(_ e: Estado) {
        guard tarefa == nil, let itens = e.projeto.legendas.first(where: { $0.lingua == lingua })?.itens, !itens.isEmpty else { return }
        andamento = 0; aviso = nil
        let manuais = trocas.filter { $0.id.hasPrefix("m-") }
        tarefa = Task {
            defer { andamento = nil; tarefa = nil }
            do {
                var lista = nomes
                if let s = slides { if let x = try? await Nomes.dosSlides(s) { lista += ", " + x.joined(separator: ", ") } else { aviso = "Não consegui ler os slides; usei só a lista de nomes." } }
                let ms = await Assistente.disponiveis(), id = UserDefaults.standard.string(forKey: "rascunhoModelo")
                guard let a = ms.first(where: { $0.id == id }) ?? ms.first else { aviso = "Nem o Splash nem o Ollama estão respondendo. Abra um deles, ou acrescente as trocas à mão aqui embaixo."; return }
                var r = try await Nomes.sugerir(itens, lingua: lingua, nomes: lista, com: a) { f in Task { @MainActor in if self.andamento != nil { self.andamento = f } } }
                // palavra que não existe na língua: vale em todas as legendas, não só onde o modelo viu
                for i in r.indices where estranha(r[i].errado) { r[i].onde = Nomes.onde(r[i].errado, itens) }
                trocas = manuais + r
                if r.isEmpty { aviso = "Nenhum nome suspeito." }
            } catch { if !Task.isCancelled { aviso = error.localizedDescription } }
        }
    }
    func parar() { tarefa?.cancel() }

    private func estranha(_ s: String) -> Bool {
        let c = NSSpellChecker.shared, lg = lingua.hasPrefix("pt") ? "pt_BR" : lingua
        return s.split(separator: " ").contains { w in w.contains(where: \.isNumber) || c.checkSpelling(of: String(w).lowercased(), startingAt: 0, language: lg, wrap: false, inSpellDocumentWithTag: 0, wordCount: nil).location != NSNotFound }
    }

    func acrescentar(_ e: Estado) {
        let w = errado.trimmingCharacters(in: .whitespaces), c = certo.trimmingCharacters(in: .whitespaces)
        guard !w.isEmpty, !c.isEmpty, w != c else { return }
        let itens = e.projeto.legendas.first { $0.lingua == lingua }?.itens ?? [], onde = Nomes.onde(w, itens)
        guard !onde.isEmpty else { aviso = "“\(w)” não aparece nas legendas (maiúsculas contam)."; return }
        var t = TrocaNome(w, c, onde: onde, usar: true); t.id = "m-" + t.id
        trocas.insert(t, at: 0); errado = ""; certo = ""; aviso = nil
    }
}

struct JanelaNomes: View {
    @EnvironmentObject var e: Estado
    @ObservedObject var m: NomesEmEdicao

    var body: some View {
        let itens = Dictionary((e.projeto.legendas.first { $0.lingua == m.lingua }?.itens ?? []).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let marcadas = m.trocas.filter { $0.usar && !$0.certo.isEmpty }
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("Nomes desta aula").frame(width: 120, alignment: .leading)
                TextField("XIAOML Kit, SenseCraft AI", text: $m.nomes, axis: .vertical).lineLimit(1...3)
            }
            HStack {
                Text("Slides").frame(width: 120, alignment: .leading)
                Text(m.slides?.lastPathComponent ?? "nenhum").foregroundStyle(m.slides == nil ? .secondary : .primary).lineLimit(1).truncationMode(.middle)
                Button(m.slides == nil ? "Escolher…" : "Trocar…") {
                    let p = NSOpenPanel(); p.allowedContentTypes = ["pptx", "ppsx", "pptm"].compactMap { UTType(filenameExtension: $0) }; p.message = "As siglas e os nomes escritos nos slides ajudam a corrigir as legendas"
                    if p.runModal() == .OK, let u = p.url { m.slides = u; e.arrastar { $0.slidesDaAula = u.path } }
                }.help("O arquivo só é lido")
                Spacer()
                if let f = m.andamento { ProgressView(value: f).frame(width: 140); Text("\(Int(f * 100))%").font(.caption); Button("Parar") { m.parar() } }
                else { Button { m.procurar(e) } label: { Label(m.trocas.isEmpty ? "Procurar nomes errados" : "Procurar de novo", systemImage: "sparkle.magnifyingglass") } }
            }
            if let a = m.aviso { Label(a, systemImage: "info.circle").font(.callout).foregroundStyle(.secondary) }
            Divider()
            if m.trocas.isEmpty {
                Text(m.andamento == nil ? "O modelo deste Mac procura nomes escritos pelo som e mostra uma lista. Nada muda até você clicar em Corrigir." : "Lendo as legendas…").foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                HStack {
                    Text("Marque as trocas certas. Dá para editar a palavra da direita. ▶ toca o trecho.").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button("Marcar todas") { for i in m.trocas.indices { m.trocas[i].usar = true } }.controlSize(.small)
                    Button("Desmarcar todas") { for i in m.trocas.indices { m.trocas[i].usar = false } }.controlSize(.small)
                }
                ScrollView { LazyVStack(spacing: 0) { ForEach($m.trocas) { $t in linha($t, itens); Divider() } } }
            }
            Divider()
            HStack {
                Text("Trocar"); TextField("como está", text: $m.errado).frame(width: 170)
                Text("por"); TextField("como deve ser", text: $m.certo).frame(width: 170).onSubmit { m.acrescentar(e) }
                Button("Acrescentar") { m.acrescentar(e) }.disabled(m.errado.isEmpty || m.certo.isEmpty)
                Spacer()
                Button("Fechar") { e.janelaNomes?.close() }.keyboardShortcut(.cancelAction)
                Button("Corrigir \(marcadas.count)") { m.parar(); e.trocarNomes(marcadas, lingua: m.lingua); let feitas = Set(marcadas.map(\.id)); m.trocas.removeAll { feitas.contains($0.id) }; m.aviso = e.mensagem }
                    .keyboardShortcut(.defaultAction).disabled(marcadas.isEmpty || m.andamento != nil)
            }
        }
        .padding(16).frame(minWidth: 760, minHeight: 420)
        .onDisappear { m.parar(); e.pararTrecho() }
    }

    func linha(_ t: Binding<TrocaNome>, _ itens: [String: Legenda]) -> some View {
        let v = t.wrappedValue, l = v.onde.lazy.compactMap { itens[$0] }.first
        return HStack(spacing: 10) {
            Toggle("", isOn: t.usar).toggleStyle(.checkbox).labelsHidden()
            Text(v.errado).lineLimit(2).frame(width: 150, alignment: .leading)
            Image(systemName: "arrow.right").foregroundStyle(.secondary)
            TextField("", text: t.certo).frame(width: 170)
            Text(v.onde.count == 1 ? "1 vez" : "\(v.onde.count) vezes").font(.caption).foregroundStyle(.secondary).frame(width: 50, alignment: .leading)
            if let l {
                Button {
                    e.pararTrecho(); e.linguaVista = m.lingua; e.irPara(max(0, l.inicio - 1)); e.player.play(); e.tocando = true
                    e.pararEm(min(l.fim + 0.7, e.projeto.duracao - 0.05))
                } label: { Image(systemName: "play.fill") }.buttonStyle(.borderless).help("Ouvir no vídeo, em \(relogio(l.inicio))")
                Text(l.texto.replacingOccurrences(of: "\n", with: " ")).font(.callout).foregroundStyle(.secondary).lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
            }
        }.padding(.vertical, 5).opacity(v.usar ? 1 : 0.75)
    }
}
