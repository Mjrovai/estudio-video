import CoreGraphics
import Foundation

/// Cartão de abertura ou de fechamento: uma imagem de tela cheia, antes ou depois do vídeo.
public struct Cartao: Codable, Equatable, Sendable {
    public enum Tipo: String, Codable, Sendable { case abertura, fechamento }
    /// Como o cartão passa para o vídeo (ou o vídeo para ele).
    public enum Passagem: String, Codable, Sendable, CaseIterable { case zoom, fusao, seco }
    public var tipo: Tipo
    public var passagem: Passagem
    public init(_ tipo: Tipo, _ passagem: Passagem) { self.tipo = tipo; self.passagem = passagem }
    public static let sobreposicao = 0.5

    /// O movimento do cartão: o das aulas dele (medido nos vídeos editados), um suave que não corta nada, ou nenhum.
    public enum Gesto: String, Sendable, CaseIterable { case aulas, suave, parado }
    public static func movimento(_ g: Gesto, _ t: Tipo) -> Movimento? {
        switch g {
        case .aulas: return Movimento(.livre, de: Quadro(), ate: t == .abertura ? Quadro(x: 0.31, y: 0.67, zoom: 1.6) : Quadro(x: 0.73, y: 0.40, zoom: 2.2))
        case .suave: return Movimento(.aproximar, intensidade: 0.06)
        case .parado: return nil
        }
    }
}

extension Projeto {
    public func cartao(_ t: Cartao.Tipo) -> Clipe? { trilhas.lazy.flatMap(\.clipes).first { $0.cartao?.tipo == t } }

    /// Começo e fim do vídeo em si, sem os cartões.
    func miolo() -> (Double, Double)? {
        let cs = trilhas.flatMap(\.clipes).filter { $0.cartao == nil }, v = trilhas.filter { $0.tipo == .video }.flatMap(\.clipes).filter { $0.cartao == nil }
        guard let a = cs.map(\.inicio).min(), let b = (v.isEmpty ? cs : v).map(\.fim).max() else { return nil }
        return (a, b)
    }

    /// Quanto o cartão se sobrepõe ao vídeo (o tempo da passagem).
    func sobra(_ c: Clipe) -> Double {
        guard let t = c.cartao?.tipo, let (a, b) = miolo() else { return 0 }
        return max(0, min(c.duracao, t == .abertura ? c.fim - a : b - c.inicio))
    }

    /// Leva o vídeo inteiro (com títulos, legendas e marcadores dele) d segundos para a frente ou para trás.
    private mutating func levar(de a: Double, _ d: Double) {
        guard abs(d) > 1e-6 else { return }
        for i in trilhas.indices { for j in trilhas[i].clipes.indices where trilhas[i].clipes[j].cartao?.tipo != .abertura { trilhas[i].clipes[j].inicio = max(0, trilhas[i].clipes[j].inicio + d) } }
        mover(depoisDe: a, d)
    }

    public mutating func tirarCartao(_ t: Cartao.Tipo) {
        guard cartao(t) != nil else { return }
        let a = miolo()?.0
        for i in trilhas.indices { trilhas[i].clipes.removeAll { $0.cartao?.tipo == t } }
        if t == .abertura, let a { levar(de: a, -a) }
    }

    /// Põe (ou troca) o cartão. A abertura empurra o vídeo; o fechamento entra depois do último clipe.
    public mutating func porCartao(_ t: Cartao.Tipo, arquivo: String, duracao: Double, passagem: Cartao.Passagem, movimento: Movimento?, pasta: URL) {
        guard let (a, b) = miolo() else { return }
        let antigo = cartao(t)
        for i in trilhas.indices { trilhas[i].clipes.removeAll { $0.cartao?.tipo == t } }
        let vs = trilhas.indices.filter { trilhas[$0].tipo == .video && !trilhas[$0].muda }
        // a trilha do vídeo principal: onde está o primeiro (ou o último) clipe de tela cheia; empatou, a de baixo
        func melhor(_ antes: (Clipe, Clipe) -> Bool) -> (Int, Clipe)? {
            vs.reversed().flatMap { i in trilhas[i].clipes.filter { $0.pip == nil && $0.cartao == nil }.map { (i, $0) } }.reduce(nil as (Int, Clipe)?) { m, x in m == nil || antes(x.1, m!.1) ? x : m }
        }
        let vizinho = t == .abertura ? melhor { $0.inicio < $1.inicio - 0.001 } : melhor { $0.fim > $1.fim + 0.001 }
        var onde = vizinho?.0 ?? vs.last
        if onde == nil { trilhas.insert(Trilha(nome: "Vídeo", tipo: .video), at: 0); onde = 0 }
        let q = Double(formato.fps), d = max(1, (duracao * q).rounded() / q)
        let junto = vizinho.map { abs(t == .abertura ? $0.1.inicio - a : $0.1.fim - b) < 0.05 } ?? false
        let s = passagem == .seco || !junto ? 0 : (min(Cartao.sobreposicao, vizinho!.1.duracao) * q + 0.001).rounded(.down) / q
        var c = Clipe(id: antigo?.id ?? UUID().uuidString, arquivo: arquivo, inicio: 0, duracao: d, nome: t == .abertura ? "Abertura" : "Fechamento")
        c.cartao = Cartao(t, passagem)
        if let f = Imagens.tamanho(Projeto.url(arquivo, pasta: pasta)) { let p = f.width / f.height * Double(formato.altura) / Double(formato.largura); c.preencher = p > 0.96 && p < 1.04 }
        c.movimento = movimento
        if t == .abertura { levar(de: a, d - s - a) } else { c.inicio = b - s }
        trilhas[onde!].clipes.append(c); trilhas[onde!].clipes.sort { $0.inicio < $1.inicio }
        if !midias.contains(arquivo) { midias.append(arquivo) }
    }
}
