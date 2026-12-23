import AppKit
import EstudioCore
import SwiftUI

/// Legendas que o modelo não traduziu, por língua (tempos na linha do tempo).
final class Faltas: @unchecked Sendable {
    private var v: [(String, [Double])] = [], tranca = NSLock()
    func por(_ l: String, _ ts: [Double]) { tranca.lock(); v.append((l, ts)); tranca.unlock() }
    var texto: String {
        tranca.lock(); defer { tranca.unlock() }
        return v.map { l, ts in " Em \(Traducao.nomeDaLingua(l)), ficou por traduzir: " + ts.prefix(6).map(tempoCurto).joined(separator: ", ") + (ts.count > 6 ? " e mais \(ts.count - 6)" : "") + "." }.joined()
    }
}

extension Estado {

    func traduzirLegendas(de: String, para: [String], nomes: String, com a: Assistente) {
        guard tarefaTraducao == nil, let origem = projeto.legendas.first(where: { $0.lingua == de }) else { return }
        traduzindo = 0; mensagem = nil
        tarefaTraducao = Task {
            defer { traduzindo = nil; tarefaTraducao = nil }
            var prontas: [Legendas] = []
            let falta = Faltas()
            // o que já ficou pronto entra no projeto mesmo se a língua seguinte falhar
            @MainActor func guardar() {
                guard !prontas.isEmpty else { return }
                mudar { p in for n in prontas { if let i = p.legendas.firstIndex(where: { $0.lingua == n.lingua }) { p.legendas[i] = n } else { p.legendas.append(n) } } }
                legendaSel = nil; linguaVista = prontas[0].lingua
            }
            do {
                for (k, l) in para.enumerated() {
                    let itens = try await Traducao.traduzir(origem.itens, de: de, para: l, nomes: nomes, com: a, semTraducao: { x in falta.por(l, x.map { origem.itens[$0].inicio }) }) { f in
                        Task { @MainActor in if self.traduzindo != nil { self.traduzindo = (Double(k) + f) / Double(para.count) } }
                    }
                    prontas.append(Legendas(lingua: l, itens: itens))
                }
                try Task.checkCancellation()
                guardar()
                mensagem = "Legendas traduzidas para \(para.map(Traducao.nomeDaLingua).joined(separator: " e ")). Revise antes de publicar." + falta.texto
                abrirRevisao(original: de, traducao: para.first)
            } catch {
                let parou = Task.isCancelled ? "Tradução cancelada." : error.localizedDescription
                guardar()
                mensagem = prontas.isEmpty ? parou : "Ficou pronta a tradução para \(prontas.map { Traducao.nomeDaLingua($0.lingua) }.joined(separator: " e ")). A seguinte não: \(parou)" + falta.texto
            }
        }
    }

    /// Janela à parte, para o preview continuar visível enquanto se revisa.
    func abrirRevisao(original: String? = nil, traducao: String? = nil) {
        let ls = projeto.legendas.map(\.lingua)
        guard ls.count > 1 else { mensagem = "Para revisar lado a lado, o projeto precisa de legendas em duas línguas."; return }
        let o = original ?? ls[0]
        let t = traducao ?? (linguaAtual.flatMap { $0 == o ? nil : $0 } ?? ls.first { $0 != o }!)
        revisao = (o, t)
        if let w = janelaRevisao { w.makeKeyAndOrderFront(nil); return }
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 620), styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
        w.title = "Revisar tradução"
        w.identifier = NSUserInterfaceItemIdentifier("revisao")
        w.isReleasedWhenClosed = false
        w.contentView = NSHostingView(rootView: Revisao().environmentObject(self))
        w.center(); w.makeKeyAndOrderFront(nil)
        janelaRevisao = w
    }

    /// Muda o texto de uma legenda de qualquer língua. Várias teclas seguidas viram um só desfazer.
    func mudarTexto(_ id: String, lingua: String, _ texto: String) {
        guard let l = projeto.legendas.firstIndex(where: { $0.lingua == lingua }),
              let i = projeto.legendas[l].itens.firstIndex(where: { $0.id == id }), projeto.legendas[l].itens[i].texto != texto else { return }
        if edicaoTexto != id { comecarArraste(); edicaoTexto = id }
        arrastar { $0.legendas[l].itens[i].texto = texto }
    }
}

