import AppKit
import EstudioCore
import SwiftUI
import UniformTypeIdentifiers

extension Estado {
    func importarApresentacao() {
        let painel = NSOpenPanel()
        painel.allowedContentTypes = ["pptx", "ppsx", "pptm"].compactMap { UTType(filenameExtension: $0) }
        painel.message = "Cada slide vira uma imagem, e as notas viram o texto da narração"
        guard painel.runModal() == .OK, let u = painel.url else { return }
        importarApresentacao(u)
    }

    func importarApresentacao(_ u: URL) {
        guard tarefaNarracao == nil else { mensagem = "Espere a narração terminar para importar."; return }
        if !projeto.trilhas.allSatisfy({ $0.clipes.isEmpty }) {
            let a = NSAlert()
            a.messageText = "Onde pôr os slides de \(u.lastPathComponent)?"
            a.informativeText = "Num projeto novo, ou depois do fim do que está aberto."
            let nome = u.deletingPathExtension().lastPathComponent, mesma = PlanoSlides.noProjeto(projeto, nome: nome).first.map { ($0.arquivo as NSString).lastPathComponent.hasPrefix(nome) } ?? false
            if mesma {
                a.messageText = "\(u.lastPathComponent) já está neste projeto."; a.informativeText = "Atualizar troca só os slides que mudaram e mantém os textos e as vozes."
                a.addButton(withTitle: "Atualizar os slides")
            }
            a.addButton(withTitle: "Projeto novo"); a.addButton(withTitle: "No fim deste"); a.addButton(withTitle: "Cancelar")
            var resp = a.runModal()
            if mesma { if resp == .alertFirstButtonReturn { atualizarSlides(u); return }; resp = NSApplication.ModalResponse(rawValue: resp.rawValue - 1) }
            switch resp {
            case .alertFirstButtonReturn:
                guard novo() else { return }   // cancelou ao ser perguntado se salva
            case .alertSecondButtonReturn: break
            default: return
            }
        }
        // a pasta primeiro: as imagens e as vozes já nascem dentro dela
        if url == nil {
            if projeto.nome == "Sem título" { projeto.nome = u.deletingPathExtension().lastPathComponent }
            salvar(como: true)
        }
        lerApresentacao(u)
    }

    func lerApresentacao(_ u: URL) {
        guard tarefaNarracao == nil else { return }
        let destino = pastaDasVozes, deQuem = url, vazio = projeto.trilhas.allSatisfy { $0.clipes.isEmpty }
        narrando = (0, "abrindo a apresentação"); mensagem = nil
        tarefaNarracao = Task {
            defer { narrando = nil; tarefaNarracao = nil }
            do {
                let r = try await Apresentacao.ler(u, destino: destino) { f, etapa in Task { @MainActor in if self.narrando != nil { self.narrando = (f, etapa) } } }
                guard url == deQuem else { return }
                let nome = u.deletingPathExtension().lastPathComponent, voz = Voz.todas.first { $0.idiomas.contains(r.lingua) }?.id ?? "rovai"
                mudar { p in
                    p.lingua = r.lingua; p.apresentacao = u.path
                    if p.nome == "Sem título" { p.nome = nome }
                    p.por(r.slides.map { ($0, caminho($0.imagem)) }, em: p.duracao, voz: voz, lingua: r.lingua)
                }
                let sem = r.slides.filter(\.notas.isEmpty).count
                // projeto que nasceu desta importação: já fica guardado. Num que já existia, quem salva é a pessoa.
                if vazio, let u = url, PastaProjeto.eh(u) { salvar() }
                mensagem = "\(r.slides.count) slides\(sem > 0 ? ", \(sem) sem notas" : "")\(r.doPDF ? ", com as imagens do PDF ao lado" : ""). " + (sem > 0 ? "Escreva os que faltam, ou use Escrever com IA para um primeiro rascunho." : "Revise o texto e gere a voz.")
                abrirRoteiro()
            } catch { mensagem = Task.isCancelled ? "Importação cancelada." : error.localizedDescription }
        }
    }

    /// Mostra todos os slides com os textos, a partir da imagem selecionada.
    func abrirRoteiro(em c: String? = nil) {
        irNoRoteiro = c ?? selecao
        if let w = janelaRoteiro { w.makeKeyAndOrderFront(nil); return }
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1380, height: 720), styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
        w.title = "Roteiro"
        w.identifier = NSUserInterfaceItemIdentifier("revisao-roteiro")
        w.isReleasedWhenClosed = false
        w.contentView = NSHostingView(rootView: Roteiro().environmentObject(self))
        w.center(); w.makeKeyAndOrderFront(nil)
        janelaRoteiro = w
    }

    /// Texto da narração de uma imagem, criando-a se ainda não existe.
    func escreverNarracao(clipe id: String, _ texto: String) {
        if let n = projeto.narracoes.first(where: { $0.clipe == id }) { if n.texto != texto { editarNarracao(n.id, texto: true) { $0.texto = texto; $0.rascunho = nil; $0.slideMudou = nil } } }
        else if !texto.isEmpty { var n = Narracao(clipe: id); n.texto = texto; criar(n); edicaoTexto = projeto.narracoes.last?.id }
    }
}

