import Foundation

public enum ErroTraducao: LocalizedError {
    case foraDoAr(String), resposta(String), incompleta(Int)
    public var errorDescription: String? {
        switch self {
        case .foraDoAr(let n): return "O \(n) não respondeu. Confira se ele está aberto."
        case .resposta(let m): return "O modelo falhou: \(m)"
        case .incompleta(let n): return "O modelo deixou \(n) legendas sem tradução. Tente de novo ou escolha outro modelo."
        }
    }
}

/// Um modelo de linguagem que roda neste Mac.
public struct Assistente: Hashable, Identifiable, Sendable {
    public enum Servico: String, Sendable { case splash = "Splash", ollama = "Ollama" }
    public var servico: Servico
    public var modelo: String
    public var detalhe: String
    /// Lê imagens.
    public var visao = false
    public init(servico: Servico, modelo: String, detalhe: String, visao: Bool = false) { self.servico = servico; self.modelo = modelo; self.detalhe = detalhe; self.visao = visao }
    public var id: String { servico.rawValue + ":" + modelo }
    public var nome: String { "\(servico.rawValue) · \(modelo.components(separatedBy: "/").last ?? modelo)\(detalhe)" }

    /// ESTUDIO_SPLASH: outro endereço, para testar com um modelo que falha de propósito.
    static let bases: [Servico: String] = [.splash: ProcessInfo.processInfo.environment["ESTUDIO_SPLASH"] ?? "http://127.0.0.1:8085", .ollama: "http://127.0.0.1:11434"]

    /// Modelos disponíveis agora: o que o Splash tem carregado e os de texto instalados no Ollama.
    public static func disponiveis() async -> [Assistente] {
        async let s = splash()
        async let o = ollama()
        return await s + o
    }

