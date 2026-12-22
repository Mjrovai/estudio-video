import AppKit
import EstudioCore
import SwiftUI

extension Estado {
    /// Pasta da versão: ao lado da do projeto aberto.
    func lugarDaVersao(_ nome: String) -> URL {
        let raiz = PastaProjeto.eh(url) ? url!.deletingLastPathComponent().deletingLastPathComponent() : Estado.pastaDosProjetos()
        return raiz.appendingPathComponent(nome)
    }

    /// Traduz uma cópia do projeto, cria a pasta dela e a abre. O original fica como está no disco.
    func criarVersao(para: String, nome: String, titulos: Bool, com a: Assistente) {
        guard tarefaNarracao == nil else { return }
        let destino = lugarDaVersao(nome), original = projeto, origem = pasta, deQuem = url
        guard !FileManager.default.fileExists(atPath: destino.path) else { mensagem = "Já existe uma pasta \(nome)."; return }
        narrando = (0, "começando"); mensagem = nil
        tarefaNarracao = Task {
            defer { narrando = nil; tarefaNarracao = nil }
            do {
                let r = try await VersaoLingua.criar(original, para: para, titulos: titulos, com: a) { f, etapa in Task { @MainActor in if self.narrando != nil { self.narrando = (f, etapa) } } }
                let temp = destino.deletingLastPathComponent().appendingPathComponent(".\(nome)-\(UUID().uuidString.prefix(6))")
                do {
                    let j = try PastaProjeto.juntar(r.projeto, de: origem, em: temp)
                    var p = j.projeto; p.nome = nome
                    try p.gravar(temp.appendingPathComponent("projeto.json"))
                    try FileManager.default.moveItem(at: temp, to: destino)
                    try PastaProjeto.gravar(p, em: destino)
                } catch { try? FileManager.default.removeItem(at: temp); throw error }
                let resumo = "Versão em \(Traducao.nomeDaLingua(para)): \(r.textos) texto(s) da narração, \(r.titulos) título(s)\(r.legendas > 0 ? ", \(r.legendas) legendas" : "") traduzidos."
                    + (r.falhas > 0 ? " \(r.falhas) ficaram na língua original." : "")
                // mexeram no original enquanto traduzia: não o fecha por cima
                guard url == deQuem, projeto == original, !modificado else {
                    lembrar(destino.appendingPathComponent("projeto.json"))
                    mensagem = resumo + " Está em \(Estado.curto(destino)); abra por Arquivo → Abrir recente."; return
                }
                abrir(destino)
                mensagem = (mensagem.map { $0 + " " } ?? "") + resumo + (projeto.narracoes.isEmpty ? "" : " Revise e gere a voz.")
                if projeto.narracoes.contains(where: { $0.clipe != nil }) { abrirRoteiro() }
            } catch { mensagem = Task.isCancelled || error is CancellationError ? "Versão cancelada. Nada foi criado." : "Não criei a versão: \(error.localizedDescription)" }
        }
    }
}

/// Janela "Criar versão em outra língua".
struct FolhaVersao: View {
    @EnvironmentObject var e: Estado
    @StateObject private var para = Guarda<String>("")
    @StateObject private var nome = Guarda<String>("")
    @StateObject private var titulos = Guarda<Bool>(true)
    @StateObject private var modelos = Guarda<[Assistente]?>(nil)
    @AppStorage("rascunhoModelo") private var escolhido = ""
    var modelo: Assistente? { modelos.v?.first { $0.id == escolhido } ?? modelos.v?.first }

    static func sugestao(_ nome: String, _ l: String) -> String {
        nome.replacingOccurrences(of: #" - (PT|EN|ES)$"#, with: "", options: .regularExpression) + " - " + l.uppercased()
    }
    var limpo: String { nome.v.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-") }

    var body: some View {
        let ns = e.projeto.narracoes.filter { !$0.vazia }, de = e.linguaDoRascunho
        let existe = !limpo.isEmpty && FileManager.default.fileExists(atPath: e.lugarDaVersao(limpo).path)
        VStack(alignment: .leading, spacing: 14) {
            Text("Criar versão em outra língua").font(.headline)
            Text("Faz uma cópia deste projeto e traduz os textos nela. Depois você revisa e gera a voz. Este projeto não muda, e nada sai para a internet.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Picker("De \(Traducao.nomeDaLingua(de)) para", selection: Binding(get: { para.v }, set: { para.v = $0; nome.v = Self.sugestao(e.nomeProjeto, $0) })) {
                ForEach(["pt", "en", "es"].filter { $0 != de }, id: \.self) { Text(Traducao.nomeDaLingua($0)).tag($0) }
            }
            HStack { Text("Nome"); TextField("", text: $nome.v) }
            if existe { Label("Já existe uma pasta com este nome.", systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.orange) }
            else { Text("Pasta: \(Estado.curto(e.lugarDaVersao(limpo)))").font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle) }
            if let ms = modelos.v {
                if ms.isEmpty { Label("Nem o Splash nem o Ollama estão respondendo. Abra um deles e tente de novo.", systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.orange) }
                else { Picker("Modelo", selection: Binding(get: { modelo?.id ?? "" }, set: { escolhido = $0 })) { ForEach(ms) { Text($0.nome).tag($0.id) } } }
            } else { HStack { ProgressView().controlSize(.small); Text("procurando modelos…").font(.caption) } }
            if !e.projeto.titulos.isEmpty { Toggle("Traduzir também os títulos na tela (\(e.projeto.titulos.count))", isOn: $titulos.v) }
            if ns.isEmpty { Label("Este projeto não tem narração escrita. Falas gravadas continuam na língua original.", systemImage: "info.circle").font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
            else { Text("\(ns.count) texto\(ns.count > 1 ? "s" : "") de narração. O que está escrito dentro dos slides e das imagens não muda.").font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
            if e.modificado || e.url == nil { Label("Este projeto tem mudanças não salvas. Elas serão salvas nele antes de criar a cópia.", systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true) }
            HStack {
                Spacer()
                Button("Cancelar") { e.folhaVersao = false }.keyboardShortcut(.cancelAction)
                Button(e.modificado || e.url == nil ? "Salvar e criar" : "Criar") {
                    guard let m = modelo else { return }
                    let l = para.v, n = limpo, t = titulos.v
                    e.folhaVersao = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {   // a folha fecha antes de um painel de salvar
                        if e.modificado || e.url == nil { guard e.salvar() else { return } }
                        e.criarVersao(para: l, nome: n, titulos: t, com: m)
                    }
                }.keyboardShortcut(.defaultAction).disabled(modelo == nil || para.v.isEmpty || limpo.isEmpty || existe)
            }
        }
        .padding(20).frame(width: 480)
        .onAppear {
            para.v = ["es", "en", "pt"].first { $0 != de }!; nome.v = Self.sugestao(e.nomeProjeto, para.v)
            Task { modelos.v = await Assistente.disponiveis() }
        }
    }
}