/// Janela "Roteiro": todas as imagens e vídeos em ordem, com o texto de cada um. Aqui se confirma e se gera a voz.
struct Roteiro: View {
    @EnvironmentObject var e: Estado
    @AppStorage("tomadas") private var tomadas = 3

    var linhas: [Clipe] {
        e.projeto.trilhas.filter { $0.tipo == .video }.flatMap(\.clipes).filter { $0.pip == nil }.sorted { $0.inicio < $1.inicio }
    }

    var body: some View {
        let porClipe = Dictionary(e.projeto.narracoes.compactMap { n in n.clipe.map { ($0, n) } }, uniquingKeysWith: { a, _ in a })
        let faltam = linhas.compactMap { porClipe[$0.id] }.filter(\.falta)
        let fila = faltam.filter { !e.semNarrar.contains($0.id) }
        let segundos = fila.reduce(0) { $0 + $1.estimativa }
        let base = porClipe.values.first
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                if let b = base {
                    Picker("Voz", selection: Binding(get: { b.voz }, set: { v in todos { $0.voz = v; if let i = Voz.com(v)?.idiomas, !i.contains($0.lingua) { $0.lingua = i.first ?? "pt" } } })) {
                        ForEach(Voz.todas) { Text($0.nome).tag($0.id) }
                    }.fixedSize()
                }
                Picker("Narrar em", selection: Binding(get: { e.linguaDoRascunho }, set: { e.narrarEm($0) })) { Text("Português").tag("pt"); Text("Inglês").tag("en"); Text("Espanhol").tag("es") }
                    .fixedSize().help("Língua da voz e das legendas. Pode ser diferente da dos slides")
                Picker("Qualidade", selection: $tomadas) { Text("Melhor (3 tomadas)").tag(3); Text("Rascunho (1 tomada)").tag(1) }.fixedSize()
                    .help("Com 3 tomadas, o app grava cada frase três vezes e fica com a melhor")
                BotaoRascunho()
                if linhas.contains(where: { tipoMidia($0.arquivo) == .imagem }) { BotaoAnimarTodos() }
                if e.temSlides { Button { e.atualizarSlides() } label: { Label("Atualizar slides…", systemImage: "arrow.triangle.2.circlepath") }.fixedSize().disabled(e.narrando != nil).help("Corrigiu o PowerPoint? Troca as imagens e mantém os textos e as vozes") }
                HStack(spacing: 4) {
                    Button { e.desfazerUltima() } label: { Image(systemName: "arrow.uturn.backward") }.help("Desfazer (⌘Z). O que a IA escreveu de uma vez se desfaz de uma vez").disabled(!e.podeDesfazer || e.narrando != nil)
                    Button { e.refazerUltima() } label: { Image(systemName: "arrow.uturn.forward") }.help("Refazer (⇧⌘Z)").disabled(!e.podeRefazer || e.narrando != nil)
                }
                Spacer()
                if !faltam.isEmpty {
                    Button("Marcar todos") { e.semNarrar.subtract(faltam.map(\.id)) }.fixedSize().disabled(fila.count == faltam.count)
                    Button("Desmarcar todos") { e.semNarrar.formUnion(faltam.map(\.id)) }.fixedSize().disabled(fila.isEmpty)
                }
            }.padding(12)
            AvisoLingua()
            Divider()
            ScrollViewReader { rolo in
            ScrollView {
                LazyVStack(spacing: 10) {
                    ForEach(Array(linhas.enumerated()), id: \.element.id) { i, c in
                        LinhaRoteiro(numero: i + 1, c: c, n: porClipe[c.id], fora: $e.semNarrar, tomadas: tomadas)
                    }
                }.padding(12)
            }
            .onAppear { rolar(rolo) }
            .onChange(of: e.irNoRoteiro) { rolar(rolo) }
            }
            Divider()
            HStack(spacing: 12) {
                if let (f, etapa) = e.narrando {
                    ProgressView(value: f).frame(width: 180)
                    Text("\(etapa) \(Int(f * 100))%").font(.caption)
                    Button("Parar") { e.tarefaNarracao?.cancel() }.help("O que já ficou pronto continua no projeto")
                } else if let m = e.mensagem { Text(m).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
                Spacer()
                let crus = porClipe.values.filter { $0.rascunho == true || $0.slideMudou == true }.count
                if crus > 0 { Label("\(crus) por revisar", systemImage: "sparkles").font(.caption).foregroundStyle(.orange).help("Rascunhos da IA e slides que mudaram, ainda sem edição nem “Revisado”") }
                if !fila.isEmpty { Text("\(fila.count) por gerar · \(Self.tempo(segundos)) de fala · leva uns \(Self.tempo(Self.espera(fila, tomadas)))").font(.caption).foregroundStyle(.secondary) }
                Button { e.narrar(fila.map(\.id), tomadas: tomadas) } label: { Label(faltam.isEmpty ? "Tudo gerado" : fila.isEmpty ? "Nenhum marcado" : "Gerar áudio e legendas (\(fila.count))", systemImage: "waveform.badge.mic") }
                    .buttonStyle(.borderedProminent).disabled(fila.isEmpty || e.narrando != nil)
            }.padding(12)
        }
        .frame(minWidth: 1340, minHeight: 420)
    }

    func rolar(_ r: ScrollViewProxy) {
        guard let c = e.irNoRoteiro else { return }
        DispatchQueue.main.async { r.scrollTo(c, anchor: .top); e.irNoRoteiro = nil }
    }

    func todos(_ f: (inout Narracao) -> Void) { e.mudar { p in for k in p.narracoes.indices where p.narracoes[k].clipe != nil { f(&p.narracoes[k]) } } }

    static func tempo(_ s: Double) -> String { s < 90 ? "\(max(1, Int(s.rounded()))) s" : "\(Int((s / 60).rounded())) min" }
    /// Medido neste Mac: segundos de trabalho por segundo de fala e tomada, mais a conferência de cada texto.
    static func espera(_ ns: [Narracao], _ tomadas: Int) -> Double {
        8 + ns.reduce(0) { $0 + 4 + $1.estimativa * Double(tomadas) * ($1.voz == "rovai" && $1.lingua == "pt" ? 0.42 : 0.8) }
    }
}

