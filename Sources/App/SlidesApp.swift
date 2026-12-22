import AppKit
import EstudioCore
import SwiftUI
import UniformTypeIdentifiers

/// Uma atualização à espera do "Atualizar" da pessoa.
struct EsperaSlides { var plano: PlanoSlides; var temp: URL; var arquivo: URL; var lingua: String; var projeto: URL?; var doPDF = false }

extension Estado {
    var temSlides: Bool { !PlanoSlides.noProjeto(projeto).isEmpty }

    func atualizarSlides() {
        guard tarefaNarracao == nil else { mensagem = "Espere a tarefa atual terminar para atualizar os slides."; return }
        let painel = NSOpenPanel()
        painel.allowedContentTypes = ["pptx", "ppsx", "pptm"].compactMap { UTType(filenameExtension: $0) }
        painel.message = "Escolha a apresentação corrigida. Os textos e as vozes ficam."
        painel.prompt = "Comparar"
        if let a = projeto.apresentacao { painel.directoryURL = URL(fileURLWithPath: a).deletingLastPathComponent(); painel.nameFieldStringValue = (a as NSString).lastPathComponent }
        guard painel.runModal() == .OK, let u = painel.url else { return }
        atualizarSlides(u)
    }

    /// Desenha a apresentação numa pasta provisória, compara e mostra o que muda. Não mexe no projeto.
    func atualizarSlides(_ u: URL) {
        guard tarefaNarracao == nil else { return }
        guard temSlides else { mensagem = "Este projeto não tem slides importados."; return }
        fecharSlides()
        let deQuem = url, temp = FileManager.default.temporaryDirectory.appendingPathComponent("estudio-atualizar-" + UUID().uuidString)
        narrando = (0, "abrindo a apresentação"); mensagem = nil
        tarefaNarracao = Task {
            defer { narrando = nil; tarefaNarracao = nil }
            do {
                let r = try await Apresentacao.ler(u, destino: temp) { f, etapa in Task { @MainActor in if self.narrando != nil { self.narrando = (f * 0.95, etapa) } } }
                narrando = (0.96, "comparando os slides")
                let p = projeto, pasta = pasta, nome = u.deletingPathExtension().lastPathComponent
                let plano = await Task.detached { PlanoSlides.comparar(p, pasta: pasta, com: r.slides, nome: nome, lingua: r.lingua) }.value
                try Task.checkCancellation()
                guard url == deQuem else { try? FileManager.default.removeItem(at: temp); return }
                if plano.nada {
                    try? FileManager.default.removeItem(at: temp)
                    mensagem = "Os \(r.slides.count) slides estão iguais aos do projeto. Nada para atualizar."; return
                }
                esperaSlides = EsperaSlides(plano: plano, temp: temp, arquivo: u, lingua: r.lingua, projeto: url, doPDF: r.doPDF)
                abrirJanelaSlides()
            } catch { try? FileManager.default.removeItem(at: temp); mensagem = Task.isCancelled ? "Atualização cancelada. Nada mudou." : error.localizedDescription }
        }
    }

    func abrirJanelaSlides() {
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 820, height: 640), styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        w.title = "Atualizar slides"; w.isReleasedWhenClosed = false
        w.contentView = NSHostingView(rootView: ConferirSlides().environmentObject(self))
        w.center(); w.makeKeyAndOrderFront(nil); janelaSlides = w
    }

    func fecharSlides() {
        janelaSlides?.close(); janelaSlides = nil
        if let s = esperaSlides { try? FileManager.default.removeItem(at: s.temp); esperaSlides = nil }
    }

    func aplicarSlides(tirar: Bool) {
        guard let s = esperaSlides else { return }
        guard s.projeto == url else { fecharSlides(); mensagem = "O projeto aberto é outro. Compare de novo."; return }
        guard narrando == nil, s.plano.duvidas == 0 else { return }
        let fm = FileManager.default, destino = pastaDasVozes
        do {
            // as imagens novas entram com um nome livre: as antigas ficam, para o desfazer
            try fm.createDirectory(at: destino, withIntermediateDirectories: true)
            let nome = s.arquivo.deletingPathExtension().lastPathComponent, ja = (try? fm.contentsOfDirectory(atPath: destino.path)) ?? []
            var base = nome, k = 2
            while ja.contains(where: { $0.hasPrefix(base + " - slide ") }) { base = "\(nome) (\(k))"; k += 1 }
            var img: [String: String] = [:]
            for (i, it) in s.plano.itens.enumerated() where it.antigo == nil || it.mudou {
                let d = destino.appendingPathComponent("\(base) - slide \(String(format: "%02d", i + 1)).png")
                try fm.copyItem(at: it.slide.imagem, to: d); img[it.id] = caminho(d)
            }
            var r = Projeto.Atualizado()
            let antes = Dictionary(projeto.trilhas.flatMap(\.clipes).filter { $0.animacao != nil }.map { ($0.id, $0.arquivo) }, uniquingKeysWith: { a, _ in a })
            mudar { p in
                r = p.atualizar(s.plano, imagem: img, tirar: tirar, voz: Voz.todas.first { $0.idiomas.contains(s.lingua) }?.id ?? "rovai", lingua: s.lingua)
                p.apresentacao = s.arquivo.path
            }
            fecharSlides()
            let rever = projeto.trilhas.flatMap(\.clipes).filter { c in antes[c.id].map { $0 != c.arquivo } ?? false }.map(\.id)
            if !rever.isEmpty { completando?.cancel(); completando = Task { await reverAnimacoes(rever, s.arquivo) } }
            func q(_ n: Int, _ um: String, _ varios: String) -> String? { n == 0 ? nil : n == 1 ? "1 \(um)" : "\(n) \(varios)" }
            let partes = [q(r.trocadas, "imagem trocada", "imagens trocadas"), q(r.novos, "slide novo", "slides novos"), q(r.tirados, "slide tirado", "slides tirados"), q(r.textos, "texto atualizado", "textos atualizados")].compactMap { $0 }
            mensagem = "Slides atualizados" + (partes.isEmpty ? "" : ": " + partes.joined(separator: ", ")) + "." + (r.porConferir > 0 ? " Confira os textos marcados com “O slide mudou”." : "")
                + (r.conferirSons ? " Os tempos mudaram: confira a música e os efeitos." : "") + " ⌘Z desfaz."
            abrirRoteiro(em: projeto.trilhas.flatMap(\.clipes).first { c in img.values.contains(c.arquivo) }?.id)
        } catch { mensagem = "Não consegui atualizar: \(error.localizedDescription)" }
    }
}

