import AppKit
import AVFoundation
import EstudioCore
import SwiftUI

/// Instala o que falta neste Mac. Continua mesmo com a janela fechada.
@MainActor final class Preparo: ObservableObject {
    static let unico = Preparo()
    enum Situacao: Equatable { case vendo, pronta, falta, instalando(Double, String), falhou(String) }
    @Published var partes: [Ferramentas.Parte: Situacao] = Dictionary(uniqueKeysWithValues: Ferramentas.Parte.allCases.map { ($0, .vendo) })
    private var tarefa: Task<Void, Never>?
    var ocupado: Bool { tarefa != nil }
    var faltam: [Ferramentas.Parte] { Ferramentas.Parte.allCases.filter { p in switch partes[p] { case .falta, .falhou: return true; default: return false } } }

    func ver() async {
        guard !ocupado else { return }
        let v = Ferramentas.temVoz, s = Ferramentas.temSlides, i = await Ferramentas.temIA()
        guard !ocupado else { return }
        for (p, tem) in [(Ferramentas.Parte.voz, v), (.slides, s), (.ia, i)] {
            if tem { partes[p] = .pronta } else if case .falhou = partes[p] {} else { partes[p] = .falta }
        }
    }
    func instalar(_ quais: [Ferramentas.Parte]) {
        guard !ocupado, !quais.isEmpty else { return }
        tarefa = Task {
            // o Mac não pode dormir no meio de um download grande
            let acordado = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleSystemSleepDisabled], reason: "Preparar o Video Editor Studio")
            for p in quais {
                if Task.isCancelled { break }
                partes[p] = .instalando(0, "começando")
                do {
                    try await Ferramentas.instalar(p) { f, e in Task { @MainActor in if case .instalando = self.partes[p] { self.partes[p] = .instalando(f, e) } } }
                    partes[p] = .pronta
                } catch { partes[p] = Task.isCancelled || error is CancellationError ? .falta : .falhou(error.localizedDescription) }
            }
            ProcessInfo.processInfo.endActivity(acordado)
            tarefa = nil; await ver(); objectWillChange.send()
        }
        objectWillChange.send()
    }
    func parar() { tarefa?.cancel() }
}

extension Ferramentas.Parte {
    var nome: String { switch self { case .voz: return "Voz e legendas"; case .slides: return "PowerPoint"; case .ia: return "Assistente de IA" } }
    var icone: String { switch self { case .voz: return "waveform"; case .slides: return "rectangle.on.rectangle.angled"; case .ia: return "sparkles" } }
    var serve: String {
        switch self {
        case .voz: return "Ouvir a fala, criar legendas e narrar com uma voz clonada (Whisper e OmniVoice). Baixa cerca de 6 GB."
        case .slides: return "Transformar apresentações em vídeo (LibreOffice). Baixa cerca de 330 MB."
        case .ia: return "Traduzir, sugerir cortes e escrever textos. Se o Ollama já tem um modelo, só o abre; senão, baixa cerca de 4 GB."
        }
    }
}

/// Ajuda → Preparar este Mac…
struct FolhaPreparar: View {
    @EnvironmentObject var e: Estado
    @ObservedObject var m = Preparo.unico
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Preparar este Mac").font(.title2.bold())
            Text("O Video Editor Studio já corta, junta, põe títulos e exporta. Para o resto, ele usa programas gratuitos que rodam neste Mac.")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            ForEach(Ferramentas.Parte.allCases, id: \.self) { linha($0) }
            Text("Demora conforme a internet. Pode fechar esta janela e usar o Video Editor Studio, mas não feche o app. Se parar no meio, clique outra vez: os modelos continuam de onde estavam.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                if m.partes[.voz] == .pronta { Button("Vozes…") { e.folhaPreparar = false; DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { e.folhaVozes = true } } }
                Spacer()
                if m.ocupado { Button("Parar") { m.parar() } }
                Button("Fechar") { e.folhaPreparar = false }.keyboardShortcut(.cancelAction)
                if !m.faltam.isEmpty && !m.ocupado { Button("Instalar o que falta") { m.instalar(m.faltam) }.keyboardShortcut(.defaultAction) }
            }
        }
        .padding(24).frame(width: 560).task { await m.ver() }
    }
    func linha(_ p: Ferramentas.Parte) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: p.icone).font(.system(size: 22)).foregroundStyle(Color.accentColor).frame(width: 32)
            VStack(alignment: .leading, spacing: 4) {
                Text(p.nome).font(.headline)
                Text(p.serve).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                switch m.partes[p] ?? .vendo {
                case .instalando(let f, let etapa): ProgressView(value: min(1, f)); Text("\(etapa) · \(Int(f * 100))%").font(.caption)
                case .falhou(let x): Label(x, systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                default: EmptyView()
                }
            }
            Spacer(minLength: 8)
            switch m.partes[p] ?? .vendo {
            case .vendo: ProgressView().controlSize(.small)
            case .pronta: Label("Pronto", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
            case .instalando: EmptyView()
            default: Button("Instalar") { m.instalar([p]) }.disabled(m.ocupado)
            }
        }
        .padding(12).background(RoundedRectangle(cornerRadius: 10).fill(Color.gray.opacity(0.1)))
    }
}