struct LinhaRoteiro: View {
    @EnvironmentObject var e: Estado
    let numero: Int, c: Clipe, n: Narracao?
    @Binding var fora: Set<String>
    let tomadas: Int
    @StateObject private var mini = Guarda<NSImage?>(nil)

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                ZStack {
                    Color.black
                    if let i = mini.v { Image(nsImage: i).resizable().aspectRatio(contentMode: .fit) }
                    else if tipoMidia(c.arquivo) == .video { Image(systemName: "film").foregroundStyle(.white) }
                }.frame(width: 224, height: 126).clipShape(RoundedRectangle(cornerRadius: 5))
                    .onTapGesture { e.selecao = c.id; e.irPara(c.inicio) }.help("Mostrar na linha do tempo")
                Text(c.nome ?? "\(numero). \(c.rotulo)").font(.caption).lineLimit(1).frame(width: 224, alignment: .leading)
            }
            VStack(alignment: .leading, spacing: 5) {
                CampoTexto(ler: { e.projeto.narracoes.first { $0.clipe == c.id }?.texto ?? "" }, gravar: { e.escreverNarracao(clipe: c.id, $0) }, chave: c.id)
                    .frame(height: 120)
                    .overlay(RoundedRectangle(cornerRadius: 5).stroke(.gray.opacity(0.35)))
                HStack(spacing: 10) {
                    MenuExpressao(chave: c.id)
                    if let n, !n.vazia {
                        if n.falta {
                            Toggle("Narrar", isOn: Binding(get: { !fora.contains(n.id) }, set: { if $0 { fora.remove(n.id) } else { fora.insert(n.id) } })).toggleStyle(.checkbox)
                            Button("Gerar só este") { e.narrar([n.id], tomadas: tomadas) }.disabled(e.narrando != nil).help("Grava a voz e as legendas deste slide, sem mexer nos outros")
                            Text(n.som == nil ? "cerca de \(Roteiro.tempo(n.estimativa))" : "o texto mudou: falta gerar de novo").foregroundStyle(n.som == nil ? Color.secondary : .orange)
                        } else {
                            Label("Pronta", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                            Button("Ouvir") { e.ouvirNarracao(n) }
                            Button("Outra tomada") { e.narrar([n.id], outra: true) }.disabled(e.narrando != nil)
                        }
                        if let d = n.duvida, !n.falta { Label("Ouça com atenção", systemImage: "ear").foregroundStyle(.orange).help(d) }
                    } else {
                        if tipoMidia(c.arquivo) == .imagem { Button { e.rascunhar([c.id]) } label: { Label("Escrever com IA", systemImage: "sparkles") }.disabled(e.narrando != nil).help("Um modelo deste Mac olha este slide e escreve um primeiro rascunho") }
                        Text("Sem texto: fica em silêncio por \(Roteiro.tempo(c.duracao)).").foregroundStyle(.secondary)
                    }
                    if tipoMidia(c.arquivo) == .imagem { BotaoAnimar(c: c) }
                    Spacer()
                    if let n { MarcaRascunho(n: n) }
                }.font(.caption)
            }
        }
        .padding(10).background(RoundedRectangle(cornerRadius: 8).fill(Color.gray.opacity(0.07)))
        .task(id: c.arquivo) {
            guard tipoMidia(c.arquivo) == .imagem else { return }
            let u = Projeto.url(c.arquivo, pasta: e.pasta)
            let i = await Task.detached { () -> CGImage? in
                guard let s = CGImageSourceCreateWithURL(u as CFURL, nil) else { return nil }
                return CGImageSourceCreateThumbnailAtIndex(s, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 480] as CFDictionary)
            }.value
            mini.v = i.map { NSImage(cgImage: $0, size: .zero) }
        }
    }
}