/// Janela "Atualizar slides": só o que muda, com a imagem antiga e a nova.
struct ConferirSlides: View {
    @EnvironmentObject var e: Estado
    @StateObject private var tirar = Guarda<Bool>(true)
    @StateObject private var iguais = Guarda<Bool>(false)

    var body: some View {
        if let s = e.esperaSlides {
            let p = s.plano, saem = p.saem
            let linhas = Array(p.itens.enumerated()).filter { iguais.v || $0.element.antigo == nil || $0.element.mudou || $0.element.nota != nil }
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(resumo(p)).font(.headline)
                    Text("As vozes, as legendas, os movimentos e os textos dos outros slides ficam como estão. Nada muda até você clicar em Atualizar.").font(.caption).foregroundStyle(.secondary)
                    if p.estranha { Label("Quase nenhum slide bate com os do projeto. Esta é mesmo a mesma apresentação?", systemImage: "exclamationmark.triangle").font(.callout).foregroundStyle(.orange) }
                    if p.redesenhada {
                        HStack(alignment: .top, spacing: 10) {
                            Label(aviso(s), systemImage: "exclamationmark.triangle").font(.callout).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                            Button("Comparar de novo") { e.atualizarSlides(s.arquivo) }.fixedSize().disabled(e.narrando != nil)
                        }
                    }
                }.padding(14)
                Divider()
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        ForEach(linhas, id: \.element.id) { k, it in linha(k, it, p) }
                        if !saem.isEmpty {
                            Text(saem.count == 1 ? "Não está mais na apresentação" : "Não estão mais na apresentação").font(.subheadline.bold()).padding(.top, 6)
                            ForEach(saem) { a in
                                HStack(spacing: 12) { MiniSlide(url: Projeto.url(a.arquivo, pasta: e.pasta)); Text(a.rotulo).font(.callout); Spacer(); Text(tirar.v ? "sai do vídeo" : "fica").font(.caption).foregroundStyle(tirar.v ? .red : .secondary) }
                            }
                        }
                    }.padding(14)
                }
                Divider()
                HStack(spacing: 14) {
                    Toggle("Mostrar também os iguais", isOn: $iguais.v).toggleStyle(.checkbox)
                    if !saem.isEmpty { Toggle(saem.count == 1 ? "Tirar do vídeo o slide que saiu, com a narração" : "Tirar do vídeo os \(saem.count) que saíram, com a narração", isOn: $tirar.v).toggleStyle(.checkbox) }
                    Spacer()
                    Button("Cancelar") { e.fecharSlides() }.keyboardShortcut(.cancelAction)
                    if p.duvidas > 0 { Text(p.duvidas == 1 ? "Falta responder 1 dúvida" : "Falta responder \(p.duvidas) dúvidas").font(.caption).foregroundStyle(.red) }
                    Button("Atualizar") { e.aplicarSlides(tirar: tirar.v) }.keyboardShortcut(.defaultAction).disabled(e.narrando != nil || p.duvidas > 0)
                }.padding(12)
            }.frame(minWidth: 760, minHeight: 380)
        }
    }

    func aviso(_ s: EsperaSlides) -> String {
        if s.doPDF { return "Quase todas as imagens mudaram. Se antes não havia o PDF ao lado do PowerPoint, é normal: agora elas vêm dele, com as letras certas. Pode atualizar." }
        let pdf = s.arquivo.deletingPathExtension().appendingPathExtension("pdf"), ha = FileManager.default.fileExists(atPath: pdf.path)
        return (ha ? "O PDF ao lado é mais antigo que o PowerPoint, então" : "Não há um PDF ao lado do PowerPoint, então")
            + " os slides foram desenhados pelo LibreOffice, e quase todos ficaram um pouco diferentes. Para trocar só o que você corrigiu, exporte o PDF pelo PowerPoint, com o mesmo nome e na mesma pasta, e compare de novo."
    }

    func resumo(_ p: PlanoSlides) -> String {
        func q(_ n: Int, _ um: String, _ varios: String) -> String? { n == 0 ? nil : n == 1 ? "1 \(um)" : "\(n) \(varios)" }
        let notas = p.itens.filter { $0.nota != nil }.count
        return [q(p.mudados, "slide mudou", "slides mudaram"), q(p.novos, "é novo", "são novos"), q(p.saem.count, "saiu", "saíram"), p.foraDeOrdem ? "a ordem mudou" : nil, q(notas, "nota diferente do texto", "notas diferentes do texto")].compactMap { $0 }.joined(separator: " · ")
    }

    func linha(_ k: Int, _ it: PlanoSlides.Item, _ p: PlanoSlides) -> some View {
        let antigo = it.antigo.flatMap { a in p.antigos.first { $0.arquivo == a } }
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                if let a = antigo, it.mudou { MiniSlide(url: Projeto.url(a.arquivo, pasta: e.pasta)); Image(systemName: "arrow.right").foregroundStyle(.secondary) }
                MiniSlide(url: it.slide.imagem)
                VStack(alignment: .leading, spacing: 6) {
                    Text("\(k + 1). \(it.slide.titulo.isEmpty ? "Slide" : it.slide.titulo)").font(.callout.bold()).lineLimit(2)
                    Text(it.duvida && !p.saem.isEmpty ? "É novo, ou um slide antigo que mudou muito?" : it.antigo == nil ? "Slide novo" : it.mudou ? "A imagem mudou" : "Imagem igual").font(.caption).foregroundStyle(it.duvida && !p.saem.isEmpty ? .red : it.antigo == nil ? .green : it.mudou ? .orange : .secondary)
                    if it.antigo == nil && !p.saem.isEmpty || it.mudou {
                        Picker("No lugar de", selection: Binding(get: { it.duvida ? "?" : it.antigo ?? "" }, set: { v in if v == "?" { return }; e.esperaSlides?.plano.trocar(it.id, para: v.isEmpty ? nil : v, e.projeto, lingua: e.esperaSlides?.lingua ?? "pt") })) {
                            if it.duvida { Text("escolha…").tag("?") }
                            Text("nenhum: é novo").tag("")
                            ForEach(p.antigos.filter { a in a.arquivo == it.antigo || p.saem.contains { $0.arquivo == a.arquivo } }) { Text($0.rotulo).tag($0.arquivo) }
                        }.font(.caption).frame(maxWidth: 300).help("Se o app não reconheceu o slide, diga qual era: o texto e a voz dele ficam, a não ser que você marque a nota nova")
                    }
                }
                Spacer(minLength: 0)
            }
            if let n = it.nota {
                Toggle(isOn: Binding(get: { it.usarNota }, set: { v in if let q = e.esperaSlides?.plano.itens.firstIndex(where: { $0.id == it.id }) { e.esperaSlides?.plano.itens[q].usarNota = v } })) {
                    Text("Usar a nota do PowerPoint no lugar do texto atual (pede uma voz nova): ").font(.caption) + Text(n.replacingOccurrences(of: "\n", with: " ")).font(.caption).foregroundColor(.secondary)
                }.toggleStyle(.checkbox).lineLimit(3)
            }
        }.padding(10).frame(maxWidth: .infinity, alignment: .leading).background(RoundedRectangle(cornerRadius: 8).fill(Color.gray.opacity(0.07)))
    }
}

struct MiniSlide: View {
    let url: URL
    @StateObject private var mini = Guarda<NSImage?>(nil)
    var body: some View {
        ZStack { Color.gray.opacity(0.2); if let i = mini.v { Image(nsImage: i).resizable().aspectRatio(contentMode: .fit) } }
            .frame(width: 176, height: 99).clipShape(RoundedRectangle(cornerRadius: 4))
            .task(id: url) {
                let u = url
                let i = await Task.detached { () -> CGImage? in
                    guard let s = CGImageSourceCreateWithURL(u as CFURL, nil) else { return nil }
                    return CGImageSourceCreateThumbnailAtIndex(s, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 380] as CFDictionary)
                }.value
                mini.v = i.map { NSImage(cgImage: $0, size: .zero) }
            }
    }
}