/// Janela "Traduzir legendas": de qual, para quais, com que modelo.
struct FolhaTraducao: View {
    @EnvironmentObject var e: Estado
    @StateObject private var de = Guarda<String>("")
    @StateObject private var para = Guarda<Set<String>>([])
    @StateObject private var modelos = Guarda<[Assistente]?>(nil)
    @AppStorage("assistenteTraducao") private var escolhido = ""
    @AppStorage("nomesDaFala") private var nomes = ""

    static let linguas = ["pt", "en", "es"]
    var destinos: [String] { Self.linguas.filter { $0 != String(de.v.lowercased().prefix(2)) } }
    /// Se o projeto já usa "pt-BR", a tradução para português fica nesse código.
    func codigo(_ l: String) -> String { e.projeto.legendas.first { $0.lingua.lowercased().prefix(2) == l }?.lingua ?? l }
    var trocadas: [String] { destinos.filter(para.v.contains).map(codigo).filter { c in e.projeto.legendas.contains { $0.lingua == c && !$0.itens.isEmpty } } }
    var modelo: Assistente? { modelos.v?.first { $0.id == escolhido } ?? modelos.v?.first }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Traduzir legendas").font(.headline)
            Text("Um modelo deste Mac traduz o texto. Os tempos e a posição de cada legenda não mudam. Nada sai para a internet.").font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Picker("Traduzir de", selection: $de.v) {
                ForEach(e.projeto.legendas, id: \.lingua) { Text("\(Traducao.nomeDaLingua($0.lingua)) (\($0.itens.count))").tag($0.lingua) }
            }
            HStack(spacing: 16) {
                Text("Para")
                ForEach(destinos, id: \.self) { l in
                    Toggle(Traducao.nomeDaLingua(l), isOn: Binding(get: { para.v.contains(l) }, set: { if $0 { para.v.insert(l) } else { para.v.remove(l) } })).toggleStyle(.checkbox)
                }
            }
            if let ms = modelos.v {
                if ms.isEmpty {
                    Label("Nem o Splash nem o Ollama estão respondendo. Abra um deles e tente de novo.", systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.orange)
                } else {
                    Picker("Modelo", selection: Binding(get: { modelo?.id ?? "" }, set: { escolhido = $0 })) {
                        ForEach(ms) { Text($0.nome).tag($0.id) }
                    }
                    if modelo?.servico == .ollama { Text("O Ollama carrega o modelo na memória antes de começar; os grandes demoram mais.").font(.caption).foregroundStyle(.secondary) }
                }
            } else { HStack { ProgressView().controlSize(.small); Text("procurando modelos…").font(.caption) } }
            VStack(alignment: .leading, spacing: 4) {
                Text("Nomes que não se traduzem (opcional)")
                TextField("MJRoBot, Saturno V, UNIFEI", text: $nomes)
            }
            if !trocadas.isEmpty {
                Label("As legendas que já existem em \(trocadas.map(Traducao.nomeDaLingua).joined(separator: " e ")) serão substituídas (⌘Z desfaz).", systemImage: "exclamationmark.triangle")
                    .font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Spacer()
                Button("Cancelar") { e.folhaTraducao = false }.keyboardShortcut(.cancelAction)
                Button("Traduzir") {
                    guard let m = modelo else { return }
                    e.folhaTraducao = false
                    e.traduzirLegendas(de: de.v, para: destinos.filter(para.v.contains).map(codigo), nomes: nomes.trimmingCharacters(in: .whitespacesAndNewlines), com: m)
                }.keyboardShortcut(.defaultAction).disabled(modelo == nil || !destinos.contains(where: para.v.contains))
            }
        }
        .padding(20).frame(width: 460)
        .onAppear {
            de.v = e.projeto.legendas.first { $0.lingua == e.transcrita?.lingua }?.lingua ?? e.linguaAtual ?? ""
            if nomes.isEmpty, e.transcrita != nil { nomes = UserDefaults.standard.string(forKey: "nomesDasLegendas") ?? NomesEmEdicao.padrao }
            // sugere as línguas que ainda faltam
            para.v = Set(destinos.filter { l in !e.projeto.legendas.contains { $0.lingua.lowercased().prefix(2) == l } })
            Task { modelos.v = await Assistente.disponiveis() }
        }
    }
}

