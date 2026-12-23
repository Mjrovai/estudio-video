import EstudioCore
import SwiftUI

extension Estado {

    /// Trilhas que podem ter fala: as que têm clipes de som ou de vídeo.
    var trilhasComSom: [Trilha] {
        projeto.trilhas.filter { $0.clipes.contains { tipoMidia($0.arquivo) != .imagem } }
    }

    /// Sugestão: trilhas de áudio que não são de efeitos nem música; sem nenhuma, as de vídeo (aula gravada).
    var trilhasDeFala: Set<String> {
        let fora = ["efeito", "música", "musica", "fundo", "ambiente"]
        let a = trilhasComSom.filter { t in t.tipo == .audio && !fora.contains { t.nome.lowercased().contains($0) } }
        return Set((a.isEmpty ? trilhasComSom.filter { $0.tipo == .video } : a).map(\.id))
    }

    func gerarLegendas(trilhas: Set<String>, lingua: String, nomes: String) {
        guard tarefaFala == nil else { return }
        let p = projeto, pasta = pasta
        transcrevendo = 0; mensagem = nil
        tarefaFala = Task {
            defer { transcrevendo = nil; tarefaFala = nil }
            do {
                let itens = try await Transcricao.legendas(p, pasta: pasta, trilhas: trilhas, lingua: lingua, nomes: nomes) { f in
                    Task { @MainActor in if self.transcrevendo != nil { self.transcrevendo = f } }
                }
                guard !itens.isEmpty else { mensagem = "Não encontrei fala nas trilhas escolhidas."; return }
                mudar { p in
                    if let l = p.legendas.firstIndex(where: { $0.lingua == lingua }) { p.legendas[l].itens = itens }
                    else { p.legendas.append(Legendas(lingua: lingua, itens: itens)) }
                }
                linguaVista = lingua; legendaSel = nil
                mensagem = "\(itens.count) legendas em \(lingua) geradas da fala. Confira nomes e números."
            } catch {
                mensagem = Task.isCancelled ? "Transcrição cancelada." : error.localizedDescription
            }
        }
    }
}

/// Janela "Gerar legendas da fala": língua, trilhas a ouvir e nomes próprios.
struct FolhaFala: View {
    @EnvironmentObject var e: Estado
    @StateObject private var trilhas = Guarda<Set<String>>([])
    @StateObject private var lingua = Guarda<String>("pt")
    @AppStorage("nomesDaFala") private var nomes = ""

    var jaTem: Int { e.projeto.legendas.first { $0.lingua == lingua.v }?.itens.count ?? 0 }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Gerar legendas da fala").font(.headline)
            Text("O Whisper deste Mac ouve as trilhas e escreve as legendas. Nada sai para a internet.").font(.caption).foregroundStyle(.secondary)
            if let g = e.transcrita {
                VStack(alignment: .leading, spacing: 8) {
                    Label("Esta gravação já foi ouvida em Limpar gravação.", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    Text("As legendas saem na hora, só do que ficou no vídeo. Em seguida o app procura nomes escritos errado e mostra a lista para você conferir.").font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    Button("Criar legendas em \(Traducao.nomeDaLingua(g.lingua))") {
                        e.folhaFala = false
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { let n = e.projeto.legendas; e.legendasDaGravacao(); if e.projeto.legendas != n { e.abrirNomes(procurar: true) } }
                    }.buttonStyle(.borderedProminent).controlSize(.large)
                }.padding(12).frame(maxWidth: .infinity, alignment: .leading).background(RoundedRectangle(cornerRadius: 8).fill(Color.gray.opacity(0.1)))
                Text("Ou ouvir tudo de novo:").font(.callout.bold())
            }
            Picker("Língua falada", selection: $lingua.v) {
                Text("Português").tag("pt"); Text("Inglês").tag("en"); Text("Espanhol").tag("es")
            }.pickerStyle(.segmented)
            VStack(alignment: .leading, spacing: 6) {
                Text("Ouvir estas trilhas")
                if e.trilhasComSom.isEmpty { Text("O projeto ainda não tem som nem vídeo.").font(.caption).foregroundStyle(.secondary) }
                ForEach(e.trilhasComSom) { t in
                    Toggle(isOn: Binding(get: { trilhas.v.contains(t.id) }, set: { if $0 { trilhas.v.insert(t.id) } else { trilhas.v.remove(t.id) } })) {
                        Label(t.nome, systemImage: t.tipo == .video ? "film" : "waveform")
                    }.toggleStyle(.checkbox)
                }
                Text("Deixe de fora música, efeitos e falas em outra língua.").font(.caption).foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("Nomes próprios (opcional)")
                TextField("MJRoBot, Saturno V, UNIFEI", text: $nomes)
                Text("Separe com vírgulas. Ajuda a escrever certo os nomes que aparecem na fala.").font(.caption).foregroundStyle(.secondary)
            }
            if jaTem > 0 {
                Label("As \(jaTem) legendas em \(lingua.v) que já existem serão substituídas (⌘Z desfaz).", systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.orange)
            }
            HStack {
                Spacer()
                Button("Cancelar") { e.folhaFala = false }.keyboardShortcut(.cancelAction)
                Button(e.transcrita == nil ? "Gerar" : "Ouvir de novo") {
                    e.folhaFala = false
                    e.gerarLegendas(trilhas: trilhas.v, lingua: lingua.v, nomes: nomes.trimmingCharacters(in: .whitespacesAndNewlines))
                }.disabled(trilhas.v.isEmpty)
            }
        }
        .padding(20).frame(width: 440)
        .onAppear { trilhas.v = e.trilhasDeFala }
    }
}
