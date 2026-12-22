import EstudioCore
import SwiftUI

extension Estado {
    /// Imagens da linha do tempo, na ordem do Roteiro.
    var imagensDoRoteiro: [Clipe] {
        projeto.trilhas.filter { $0.tipo == .video }.flatMap(\.clipes).filter { $0.pip == nil }.sorted { $0.inicio < $1.inicio }
    }
    var semTexto: [Clipe] {
        let com = Set(projeto.narracoes.filter { !$0.vazia }.compactMap(\.clipe))
        return imagensDoRoteiro.filter { tipoMidia($0.arquivo) == .imagem && !com.contains($0.id) }
    }
    /// Rascunhos da IA que ninguém editou nem marcou como revisados (as traduções do texto da pessoa não contam).
    var rascunhosDaIA: [Clipe] {
        let r = Set(projeto.narracoes.filter { $0.rascunho == true && $0.traduzido != true }.compactMap(\.clipe))
        return imagensDoRoteiro.filter { tipoMidia($0.arquivo) == .imagem && r.contains($0.id) }
    }
    var linguaDoRascunho: String { projeto.narracoes.last { $0.clipe != nil }?.lingua ?? projeto.lingua ?? "pt" }

    /// Escreve o rascunho das imagens dadas. Só preenche as vazias; `outra` pede uma versão diferente da que está lá; `refazer` escreve do zero, por cima do que houver.
    func rascunhar(_ clipes: [String], outra: Bool = false, refazer deNovo: Bool = false, com escolhido: Assistente? = nil) {
        guard tarefaNarracao == nil else { return }
        let alvo = imagensDoRoteiro.enumerated().filter { clipes.contains($0.element.id) && tipoMidia($0.element.arquivo) == .imagem }
        guard !alvo.isEmpty else { return }
        let d = UserDefaults.standard, lingua = linguaDoRascunho
        let tamanho = Rascunho.Tamanho(rawValue: d.string(forKey: "rascunhoTamanho") ?? "") ?? .media
        let orientacao = (d.string(forKey: "rascunhoOrientacao") ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let noComeco = Dictionary(projeto.narracoes.compactMap { n in n.clipe.map { ($0, n.texto) } }, uniquingKeysWith: { a, _ in a })
        narrando = (0, "procurando o modelo"); mensagem = nil
        tarefaNarracao = Task {
            defer { narrando = nil; tarefaNarracao = nil }
            var feitos = 0, desfazerDepois = -1
            func fim(_ s: String) -> String { feitos == 0 ? s : s + (s.isEmpty ? "" : " ") + "\(feitos) rascunho\(feitos > 1 ? "s" : "") da IA. Confira os fatos antes de gerar a voz. ⌘Z desfaz." }
            do {
                var modelo = escolhido
                if modelo == nil {
                    let ms = await Assistente.disponiveis().filter(\.visao), id = d.string(forKey: "rascunhoModelo")
                    modelo = ms.first { $0.id == id } ?? ms.first
                }
                guard let modelo else { mensagem = "Não achei um modelo que leia imagens. Abra o Splash ou o Ollama e tente de novo."; return }
                for (k, (i, c)) in alvo.enumerated() {
                    if self.narrando != nil { narrando = (Double(k) / Double(alvo.count), alvo.count > 1 ? "escrevendo o slide \(k + 1) de \(alvo.count)" : "escrevendo o rascunho") }
                    // lê o projeto de agora: inclui o que acabou de ser escrito
                    let todos = imagensDoRoteiro
                    @MainActor func texto(_ id: String) -> String? { projeto.narracoes.first { $0.clipe == id && !$0.vazia }?.falado }
                    guard todos.contains(where: { $0.id == c.id }) else { continue }
                    let antes = todos.prefix { $0.id != c.id }.suffix(2).compactMap { texto($0.id) }
                    let trocar = outra || deNovo, velho = deNovo ? noComeco[c.id] : outra ? projeto.narracoes.first { $0.clipe == c.id }?.texto : nil
                    if !trocar, texto(c.id) != nil { continue }
                    let r = try await Rascunho.escrever(imagem: Projeto.url(c.arquivo, pasta: pasta), numero: i + 1, titulos: todos.enumerated().map { $1.nome ?? "\($0 + 1)." }, antes: Array(antes),
                                                        lingua: lingua, tamanho: tamanho, orientacao: orientacao, evitar: outra ? velho : nil, com: modelo)
                    try Task.checkCancellation()
                    guard imagensDoRoteiro.contains(where: { $0.id == c.id }) else { if feitos == 0 && alvo.count == 1 { return }; continue }
                    // a pessoa escreveu neste slide enquanto o modelo pensava: vale o texto dela
                    let agora = projeto.narracoes.first { $0.clipe == c.id }
                    if trocar ? (agora?.texto != velho) : !(agora?.vazia ?? true) { continue }
                    if desfazer.count != desfazerDepois { comecarArraste() }
                    desfazerDepois = desfazer.count; edicaoTexto = nil
                    arrastar { p in
                        if let j = p.narracoes.firstIndex(where: { $0.clipe == c.id }) { p.narracoes[j].texto = r; p.narracoes[j].rascunho = true; p.narracoes[j].slideMudou = nil; p.narracoes[j].traduzido = nil; return }
                        var n = Narracao(clipe: c.id, inicio: c.inicio); n.texto = r; n.lingua = lingua; n.rascunho = true
                        let u = p.narracoes.last { $0.clipe != nil }
                        n.voz = u?.voz ?? Voz.todas.first { $0.idiomas.contains(lingua) }?.id ?? "rovai"; n.comLegenda = u?.comLegenda ?? true
                        p.narracoes.append(n)
                    }
                    terminarArraste(); feitos += 1
                }
                mensagem = fim("")
            } catch { mensagem = fim(Task.isCancelled || error is CancellationError ? "Parei de escrever." : error.localizedDescription) }
        }
    }
}

extension Estado {
    /// Língua em que se narra o projeto todo: muda a voz de todas as imagens. Os textos só mudam com `traduzirTextos`.
    func narrarEm(_ l: String) {
        mudar { p in
            p.lingua = l
            for k in p.narracoes.indices where p.narracoes[k].clipe != nil {
                p.narracoes[k].lingua = l
                if !(Voz.com(p.narracoes[k].voz)?.idiomas.contains(l) ?? false), let v = Voz.todas.first(where: { $0.idiomas.contains(l) }) { p.narracoes[k].voz = v.id }
            }
        }
    }
    /// Textos das imagens que estão noutra língua que não a da narração.
    var textosNoutraLingua: [Narracao] {
        projeto.narracoes.filter { n in n.clipe != nil && !n.vazia && Rascunho.lingua(de: n.texto).map { $0 != n.lingua } ?? false }
    }
    func traduzirTextos() {
        guard tarefaNarracao == nil else { return }
        let ns = textosNoutraLingua.sorted { projeto.comeco($0) < projeto.comeco($1) }
        guard !ns.isEmpty else { return }
        narrando = (0, "procurando o modelo"); mensagem = nil
        tarefaNarracao = Task {
            defer { narrando = nil; tarefaNarracao = nil }
            var feitos = 0, falhas = 0, desfazerDepois = -1
            func fim(_ s: String) -> String { s + "\(feitos) texto\(feitos == 1 ? "" : "s") traduzido\(feitos == 1 ? "" : "s")." + (falhas > 0 ? " \(falhas) não saíram bem e ficaram como estavam." : "") + " Revise antes de gerar a voz." }
            let ms = await Assistente.disponiveis(), id = UserDefaults.standard.string(forKey: "rascunhoModelo")
            guard let modelo = ms.first(where: { $0.id == id }) ?? ms.first else { mensagem = "Nem o Splash nem o Ollama estão respondendo. Abra um deles e tente de novo."; return }
            do {
                for (k, n) in ns.enumerated() {
                    if narrando != nil { narrando = (Double(k) / Double(ns.count), "traduzindo o texto \(k + 1) de \(ns.count)") }
                    let r: String
                    do { r = try await Rascunho.traduzir(n.texto, para: n.lingua, com: modelo) } catch ErroTraducao.resposta { falhas += 1; continue }
                    try Task.checkCancellation()
                    guard projeto.narracoes.contains(where: { $0.id == n.id && $0.texto == n.texto && $0.lingua == n.lingua }) else { continue }
                    if desfazer.count != desfazerDepois { comecarArraste() }
                    desfazerDepois = desfazer.count; edicaoTexto = nil
                    arrastar { p in if let j = p.narracoes.firstIndex(where: { $0.id == n.id }) { p.narracoes[j].texto = r; p.narracoes[j].rascunho = true; p.narracoes[j].traduzido = true } }
                    terminarArraste(); feitos += 1
                }
                mensagem = fim("")
            } catch { mensagem = fim(Task.isCancelled || error is CancellationError ? "Parei de traduzir. " : error.localizedDescription + " ") }
        }
    }
}

/// "12 textos estão em inglês": oferece a tradução para a língua da narração.
struct AvisoLingua: View {
    @EnvironmentObject var e: Estado
    var body: some View {
        let ns = e.textosNoutraLingua
        if let p = ns.first {
            let para = Traducao.nomeDaLingua(p.lingua), de = Set(ns.compactMap { Rascunho.lingua(de: $0.texto) })
            HStack(spacing: 10) {
                Label("\(ns.count) texto\(ns.count > 1 ? "s estão" : " está") em \(de.map(Traducao.nomeDaLingua).sorted().joined(separator: " e ")), e a narração é em \(para).", systemImage: "character.bubble").foregroundStyle(.orange)
                Button("Traduzir para \(para)") { e.traduzirTextos() }.disabled(e.narrando != nil).help("Um modelo deste Mac traduz os textos. ⌘Z volta ao original")
                Spacer()
            }.font(.callout).padding(.horizontal, 12).padding(.bottom, 10)
        }
    }
}

/// Botão do Roteiro: opções e "escrever os que estão sem texto".
struct BotaoRascunho: View {
    @EnvironmentObject var e: Estado
    @StateObject private var aberto = Guarda<Bool>(false)
    var body: some View {
        let n = e.semTexto.count
        Button { aberto.v = true } label: { Label(n > 0 ? "Escrever com IA (\(n))…" : e.rascunhosDaIA.isEmpty ? "Escrever com IA…" : "Refazer com IA…", systemImage: "sparkles") }
            .fixedSize().disabled(e.narrando != nil).help("Um modelo deste Mac olha cada slide sem texto e escreve um primeiro rascunho da narração")
            .popover(isPresented: $aberto.v, arrowEdge: .bottom) { OpcoesRascunho(fechar: { aberto.v = false }).environmentObject(e) }
    }
}

struct OpcoesRascunho: View {
    @EnvironmentObject var e: Estado
    let fechar: () -> Void
    @StateObject private var modelos = Guarda<[Assistente]?>(nil)
    @AppStorage("rascunhoModelo") private var escolhido = ""
    @StateObject private var quais = Guarda<Int>(0)      // 0 vazios, 1 rascunhos da IA, 2 todos
    @AppStorage("rascunhoTamanho") private var tamanho = Rascunho.Tamanho.media.rawValue
    @AppStorage("rascunhoOrientacao") private var orientacao = ""
    var modelo: Assistente? { modelos.v?.first { $0.id == escolhido } ?? modelos.v?.first }

