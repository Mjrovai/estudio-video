import AVFoundation
import Foundation

public enum ErroTranscricao: LocalizedError {
    case semPrograma, semModelo, semSom, falhou(String), cancelada
    public var errorDescription: String? {
        switch self {
        case .semPrograma: return "Falta o programa que ouve a fala. Instale em Ajuda → Preparar este Mac…"
        case .semModelo: return "Falta o modelo do Whisper. Instale em Ajuda → Preparar este Mac…"
        case .semSom: return "As trilhas escolhidas não têm som."
        case .falhou(let m): return "A transcrição falhou: \(m)"
        case .cancelada: return "Transcrição cancelada."
        }
    }
}

/// Uma palavra ouvida, com os tempos.
public struct Palavra: Equatable, Sendable {
    public var texto: String, inicio: Double, fim: Double
    public init(_ texto: String, _ inicio: Double, _ fim: Double) { self.texto = texto; self.inicio = inicio; self.fim = fim }
}

/// Legendas a partir da fala, com o Whisper deste Mac (mlx_whisper). Nada sai para a internet.
public enum Transcricao {

    static let modelo = "mlx-community/whisper-large-v3-turbo"

    static func programa() -> URL? {
        let c = Ferramentas.casa
        return Ferramentas.achar(["\(c)/miniconda3/bin/mlx_whisper", "/opt/homebrew/bin/mlx_whisper", "/usr/local/bin/mlx_whisper", "\(c)/.local/bin/mlx_whisper"], "mlx_whisper")
    }
    static func temModelo() -> Bool { Ferramentas.temModelo(modelo) }

    /// Ouve as trilhas dadas (juntas, nos tempos da linha do tempo) e devolve as legendas.
    /// `nomes`: palavras que o Whisper deve conhecer, como "MJRoBot, Saturno V".
    public static func legendas(_ p: Projeto, pasta: URL, trilhas ids: Set<String>, lingua: String, nomes: String = "",
                                progresso: (@Sendable (Double) -> Void)? = nil) async throws -> [Legenda] {
        montar(try await ouvir(p, pasta: pasta, trilhas: ids, lingua: lingua, nomes: nomes, progresso: progresso))
    }

    /// As palavras ditas nas trilhas, nos tempos da linha do tempo.
    public static func ouvir(_ p: Projeto, pasta: URL, trilhas ids: Set<String>, lingua: String, nomes: String = "",
                             progresso: (@Sendable (Double) -> Void)? = nil) async throws -> [Palavra] {
        guard let prog = programa() else { throw ErroTranscricao.semPrograma }
        guard temModelo() else { throw ErroTranscricao.semModelo }
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent("estudio-fala-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: temp) }
        let wav = temp.appendingPathComponent("fala.wav")
        let dur = try await gravarSom(p, pasta: pasta, trilhas: ids, em: wav)
        try Task.checkCancellation()
        progresso?(0.03)
        try await rodar(prog, wav: wav, saida: temp, lingua: lingua, nomes: nomes) { f in progresso?(0.03 + 0.97 * f) }
        let dados = try Data(contentsOf: temp.appendingPathComponent("fala.json"))
        return acertarNomes(conferirComSom(try palavras(dados, duracao: dur), nivel: try nivel(wav)), nomes)
    }

    /// Som das trilhas escolhidas num WAV mono de 16 kHz. Devolve a duração.
    static func gravarSom(_ p: Projeto, pasta: URL, trilhas ids: Set<String>, em destino: URL) async throws -> Double {
        var q = p; q.titulos = []
        q.trilhas = p.trilhas.filter { ids.contains($0.id) }
        for i in q.trilhas.indices {
            q.trilhas[i].muda = false
            q.trilhas[i].clipes.removeAll { tipoMidia($0.arquivo) == .imagem }
        }
        let m = try await Montador.montar(q, pasta: pasta)
        let faixas = try await m.composicao.loadTracks(withMediaType: .audio)
        guard !faixas.isEmpty else { throw ErroTranscricao.semSom }
        let r = try AVAssetReader(asset: m.composicao)
        let o = AVAssetReaderAudioMixOutput(audioTracks: faixas, audioSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 16_000, AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsNonInterleaved: false, AVLinearPCMIsBigEndianKey: false])
        o.audioMix = m.audio
        r.add(o)
        guard r.startReading() else { throw ErroTranscricao.falhou(r.error?.localizedDescription ?? "leitura do som") }
        FileManager.default.createFile(atPath: destino.path, contents: nil)
        let f = try FileHandle(forWritingTo: destino)
        defer { try? f.close() }
        try f.write(contentsOf: cabecalhoWAV(0))
        var total = 0
        while let sb = o.copyNextSampleBuffer() {
            try Task.checkCancellation()
            guard let b = CMSampleBufferGetDataBuffer(sb) else { continue }
            let n = CMBlockBufferGetDataLength(b)
            var d = Data(count: n)
            _ = d.withUnsafeMutableBytes { CMBlockBufferCopyDataBytes(b, atOffset: 0, dataLength: n, destination: $0.baseAddress!) }
            try f.write(contentsOf: d); total += n
        }
        guard r.status == .completed, total > 0 else { throw ErroTranscricao.falhou(r.error?.localizedDescription ?? "som vazio") }
        try f.seek(toOffset: 0)
        try f.write(contentsOf: cabecalhoWAV(total))
        return Double(total) / 32_000
    }

