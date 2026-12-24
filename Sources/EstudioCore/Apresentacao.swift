import CoreGraphics
import Foundation
import ImageIO
import NaturalLanguage

public enum ErroApresentacao: LocalizedError {
    case semLibreOffice, falhou(String), contagem(Int, Int)
    public var errorDescription: String? {
        switch self {
        case .semLibreOffice: return "Para ler apresentações, falta o LibreOffice. Instale em Ajuda → Preparar este Mac…"
        case .falhou(let m): return "Não consegui abrir a apresentação: \(m)"
        case .contagem(let a, let b): return "A apresentação tem \(a) slides, mas saíram \(b) páginas. Exporte um PDF pelo PowerPoint, com o mesmo nome e na mesma pasta, e importe de novo."
        }
    }
}

public struct Slide: Sendable { public var titulo: String, notas: String, imagem: URL; public var id: Int? = nil }

/// Lê um .pptx: cada slide visível vira uma imagem, com as suas notas. O arquivo original só é lido.
public enum Apresentacao {
    public static func eh(_ u: URL) -> Bool { ["pptx", "ppsx", "pptm"].contains(u.pathExtension.lowercased()) }

    /// `soPontas`: só o primeiro e o último slide visíveis. `destino`: pasta das imagens. Um PDF de mesmo nome, ao lado e não mais antigo, tem preferência sobre a conversão.
    public static func ler(_ arquivo: URL, destino: URL, soPontas: Bool = false, progresso: @escaping @Sendable (Double, String) -> Void) async throws -> (slides: [Slide], lingua: String, doPDF: Bool) {
        let fm = FileManager.default
        let temp = fm.temporaryDirectory.appendingPathComponent("estudio-slides-" + UUID().uuidString)
        try fm.createDirectory(at: temp, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: temp) }
        let copia = temp.appendingPathComponent("a.pptx")
        try fm.copyItem(at: arquivo, to: copia)
        progresso(0.05, "lendo as notas")
        struct S: Decodable { var id: Int, titulo: String, oculto: Bool, notas: String, texto: String }
        let todos: [S]
        do { todos = try JSONDecoder().decode([S].self, from: try await rodar(python(), ["-I", try script().path, copia.path])) }
        catch let e as ErroApresentacao { throw e } catch { throw ErroApresentacao.falhou("as notas não puderam ser lidas") }
        var visiveis = todos.filter { !$0.oculto }
        guard !visiveis.isEmpty else { throw ErroApresentacao.falhou("não há slides visíveis") }

        var pdf: CGPDFDocument?, doPDF = false
        let aoLado = arquivo.deletingPathExtension().appendingPathExtension("pdf")
        func data(_ u: URL) -> Date { (try? u.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast }
        if fm.fileExists(atPath: aoLado.path), data(aoLado) >= data(arquivo), let d = CGPDFDocument(aoLado as CFURL), [visiveis.count, todos.count].contains(d.numberOfPages) {
            pdf = d; doPDF = true
            if d.numberOfPages == todos.count { visiveis = todos }   // para casar as páginas; os ocultos saem depois
        } else {
            let lo = URL(fileURLWithPath: "/Applications/LibreOffice.app/Contents/MacOS/soffice")
            guard fm.isExecutableFile(atPath: lo.path) else { throw ErroApresentacao.semLibreOffice }
            progresso(0.1, "desenhando os slides")
            // perfil próprio: não mexe no LibreOffice da pessoa, mesmo aberto
            _ = try await rodar(lo, ["-env:UserInstallation=\(temp.appendingPathComponent("perfil").absoluteString)", "--headless", "--convert-to", "pdf", "--outdir", temp.path, copia.path])
            pdf = CGPDFDocument(temp.appendingPathComponent("a.pdf") as CFURL)
        }
        guard let pdf else { throw ErroApresentacao.falhou("a conversão não gerou os slides") }
        guard pdf.numberOfPages == visiveis.count else { throw ErroApresentacao.contagem(visiveis.count, pdf.numberOfPages) }

        try fm.createDirectory(at: destino, withIntermediateDirectories: true)
        let nome = arquivo.deletingPathExtension().lastPathComponent
        var base = nome, k = 2
        let existentes = (try? fm.contentsOfDirectory(atPath: destino.path)) ?? []
        while existentes.contains(where: { $0.hasPrefix(base + " - slide ") }) { base = "\(nome) (\(k))"; k += 1 }
        var r: [Slide] = []
        let vistos = visiveis.indices.filter { !visiveis[$0].oculto }
        do {
            for (i, s) in visiveis.enumerated() where !s.oculto && (!soPontas || i == vistos.first || i == vistos.last) {
                try Task.checkCancellation()
                let u = destino.appendingPathComponent("\(base) - slide \(String(format: "%02d", i + 1)).png")
                guard let p = pdf.page(at: i + 1), desenhar(p, em: u) else { throw ErroApresentacao.falhou("slide \(i + 1)") }
                r.append(Slide(titulo: s.titulo, notas: limpar(s.notas), imagem: u, id: s.id))
                progresso(0.5 + 0.5 * Double(i + 1) / Double(visiveis.count), "desenhando os slides")
                await Task.yield()
            }
        } catch { for s in r { try? fm.removeItem(at: s.imagem) }; throw error }
        let notas = r.map(\.notas).filter { !$0.isEmpty }.joined(separator: "\n")
        return (r, lingua(notas.isEmpty ? visiveis.map(\.texto).joined(separator: "\n") : notas), doPDF)
    }

