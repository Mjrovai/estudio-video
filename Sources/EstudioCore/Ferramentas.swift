import Foundation

/// Onde estão os programas que o app usa: os que a pessoa já tinha ou os que o próprio app instalou (Ajuda → Preparar este Mac…).
public enum Ferramentas {
    static let casa = FileManager.default.homeDirectoryForCurrentUser.path
    static let suporte = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Estudio")
    /// ESTUDIO_PROGRAMAS: outra pasta, para testar como num Mac que não tem nada.
    static let outra = ProcessInfo.processInfo.environment["ESTUDIO_PROGRAMAS"].map { URL(fileURLWithPath: $0) }
    public static let programas = outra ?? suporte.appendingPathComponent("programas")
    public static let vozes = outra?.appendingPathComponent("vozes") ?? suporte.appendingPathComponent("vozes")

    static func achar(_ antes: [String], _ nosso: String) -> URL? {
        ((outra == nil ? antes : []) + [programas.appendingPathComponent("venv/bin/" + nosso).path])
            .first { FileManager.default.isExecutableFile(atPath: $0) }.map { URL(fileURLWithPath: $0) }
    }
    static var pythonDaVoz: URL? { achar([casa + "/video/Omnivoice/venv/bin/python"], "python") }
    static var caminho: String { (outra == nil ? "/opt/homebrew/bin:/usr/local/bin:" : "") + programas.appendingPathComponent("bin").path + ":/usr/bin:/bin" }
    static func temModelo(_ m: String) -> Bool {
        let u = casa + "/.cache/huggingface/hub/models--" + m.replacingOccurrences(of: "/", with: "--") + "/snapshots"
        return !((try? FileManager.default.contentsOfDirectory(atPath: u)) ?? []).isEmpty
    }

    // o que cada parte precisa
    public static var temVoz: Bool {
        guard let py = pythonDaVoz, Transcricao.programa() != nil else { return false }
        // o que o app instalou só vale quando chegou ao fim
        if py.path.hasPrefix(programas.path) { return FileManager.default.fileExists(atPath: programas.appendingPathComponent("pronto").path) }
        return temModelo("k2-fsa/OmniVoice") && temModelo(Transcricao.modelo)
    }
    public static var temSlides: Bool { FileManager.default.isExecutableFile(atPath: "/Applications/LibreOffice.app/Contents/MacOS/soffice") }
    public static func temIA() async -> Bool { await !Assistente.disponiveis().isEmpty }

    static func recurso(_ r: String) -> URL? {
        [Bundle.main.resourceURL, Bundle.main.bundleURL.appendingPathComponent("Video Editor Studio.app/Contents/Resources"), URL(fileURLWithPath: "/Applications/Video Editor Studio.app/Contents/Resources")]
            .compactMap { $0?.appendingPathComponent(r) }.first { FileManager.default.fileExists(atPath: $0.path) }
    }

    /// Roda um programa entregando cada linha da saída. Devolve o fim do que ele escreveu como erro.
    static func rodar(_ prog: URL, _ args: [String], linha: @escaping @Sendable (String) -> Void) async throws -> (codigo: Int32, erro: String) {
        let p = Process(), o = Pipe(), e = Pipe(), cauda = Transcricao.Cauda()
        p.executableURL = prog; p.arguments = args; p.standardOutput = o; p.standardError = e; p.standardInput = FileHandle.nullDevice
        var amb = ProcessInfo.processInfo.environment; amb["PATH"] = caminho + ":/usr/sbin:/sbin"; p.environment = amb
        e.fileHandleForReading.readabilityHandler = { h in let d = h.availableData; if d.isEmpty { h.readabilityHandler = nil } else { cauda.juntar(String(decoding: d, as: UTF8.self)) } }
        return try await withTaskCancellationHandler {
            try p.run()
            for try await l in o.fileHandleForReading.bytes.lines { linha(l) }
            await Task.detached { p.waitUntilExit() }.value
            try Task.checkCancellation()
            return (p.terminationStatus, cauda.ultimaLinha)
        } onCancel: { if p.isRunning { p.terminate() } }
    }

    public enum Parte: String, CaseIterable, Sendable { case voz, slides, ia }

    public static func instalar(_ parte: Parte, progresso: @escaping @Sendable (Double, String) -> Void) async throws {
        guard let s = recurso("preparar/preparar.sh") else { throw ErroInstalacao("Falta uma peça no app: preparar.sh.") }
        let r = try await rodar(URL(fileURLWithPath: "/bin/bash"), [s.path, parte.rawValue]) { l in
            guard l.hasPrefix("@@") else { return }
            let c = l.dropFirst(2).split(separator: "|", maxSplits: 1)
            if c.count == 2, let f = Double(c[0]) { progresso(f, String(c[1])) }
        }
        guard r.codigo == 0 else { throw ErroInstalacao(r.erro) }
    }
}

public struct ErroInstalacao: LocalizedError {
    let texto: String
    init(_ t: String) { texto = t }
    public var errorDescription: String? { texto }
}

/// Uma amostra de voz já preparada, ainda não guardada.
public struct Amostra: Sendable {
    public var arquivo: URL, duracao: Double, ruido: Double, pico: Double, ouvi: String
    /// O que vale a pena dizer à pessoa antes de guardar.
    public var aviso: String? {
        if pico > 0.985 { return "O som estourou. Grave de novo, um pouco mais longe do microfone." }
        if ruido > -30 { return "Há barulho no fundo, e a voz criada pode sair com chiado. Grave num lugar mais quieto." }
        if duracao < 7 { return "A amostra é curta. Com 10 a 15 segundos a voz fica mais parecida." }
        return nil
    }

    public static func preparar(_ gravacao: URL, lingua: String) async throws -> Amostra {
        guard let py = Ferramentas.pythonDaVoz, let s = Ferramentas.recurso("narrador/amostra.py") else { throw ErroNarracao.semPrograma }
        let sai = FileManager.default.temporaryDirectory.appendingPathComponent("estudio-amostra-\(UUID().uuidString.prefix(8)).wav")
        let saida = Transcricao.Cauda()
        let r = try await Ferramentas.rodar(py, ["-B", s.path, gravacao.path, sai.path, lingua]) { l in if l.hasPrefix("@@") { saida.juntar(String(l.dropFirst(2)) + "\n") } }
        guard let j = try? JSONSerialization.jsonObject(with: Data(saida.ultimaLinha.utf8)) as? [String: Any] else { throw ErroInstalacao(r.erro) }
        if let e = j["erro"] as? String { throw ErroInstalacao("Não deu para usar: \(e).") }
        return Amostra(arquivo: sai, duracao: j["dur"] as? Double ?? 0, ruido: j["ruido"] as? Double ?? -60, pico: j["pico"] as? Double ?? 0, ouvi: j["ouvi"] as? String ?? "")
    }
    /// Quanto o que foi ouvido parece com o texto, de 0 a 1 (palavras em comum, na ordem).
    public static func parecido(_ a: String, _ b: String) -> Double {
        func ps(_ s: String) -> [String] { s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty } }
        let x = ps(a), y = ps(b); guard !x.isEmpty, !y.isEmpty else { return 0 }
        var l = [Int](repeating: 0, count: y.count + 1)
        for p in x { var ant = 0; for j in 1...y.count { let t = l[j]; l[j] = p == y[j - 1] ? ant + 1 : max(l[j], l[j - 1]); ant = t } }
        return 2 * Double(l[y.count]) / Double(x.count + y.count)
    }
}
