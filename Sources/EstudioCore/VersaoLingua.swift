import Foundation

/// O mesmo vídeo noutra língua: textos e títulos traduzidos, sem as vozes antigas. Não grava nada.
public enum VersaoLingua {
    public struct Resultado: Sendable { public var projeto: Projeto; public var textos = 0, titulos = 0, legendas = 0, falhas = 0 }

    public static func criar(_ original: Projeto, para: String, titulos: Bool, com a: Assistente, progresso: @escaping @Sendable (Double, String) -> Void) async throws -> Resultado {
        var r = Resultado(projeto: original)
        var p = original
        // 1. as falas geradas saem, com as legendas delas em qualquer língua: os tempos vão mudar
        var vozes = Set<String>()
        for k in p.narracoes.indices {
            var n = p.narracoes[k]
            if let s = p.trilhas.flatMap(\.clipes).first(where: { $0.id == n.som }) {
                vozes.insert(s.arquivo)
                for l in p.legendas.indices { p.legendas[l].itens.removeAll { min($0.fim, s.fim) - max($0.inicio, s.inicio) > 0.05 } }
            }
            p.tirarVoz(&n); p.narracoes[k] = n
        }
        let usados = Set(p.trilhas.flatMap { $0.clipes.map(\.arquivo) })
        p.midias.removeAll { vozes.contains($0) && !usados.contains($0) }
        p.legendas.removeAll { $0.itens.isEmpty }

        let ts: [(Int, WritableKeyPath<Titulo, String>)] = titulos ? p.titulos.indices.flatMap { i in [(i, \Titulo.texto), (i, \Titulo.apoio)].filter { p.titulos[i][keyPath: $0.1].contains(where: \.isLetter) } } : []
        let ns = p.narracoes.indices.filter { !p.narracoes[$0].vazia }
        let total = Double(ns.count + ts.count + 1); var feito = 0.0

        // 2. narração
        for (j, k) in ns.enumerated() {
            try Task.checkCancellation()
            progresso(feito / total, "traduzindo a narração \(j + 1) de \(ns.count)")
            if Rascunho.lingua(de: p.narracoes[k].texto) != para {
                do { p.narracoes[k].texto = try await Rascunho.traduzir(p.narracoes[k].texto, para: para, com: a); p.narracoes[k].rascunho = true; p.narracoes[k].traduzido = true; r.textos += 1 }
                catch ErroTraducao.resposta { r.falhas += 1 }
            }
            feito += 1
        }
        for k in p.narracoes.indices {
            p.narracoes[k].lingua = para
            if !(Voz.com(p.narracoes[k].voz)?.idiomas.contains(para) ?? false), let v = Voz.todas.first(where: { $0.idiomas.contains(para) }) { p.narracoes[k].voz = v.id }
        }
        p.lingua = para

        // 3. títulos na tela
        for (j, (i, c)) in ts.enumerated() {
            try Task.checkCancellation()
            progresso(feito / total, "traduzindo os títulos \(j + 1) de \(ts.count)")
            do { p.titulos[i][keyPath: c] = try await titulo(p.titulos[i][keyPath: c], para: para, com: a); r.titulos += 1 }
            catch ErroTraducao.resposta { r.falhas += 1 }
            feito += 1
        }
        // 4. legendas que não são da narração (fala gravada): os tempos valem, falta só a língua
        if !p.legendas.contains(where: { $0.lingua.hasPrefix(para) }), let o = p.legendas.first {
            progresso(feito / total, "traduzindo as legendas")
            let itens = try await Traducao.traduzir(o.itens, de: o.lingua, para: para, com: a)
            p.legendas.append(Legendas(lingua: para, itens: itens)); r.legendas = itens.count
        }
        if p.legendaQueimada != nil { p.legendaQueimada = para }
        try Task.checkCancellation()
        progresso(1, "criando a pasta")
        r.projeto = p
        return r
    }

    static func titulo(_ s: String, para: String, com a: Assistente) async throws -> String {
        let sis = """
        You translate text shown on screen in a video (titles, name cards, credits) into \(Traducao.lingua(para)). Keep the same number of lines and the same capitalization style, and stay about as short.
        Keep names of people, institutions, places without a common translation, and products exactly as they are. If the text is only names, return it unchanged. Reply only with the translation.
        """
        let t = try await a.perguntar(sis, s).trimmingCharacters(in: .whitespacesAndNewlines)
        let linhas = { (x: String) in x.split(whereSeparator: \.isNewline).count }
        guard t.contains(where: \.isLetter), linhas(t) == linhas(s), t.count <= s.count * 2 + 20 else { throw ErroTraducao.resposta("título") }
        return t
    }
}
