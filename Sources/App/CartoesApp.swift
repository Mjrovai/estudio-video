import AppKit
import EstudioCore
import SwiftUI
import UniformTypeIdentifiers

extension Cartao.Passagem {
    var nome: String { switch self { case .zoom: return "Zoom borrado"; case .fusao: return "Fusão"; case .seco: return "Corte seco" } }
}
extension Cartao.Gesto {
    var nome: String { switch self { case .aulas: return "Como nas minhas aulas"; case .suave: return "Suave, sem cortar o texto"; case .parado: return "Parado" } }
}

/// O que a janela escolhe para cada cartão. `imagem` nil: sem este cartão.
struct EscolhaCartao: Equatable {
    var imagem: URL?, usar = true, duracao = 4.0, passagem = Cartao.Passagem.zoom, gesto: Cartao.Gesto? = .aulas
}

extension Estado {
    /// Põe, troca ou tira os dois cartões, num desfazer só. As imagens vão para a pasta do projeto.
    func porCartoes(_ ab: EscolhaCartao, _ fe: EscolhaCartao, slides: String? = nil) {
        var arquivos: [Cartao.Tipo: String] = [:]
        do { for (t, x) in [(Cartao.Tipo.abertura, ab), (.fechamento, fe)] { if x.usar, let u = x.imagem { arquivos[t] = try guardarCartao(u, t) } } }
        catch { mensagem = "Não consegui guardar a imagem: \(error.localizedDescription)"; return }
        let antes = projeto, base = pasta
        mudar { p in
            if let slides { p.slidesDaAula = slides }
            for (t, x) in [(Cartao.Tipo.abertura, ab), (.fechamento, fe)] {
                guard let a = arquivos[t] else { p.tirarCartao(t); continue }
                // sem gesto escolhido: fica o movimento que a pessoa ajustou à mão
                p.porCartao(t, arquivo: a, duracao: x.duracao, passagem: x.passagem, movimento: x.gesto.map { Cartao.movimento($0, t) } ?? antes.cartao(t)?.movimento, pasta: base)
            }
        }
        let n = [Cartao.Tipo.abertura: "Abertura", .fechamento: "fechamento"], tem = [Cartao.Tipo.abertura, .fechamento].filter { arquivos[$0] != nil }
        mensagem = tem.isEmpty ? "Cartões retirados. ⌘Z desfaz." : (tem.count == 2 ? "Abertura e fechamento no lugar." : "\(n[tem[0]]!.capitalized) no lugar.") + " ⌘Z desfaz."
        selecao = nil; irPara(0)
    }

    /// Copia para as mídias do projeto, com um nome livre. O que já está no projeto fica onde está.
    private func guardarCartao(_ u: URL, _ t: Cartao.Tipo) throws -> String {
        let a = caminho(u)
        if projeto.todasAsMidias.contains(a) { return a }
        let fm = FileManager.default, dir = pastaDasVozes; try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let nome = u.deletingPathExtension().lastPathComponent, ext = u.pathExtension
        var d = dir.appendingPathComponent("\(nome).\(ext)"), k = 2
        while fm.fileExists(atPath: d.path) {
            if fm.contentsEqual(atPath: d.path, andPath: u.path) { return caminho(d) }
            d = dir.appendingPathComponent("\(nome) (\(k)).\(ext)"); k += 1
        }
        try fm.copyItem(at: u, to: d); return caminho(d)
    }
}

/// O que a janela guarda enquanto está aberta.
@MainActor final class CartoesEmEdicao: ObservableObject {
    @Published var ab = EscolhaCartao()
    @Published var fe = EscolhaCartao()
    @Published var lendo: String?
    @Published var erro: String?
    @Published var slides: String?
    var origem: String?
    let temp = FileManager.default.temporaryDirectory.appendingPathComponent("estudio-cartoes-" + UUID().uuidString)
    private var tarefa: Task<Void, Never>?

    /// O que já está no projeto; o que falta vem do que foi usado da última vez (de início, o padrão das aulas).
    func comecar(_ e: Estado) {
        let u = UserDefaults.standard
        func um(_ t: Cartao.Tipo) -> EscolhaCartao {
            var x = EscolhaCartao(); let k = "cartao-\(t.rawValue)-"
            x.passagem = u.string(forKey: k + "passagem").flatMap(Cartao.Passagem.init) ?? (t == .abertura ? .zoom : .seco)
            if u.double(forKey: k + "duracao") > 0 { x.duracao = u.double(forKey: k + "duracao") }
            x.gesto = u.string(forKey: k + "gesto").flatMap(Cartao.Gesto.init) ?? .aulas
            if let c = e.projeto.cartao(t) {
                x.imagem = e.projeto.url(de: c, pasta: e.pasta); x.duracao = c.duracao; x.passagem = c.cartao!.passagem
                x.gesto = Cartao.Gesto.allCases.first { Cartao.movimento($0, t) == c.movimento }
            } else if e.projeto.cartao(t == .abertura ? .fechamento : .abertura) != nil { x.usar = false }
            return x
        }
        ab = um(.abertura); fe = um(.fechamento)
    }
    func lembrar() {
        let u = UserDefaults.standard
        for (t, x) in [(Cartao.Tipo.abertura, ab), (.fechamento, fe)] where x.usar {
            let k = "cartao-\(t.rawValue)-"
            u.set(x.passagem.rawValue, forKey: k + "passagem"); u.set(x.duracao, forKey: k + "duracao")
            if let g = x.gesto { u.set(g.rawValue, forKey: k + "gesto") }
        }
    }

