import EstudioCore
import SwiftUI

extension Estado {
    var narracaoSelecionada: Int? {
        // sem clipe selecionado, a escolhida na lista ou criada no cursor
        guard let c = selecao else { return narracaoSel.flatMap { s in projeto.narracoes.firstIndex { $0.id == s } } }
        return projeto.narracoes.firstIndex { $0.som == c || $0.clipe == c }
    }

    /// Botão e menus: na imagem ou vídeo selecionado, ou solta a partir do cursor.
    func novaNarracao() {
        legendaSel = nil; tituloSel = nil
        if let (i, j) = clipeSelecionado, narracaoSelecionada != nil || projeto.trilhas[i].tipo == .video {
            let c = projeto.trilhas[i].clipes[j]
            if narracaoSelecionada == nil { criar(Narracao(clipe: c.id)) }
        } else {
            selecao = nil
            let n = Narracao(inicio: cabeca)
            criar(n); narracaoSel = n.id
        }
        focarNarracao += 1
    }
    func criar(_ novo: Narracao) {
        var n = novo
        if let u = projeto.narracoes.last { n.voz = u.voz; n.lingua = u.lingua; n.comLegenda = u.comLegenda }
        else if let l = projeto.lingua { n.lingua = l; if !(Voz.com(n.voz)?.idiomas.contains(l) ?? false), let v = Voz.todas.first(where: { $0.idiomas.contains(l) }) { n.voz = v.id } }
        if Voz.com(n.voz) == nil { n.voz = Voz.padrao(n.lingua) }   // neste Mac a voz pode ser outra
        comecarArraste(); arrastar { $0.narracoes.append(n) }
    }

    func editarNarracao(_ id: String, texto: Bool = false, _ f: (inout Narracao) -> Void) {
        if !(texto && edicaoTexto == id) { comecarArraste() }
        edicaoTexto = texto ? id : nil
        arrastar { p in if let k = p.narracoes.firstIndex(where: { $0.id == id }) { f(&p.narracoes[k]) } }
    }

    func apagarNarracao(_ id: String) {
        mudar { p in
            guard let k = p.narracoes.firstIndex(where: { $0.id == id }) else { return }
            var n = p.narracoes[k]; p.tirarVoz(&n); p.narracoes.remove(at: k)
        }
        if narracaoSel == id { narracaoSel = nil }
    }

    func selecionarNarracao(_ n: Narracao) {
        legendaSel = nil; tituloSel = nil; selecao = n.clipe ?? n.som
        if selecao == nil { narracaoSel = n.id }
        irPara(projeto.comeco(n))
    }

    /// Lugar dos arquivos de voz: a pasta do projeto; antes do primeiro ⌘S, uma pasta do app (o ⌘S copia para o projeto).
    var pastaDasVozes: URL {
        if PastaProjeto.eh(url) { return pasta.appendingPathComponent("midias") }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Estudio/narracoes")
    }

    /// Gera uma narração por vez e põe cada uma no projeto assim que fica pronta: parar no meio não perde o que já foi feito.
    func narrar(_ ids: [String], outra: Bool = false, tomadas: Int = 3) {
        guard tarefaNarracao == nil else { return }
        let ns = projeto.narracoes.filter { ids.contains($0.id) && !$0.vazia }.sorted { projeto.comeco($0) < projeto.comeco($1) }
        guard !ns.isEmpty else { mensagem = "Escreva o texto da narração primeiro."; return }
        let trocas = Narrador.trocas(UserDefaults.standard.string(forKey: "pronuncia") ?? Estado.pronunciaPadrao)
        let total = ns.reduce(0) { $0 + $1.estimativa + 1 }
        narrando = (0, "abrindo a voz"); mensagem = nil
        tarefaNarracao = Task {
            defer { narrando = nil; tarefaNarracao = nil }
            var feitas = 0, avisos: [String] = [], passou = 0.0, desfazerDepois = -1
            do {
                for (k, n) in ns.enumerated() {
                    let destino = pastaDasVozes, peso = (n.estimativa + 1) / total, antes = passou
                    try FileManager.default.createDirectory(at: destino, withIntermediateDirectories: true)
                    let r = try await Narrador.unico.gerar([n], pasta: destino, tomadas: tomadas, trocas: n.lingua == "pt" ? trocas : [:], semente: outra ? .random(in: 1...900_000) : 0, cabe: projeto.cabe(n)) { f, etapa in
                        Task { @MainActor in if self.narrando != nil { self.narrando = (antes + peso * f, ns.count > 1 ? "\(k + 1) de \(ns.count): \(etapa)" : etapa) } }
                    }
                    if Task.isCancelled { throw CancellationError() }
                    guard let f = r.first, projeto.narracoes.contains(where: { $0.id == n.id }) else {
                        if !projeto.narracoes.contains(where: { x in ns.contains { $0.id == x.id } }) { return }   // abriu outro projeto
                        continue                                                                                 // apagou esta enquanto gerava
                    }
                    let arquivo = caminho(f.arquivo)
                    // o lote é um desfazer só, a não ser que a pessoa edite algo no meio
                    if desfazer.count != desfazerDepois { comecarArraste() }
                    desfazerDepois = desfazer.count
                    arrastar { avisos += $0.por(f, assinatura: n.assinatura, arquivo: arquivo) }
                    terminarArraste()
                    if f.ritmo > 1.005 { avisos.append("Algumas falas foram aceleradas um pouco para caber no trecho.") }
                    if f.duvida != nil { avisos.append("Ouça: uma frase pode ter saído diferente do texto.") }
                    if linguaVista == nil, n.comLegenda { linguaVista = projeto.legendas.first { $0.lingua.hasPrefix(n.lingua) }?.lingua }
                    feitas += 1; passou += peso
                }
                mensagem = resumo(feitas, avisos)
            } catch {
                let parou = Task.isCancelled || error is CancellationError ? "Narração cancelada." : error.localizedDescription
                mensagem = feitas > 0 ? "\(parou) \(resumo(feitas, avisos))" : parou
            }
        }
    }

