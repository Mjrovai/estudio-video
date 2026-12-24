import AppKit
import AVFoundation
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
                let nome = u.deletingPathExtension().lastPathComponent, voz = Voz.padrao(r.lingua)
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
        irNoRoteiro = c ?? projeto.narracoes.first { $0.trecho == true && $0.som != nil && $0.som == selecao }?.id ?? selecao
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

/// Uma linha do Roteiro: uma imagem ou vídeo, ou um trecho de fala dentro de um vídeo.
struct ItemRoteiro: Identifiable { var id: String, c: Clipe?, n: Narracao?, t: Double }

/// Janela "Roteiro": todas as imagens e vídeos em ordem, com o texto de cada um. Aqui se confirma e se gera a voz.
struct Roteiro: View {
    @EnvironmentObject var e: Estado
    @AppStorage("tomadas") private var tomadas = 3

    var clipes: [Clipe] {
        e.projeto.trilhas.filter { $0.tipo == .video }.flatMap(\.clipes).filter { $0.pip == nil }.sorted { $0.inicio < $1.inicio }
    }
    var linhas: [ItemRoteiro] {
        let cs = clipes, porClipe = Dictionary(e.projeto.narracoes.compactMap { n in n.clipe.map { ($0, n) } }, uniquingKeysWith: { a, _ in a })
        var usados = Set<String>()
        let ts = e.projeto.narracoes.filter { $0.trecho == true && $0.clipe == nil }.map { n -> ItemRoteiro in
            let t = e.projeto.comeco(n), c = cs.last { $0.inicio <= t + 0.01 && $0.fim > t }
            if let c { usados.insert(c.id) }
            return ItemRoteiro(id: n.id, c: c, n: n, t: t)
        }
        // o vídeo que já aparece pelos trechos não ganha outra linha vazia
        return (ts + cs.filter { !usados.contains($0.id) || porClipe[$0.id] != nil }.map { ItemRoteiro(id: $0.id, c: $0, n: porClipe[$0.id], t: $0.inicio) }).sorted { $0.t < $1.t }
    }

