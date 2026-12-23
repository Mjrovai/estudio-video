import Foundation

/// Uma troca de nome nas legendas: o que se ouviu e como se escreve.
public struct TrocaNome: Identifiable, Equatable, Sendable {
    public var id = UUID().uuidString
    public var errado: String, certo: String
    /// Legendas em que aparece.
    public var onde: [String]
    public var usar: Bool
    public init(_ errado: String, _ certo: String, onde: [String], usar: Bool) { self.errado = errado; self.certo = certo; self.onde = onde; self.usar = usar }
}

/// Acha nomes de produtos, siglas e termos técnicos que o Whisper escreveu pelo som. Só sugere: quem decide é a pessoa.
public enum Nomes {
    /// Siglas e nomes que aparecem escritos nos slides.
    public static func dosSlides(_ pptx: URL) async throws -> [String] {
        struct S: Decodable { var titulo: String, oculto: Bool, texto: String }
        let ss = try JSONDecoder().decode([S].self, from: try await Apresentacao.rodar(Apresentacao.python(), ["-I", try Apresentacao.script().path, pptx.path]))
        return siglas(ss.filter { !$0.oculto }.map { $0.titulo + " " + $0.texto }.joined(separator: " "))
    }
    static func siglas(_ s: String) -> [String] {
        let t = s.replacingOccurrences(of: #"(https?://|www\.)\S+"#, with: " ", options: .regularExpression)
        var n: [String: Int] = [:], ordem: [String] = []
        for w in t.split(whereSeparator: { !$0.isLetter && !$0.isNumber && $0 != "-" }).map({ $0.trimmingCharacters(in: CharacterSet(charactersIn: "-")) }) {
            let mai = w.filter(\.isUppercase).count, letras = w.filter(\.isLetter).count
            guard w.count >= 3, w.count <= 20, w.first!.isLetter, letras >= 2, mai >= 2, mai >= 2 || w.contains(where: \.isNumber) else { continue }
            if n[w] == nil { ordem.append(w) }; n[w, default: 0] += 1
        }
        return Array(ordem.enumerated().sorted { (n[$0.element]!, -$0.offset) > (n[$1.element]!, -$1.offset) }.map(\.element).prefix(40))
    }

    static func plano(_ s: String) -> String { s.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
    static func achar(_ w: String, em t: String, comecando: String.Index? = nil) -> Range<String.Index>? {
        guard !w.isEmpty else { return nil }
        var i = comecando ?? t.startIndex
        while let r = t.range(of: w, range: i..<t.endIndex) {
            func solto(_ c: Character?) -> Bool { c.map { !$0.isLetter && !$0.isNumber } ?? true }
            if solto(r.lowerBound > t.startIndex ? t[t.index(before: r.lowerBound)] : nil), solto(r.upperBound < t.endIndex ? t[r.upperBound] : nil) { return r }
            i = t.index(after: r.lowerBound)
        }
        return nil
    }
    /// Legendas que têm a palavra (ou palavras) inteira, com estas maiúsculas e minúsculas.
    public static func onde(_ w: String, _ itens: [Legenda]) -> [String] { itens.filter { achar(plano(w), em: plano($0.texto)) != nil }.map(\.id) }

    /// Quanto duas escritas se parecem, de 0 a 1.
    static func parecidas(_ a: String, _ b: String) -> Double {
        let x = Array(Traducao.chave(a)), y = Array(Traducao.chave(b)); guard !x.isEmpty, !y.isEmpty else { return 0 }
        var d = Array(0...y.count)
        for i in 1...x.count { var ant = d[0]; d[0] = i; for j in 1...y.count { let t = d[j]; d[j] = min(d[j] + 1, d[j - 1] + 1, ant + (x[i - 1] == y[j - 1] ? 0 : 1)); ant = t } }
        return 1 - Double(d[y.count]) / Double(max(x.count, y.count))
    }

    public static func sugerir(_ itens: [Legenda], lingua: String, nomes: String, com a: Assistente, progresso: (@Sendable (Double) -> Void)? = nil) async throws -> [TrocaNome] {
        let ts = itens.map { plano($0.texto) }
        let sis = """
        You correct names in automatic subtitles of a class or talk recorded in \(Traducao.lingua(lingua)). Speech recognition misspelled product names, technical terms, acronyms, and institutions because of how they sound.
        Names used in this recording: \(nomes.isEmpty ? "(not given)" : nomes).
        The user sends numbered subtitles. Find words that are clearly a wrong spelling of a name or technical term, given the sentence and the list. Reply only with a JSON list: {"n": subtitle number, "wrong": the exact words as written in that subtitle, "right": the correct spelling}. Reply [] if there is nothing to fix.
        "wrong" has only the misspelled words, not the words around them. Do not change grammar, ordinary words, style, punctuation, or names that are already right. Do not guess: if unsure, leave it out.
        """
        struct Par: Hashable { var e: String, c: String }
        var r: [Par: [Int]] = [:], ordem: [Par] = []
        let passo = 60
        for k in stride(from: 0, to: ts.count, by: passo) {
            try Task.checkCancellation()
            let f = min(k + passo, ts.count)
            let resp = try await a.perguntar(sis, (k..<f).map { "\($0 + 1)|\(ts[$0])" }.joined(separator: "\n"), temperatura: 0.1)
            for (n, e, c) in ler(resp) where (k + 1...f).contains(n) {
                let e = plano(e), c = plano(c)
                guard e != c, !e.isEmpty, !c.isEmpty, c.count <= 40, !c.contains(","), achar(e, em: ts[n - 1]) != nil else { continue }
                // "ESP32S3" e "ESP32 S3" para a mesma palavra: fica a primeira forma
                let p = ordem.first { $0.e == e && Traducao.chave($0.c) == Traducao.chave(c) } ?? Par(e: e, c: c); if r[p] == nil { ordem.append(p) }
                if r[p]?.contains(n - 1) != true { r[p, default: []].append(n - 1) }
            }
            progresso?(Double(f) / Double(ts.count))
        }
        let conhecidos = nomes.split(whereSeparator: { $0 == "," || $0 == "\n" }).map { Traducao.chave(String($0)) }
        return ordem.map { p in
            let c = Traducao.chave(p.c), naLista = conhecidos.contains { $0 == c || $0.contains(c) && c.count >= 3 || c.contains($0) && $0.count >= 4 }
            // já vem marcada só se é um nome da lista e soa parecido
            return TrocaNome(p.e, p.c, onde: r[p]!.map { itens[$0].id }, usar: naLista && parecidas(p.e, p.c) >= 0.45 || p.e.contains(" ") && Traducao.chave(p.e) == c)
        }.sorted { $0.usar != $1.usar ? $0.usar : false }
    }
    static func ler(_ s: String) -> [(Int, String, String)] {
        guard let re = try? NSRegularExpression(pattern: #"\{(?:[^{}"]|"(?:[^"\\]|\\.)*")*\}"#) else { return [] }
        return re.matches(in: s, range: NSRange(s.startIndex..., in: s)).compactMap { m in
            guard let f = Range(m.range, in: s), let o = try? JSONSerialization.jsonObject(with: Data(s[f].utf8)) as? [String: Any],
                  let n = (o["n"] as? Int) ?? (o["n"] as? String).flatMap(Int.init), let e = o["wrong"] as? String, let c = o["right"] as? String else { return nil }
            return (n, e, c)
        }
    }

    /// Faz as trocas marcadas. As mais compridas primeiro, para "Shaw ML Kit" não virar "XIAO ML Kit" pela metade. Devolve quantas legendas mudaram.
    @discardableResult public static func trocar(_ ts: [TrocaNome], em itens: inout [Legenda]) -> Int {
        var n = 0
        let ordem = ts.filter { $0.usar && !$0.certo.isEmpty }.sorted { $0.errado.count > $1.errado.count }, onde = ordem.map { Set($0.onde) }
        for i in itens.indices {
            // o que já foi trocado não é trocado de novo
            var partes: [(String, Bool)] = [(plano(itens[i].texto), false)], mudou = false
            for (k, t) in ordem.enumerated() where onde[k].contains(itens[i].id) {
                partes = partes.flatMap { s, pronto -> [(String, Bool)] in
                    if pronto { return [(s, true)] }
                    var r: [(String, Bool)] = [], resto = s
                    while let x = achar(plano(t.errado), em: resto) { r += [(String(resto[..<x.lowerBound]), false), (plano(t.certo), true)]; resto = String(resto[x.upperBound...]); mudou = true }
                    return r + [(resto, false)]
                }
            }
            if mudou { itens[i].texto = Transcricao.linhas(partes.map(\.0).joined().split(separator: " ").map(String.init)); n += 1 }
        }
        return n
    }
}