    /// Notas para falar: sem linhas que são só um link nem indicações entre colchetes ("[clique]"), menos as marcas da voz ("[pausa]").
    static func limpar(_ s: String) -> String {
        Expressao.semDesconhecidas(s)
            .components(separatedBy: "\n").map { $0.replacingOccurrences(of: "  ", with: " ").trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && $0.range(of: #"^(https?://|www\.)\S+$"#, options: .regularExpression) == nil }.joined(separator: "\n")
    }

    public static func lingua(_ s: String) -> String {
        let n = NLLanguageRecognizer(); n.languageConstraints = [.portuguese, .english, .spanish]; n.processString(s)
        return n.dominantLanguage?.rawValue ?? "pt"
    }

    static func desenhar(_ p: CGPDFPage, em u: URL) -> Bool {
        let b = p.getBoxRect(.cropBox), giro = p.rotationAngle % 180 != 0
        let w = giro ? b.height : b.width, h = giro ? b.width : b.height
        guard w > 0, h > 0 else { return false }
        let e = 2560 / max(w, h * 16 / 9), W = Int((w * e).rounded()), H = Int((h * e).rounded())
        guard let c = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
        c.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: W, height: H))
        c.interpolationQuality = .high
        c.scaleBy(x: CGFloat(W) / w, y: CGFloat(H) / h)
        c.concatenate(p.getDrawingTransform(.cropBox, rect: CGRect(x: 0, y: 0, width: w, height: h), rotate: 0, preserveAspectRatio: true))
        c.drawPDFPage(p)
        guard let i = c.makeImage(), let d = CGImageDestinationCreateWithURL(u as CFURL, "public.png" as CFString, 1, nil) else { return false }
        CGImageDestinationAddImage(d, i, nil); return CGImageDestinationFinalize(d)
    }

    static func script() throws -> URL {
        let b = Bundle.main.bundleURL
        guard let u = [Bundle.main.resourceURL, b.appendingPathComponent("Video Editor Studio.app/Contents/Resources"), URL(fileURLWithPath: "/Applications/Video Editor Studio.app/Contents/Resources")]
            .compactMap({ $0?.appendingPathComponent("apresentacao/notas.py") }).first(where: { FileManager.default.fileExists(atPath: $0.path) }) else { throw ErroApresentacao.falhou("falta notas.py no app") }
        return u
    }
    static func python() throws -> URL {
        if let u = Ferramentas.pythonDaVoz ?? Ferramentas.achar(["\(Ferramentas.casa)/miniconda3/bin/python", "/opt/homebrew/bin/python3"], "python") { return u }
        // o /usr/bin/python3 não serve: num Mac sem as ferramentas da Apple ele só abre um pedido de instalação
        let apple = "/Library/Developer/CommandLineTools/usr/bin/python3"
        if FileManager.default.isExecutableFile(atPath: apple) { return URL(fileURLWithPath: apple) }
        throw ErroApresentacao.falhou("falta a parte Voz e legendas. Instale em Ajuda → Preparar este Mac…")
    }

    /// Roda um programa e devolve a saída. Para se a tarefa for cancelada ou passar de 5 minutos.
    static func rodar(_ prog: URL, _ args: [String]) async throws -> Data {
        let p = Process(), o = Pipe()
        p.executableURL = prog; p.arguments = args; p.standardOutput = o; p.standardError = FileHandle.nullDevice; p.standardInput = FileHandle.nullDevice
        return try await withTaskCancellationHandler {
            try p.run()
            let limite = Task { try await Task.sleep(for: .seconds(300)); p.terminate() }
            defer { limite.cancel() }
            let d = await Task.detached { () -> Data in let d = o.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit(); return d }.value
            try Task.checkCancellation()
            guard p.terminationStatus == 0 else { throw ErroApresentacao.falhou("\(prog.lastPathComponent) parou com erro") }
            return d
        } onCancel: { if p.isRunning { p.terminate() } }
    }
}

extension Projeto {
    /// Põe os slides em sequência a partir de t, cada um com as suas notas como narração por confirmar.
    public mutating func por(_ slides: [(slide: Slide, arquivo: String)], em t: Double, voz: String, lingua: String) {
        var i = trilhas.firstIndex { $0.tipo == .video }
        if i == nil { trilhas.insert(Trilha(nome: "Vídeo", tipo: .video), at: 0); i = 0 }
        var x = t
        for (k, s) in slides.enumerated() {
            var c = Clipe(arquivo: s.arquivo, inicio: x, duracao: Imagens.duracaoPadrao, nome: "\(k + 1). \(s.slide.titulo.isEmpty ? "Slide" : String(s.slide.titulo.prefix(50)))")
            c.slide = s.slide.id
            trilhas[i!].clipes.append(c); x = c.fim
            if s.slide.notas.isEmpty { continue }
            var n = Narracao(clipe: c.id, inicio: c.inicio); n.texto = s.slide.notas; n.nota = s.slide.notas; n.voz = voz; n.lingua = lingua; n.lugarClipe = c.inicio
            narracoes.append(n)
        }
    }
}
