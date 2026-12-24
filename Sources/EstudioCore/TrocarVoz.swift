import Foundation

/// Trocar a voz de um vídeo pronto: a fala gravada vira trechos de texto, cada um no seu lugar, para outra voz dizer.
public enum TrocarVoz {
    /// Junta as palavras em trechos de umas poucas frases. Trecho curto mantém a fala junto da imagem; frase inteira soa natural.
    public static func trechos(_ ps: [Palavra]) -> [[Palavra]] {
        var r: [[Palavra]] = [], atual: [Palavra] = []
        for (i, w) in ps.enumerated() {
            atual.append(w)
            guard i + 1 < ps.count else { break }
            let pausa = ps[i + 1].inicio - w.fim, dura = w.fim - atual[0].inicio, frase = Transcricao.fimDeFrase(w.texto)
            let virgula = w.texto.last.map { ",;:".contains($0) } ?? false
            if pausa > 1.5 || (frase && (dura >= 8 || (pausa > 0.45 && dura >= 1.5))) || (dura >= 18 && (virgula || pausa > 0.35)) || dura >= 28 { r.append(atual); atual = [] }
        }
        if !atual.isEmpty { r.append(atual) }
        return r
    }
}

extension Projeto {
    /// Volume de um clipe calado pelo app.
    static let calado = -100.0

    /// Trilhas só com vozes criadas pelo app: ali a voz se troca no Roteiro.
    public func soNarracao(_ t: Trilha) -> Bool {
        let vozes = Set(narracoes.compactMap(\.som)); return !t.clipes.isEmpty && t.clipes.allSatisfy { vozes.contains($0.id) }
    }

    /// As mesmas trilhas com o som de volta, para ouvir de novo uma fala que já foi calada.
    public func comSom(_ ids: Set<String>) -> Projeto {
        var p = self
        for i in p.trilhas.indices where ids.contains(p.trilhas[i].id) { for j in p.trilhas[i].clipes.indices where p.trilhas[i].clipes[j].volumeDB <= -90 { p.trilhas[i].clipes[j].volumeDB = 0 } }
        return p
    }

    /// Escreve os trechos no lugar dos que havia. As legendas da fala antiga saem; o som antigo só se cala quando a voz nova entra.
    public mutating func porTrechos(_ ts: [[Palavra]], trilhas ids: Set<String>, voz: String, lingua: String) {
        for k in narracoes.indices where narracoes[k].trecho == true { var n = narracoes[k]; tirarVoz(&n); narracoes[k] = n }
        narracoes.removeAll { $0.trecho == true }
        let presas = Set(narracoes.flatMap(\.legendas))
        for l in legendas.indices where legendas[l].lingua.hasPrefix(lingua) {
            legendas[l].itens.removeAll { g in !presas.contains(g.id) && ts.contains { $0[0].inicio < g.fim && g.inicio < $0.last!.fim } }
        }
        legendas.removeAll { $0.itens.isEmpty }
        for t in ts {
            var n = Narracao(inicio: t[0].inicio)
            n.texto = t.map(\.texto).joined(separator: " "); n.voz = voz; n.lingua = lingua
            n.trecho = true; n.calar = ids.sorted()
            narracoes.append(n)
        }
    }

    /// Cala a fala gravada nos clipes que tocam durante o trecho.
    mutating func calarOriginal(_ n: Narracao, ate fim: Double) {
        for i in trilhas.indices where n.calar?.contains(trilhas[i].id) ?? false {
            for j in trilhas[i].clipes.indices where trilhas[i].clipes[j].inicio < fim && trilhas[i].clipes[j].fim > n.inicio { trilhas[i].clipes[j].volumeDB = Projeto.calado }
        }
    }
    /// A fala gravada ainda se ouve neste trecho.
    public func ouveOriginal(_ n: Narracao) -> Bool {
        trilhas.contains { t in (n.calar?.contains(t.id) ?? false) && t.clipes.contains { $0.inicio <= n.inicio && $0.fim > n.inicio && $0.volumeDB > -90 } }
    }
}
