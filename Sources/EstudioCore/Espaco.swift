import Foundation

extension Projeto {
    /// Empurra tudo o que vem depois de t (clipes de todas as trilhas, títulos, legendas e marcadores) d segundos para a frente.
    /// Um clipe que atravessa t é dividido em dois.
    public mutating func abrirEspaco(em t: Double, de d: Double, pasta: URL) {
        guard d > 0 else { return }
        let sobras = Dictionary(trilhas.flatMap(\.clipes).filter { $0.cartao != nil }.map { ($0.id, sobra($0)) }, uniquingKeysWith: { a, _ in a })
        for i in trilhas.indices {
            var novos: [Clipe] = []
            for c in trilhas[i].clipes {
                // mexer na ponta do vídeo não divide o cartão que passa por cima dela
                if c.cartao?.tipo == .abertura, t >= c.fim - sobras[c.id, default: 0] - 0.02 { novos.append(c); continue }
                if c.cartao?.tipo == .fechamento, t <= c.inicio + sobras[c.id, default: 0] + 0.02 { var m = c; m.inicio += d; novos.append(m); continue }
                if c.inicio >= t - 0.02 { var m = c; m.inicio += d; novos.append(m) }
                else if c.fim <= t + 0.02 { novos.append(c) }
                else {
                    let (a, b0) = dividir(c, em: t, pasta: pasta)
                    var b = b0; b.inicio += d
                    novos += [a, b]
                }
            }
            trilhas[i].clipes = novos
        }
        mover(depoisDe: t, d)
    }

    /// Os dois pedaços de um clipe cortado no instante t.
    public func dividir(_ c: Clipe, em t: Double, pasta: URL) -> (Clipe, Clipe) {
        c.dividido(em: t - c.inicio, foto: c.movimento == nil ? nil : Imagens.tamanho(url(de: c, pasta: pasta)),
                   tela: CGSize(width: formato.largura, height: formato.altura))
    }

    /// O trecho vazio (sem clipe, título nem legenda em nenhuma trilha) em volta de t, com algo depois dele.
    public func vazio(em t: Double) -> ClosedRange<Double>? {
        let ocupados = trilhas.flatMap(\.clipes).map { ($0.inicio, $0.fim) } + titulos.map { ($0.inicio, $0.fim) } + legendas.flatMap(\.itens).map { ($0.inicio, $0.fim) }
        if ocupados.contains(where: { $0.0 < t - 0.001 && $0.1 > t + 0.001 }) { return nil }
        let a = ocupados.map(\.1).filter { $0 <= t + 0.001 }.max() ?? 0
        guard let b = ocupados.map(\.0).filter({ $0 >= t - 0.001 && $0 > a + 0.02 }).min(),
              !ocupados.contains(where: { $0.0 < b - 0.001 && $0.1 > a + 0.001 }) else { return nil }
        return a...b
    }

    /// Fecha o trecho vazio em volta de t, puxando tudo para trás. Devolve quantos segundos fechou.
    @discardableResult public mutating func fecharEspaco(em t: Double) -> Double {
        guard let v = vazio(em: t) else { return 0 }
        let d = v.upperBound - v.lowerBound
        for i in trilhas.indices { for j in trilhas[i].clipes.indices where trilhas[i].clipes[j].inicio >= v.upperBound - 0.001 {
            trilhas[i].clipes[j].inicio = max(0, trilhas[i].clipes[j].inicio - d)
        } }
        mover(depoisDe: v.upperBound, -d)
        return d
    }

    mutating func mover(depoisDe t: Double, _ d: Double) {
        for i in titulos.indices where titulos[i].inicio >= t - 0.02 { titulos[i].inicio = max(0, titulos[i].inicio + d); titulos[i].fim += d }
        for l in legendas.indices { for i in legendas[l].itens.indices where legendas[l].itens[i].inicio >= t - 0.02 {
            legendas[l].itens[i].inicio = max(0, legendas[l].itens[i].inicio + d); legendas[l].itens[i].fim += d
        } }
        marcadores = marcadores.map { $0 >= t - 0.02 && $0 > 0.001 ? max(0, $0 + d) : $0 }
    }
}