// MARK: vozes

@MainActor final class VozNova: NSObject, ObservableObject {
    @Published var nome = ""
    @Published var lingua = "pt"
    @Published var texto = VozNova.leitura["pt"]!
    @Published var autorizada = false
    @Published var gravando = false
    @Published var segundos = 0.0
    @Published var nivel = 0.0
    @Published var preparando = false
    @Published var amostra: Amostra?
    @Published var aviso: String?
    @Published var vozes = Voz.todas
    private var gravador: AVAudioRecorder?, tocador: AVAudioPlayer?, relogioDaGravacao: Timer?

    /// Frases com sons variados, de uns 12 segundos.
    static let leitura = [
        "pt": "Hoje cedo abri a janela e o sol já esquentava o jardim. Fiz um café, li as notícias com calma e pensei: que dia bom para começar um trabalho novo! Você também gosta de manhãs assim?",
        "en": "This morning I opened the window, and the sun was already warming the garden. I made some coffee, read the news, and thought: what a good day to start something new! Do you enjoy mornings like this?",
        "es": "Esta mañana abrí la ventana y el sol ya calentaba el jardín. Preparé un café, leí las noticias con calma y pensé: ¡qué buen día para empezar un trabajo nuevo! ¿A ti también te gustan estas mañanas?"]

    func trocar(_ l: String) { lingua = l; texto = Self.leitura[l]!; amostra = nil; aviso = nil }

    func gravar() {
        aviso = nil
        AVCaptureDevice.requestAccess(for: .audio) { ok in Task { @MainActor in
            guard ok else { self.aviso = "O macOS não deixou usar o microfone. Permita em Ajustes do Sistema → Privacidade e Segurança → Microfone."; return }
            let u = FileManager.default.temporaryDirectory.appendingPathComponent("estudio-gravacao-\(UUID().uuidString.prefix(8)).wav")
            do {
                let g = try AVAudioRecorder(url: u, settings: [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 48_000, AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false])
                g.isMeteringEnabled = true
                guard g.record() else { self.aviso = "O microfone não começou a gravar."; return }
                self.gravador = g; self.gravando = true; self.segundos = 0; self.amostra = nil
                self.texto = Self.leitura[self.lingua]!
                self.relogioDaGravacao = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { _ in Task { @MainActor in
                    guard let g = self.gravador, g.isRecording else { return }
                    g.updateMeters(); self.segundos = g.currentTime; self.nivel = max(0, min(1, Double(g.averagePower(forChannel: 0) + 50) / 50))
                    if g.currentTime > 19.5 { self.pararGravacao() }
                } }
            } catch { self.aviso = error.localizedDescription }
        } }
    }
    func pararGravacao() {
        guard let g = gravador else { return }
        relogioDaGravacao?.invalidate(); g.stop(); gravador = nil; gravando = false; nivel = 0
        preparar(g.url, lida: true)
    }
    func escolher() {
        let p = NSOpenPanel(); p.allowedContentTypes = [.audio, .movie]; p.message = "Escolha uma gravação de 5 a 20 segundos, só com a voz da pessoa."
        if p.runModal() == .OK, let u = p.url { preparar(u, lida: false) }
    }
    func preparar(_ u: URL, lida: Bool) {
        preparando = true; aviso = nil; amostra = nil
        let l = lingua, lido = texto
        Task {
            defer { preparando = false }
            do {
                let a = try await Amostra.preparar(u, lingua: l)
                amostra = a; aviso = a.aviso
                if !lida { texto = a.ouvi }
                else if Amostra.parecido(lido, a.ouvi) < 0.85 { texto = a.ouvi; aviso = "A leitura saiu diferente do texto. Escrevi abaixo o que ouvi: corrija, ou grave de novo." }
            } catch { aviso = error.localizedDescription }
        }
    }
    func ouvir() {
        guard let a = amostra else { return }
        tocador = try? AVAudioPlayer(contentsOf: a.arquivo); tocador?.play()
    }
    func guardar() {
        guard let a = amostra else { return }
        do {
            let v = try Voz.guardar(a, nome: nome.trimmingCharacters(in: .whitespaces), lingua: lingua, texto: texto)
            vozes = Voz.todas; amostra = nil; aviso = "Voz “\(v.nome)” guardada. Ela já aparece na lista de vozes da narração."
        } catch { aviso = error.localizedDescription }
    }
    func apagar(_ v: Voz) {
        let a = NSAlert(); a.messageText = "Apagar a voz “\(v.nome)”?"; a.informativeText = "As narrações já feitas continuam. A amostra vai para o Lixo."
        a.addButton(withTitle: "Apagar"); a.addButton(withTitle: "Cancelar")
        guard a.runModal() == .alertFirstButtonReturn else { return }
        do { try Voz.apagar(v.id); vozes = Voz.todas } catch { aviso = error.localizedDescription }
    }
}