    static func cabecalhoWAV(_ n: Int) -> Data {
        var d = Data()
        func t(_ s: String) { d.append(contentsOf: s.utf8) }
        func u32(_ v: Int) { withUnsafeBytes(of: UInt32(v).littleEndian) { d.append(contentsOf: $0) } }
        func u16(_ v: Int) { withUnsafeBytes(of: UInt16(v).littleEndian) { d.append(contentsOf: $0) } }
        t("RIFF"); u32(36 + n); t("WAVEfmt "); u32(16); u16(1); u16(1); u32(16_000); u32(32_000); u16(2); u16(16); t("data"); u32(n)
        return d
    }

    static func rodar(_ prog: URL, wav: URL, saida: URL, lingua: String, nomes: String, progresso: @escaping @Sendable (Double) -> Void) async throws {
        let pr = Process()
        pr.executableURL = prog
        pr.arguments = [wav.path, "--model", modelo, "--language", String(lingua.prefix(2)), "--word-timestamps", "True",
                        "--condition-on-previous-text", nomes.isEmpty ? "False" : "True", "--hallucination-silence-threshold", "2",
                        "-f", "json", "-o", saida.path, "--verbose", "False"]
        if !nomes.isEmpty { pr.arguments! += ["--initial-prompt", nomes] }
        var amb = ProcessInfo.processInfo.environment
        amb["PATH"] = Ferramentas.caminho   // o app aberto pelo Finder não herda o PATH do terminal (precisa do ffmpeg)
        amb["HF_HUB_OFFLINE"] = "1"
        pr.environment = amb
        let cano = Pipe(); pr.standardError = cano; pr.standardOutput = FileHandle.nullDevice
        let fim = Cauda()
        cano.fileHandleForReading.readabilityHandler = { h in
            let d = h.availableData
            if d.isEmpty { h.readabilityHandler = nil; return }
            let s = String(decoding: d, as: UTF8.self)
            fim.juntar(s)
            // barra do tqdm: " 48%|███…"
            if let r = s.range(of: #"\d+(?=%\|)"#, options: [.regularExpression, .backwards]), let v = Double(s[r]) { progresso(v / 100) }
        }
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
                pr.terminationHandler = { q in
                    if q.terminationStatus == 0 { c.resume() }
                    else if q.terminationReason == .uncaughtSignal { c.resume(throwing: ErroTranscricao.cancelada) }
                    else { c.resume(throwing: ErroTranscricao.falhou(fim.ultimaLinha)) }
                }
                do { try pr.run() } catch { pr.terminationHandler = nil; c.resume(throwing: ErroTranscricao.falhou(error.localizedDescription)) }
            }
        } onCancel: { if pr.isRunning { pr.terminate() } }
        guard FileManager.default.fileExists(atPath: saida.appendingPathComponent("fala.json").path) else { throw ErroTranscricao.falhou(fim.ultimaLinha) }
    }

    final class Cauda: @unchecked Sendable {
        private let trava = NSLock(); private var s = ""
        func juntar(_ x: String) { trava.lock(); s = String((s + x).suffix(2000)); trava.unlock() }
        var ultimaLinha: String { trava.lock(); defer { trava.unlock() }; return s.split(whereSeparator: \.isNewline).last.map(String.init) ?? "sem detalhes" }
    }

    // MARK: das palavras às legendas

    /// Palavras do JSON do Whisper, sem as repetições que ele inventa no silêncio.
    public static func palavras(_ dados: Data, duracao: Double) throws -> [Palavra] {
        struct P: Decodable { let word: String, start: Double, end: Double }
        struct S: Decodable { let text: String, words: [P]? }
        struct R: Decodable { let segments: [S] }
        // o Python grava NaN em alguns campos que não usamos; o JSON de Swift não aceita
        let limpo = String(decoding: dados, as: UTF8.self).replacingOccurrences(of: "NaN", with: "null")
        let r = try JSONDecoder().decode(R.self, from: Data(limpo.utf8))
        var saida: [Palavra] = []; var anterior = ""
        for s in r.segments {
            let ws = (s.words ?? []).filter { !$0.word.trimmingCharacters(in: .whitespaces).isEmpty && $0.start < duracao }
            guard let a = ws.first, let b = ws.last else { continue }
            let texto = s.text.trimmingCharacters(in: .whitespaces)
            // falado depressa demais para ser fala, ou a mesma frase outra vez quase sem duração
            let porLetra = (b.end - a.start) / Double(max(1, texto.count))
            if porLetra < 0.015 || (texto == anterior && porLetra < 0.035) { continue }
            anterior = texto
            for w in ws {
                if w.word.hasPrefix(" ") || saida.isEmpty { saida.append(Palavra(w.word.trimmingCharacters(in: .whitespaces), w.start, max(w.end, w.start))) }
                else { saida[saida.count - 1].texto += w.word; saida[saida.count - 1].fim = max(w.end, saida[saida.count - 1].fim) }   // "Saturno" + "-5"
            }
        }
        return saida
    }

    /// Nível do som (RMS, 0 a 1) a cada 10 ms do WAV mono de 16 kHz.
    static func nivel(_ wav: URL) throws -> [Float] {
        let d = try Data(contentsOf: wav, options: .mappedIfSafe)
        return d.withUnsafeBytes { raw in
            let n = (raw.count - 44) / 2
            return (0..<max(0, n / 160)).map { k in
                var s: Float = 0
                for j in 0..<160 { let x = Float(raw.loadUnaligned(fromByteOffset: 44 + (k * 160 + j) * 2, as: Int16.self)) / 32768; s += x * x }
                return (s / 160).squareRoot()
            }
        }
    }

    /// O Whisper adianta o começo das falas depois de uma pausa e às vezes inventa palavras no silêncio:
    /// tira as que não têm som nenhum e leva o começo de cada palavra até onde o som começa.
    static func conferirComSom(_ ps: [Palavra], nivel: [Float]) -> [Palavra] {
        let ordenado = nivel.sorted()
        guard let forte = ordenado.isEmpty ? nil : ordenado[Int(Double(ordenado.count - 1) * 0.95)], forte > 0.0005 else { return ps }
        let limiar = forte * 0.05   // 26 dB abaixo da fala forte
        return ps.compactMap { w in
            let a = max(0, Int(w.inicio * 100)), b = min(nivel.count, max(a + 1, Int(w.fim * 100)))
            guard a < b, let k = (a..<b).first(where: { nivel[$0] > limiar }) else {
                // sem som no trecho: só fica se houver fala encostada (tempos do Whisper imprecisos)
                let c = max(0, a - 15), e = min(nivel.count, b + 15)
                return c < e && nivel[c..<e].contains { $0 > limiar } ? w : nil
            }
            var x = w; x.inicio = min(max(w.inicio, Double(k) / 100 - 0.04), w.fim - 0.02); return x
        }
    }

    /// "MJ Robot" vira "MJRoBot" se esse nome foi informado: compara só as letras, juntando até três palavras.
    static func acertarNomes(_ ps: [Palavra], _ nomes: String) -> [Palavra] {
        func chave(_ s: String) -> String { String(s.lowercased().folding(options: .diacriticInsensitive, locale: nil).filter { $0.isLetter || $0.isNumber }) }
        let lista = nomes.components(separatedBy: CharacterSet(charactersIn: ",;\n")).map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { chave($0).count >= 4 && !$0.contains(" ") }
        if lista.isEmpty { return ps }
        var r: [Palavra] = []; var i = 0
        procura: while i < ps.count {
            for n in stride(from: min(3, ps.count - i), through: 1, by: -1) {
                let t = Array(ps[i..<(i + n)])
                if let nome = lista.first(where: { chave($0) == chave(t.map(\.texto).joined()) }) {
                    let fim = String(t.last!.texto.reversed().prefix { !$0.isLetter && !$0.isNumber }.reversed())   // pontuação
                    r.append(Palavra(nome + fim, t[0].inicio, t.last!.fim)); i += n; continue procura
                }
            }
            r.append(ps[i]); i += 1
        }
        return r
    }

    public static let letrasPorLinha = 42

    /// Junta as palavras em legendas de até duas linhas: uma frase por legenda; as compridas se dividem em vírgulas e pausas.
    public static func montar(_ ps: [Palavra]) -> [Legenda] {
        var frases: [[Palavra]] = []; var atual: [Palavra] = []
        for (i, w) in ps.enumerated() {
            atual.append(w)
            let pausa = i + 1 < ps.count ? ps[i + 1].inicio - w.fim : .infinity
            if fimDeFrase(w.texto) || pausa > 2 { frases.append(atual); atual = [] }
        }
        var partes: [[Palavra]] = []
        for f in frases.flatMap(dividir) {
            // frase curtinha logo em seguida ("Vamos lá.") fica com a anterior
            if let u = partes.last, comprimento(f) <= 12, f[0].inicio - u.last!.fim < 0.7, fimDeFrase(u.last!.texto), cabe(u + f) { partes[partes.count - 1] += f }
            else { partes.append(f) }
        }
        var r = partes.map { Legenda(inicio: $0.first!.inicio, fim: $0.last!.fim, texto: linhas($0.map(\.texto))) }
        // tempo de leitura: fica um pouco depois da fala, sem encostar na próxima
        for i in r.indices {
            let limite = i + 1 < r.count ? r[i + 1].inicio - 0.05 : .infinity
            r[i].fim = max(r[i].fim, min(max(r[i].fim + 0.35, r[i].inicio + 1.1), limite))
            if i + 1 < r.count { r[i].fim = min(r[i].fim, r[i + 1].inicio) }
        }
        return r.filter { $0.duracao > 0.05 }
    }

    static func fimDeFrase(_ s: String) -> Bool { s.last.map { ".!?…".contains($0) } ?? false }
    static func comprimento(_ f: [Palavra]) -> Int { f.reduce(-1) { $0 + $1.texto.count + 1 } }
    static func cabe(_ f: [Palavra]) -> Bool {
        f.last!.fim - f.first!.inicio <= 7 && linhas(f.map(\.texto)).split(separator: "\n").allSatisfy { $0.count <= letrasPorLinha }
    }

    static func dividir(_ f: [Palavra]) -> [[Palavra]] {
        if f.count < 2 || cabe(f) { return [f] }
        let total = Double(comprimento(f))
        var melhor = 1, nota = -Double.infinity
        for k in 1..<f.count {
            let x = Double(comprimento(Array(f[..<k]))) / total
            var n = -abs(x - 0.5) * 4 + min(f[k].inicio - f[k - 1].fim, 0.8) * 2
            if ",;:".contains(f[k - 1].texto.last ?? " ") { n += 1.2 }
            if pequena(f[k - 1].texto) { n -= 1 }
            if n > nota { nota = n; melhor = k }
        }
        return dividir(Array(f[..<melhor])) + dividir(Array(f[melhor...]))
    }

    /// Artigos, preposições e conjunções: não ficam soltos no fim da linha.
    static func pequena(_ s: String) -> Bool {
        ["o", "a", "os", "as", "um", "uma", "de", "do", "da", "dos", "das", "no", "na", "nos", "nas", "em", "e", "ou", "que", "com", "por", "para", "pra", "ao", "à",
         "the", "an", "of", "in", "on", "to", "and", "or", "that", "with", "for", "at", "by", "el", "la", "los", "las", "un", "una", "del", "en", "y", "con", "al"]
            .contains(s.lowercased())
    }

    /// Uma linha se couber; senão duas, equilibradas, de preferência depois de vírgula.
    static func linhas(_ ps: [String]) -> String {
        let inteiro = ps.joined(separator: " ")
        if inteiro.count <= letrasPorLinha || ps.count < 2 { return inteiro }
        var melhor = 1, nota = -Double.infinity
        for k in 1..<ps.count {
            let a = ps[..<k].joined(separator: " ").count, b = ps[k...].joined(separator: " ").count
            var n = -Double(abs(a - b)) - Double(max(0, max(a, b) - letrasPorLinha)) * 10
            if let c = ps[k - 1].last, ",;:.!?".contains(c) { n += 14 }
            if pequena(ps[k - 1]) { n -= 10 }
            if n > nota { nota = n; melhor = k }
        }
        return ps[..<melhor].joined(separator: " ") + "\n" + ps[melhor...].joined(separator: " ")
    }
}