    var body: some View {
        let vazios = e.semTexto, crus = e.rascunhosDaIA, imagens = e.imagensDoRoteiro.filter { tipoMidia($0.arquivo) == .imagem }
        let alvo = quais.v == 0 ? vazios : quais.v == 1 ? imagens.filter { i in vazios.contains { $0.id == i.id } || crus.contains { $0.id == i.id } } : imagens
        let meus = imagens.count - vazios.count - crus.count
        VStack(alignment: .leading, spacing: 12) {
            Text("Escrever a narração com IA").font(.headline)
            Text("O modelo olha a imagem de cada slide sem texto e escreve um primeiro rascunho, na língua que você escolher. Nada sai para a internet.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if let ms = modelos.v {
                if ms.isEmpty { Label("Nenhum modelo que leia imagens está respondendo. Abra o Splash ou o Ollama.", systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.orange) }
                else { Picker("Modelo", selection: Binding(get: { modelo?.id ?? "" }, set: { escolhido = $0 })) { ForEach(ms) { Text($0.nome).tag($0.id) } } }
            } else { HStack { ProgressView().controlSize(.small); Text("procurando modelos…").font(.caption) } }
            Picker("Narrar em", selection: Binding(get: { e.linguaDoRascunho }, set: { e.narrarEm($0) })) { Text("Português").tag("pt"); Text("Inglês").tag("en"); Text("Espanhol").tag("es") }
                .help("Pode ser diferente da língua dos slides")
            Picker("Cada slide", selection: $tamanho) { ForEach(Rascunho.Tamanho.allCases, id: \.rawValue) { Text($0.nome).tag($0.rawValue) } }
            VStack(alignment: .leading, spacing: 4) {
                Text("Orientação para o modelo (opcional)")
                TextField("Ex.: alunos do 1º ano de engenharia, tom leve, explicar as siglas", text: $orientacao, axis: .vertical).lineLimit(2...5)
            }
            Picker("Quais", selection: $quais.v) {
                Text("Só os sem texto (\(vazios.count))").tag(0)
                if !crus.isEmpty { Text("Refazer os rascunhos da IA (\(crus.count))" + (vazios.isEmpty ? "" : " e os sem texto")).tag(1) }
                if meus > 0 { Text("Refazer todos (\(imagens.count))").tag(2) }
            }
            if quais.v == 2 { Label("Troca também \(meus) texto\(meus > 1 ? "s" : "") que você escreveu, editou ou revisou. ⌘Z desfaz.", systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true) }
            else if quais.v == 1 { Text("O que você escreveu, editou ou marcou como revisado não muda.").font(.caption).foregroundStyle(.secondary) }
            HStack {
                Spacer()
                Button("Cancelar", action: fechar).keyboardShortcut(.cancelAction)
                Button(alvo.isEmpty ? "Todos já têm texto" : "\(quais.v == 0 ? "Escrever" : "Refazer") \(alvo.count) rascunho\(alvo.count > 1 ? "s" : "")") { let m = modelo, q = quais.v, ids = alvo.map(\.id); fechar(); e.rascunhar(ids, refazer: q > 0, com: m) }
                    .buttonStyle(.borderedProminent).disabled(alvo.isEmpty || modelo == nil || e.narrando != nil)
            }
        }
        .padding(16).frame(width: 420)
        .onAppear { quais.v = e.semTexto.isEmpty && !e.rascunhosDaIA.isEmpty ? 1 : 0; Task { modelos.v = await Assistente.disponiveis().filter(\.visao) } }
    }
}

/// Aviso num texto que a IA escreveu e ninguém mexeu ainda.
struct MarcaRascunho: View {
    @EnvironmentObject var e: Estado
    let n: Narracao
    var body: some View {
        if n.slideMudou == true { Label("O slide mudou", systemImage: "photo.badge.exclamationmark").foregroundStyle(.orange).fixedSize().help("A imagem foi trocada. Veja se o texto ainda combina com ela.") }
        if n.slideMudou == true && n.rascunho != true { Button("Revisado") { e.editarNarracao(n.id) { $0.slideMudou = nil } }.fixedSize().help("O texto continua valendo") }
        if n.rascunho == true {
            Label(n.traduzido == true ? "Traduzido pela IA" : "Rascunho da IA", systemImage: "sparkles").foregroundStyle(.orange).fixedSize().help("Confira nomes, números e fatos. O aviso sai quando você editar o texto ou clicar em Revisado.")
            Button("Revisado") { e.editarNarracao(n.id) { $0.rascunho = nil; $0.slideMudou = nil } }.fixedSize().help("O texto está bom assim")
            if n.traduzido != true, let c = n.clipe { Button("Outra versão") { e.rascunhar([c], outra: true) }.fixedSize().disabled(e.narrando != nil).help("O modelo escreve este slide de outro jeito; ⌘Z volta") }
        }
    }
}