    private func resumo(_ n: Int, _ avisos: [String]) -> String {
        var unicos: [String] = []; for a in avisos where !unicos.contains(a) { unicos.append(a) }
        return (["\(n == 1 ? "Narração pronta" : "\(n) narrações prontas")."] + unicos.prefix(3)).joined(separator: " ")
    }

    static let pronunciaPadrao = "IA = iá, MJRoBot = ême jota rôbóti"

    func ouvirNarracao(_ n: Narracao) { irPara(max(0, projeto.comeco(n) - 0.2)); player.play(); conferirReforco() }
}

/// Texto, voz e botões de uma narração. Aparece no painel da foto, do vídeo, do som gerado ou sozinha.
struct PainelNarracao: View {
    @EnvironmentObject var e: Estado
    let k: Int
    var sozinha = false
    @AppStorage("pronuncia") private var pronuncia = Estado.pronunciaPadrao

    var body: some View {
        if e.projeto.narracoes.indices.contains(k) { corpo(e.projeto.narracoes[k]) }
    }

    @ViewBuilder func corpo(_ n: Narracao) -> some View {
        let voz = Voz.com(n.voz)
        VStack(alignment: .leading, spacing: 8) {
            Text("Narração").font(sozinha ? .headline : .subheadline.bold())
            Text(n.trecho == true ? "Substitui a fala gravada a partir de \(relogio(e.projeto.comeco(n)))." : n.clipe == nil ? "Começa em \(relogio(e.projeto.comeco(n)))" : "Acompanha esta imagem ou vídeo.").font(.caption).foregroundStyle(.secondary)
            if n.noRoteiro { Button { e.abrirRoteiro(em: n.clipe ?? n.id) } label: { Label("Ver todos no Roteiro…", systemImage: "list.bullet.rectangle") } }
            CampoTexto(ler: { e.projeto.narracoes.first { $0.id == n.id }?.texto ?? "" }, gravar: { v in e.editarNarracao(n.id, texto: true) { $0.texto = v; $0.rascunho = nil; $0.slideMudou = nil } },
                       pedirFoco: e.focarNarracao, focoAoAbrir: n.texto.isEmpty && e.narracaoRecente, chave: "painel")
                .id(n.id).frame(height: 130)
                .overlay(RoundedRectangle(cornerRadius: 5).stroke(.gray.opacity(0.35)))
                .overlay(alignment: .topLeading) { if n.texto.isEmpty { Text("Escreva aqui o que a voz deve dizer.").foregroundStyle(.tertiary).padding(.leading, 6).padding(.top, 4).allowsHitTesting(false) } }
            MenuExpressao(chave: "painel")
            HStack { MarcaRascunho(n: n) }.font(.caption)
            if !n.vazia { Text("cerca de \(max(1, Int(n.estimativa.rounded()))) s de fala. Uma linha nova faz uma pausa maior.").font(.caption).foregroundStyle(.secondary) }
            Picker("Voz", selection: Binding(get: { n.voz }, set: { v in e.editarNarracao(n.id) { $0.trocarVoz(v) } })) {
                ForEach(Voz.todas) { Text($0.nome).tag($0.id) }
            }
            Picker("Língua do texto", selection: Binding(get: { n.lingua }, set: { v in e.editarNarracao(n.id) { $0.lingua = v } })) {
                ForEach(voz?.idiomas ?? ["pt"], id: \.self) { Text(["pt": "Português", "en": "Inglês", "es": "Espanhol"][$0] ?? $0).tag($0) }
            }
            Toggle("Pôr também as legendas", isOn: Binding(get: { n.comLegenda }, set: { v in e.editarNarracao(n.id) { $0.comLegenda = v } }))
            if n.clipe != nil, e.projeto.trilhas.flatMap(\.clipes).contains(where: { $0.id == n.clipe && tipoMidia($0.arquivo) == .imagem }) {
                Toggle("Se a fala for mais longa, a foto espera", isOn: Binding(get: { n.esticar }, set: { v in e.editarNarracao(n.id) { $0.esticar = v } }))
            }
            HStack {
                if n.falta || n.som == nil {
                    Button { e.narrar([n.id]) } label: { Label(n.som == nil ? "Gerar voz" : "Gerar de novo", systemImage: "waveform.badge.mic") }
                        .buttonStyle(.borderedProminent).disabled(n.vazia || e.narrando != nil)
                } else {
                    Button { e.ouvirNarracao(n) } label: { Label("Ouvir", systemImage: "play.fill") }
                    Button("Outra tomada") { e.narrar([n.id], outra: true) }.disabled(e.narrando != nil).help("Grava de novo o mesmo texto; ⌘Z volta à anterior")
                }
                Spacer()
                Button(role: .destructive) { e.apagarNarracao(n.id) } label: { Image(systemName: "trash") }.help("Apagar o texto, a voz e as legendas desta narração").disabled(e.narrando != nil)
            }
            if n.som != nil && n.falta { Label("O texto ou a voz mudou. O som ainda é o anterior.", systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.orange) }
            if let d = n.duvida, !n.falta { Label("Ouça com atenção: \(d)", systemImage: "ear").font(.caption).foregroundStyle(.orange) }
            if n.lingua == "pt" {
                DisclosureGroup("Pronúncia") {
                    TextField(Estado.pronunciaPadrao, text: $pronuncia, axis: .vertical)
                    Text("Como a voz deve dizer siglas e nomes. A legenda continua com a escrita normal.").font(.caption).foregroundStyle(.secondary)
                }.font(.callout)
            }
        }
    }
}