    private static func ler(_ u: String) async -> [String: Any]? {
        var r = URLRequest(url: URL(string: u)!); r.timeoutInterval = 4
        guard let (d, _) = try? await URLSession.shared.data(for: r) else { return nil }
        return try? JSONSerialization.jsonObject(with: d) as? [String: Any]
    }
    private static func splash() async -> [Assistente] {
        let lista = await ler(bases[.splash]! + "/v1/models")?["data"] as? [[String: Any]] ?? []
        // os que têm "root" são apelidos do mesmo modelo: fica o apelido, que é mais curto
        let raizes = Set(lista.compactMap { $0["root"] as? String })
        return lista.compactMap { m in
            guard let n = m["id"] as? String, !raizes.contains(n) else { return nil }
            return Assistente(servico: .splash, modelo: n, detalhe: "", visao: m["vision"] as? Bool ?? false)
        }
    }
    private static func ollama() async -> [Assistente] {
        let lista = await ler(bases[.ollama]! + "/api/tags")?["models"] as? [[String: Any]] ?? []
        var r: [Assistente] = lista.compactMap { m in
            // fora: modelos que rodam na nuvem, de busca, de imagem e os pequenos demais para traduzir
            guard let n = m["name"] as? String, (m["remote_host"] as? String ?? "").isEmpty, !n.contains("cloud"),
                  !["embed", "flux", "moondream"].contains(where: n.contains), let t = m["size"] as? Double, t > 1.8e9 else { return nil }
            return Assistente(servico: .ollama, modelo: n, detalhe: String(format: " (%.0f GB)", t / 1e9))
        }
        for i in r.indices {
            var q = URLRequest(url: URL(string: bases[.ollama]! + "/api/show")!); q.httpMethod = "POST"; q.timeoutInterval = 4
            q.httpBody = try? JSONSerialization.data(withJSONObject: ["model": r[i].modelo])
            if let (d, _) = try? await URLSession.shared.data(for: q), let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any] {
                r[i].visao = (j["capabilities"] as? [String] ?? []).contains("vision")
            }
        }
        return r
    }

    /// Uma pergunta, uma resposta, sem a etapa de raciocínio (para traduzir ela só atrasa).
    func perguntar(_ sistema: String, _ texto: String, imagem: Data? = nil, temperatura: Double = 0.2) async throws -> String {
        var pessoa: [String: Any] = ["role": "user", "content": texto]
        if let i = imagem?.base64EncodedString() {
            switch servico {
            case .splash: pessoa["content"] = [["type": "text", "text": texto], ["type": "image_url", "image_url": ["url": "data:image/jpeg;base64," + i]]] as [[String: Any]]
            case .ollama: pessoa["images"] = [i]
            }
        }
        let msgs: [[String: Any]] = [["role": "system", "content": sistema], pessoa]
        var corpo: [String: Any] = ["model": modelo, "messages": msgs, "stream": false]
        let caminho: String
        switch servico {
        case .splash: caminho = "/v1/chat/completions"; corpo["temperature"] = temperatura; corpo["chat_template_kwargs"] = ["enable_thinking": false]
        case .ollama: caminho = "/api/chat"; corpo["think"] = false; corpo["options"] = ["temperature": temperatura, "num_ctx": 8192]
        }
        var r = URLRequest(url: URL(string: Self.bases[servico]! + caminho)!)
        r.httpMethod = "POST"; r.timeoutInterval = 300
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.httpBody = try JSONSerialization.data(withJSONObject: corpo)
        let d: Data, resp: URLResponse
        do { (d, resp) = try await URLSession.shared.data(for: r) }
        catch let e as URLError where e.code == .cancelled { throw CancellationError() }
        catch let e as URLError where e.code == .timedOut { throw ErroTraducao.resposta("o \(servico.rawValue) demorou demais.") }
        catch { throw ErroTraducao.foraDoAr(servico.rawValue) }
        let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any]
        let m = (j?["message"] as? [String: Any]) ?? ((j?["choices"] as? [[String: Any]])?.first?["message"] as? [String: Any])
        guard (resp as? HTTPURLResponse)?.statusCode == 200, var s = m?["content"] as? String else {
            let e = (j?["error"] as? String) ?? ((j?["error"] as? [String: Any])?["message"] as? String)
            throw ErroTraducao.resposta(e ?? "resposta que não entendi do \(servico.rawValue).")
        }
        if let f = s.range(of: "</think>") { s = String(s[f.upperBound...]) }
        return s
    }
}

/// Tradução de legendas com um modelo local. Os tempos e a posição não mudam; só o texto.
public enum Traducao {

    static let porVez = 30
    static let maximo = 96      // duas linhas de 48: o que cabe na largura do desenho; acima disso pede uma versão mais curta

    public static func nomeDaLingua(_ l: String) -> String {
        switch String(l.lowercased().prefix(2)) {
        case "pt": return "português"
        case "en": return "inglês"
        case "es": return "espanhol"
        default: return l
        }
    }
    static func lingua(_ l: String) -> String {
        switch String(l.lowercased().prefix(2)) {
        case "pt": return "Brazilian Portuguese"
        case "en": return "American English (US spelling)"
        case "es": return "neutral Latin American Spanish"
        default: return "the language with code \(l)"
        }
    }