/// Ajuda → Vozes…
struct FolhaVozes: View {
    @EnvironmentObject var e: Estado
    @StateObject var m = VozNova()
    static func lingua(_ l: String) -> String { ["pt": "português", "en": "inglês", "es": "espanhol"][l] ?? l }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Vozes").font(.title2.bold())
            if m.vozes.isEmpty { Text("Nenhuma voz ainda. Crie a primeira abaixo.").foregroundStyle(.secondary) }
            ForEach(m.vozes) { v in
                HStack {
                    Image(systemName: "person.wave.2").foregroundStyle(.secondary)
                    Text(v.nome); Text(v.idiomas.map(Self.lingua).joined(separator: ", ")).font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    if v.criada { Button("Apagar") { m.apagar(v) }.controlSize(.small) }
                }
            }
            Divider()
            Text("Criar uma voz").font(.headline)
            if !Ferramentas.temVoz {
                Label("Primeiro instale a parte Voz e legendas em Ajuda → Preparar este Mac…", systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
            } else {
                HStack {
                    Text("Nome"); TextField("", text: $m.nome)
                    Picker("Língua", selection: Binding(get: { m.lingua }, set: { m.trocar($0) })) { Text("Português").tag("pt"); Text("Inglês").tag("en"); Text("Espanhol").tag("es") }.fixedSize().disabled(m.gravando || m.preparando)
                }
                Text(m.amostra == nil ? "Leia este texto em voz alta, num lugar quieto, no seu ritmo normal:" : "Confira: o texto tem de ser exatamente o que foi dito.").font(.caption).foregroundStyle(.secondary)
                TextEditor(text: $m.texto).font(.title3).frame(height: 104).padding(6).background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .textBackgroundColor))).disabled(m.amostra == nil)
                HStack {
                    Button { m.gravando ? m.pararGravacao() : m.gravar() } label: { Label(m.gravando ? "Terminar" : m.amostra == nil ? "Gravar" : "Gravar de novo", systemImage: m.gravando ? "stop.fill" : "mic.fill") }.disabled(m.preparando)
                    if m.gravando { ProgressView(value: m.nivel).frame(width: 120); Text(String(format: "%.0f s", m.segundos)).monospacedDigit() }
                    else { Button("Usar uma gravação…") { m.escolher() }.disabled(m.preparando) }
                    if m.preparando { ProgressView().controlSize(.small); Text("ouvindo a amostra…").font(.caption) }
                    if let a = m.amostra { Button("Ouvir") { m.ouvir() }; Text("\(Int(a.duracao.rounded())) s").font(.caption).foregroundStyle(.secondary) }
                    Spacer()
                }
                if let a = m.aviso { Label(a, systemImage: "info.circle").font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true) }
                Toggle("É a minha voz, ou a pessoa autorizou que eu a clonasse", isOn: $m.autorizada)
            }
            Text("A amostra fica neste Mac. Para a mesma voz falar outra língua, grave outra amostra com o mesmo nome.").font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("Fechar") { if m.gravando { m.pararGravacao() }; e.folhaVozes = false }.keyboardShortcut(.cancelAction)
                Button("Guardar a voz") { m.guardar() }.keyboardShortcut(.defaultAction)
                    .disabled(m.amostra == nil || !m.autorizada || m.preparando || m.nome.trimmingCharacters(in: .whitespaces).isEmpty || m.texto.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(24).frame(width: 600)
    }
}

/// Faixa na tela de início quando falta alguma coisa.
struct AvisoPreparar: View {
    @EnvironmentObject var e: Estado
    @ObservedObject var m = Preparo.unico
    let abrir: () -> Void
    var body: some View {
        Group {
            if m.ocupado || !m.faltam.isEmpty {
                HStack {
                    Image(systemName: "arrow.down.circle").foregroundStyle(Color.accentColor)
                    Text(m.ocupado ? "Instalando os programas…" : "Falta instalar: \(m.faltam.map { $0.nome.lowercased().replacingOccurrences(of: "powerpoint", with: "PowerPoint").replacingOccurrences(of: " ia", with: " IA") }.joined(separator: ", ")).")
                    Spacer()
                    Button("Preparar este Mac…", action: abrir)
                }.padding(10).background(RoundedRectangle(cornerRadius: 8).fill(Color.accentColor.opacity(0.1)))
            }
        }
    }
}
