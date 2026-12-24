import Foundation

extension Projeto {
    /// Empurra tudo o que vem depois de t (clipes de todas as trilhas, títulos, legendas e marcadores) d segundos para a frente.
    /// Um clipe que atravessa t é dividido em dois, menos os `inteiros`, que ficam onde estão.
    public mutating func abrirEspaco(em t: Double, de d: Double, pasta: URL, inteiros: Set<String> = []) {
        guard d > 0 else { return }
        let sobras = Dictionary(trilhas.flatMap(\.clipes).filter { $0.cartao != nil }.map { ($0.id, sobra($0)) }, uniquingKeysWith: { a, _ in a })
        for i in trilhas.indices {
            var novos: [Clipe] = []
            for c in trilhas[i].clipes {
                // mexer na ponta do vídeo não divide o cartão que passa por cima dela
                if c.cartao?.tipo == .abertura, t >= c.fim - sobras[c.id, default: 0] - 0.02 { novos.append(c); continue }
                if c.cartao?.tipo == .fechamento, t <= c.inicio + sobras[c.id, default: 0] + 0.02 { var m = c; m.inicio += d; novos.append(m); continue }
                if c.inicio >= t - 0.02 { var m = c; m.inicio += d; novos.append(m) }
                else if c.fim <= t + 0.02 || inteiros.contains(c.id) { novos.append(c) }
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

    /// Onde a mídia entra se for solta em t: na emenda de cenas (ou ponta) mais perto, até `tolerancia` segundos; senão, em t mesmo.
    public func emenda(perto t: Double, trilha i: Int, tolerancia: Double) -> Double {
        let cs = trilhas[i].clipes
        // o fim de uma cena que se funde com a seguinte não é emenda: ela é o começo da seguinte
        let fins = cs.filter { c in !cs.contains { $0.id != c.id && $0.inicio > c.inicio && $0.inicio < c.fim - 0.001 && $0.fim > c.fim } }.map(\.fim)
        let fusoes = cs.compactMap { c in cs.first { $0.id != c.id && $0.inicio > c.inicio && $0.inicio < c.fim - 0.001 && $0.fim > c.fim }.map { ($0.inicio, c.fim) } }
        if let f = fusoes.first(where: { $0.0 <= t && t <= $0.1 }) { return f.0 }
        let m = ([0] + cs.map(\.inicio) + fins).min { abs($0 - t) < abs($1 - t) } ?? t
        return abs(m - t) <= tolerancia ? m : max(0, t)
    }

    /// Insere clipes, um depois do outro, no instante t da trilha i, empurrando todas as trilhas.
    /// Entre duas cenas com fusão, a fusão continua: a cena anterior funde com o primeiro, e o último com a seguinte.
    /// Devolve os nomes dos clipes que ficaram divididos.
    @discardableResult public mutating func inserir(_ novos: [Clipe], trilha i: Int, em t: Double, pasta: URL) -> [Clipe] {
        guard let a = novos.first, let z = novos.last else { return [] }
        var f = 0.0, inteiros: Set<String> = []
        if trilhas[i].tipo == .video, let seg = trilhas[i].clipes.first(where: { abs($0.inicio - t) < 0.001 }),
           let k = trilhas[i].clipes.firstIndex(where: { $0.inicio < t - 0.02 && $0.fim > t + 0.02 && $0.fim < seg.fim }) {
            let ant = trilhas[i].clipes[k]
            if min(a.duracao, z.duracao) > 2 * (ant.fim - t) { f = ant.fim - t; inteiros = [ant.id] }
            else { trilhas[i].clipes[k] = dividir(ant, em: t, pasta: pasta).0 }      // curto demais para fundir: corte seco
        }
        let cortados = trilhas.flatMap(\.clipes).filter { $0.inicio < t - 0.02 && $0.fim > t + 0.02 && !inteiros.contains($0.id) && $0.cartao == nil }
        abrirEspaco(em: t, de: novos.reduce(0) { $0 + $1.duracao } - f, pasta: pasta, inteiros: inteiros)
        var x = t
        for var c in novos { c.inicio = x; x = c.fim; trilhas[i].clipes.append(c) }
        trilhas[i].clipes.sort { $0.inicio < $1.inicio }
        return cortados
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
        if let m = miniatura, m >= t - 0.02 { miniatura = max(0, m + d) }
    }
}