    /// `semTraducao`: recebe as posições que o modelo não traduziu e ficaram no original. Sem ele, qualquer falta é um erro.
    public static func traduzir(_ itens: [Legenda], de: String, para: String, nomes: String = "", com a: Assistente, semTraducao: (@Sendable ([Int]) -> Void)? = nil,
                                progresso: (@Sendable (Double) -> Void)? = nil) async throws -> [Legenda] {
        let textos = itens.map { $0.texto.split(whereSeparator: \.isNewline).joined(separator: " ") }
        var r = [String?](repeating: nil, count: itens.count)
        var sis = """
        You translate video subtitles from \(lingua(de)) to \(lingua(para)). The user sends a JSON list of consecutive subtitles from one video, each with "n" and "source".
        Reply with a JSON list with one object per subtitle, in the same order: {"n": number, "source": the source text copied exactly, "translation": its translation}. Nothing else.
        Each translation says everything its own source says, and nothing from the neighboring subtitles, even when a sentence continues in the next one.
        Use natural, concise spoken language. Keep all numbers and facts. Check gender and number agreement.
        """
        if !nomes.isEmpty { sis += "\nKeep these names exactly as written: \(nomes)." }

        func pedir(_ ids: [Int]) async throws {
            var texto = ""
            if let p = ids.first, p > 0 {
                texto = "Previous lines, for context only (do not translate):\n" + textos[max(0, p - 3)..<p].joined(separator: "\n") + "\n\nTranslate:\n"
            }
            let lista = ids.map { ["n": $0 + 1, "source": textos[$0]] as [String: Any] }
            texto += String(decoding: try JSONSerialization.data(withJSONObject: lista, options: [.sortedKeys, .withoutEscapingSlashes]), as: UTF8.self)
            // o original repetido prende cada tradução à sua linha; se não confere, a linha é refeita (sozinha, não há com que confundir)
            for (n, fonte, t) in lerJSON(try await a.perguntar(sis, texto)) where ids.contains(n - 1) {
                if ids.count == 1 || chave(fonte) == chave(textos[n - 1]) { r[n - 1] = t }
            }
        }

        for k in stride(from: 0, to: itens.count, by: porVez) {
            try Task.checkCancellation()
            try await pedir(Array(k..<min(k + porVez, itens.count)))
            progresso?(Double(min(k + porVez, itens.count)) / Double(itens.count) * 0.95)
        }
        // o que faltou: outra vez, em grupos menores
        for tam in [10, 1] {
            let faltam = itens.indices.filter { r[$0] == nil }
            for k in stride(from: 0, to: faltam.count, by: tam) {
                try Task.checkCancellation()
                try await pedir(Array(faltam[k..<min(k + tam, faltam.count)]))
            }
        }
        // ainda falta alguma: pergunta simples, sem JSON (onde uma aspa ou uma resposta vazia estraga tudo)
        for i in itens.indices where r[i] == nil {
            try Task.checkCancellation()
            let s = "You translate one video subtitle from \(lingua(de)) to \(lingua(para)). Reply with the translation only, on one line, without quotes or comments. If it is only a filler sound or a fragment, translate it literally." + (nomes.isEmpty ? "" : "\nKeep these names exactly as written: \(nomes).")
            let t = try await a.perguntar(s, textos[i]).split(whereSeparator: \.isWhitespace).joined(separator: " ")
            if !t.isEmpty, t.count <= max(40, textos[i].count * 3) { r[i] = t }
        }
        // nome ou número que veio da legenda vizinha: o texto escorregou; refaz uma a uma
        let suspeitas = deslocadas(textos, r.map { $0 ?? "" })
        for i in suspeitas {
            try Task.checkCancellation()
            let antes = r[i]; r[i] = nil
            try await pedir([i])
            if r[i] == nil { r[i] = antes }
        }
        let faltam = itens.indices.filter { r[$0] == nil }
        if !faltam.isEmpty {     // poucas: ficam no original e a pessoa é avisada; muitas: o modelo não serve
            guard let semTraducao, faltam.count <= max(3, itens.count / 20) else { throw ErroTraducao.incompleta(faltam.count) }
            for i in faltam { r[i] = textos[i] }
            semTraducao(faltam)
        }

        // as que passaram de duas linhas: pede uma versão mais curta e fica com ela só se encurtou
        let longas = itens.indices.filter { r[$0]!.count > maximo }
        if !longas.isEmpty {
            let s2 = "You shorten video subtitles in \(lingua(para)). Reply in the form number|text, one line each, and nothing else. Each text must have at most \(maximo - 6) characters. Remove filler words only: keep every fact, number, and name."
            let resp = try await a.perguntar(s2, longas.map { "\($0 + 1)|\(r[$0]!)" }.joined(separator: "\n"))
            for (n, t) in ler(resp) where longas.contains(n - 1) && t.count < r[n - 1]!.count { r[n - 1] = t }
        }
        progresso?(1)
        return itens.indices.map { i in
            Legenda(inicio: itens[i].inicio, fim: itens[i].fim,
                    texto: Transcricao.linhas(r[i]!.split(separator: " ").map(String.init)), posicao: itens[i].posicao)
        }
    }