/// Original à esquerda, tradução editável à direita.
struct Revisao: View {
    @EnvironmentObject var e: Estado
    @StateObject private var soAvisos = Guarda<Bool>(false)

    func escolha(_ titulo: String, _ v: Binding<String>) -> some View {
        Picker(titulo, selection: v) { ForEach(e.projeto.legendas, id: \.lingua) { Text(Traducao.nomeDaLingua($0.lingua)).tag($0.lingua) } }.fixedSize()
    }

    var body: some View {
        let o = e.projeto.legendas.first { $0.lingua == e.revisao.0 }?.itens ?? []
        let t = e.projeto.legendas.first { $0.lingua == e.revisao.1 }?.itens ?? []
        let avisos = t.filter { Traducao.aviso($0) != nil }.count
        VStack(spacing: 0) {
            HStack(spacing: 16) {
                escolha("Original", Binding(get: { e.revisao.0 }, set: { e.revisao.0 = $0 }))
                escolha("Tradução", Binding(get: { e.revisao.1 }, set: { e.revisao.1 = $0; e.linguaVista = $0; e.legendaSel = nil }))
                Spacer()
                if avisos > 0 || soAvisos.v { Toggle("Só as com aviso (\(avisos))", isOn: $soAvisos.v).toggleStyle(.checkbox) }
            }.padding(12)
            Divider()
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(soAvisos.v ? t.filter { Traducao.aviso($0) != nil } : t) { l in
                        LinhaRevisao(l: l, original: Traducao.par(l, em: o), lingua: e.revisao.1)
                        Divider()
                    }
                }
            }
            Divider()
            Text("Clique no tempo para ver a legenda no vídeo. Enter quebra a linha. As mudanças entram no projeto na hora; salve com ⌘S.")
                .font(.caption).foregroundStyle(.secondary).padding(8)
        }
        .frame(minWidth: 640, minHeight: 360)
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

struct LinhaRevisao: View {
    @EnvironmentObject var e: Estado
    let l: Legenda, original: String, lingua: String
    var body: some View {
        let aqui = l.inicio <= e.cabeca && e.cabeca < l.fim
        HStack(alignment: .top, spacing: 12) {
            Button { e.player.pause(); e.linguaVista = lingua; e.legendaSel = l.id; e.irPara(l.inicio + 0.05) } label: {
                Text(relogio(l.inicio)).font(.system(size: 11, design: .monospaced))
            }.buttonStyle(.link).frame(width: 62, alignment: .leading).help("Ver no vídeo")
            Text(original).font(.system(size: 13)).foregroundStyle(.secondary).textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                CampoTexto(ler: { e.projeto.legendas.first { $0.lingua == lingua }?.itens.first { $0.id == l.id }?.texto ?? "" }, gravar: { e.mudarTexto(l.id, lingua: lingua, $0) })
                    .frame(height: 44)
                    .background(Color(nsColor: .textBackgroundColor)).clipShape(RoundedRectangle(cornerRadius: 4))
                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.secondary.opacity(0.35)))
                if let a = Traducao.aviso(l) { Label(a, systemImage: "exclamationmark.triangle").font(.caption2).foregroundStyle(.orange) }
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 12).padding(.vertical, 7)
        .background(aqui ? corLegenda.opacity(0.18) : Color.clear)
    }
}