/// Na foto ou no vídeo sem narração: o convite para escrever.
struct ConviteNarracao: View {
    @EnvironmentObject var e: Estado
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Narração").font(.subheadline.bold())
            Button { e.novaNarracao() } label: { Label("Escrever narração…", systemImage: "text.bubble") }
            if let c = e.selecao, e.semTexto.contains(where: { $0.id == c }) {
                Button { e.rascunhar([c]) } label: { Label("Escrever com IA", systemImage: "sparkles") }.disabled(e.narrando != nil).help("Um modelo deste Mac olha a imagem e escreve um primeiro rascunho")
            }
            Text("Escreva o texto; o app cria a voz e as legendas aqui.").font(.caption).foregroundStyle(.secondary)
        }
    }
}

/// No painel do projeto: todas as narrações, em ordem, e o botão que gera as que faltam.
struct SecaoNarracoes: View {
    @EnvironmentObject var e: Estado
    var body: some View {
        let ns = e.projeto.narracoes.sorted { e.projeto.comeco($0) < e.projeto.comeco($1) }, faltam = ns.filter(\.falta)
        VStack(alignment: .leading, spacing: 6) {
            Text("Narração").font(.subheadline.bold())
            ForEach(ns) { n in
                Button { e.selecionarNarracao(n) } label: {
                    HStack(spacing: 6) {
                        Image(systemName: n.vazia ? "text.bubble" : n.falta ? "circle" : "checkmark.circle.fill").foregroundStyle(n.falta || n.vazia ? Color.secondary : .green)
                        Text(relogio(e.projeto.comeco(n))).monospacedDigit().foregroundStyle(.secondary)
                        Text(n.vazia ? "(sem texto)" : n.falado).lineLimit(1)
                        Spacer(minLength: 0)
                    }.font(.caption).contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
            HStack {
                Button { e.novaNarracao() } label: { Label("Nova no cursor", systemImage: "text.bubble") }
                Button("Ver todos no Roteiro…") { e.abrirRoteiro() }.help("Ver todas as imagens com os seus textos, revisar e gerar")
                if !faltam.isEmpty { Button("Gerar as que faltam (\(faltam.count))") { e.narrar(faltam.map(\.id)) }.disabled(e.narrando != nil) }
            }
            if ns.isEmpty { Text("Para narrar uma foto, clique nela e depois em Escrever narração.").font(.caption).foregroundStyle(.secondary) }
        }
    }
}