    static func chave(_ s: String) -> String { String(s.lowercased().filter { $0.isLetter || $0.isNumber }) }

    /// Legendas cuja tradução tem um nome próprio ou número que não está no original dela, mas está no de uma vizinha.
    static func deslocadas(_ o: [String], _ t: [String]) -> [Int] {
        func marcas(_ s: String) -> Set<String> {
            Set(s.split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { ($0.first!.isUppercase && $0.count >= 4) || ($0.first!.isNumber && $0.count >= 2) })
        }
        let mo = o.map(marcas), mt = t.map(marcas)
        var r = Set<Int>()
        for i in t.indices {
            for v in [i - 1, i + 1] where t.indices.contains(v) && !mt[i].subtracting(mo[i]).intersection(mo[v]).isEmpty {
                r.formUnion([i, v])
            }
        }
        return r.sorted()
    }

    /// Objetos {"n", "source", "translation"} da resposta, lidos um a um: um objeto estragado não perde os outros.
    static func lerJSON(_ s: String) -> [(Int, String, String)] {
        guard let re = try? NSRegularExpression(pattern: #"\{(?:[^{}"]|"(?:[^"\\]|\\.)*")*\}"#) else { return [] }
        return re.matches(in: s, range: NSRange(s.startIndex..., in: s)).compactMap { m in
            guard let f = Range(m.range, in: s), let o = try? JSONSerialization.jsonObject(with: Data(s[f].utf8)) as? [String: Any],
                  let n = (o["n"] as? Int) ?? (o["n"] as? String).flatMap(Int.init), let t = o["translation"] as? String else { return nil }
            let limpo = t.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            return limpo.isEmpty ? nil : (n, o["source"] as? String ?? "", limpo)
        }
    }

    /// Linhas "12|texto" da resposta.
    static func ler(_ s: String) -> [(Int, String)] {
        s.split(whereSeparator: \.isNewline).compactMap { l in
            let p = l.split(separator: "|", maxSplits: 1)
            guard p.count == 2, let n = Int(p[0].trimmingCharacters(in: .whitespaces)) else { return nil }
            let t = p[1].trimmingCharacters(in: .whitespaces)
            return t.isEmpty ? nil : (n, t)
        }
    }

    /// Texto da outra língua que está na tela ao mesmo tempo que esta legenda.
    public static func par(_ l: Legenda, em outras: [Legenda]) -> String {
        outras.filter { o in
            let comum = min(o.fim, l.fim) - max(o.inicio, l.inicio)
            return comum > 0.4 * min(o.duracao, l.duracao)
        }.map { $0.texto.replacingOccurrences(of: "\n", with: " ") }.joined(separator: " ")
    }

    /// Aviso de leitura: linha comprida demais, mais de duas linhas, ou texto demais para o tempo.
    public static func aviso(_ l: Legenda) -> String? {
        let ls = l.texto.split(whereSeparator: \.isNewline)
        if ls.count > 2 { return "mais de duas linhas" }
        if let m = ls.map(\.count).max(), m > maximo / 2 { return "linha comprida (\(m) letras)" }
        let v = Double(l.texto.count) / max(0.1, l.duracao)
        return v > 21 ? "rápida para ler (\(Int(v)) letras por segundo)" : nil
    }
}