    var body: some View {
        let linhas = linhas, ns = linhas.compactMap(\.n)
        let faltam = ns.filter(\.falta)
        let fila = faltam.filter { !e.semNarrar.contains($0.id) }
        let segundos = fila.reduce(0) { $0 + $1.estimativa }
        let vozes = Set(ns.map(\.voz))
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                if !vozes.isEmpty {
                    Picker("Voz de todas", selection: Binding(get: { vozes.count == 1 ? vozes.first! : "" }, set: { v in vozDeTodas(v, vozes) })) {
                        if vozes.count > 1 { Text("Várias vozes").tag("") }
                        ForEach(Voz.todas) { Text($0.nome).tag($0.id) }
                    }.fixedSize().help("Troca a voz de todas as cenas. Para uma cena só, use a Voz ao lado do texto dela")
                }
                Picker("Narrar em", selection: Binding(get: { e.linguaDoRascunho }, set: { e.narrarEm($0) })) { Text("Português").tag("pt"); Text("Inglês").tag("en"); Text("Espanhol").tag("es") }
                    .fixedSize().help("Língua da voz e das legendas. Pode ser diferente da dos slides")
                Picker("Qualidade", selection: $tomadas) { Text("Melhor (3 tomadas)").tag(3); Text("Rascunho (1 tomada)").tag(1) }.fixedSize()
                    .help("Com 3 tomadas, o app grava cada frase três vezes e fica com a melhor")
                BotaoRascunho()
                if clipes.contains(where: { tipoMidia($0.arquivo) == .imagem }) { BotaoAnimarTodos() }
                if e.temSlides { Button { e.atualizarSlides() } label: { Label("Atualizar slides…", systemImage: "arrow.triangle.2.circlepath") }.fixedSize().disabled(e.narrando != nil).help("Corrigiu o PowerPoint? Troca as imagens e mantém os textos e as vozes") }
                HStack(spacing: 4) {
                    Button { e.desfazerUltima() } label: { Image(systemName: "arrow.uturn.backward") }.help("Desfazer (⌘Z). O que a IA escreveu de uma vez se desfaz de uma vez").disabled(!e.podeDesfazer || e.narrando != nil)
                    Button { e.refazerUltima() } label: { Image(systemName: "arrow.uturn.forward") }.help("Refazer (⇧⌘Z)").disabled(!e.podeRefazer || e.narrando != nil)
                }
                Spacer(minLength: 0)
            }.padding(12)
            AvisoLingua()
            Divider()
            ScrollViewReader { rolo in
            ScrollView {
                LazyVStack(spacing: 10) {
                    ForEach(Array(linhas.enumerated()), id: \.element.id) { i, l in
                        LinhaRoteiro(numero: i + 1, id: l.id, t: l.t, c: l.c, n: l.n, fora: $e.semNarrar, tomadas: tomadas)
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
                let crus = ns.filter { $0.rascunho == true || $0.slideMudou == true }.count
                if crus > 0 { Label("\(crus) por revisar", systemImage: "sparkles").font(.caption).foregroundStyle(.orange).help("Rascunhos da IA e slides que mudaram, ainda sem edição nem “Revisado”") }
                if !faltam.isEmpty {
                    Button("Marcar todos") { e.semNarrar.subtract(faltam.map(\.id)) }.fixedSize().disabled(fila.count == faltam.count)
                    Button("Desmarcar todos") { e.semNarrar.formUnion(faltam.map(\.id)) }.fixedSize().disabled(fila.isEmpty)
                }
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

    func todos(_ f: (inout Narracao) -> Void) { e.mudar { p in for k in p.narracoes.indices where p.narracoes[k].noRoteiro { f(&p.narracoes[k]) } } }

    /// Com mais de uma voz no projeto (uma personagem, por exemplo), pergunta antes de juntar tudo numa só.
    func vozDeTodas(_ v: String, _ vozes: Set<String>) {
        guard !v.isEmpty else { return }
        if vozes.count > 1 {
            let a = NSAlert()
            a.messageText = "Usar \(Voz.com(v)?.nome ?? v) em todas as cenas?"
            a.informativeText = "Este projeto tem \(vozes.count) vozes: \(vozes.map { Voz.com($0)?.nome ?? $0 }.sorted().joined(separator: ", ")). Todas as cenas passam a usar uma só. ⌘Z desfaz."
            a.addButton(withTitle: "Trocar todas"); a.addButton(withTitle: "Cancelar")
            guard a.runModal() == .alertFirstButtonReturn else { return }
        }
        todos { $0.trocarVoz(v) }
    }

    static func tempo(_ s: Double) -> String { s < 90 ? "\(max(1, Int(s.rounded()))) s" : "\(Int((s / 60).rounded())) min" }
    /// Medido neste Mac: segundos de trabalho por segundo de fala e tomada, mais a conferência de cada texto.
    static func espera(_ ns: [Narracao], _ tomadas: Int) -> Double {
        8 + ns.reduce(0) { $0 + 4 + $1.estimativa * Double(tomadas) * ($1.voz == "rovai" && $1.lingua == "pt" ? 0.42 : 0.8) }
    }
}

struct LinhaRoteiro: View {
    @EnvironmentObject var e: Estado
    let numero: Int, id: String, t: Double, c: Clipe?, n: Narracao?
    @Binding var fora: Set<String>
    let tomadas: Int
    @StateObject private var mini = Guarda<NSImage?>(nil)

    var trecho: Bool { n?.trecho == true && n?.clipe == nil }
    var imagem: Bool { c.map { tipoMidia($0.arquivo) == .imagem } ?? false }
    /// De que ponto do arquivo sai a miniatura do vídeo.
    var ponto: Double { (c?.de ?? 0) + (trecho ? max(0, t - (c?.inicio ?? 0)) : 0) + 0.2 }
    func ler() -> String { e.projeto.narracoes.first { trecho ? $0.id == id : $0.clipe == id }?.texto ?? "" }
    func escrever(_ s: String) {
        if trecho { if ler() != s { e.editarNarracao(id, texto: true) { $0.texto = s; $0.rascunho = nil }; if n?.som != nil, s.allSatisfy(\.isWhitespace) { e.calarTrecho(id) } } } else { e.escreverNarracao(clipe: id, s) }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                ZStack {
                    Color.black
                    if let i = mini.v { Image(nsImage: i).resizable().aspectRatio(contentMode: .fit) }
                    else if !imagem { Image(systemName: c == nil ? "waveform" : "film").foregroundStyle(.white) }
                }.frame(width: 224, height: 126).clipShape(RoundedRectangle(cornerRadius: 5))
                    .onTapGesture { e.selecao = trecho ? n?.som : c?.id; if trecho && n?.som == nil { e.narracaoSel = id }; e.irPara(t) }.help("Mostrar na linha do tempo")
                Text(trecho ? "\(numero). \(relogio(t))" : c?.nome ?? "\(numero). \(c?.rotulo ?? "")").font(.caption).lineLimit(1).frame(width: 224, alignment: .leading)
            }
            VStack(alignment: .leading, spacing: 5) {
                CampoTexto(ler: ler, gravar: escrever, chave: id)
                    .frame(height: 120)
                    .overlay(RoundedRectangle(cornerRadius: 5).stroke(.gray.opacity(0.35)))
                HStack(spacing: 10) {
                    if let n {
                        Picker("Voz", selection: Binding(get: { n.voz }, set: { v in e.editarNarracao(n.id) { $0.trocarVoz(v) } })) {
                            ForEach(Voz.todas) { Text($0.nome).tag($0.id) }
                            if Voz.com(n.voz) == nil { Text("Voz de outro Mac").tag(n.voz) }
                        }.fixedSize().help("Quem fala nesta cena")
                    }
                    MenuExpressao(chave: id)
                    if let n, trecho, n.som == nil, e.projeto.ouveOriginal(n) { Button("Ouvir o original") { e.ouvirNarracao(n) }.help("Toca o vídeo a partir daqui, com a fala gravada") }
                    if let n, !n.vazia {
                        if n.falta {
                            Toggle("Narrar", isOn: Binding(get: { !fora.contains(n.id) }, set: { if $0 { fora.remove(n.id) } else { fora.insert(n.id) } })).toggleStyle(.checkbox)
                            Button("Gerar só este") { e.narrar([n.id], tomadas: tomadas) }.disabled(e.narrando != nil).help("Grava a voz e as legendas deste slide, sem mexer nos outros")
                            Text(n.som == nil ? "cerca de \(Roteiro.tempo(n.estimativa))\(lugar(n))" : "o texto ou a voz mudou: falta gerar de novo").foregroundStyle(n.som == nil && !apertado(n) ? Color.secondary : .orange)
                        } else {
                            Label("Pronta", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                            Button("Ouvir") { e.ouvirNarracao(n) }
                            Button("Outra tomada") { e.narrar([n.id], outra: true) }.disabled(e.narrando != nil)
                        }
                        if trecho, !n.falta, e.projeto.passa(n) > 0 { Label("Passa \(String(format: "%.1f", e.projeto.passa(n)).replacingOccurrences(of: ".", with: ",")) s: encurte o texto", systemImage: "arrow.right.to.line").foregroundStyle(.orange).help("A fala entra no trecho seguinte") }
                        if let d = n.duvida, !n.falta { Label("Ouça com atenção", systemImage: "ear").foregroundStyle(.orange).help(d) }
                    } else if trecho {
                        Text("Sem texto: este trecho fica sem fala.").foregroundStyle(.secondary)
                    } else if let c {
                        if imagem { Button { e.rascunhar([c.id]) } label: { Label("Escrever com IA", systemImage: "sparkles") }.disabled(e.narrando != nil).help("Um modelo deste Mac olha este slide e escreve um primeiro rascunho") }
                        Text("Sem texto: fica em silêncio por \(Roteiro.tempo(c.duracao)).").foregroundStyle(.secondary)
                    }
                    if let c, imagem { BotaoAnimar(c: c) }
                    Spacer()
                    if let n { MarcaRascunho(n: n) }
                }.font(.caption)
            }
        }
        .padding(10).background(RoundedRectangle(cornerRadius: 8).fill(Color.gray.opacity(0.07)))
        .task(id: "\(c?.arquivo ?? "") \(imagem ? 0 : ponto)") {
            guard let c else { return }
            let u = Projeto.url(c.arquivo, pasta: e.pasta)
            if !imagem {
                let g = AVAssetImageGenerator(asset: AVURLAsset(url: u)); g.appliesPreferredTrackTransform = true; g.maximumSize = CGSize(width: 480, height: 480)
                if let q = try? await g.image(at: CMTime(seconds: ponto, preferredTimescale: 600)) { mini.v = NSImage(cgImage: q.image, size: .zero) }
                return
            }
            let i = await Task.detached { () -> CGImage? in
                guard let s = CGImageSourceCreateWithURL(u as CFURL, nil) else { return nil }
                return CGImageSourceCreateThumbnailAtIndex(s, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 480] as CFDictionary)
            }.value
            mini.v = i.map { NSImage(cgImage: $0, size: .zero) }
        }
    }

    /// Texto mais longo que o lugar que tem, já contando que o app acelera um pouco.
    func apertado(_ n: Narracao) -> Bool { e.projeto.cabe(n).map { n.estimativa > $0 * 1.2 } ?? false }
    func lugar(_ n: Narracao) -> String { e.projeto.cabe(n).map { ", para um lugar de \(Roteiro.tempo($0))" + (apertado(n) ? ": encurte o texto" : "") } ?? "" }
}