    @discardableResult func ler(_ p: URL) -> Task<Void, Never> {
        parar(); erro = nil; lendo = "abrindo os slides"
        let destino = temp
        let t = Task {
            do {
                let r = try await Apresentacao.ler(p, destino: destino, soPontas: true) { _, etapa in Task { @MainActor in if self.lendo != nil { self.lendo = etapa } } }
                if Task.isCancelled { return }
                ab.imagem = r.slides.first?.imagem; fe.imagem = r.slides.last?.imagem; ab.usar = true; fe.usar = r.slides.count > 1
                slides = p.lastPathComponent; origem = p.path; lendo = nil
            } catch { if !Task.isCancelled { erro = error.localizedDescription; lendo = nil } }
        }
        tarefa = t; return t
    }
    func parar() { tarefa?.cancel(); tarefa = nil; lendo = nil }
    func fechar() { parar(); try? FileManager.default.removeItem(at: temp) }
}

/// Janela "Abertura e fechamento".
struct FolhaCartoes: View {
    @EnvironmentObject var e: Estado
    @StateObject var m = CartoesEmEdicao()

    var body: some View {
        let tem = e.projeto.cartao(.abertura) != nil || e.projeto.cartao(.fechamento) != nil
        VStack(alignment: .leading, spacing: 14) {
            Text("Abertura e fechamento").font(.title2.bold())
            HStack(spacing: 10) {
                Button { escolherSlides() } label: { Label(m.slides == nil ? "Escolher o PowerPoint da aula…" : "Outro PowerPoint…", systemImage: "rectangle.on.rectangle.angled") }.controlSize(.large).disabled(m.lendo != nil)
                if let l = m.lendo { ProgressView().controlSize(.small); Text(l + "…").font(.callout).foregroundStyle(.secondary); Button("Parar") { m.parar() } }
                else if let s = m.slides { Text(s).font(.callout).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle) }
                else { Text("O slide 1 abre o vídeo e o último fecha. O arquivo só é lido.").font(.callout).foregroundStyle(.secondary) }
            }
            if let x = m.erro { Label(x, systemImage: "exclamationmark.triangle").font(.callout).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true) }
            HStack(alignment: .top, spacing: 20) {
                coluna("Abertura", "Passagem para a aula", $m.ab)
                coluna("Fechamento", "Passagem da aula", $m.fe)
            }
            HStack {
                if tem { Button("Tirar os dois", role: .destructive) { fechar { var a = m.ab, f = m.fe; a.usar = false; f.usar = false; e.porCartoes(a, f) } } }
                Spacer()
                Button("Cancelar") { fechar {} }.keyboardShortcut(.cancelAction)
                Button(tem ? "Atualizar" : "Pôr no vídeo") { m.lembrar(); fechar { e.porCartoes(m.ab, m.fe, slides: m.origem) } }
                    .keyboardShortcut(.defaultAction).disabled(m.lendo != nil || !((m.ab.usar && m.ab.imagem != nil) || (m.fe.usar && m.fe.imagem != nil)))
            }
        }
        .padding(20).frame(width: 760)
        .onAppear { m.comecar(e) }
    }

    func fechar(_ f: () -> Void) { f(); e.folhaCartoes = false; m.fechar() }

    func escolherSlides() {
        let painel = NSOpenPanel()
        painel.allowedContentTypes = ["pptx", "ppsx", "pptm"].compactMap { UTType(filenameExtension: $0) }
        painel.message = "Escolha os slides desta aula"; painel.prompt = "Usar estes"
        if painel.runModal() == .OK, let u = painel.url { m.ler(u) }
    }

    func coluna(_ nome: String, _ passagem: String, _ x: Binding<EscolhaCartao>) -> some View {
        let v = x.wrappedValue
        return VStack(alignment: .leading, spacing: 10) {
            Toggle(nome, isOn: x.usar).font(.headline).toggleStyle(.checkbox)
            ZStack {
                RoundedRectangle(cornerRadius: 6).fill(Color.gray.opacity(0.15))
                if let u = v.imagem, let i = NSImage(contentsOf: u) { Image(nsImage: i).resizable().aspectRatio(contentMode: .fit).clipShape(RoundedRectangle(cornerRadius: 6)) }
                else { Text("Escolha o PowerPoint\nou uma imagem").font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center) }
            }.aspectRatio(16.0 / 9, contentMode: .fit)
            Group {
                Button("Usar outra imagem…") {
                    let p = NSOpenPanel(); p.allowedContentTypes = [.image]; p.message = "Imagem para: \(nome.lowercased())"
                    if p.runModal() == .OK, let u = p.url { x.wrappedValue.imagem = u }
                }
                Stepper(value: x.duracao, in: 1...20, step: 0.5) { Text("Duração: \(v.duracao.formatted(.number.precision(.fractionLength(0...1)))) s") }
                Picker(passagem, selection: x.passagem) { ForEach(Cartao.Passagem.allCases, id: \.self) { Text($0.nome).tag($0) } }
                Picker("Movimento", selection: x.gesto) {
                    if v.gesto == nil { Text("O que ajustei à mão").tag(Cartao.Gesto?.none) }
                    ForEach(Cartao.Gesto.allCases, id: \.self) { Text($0.nome).tag(Cartao.Gesto?.some($0)) }
                }
            }.disabled(!v.usar)
        }.opacity(v.usar ? 1 : 0.5).frame(maxWidth: .infinity)
    }
}
