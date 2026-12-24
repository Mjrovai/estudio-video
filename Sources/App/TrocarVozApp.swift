import AppKit
import EstudioCore
import SwiftUI
import UniformTypeIdentifiers

extension Estado {
    /// Tela de início: escolhe o vídeo pronto, cria o projeto e abre a janela de trocar a voz.
    func deVideoPronto() {
        let painel = NSOpenPanel()
        painel.allowedContentTypes = [.movie, .audio]
        painel.message = "Escolha o vídeo que já tem a fala. O arquivo original não muda."
        guard painel.runModal() == .OK, let u = painel.url else { return }
        novoComPasta(u.deletingPathExtension().lastPathComponent)
        guard projeto.trilhas.allSatisfy({ $0.clipes.isEmpty }) else { return }
        Task {
            await colocar(caminho(u), trilha: nil, em: 0)
            guard !projeto.trilhas.allSatisfy({ $0.clipes.isEmpty }) else { return }
            if url != nil { salvar() }
            folhaTrocarVoz = true
        }
    }

    /// Trilhas com fala gravada: as com som, menos as vozes que o próprio app criou.
    var trilhasGravadas: [Trilha] { trilhasComSom.filter { !projeto.soNarracao($0) } }
    var trilhasGravadasDeFala: Set<String> {
        let g = Set(trilhasGravadas.map(\.id)), s = trilhasDeFala.intersection(g)
        return s.isEmpty ? Set(trilhasGravadas.filter { $0.tipo == .video }.map(\.id)) : s
    }

    /// Texto apagado: a voz já gerada sai também.
    func calarTrecho(_ id: String) { arrastar { p in if let k = p.narracoes.firstIndex(where: { $0.id == id }) { var n = p.narracoes[k]; p.tirarVoz(&n); p.narracoes[k] = n } } }

    func escreverFala(trilhas: Set<String>, lingua: String, nomes: String, voz: String) {
        guard tarefaFala == nil else { return }
        let p = projeto.comSom(trilhas), pasta = pasta, deQuem = url
        transcrevendo = 0; mensagem = nil
        tarefaFala = Task {
            defer { transcrevendo = nil; tarefaFala = nil }
            do {
                let ps = try await Transcricao.ouvir(p, pasta: pasta, trilhas: trilhas, lingua: lingua, nomes: nomes) { f in
                    Task { @MainActor in if self.transcrevendo != nil { self.transcrevendo = f } }
                }
                guard url == deQuem else { return }
                let ts = TrocarVoz.trechos(ps)
                guard !ts.isEmpty else { mensagem = "Não encontrei fala nas trilhas escolhidas."; return }
                mudar { $0.porTrechos(ts, trilhas: trilhas, voz: voz, lingua: lingua) }
                mensagem = "\(ts.count) trecho\(ts.count == 1 ? "" : "s") de fala. Confira os textos, mude o que quiser e gere a voz."
                abrirRoteiro(em: projeto.narracoes.first { $0.trecho == true }?.id)
            } catch { mensagem = Task.isCancelled ? "Transcrição cancelada." : error.localizedDescription }
        }
    }
}

/// Janela "Trocar a voz do vídeo": que fala ouvir e quem vai falar no lugar.
struct FolhaTrocarVoz: View {
    @EnvironmentObject var e: Estado
    @StateObject private var trilhas = Guarda<Set<String>>([])
    @StateObject private var lingua = Guarda<String>("pt")
    @StateObject private var voz = Guarda<String>("")
    @AppStorage("nomesDaFala") private var nomes = ""

    var vozes: [Voz] { Voz.todas.filter { $0.idiomas.contains(lingua.v) } }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Trocar a voz do vídeo").font(.headline)
            Text("O app ouve a fala do vídeo e escreve o texto, dividido em trechos. Você confere e muda o que quiser. Depois ele grava tudo com a voz escolhida, cada trecho no mesmo lugar. Nada sai para a internet.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Picker("Língua falada no vídeo", selection: $lingua.v) {
                Text("Português").tag("pt"); Text("Inglês").tag("en"); Text("Espanhol").tag("es")
            }.pickerStyle(.segmented)
            if vozes.isEmpty { Label("Falta uma voz nesta língua. Crie em Ajuda → Vozes…", systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.orange) }
            else { Picker("Voz nova", selection: $voz.v) { ForEach(vozes) { Text($0.nome).tag($0.id) } }.fixedSize() }
            VStack(alignment: .leading, spacing: 6) {
                Text("Onde está a fala")
                if e.trilhasGravadas.isEmpty { Text("O projeto não tem vídeo nem som com fala gravada.").font(.caption).foregroundStyle(.secondary) }
                ForEach(e.trilhasGravadas) { t in
                    Toggle(isOn: Binding(get: { trilhas.v.contains(t.id) }, set: { if $0 { trilhas.v.insert(t.id) } else { trilhas.v.remove(t.id) } })) {
                        Label(t.nome, systemImage: t.tipo == .video ? "film" : "waveform")
                    }.toggleStyle(.checkbox)
                }
                Text("Ao gerar a voz nova, o som destes clipes fica mudo. Música e ruídos gravados junto com a fala também somem.").font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("Nomes próprios (opcional)")
                TextField("MJRoBot, Saturno V, UNIFEI", text: $nomes)
                Text("Separe com vírgulas. Ajuda a escrever certo os nomes que aparecem na fala.").font(.caption).foregroundStyle(.secondary)
            }
            if e.projeto.narracoes.contains(where: { $0.trecho == true }) {
                Label("Os trechos que já existem, com as mudanças no texto, serão substituídos (⌘Z desfaz).", systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.orange)
            }
            if e.projeto.narracoes.contains(where: { $0.trecho != true && $0.som != nil }) {
                Text("As vozes criadas neste projeto se trocam no Roteiro, em Voz.").font(.caption).foregroundStyle(.secondary)
            }
            HStack {
                Spacer()
                Button("Cancelar") { e.folhaTrocarVoz = false }.keyboardShortcut(.cancelAction)
                Button("Escrever a fala") {
                    e.folhaTrocarVoz = false
                    e.escreverFala(trilhas: trilhas.v, lingua: lingua.v, nomes: nomes.trimmingCharacters(in: .whitespacesAndNewlines), voz: voz.v)
                }.keyboardShortcut(.defaultAction).disabled(trilhas.v.isEmpty || !vozes.contains { $0.id == voz.v })
            }
        }
        .padding(20).frame(width: 460)
        .onAppear { trilhas.v = e.trilhasGravadasDeFala; if let l = e.projeto.lingua { lingua.v = l }; acertarVoz() }
        .onChange(of: lingua.v) { acertarVoz() }
    }
    func acertarVoz() { if !vozes.contains(where: { $0.id == voz.v }) { voz.v = vozes.first?.id ?? "" } }
}
