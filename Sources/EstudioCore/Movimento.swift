import CoreGraphics
import Foundation

/// O pedaço da foto que aparece na tela: centro (0 a 1 na foto, a partir do alto à esquerda) e aproximação.
/// Zoom 1 = a foto no tamanho normal (inteira, ou preenchendo a tela).
public struct Quadro: Codable, Equatable, Sendable {
    public var x: Double, y: Double, zoom: Double
    public init(x: Double = 0.5, y: Double = 0.5, zoom: Double = 1) { self.x = x; self.y = y; self.zoom = zoom }
}

/// Movimento lento de uma foto enquanto está na tela ("Ken Burns").
public struct Movimento: Codable, Equatable, Sendable {
    public enum Tipo: String, Codable, Sendable, CaseIterable { case aproximar, afastar, direita, esquerda, cima, baixo, livre }
    public static let zoomMaximo = 5.0
    public var tipo: Tipo
    /// Quanto se move: 0,05 (quase nada) a 0,6 (muito). Não vale para o tipo livre.
    public var intensidade: Double
    /// Começo e fim escolhidos à mão (tipo livre).
    public var de: Quadro, ate: Quadro
    public init(_ tipo: Tipo, intensidade: Double = 0.2, de: Quadro = Quadro(), ate: Quadro = Quadro(zoom: 1.2)) {
        self.tipo = tipo; self.intensidade = intensidade; self.de = de; self.ate = ate
    }
}

/// As contas de uma foto numa tela: usadas pelo preview, pela exportação e pelo painel.
public struct FotoNaTela: Sendable {
    public let foto: CGSize, tela: CGSize
    public let base: Double                 // escala com zoom 1
    public init(foto: CGSize, tela: CGSize, preencher: Bool) {
        self.foto = foto; self.tela = tela
        let a = tela.width / max(1, foto.width), b = tela.height / max(1, foto.height)
        base = preencher ? max(a, b) : min(a, b)
    }

    /// Segura o quadro dentro da foto: nada de borda preta no lado em que a foto é maior que a tela; centrada no outro.
    public func preso(_ q: Quadro) -> Quadro {
        let z = min(Movimento.zoomMaximo, max(1, q.zoom))
        func um(_ v: Double, _ f: Double, _ t: Double) -> Double {
            let meia = t / (2 * f * base * z)
            return meia >= 0.5 ? 0.5 : min(1 - meia, max(meia, v))
        }
        return Quadro(x: um(q.x, foto.width, tela.width), y: um(q.y, foto.height, tela.height), zoom: z)
    }

    /// Quadro inicial e final de um movimento.
    public func pontas(_ m: Movimento?) -> (Quadro, Quadro) {
        guard let m else { let q = preso(Quadro()); return (q, q) }
        let i = min(1, max(0.02, m.intensidade))
        func desliza(_ f: Double, _ t: Double) -> (Double, Double) {     // zoom que dá folga para andar i da tela, e meio caminho em 0…1
            let z = max(1, (1 + i) * t / (f * base)); return (z, i * t / (2 * f * base * z))
        }
        switch m.tipo {
        case .aproximar: return (preso(Quadro()), preso(Quadro(zoom: 1 + i)))
        case .afastar: return (preso(Quadro(zoom: 1 + i)), preso(Quadro()))
        case .direita: let (z, d) = desliza(foto.width, tela.width); return (preso(Quadro(x: 0.5 - d, zoom: z)), preso(Quadro(x: 0.5 + d, zoom: z)))
        case .esquerda: let (z, d) = desliza(foto.width, tela.width); return (preso(Quadro(x: 0.5 + d, zoom: z)), preso(Quadro(x: 0.5 - d, zoom: z)))
        case .baixo: let (z, d) = desliza(foto.height, tela.height); return (preso(Quadro(y: 0.5 - d, zoom: z)), preso(Quadro(y: 0.5 + d, zoom: z)))
        case .cima: let (z, d) = desliza(foto.height, tela.height); return (preso(Quadro(y: 0.5 + d, zoom: z)), preso(Quadro(y: 0.5 - d, zoom: z)))
        case .livre: return (preso(m.de), preso(m.ate))
        }
    }

    /// O quadro a k (0 a 1) do caminho, igual à rampa do AVFoundation (que interpola a posição na tela em linha reta).
    public func entre(_ a: Quadro, _ b: Quadro, _ k: Double) -> Quadro {
        let z = a.zoom + (b.zoom - a.zoom) * k
        func um(_ p: Double, _ q: Double) -> Double { ((1 - k) * p * a.zoom + k * q * b.zoom) / z }
        return Quadro(x: um(a.x, b.x), y: um(a.y, b.y), zoom: z)
    }

    /// Retângulo da foto que aparece (0 a 1; passa de 0…1 onde há barra preta).
    public func janela(_ q: Quadro) -> CGRect {
        let w = tela.width / (foto.width * base * q.zoom), h = tela.height / (foto.height * base * q.zoom)
        return CGRect(x: q.x - w / 2, y: q.y - h / 2, width: w, height: h)
    }

    /// Leva a foto (numa imagem de tamanho `fonte`) para a tela.
    func transformacao(_ q: Quadro, fonte: CGSize) -> CGAffineTransform {
        let w = foto.width * base * q.zoom, h = foto.height * base * q.zoom
        return CGAffineTransform(a: w / fonte.width, b: 0, c: 0, d: h / fonte.height, tx: tela.width / 2 - q.x * w, ty: tela.height / 2 - q.y * h)
    }
}

extension Clipe {
    /// Foto que se move ou preenche a tela: usa a foto inteira, sem barras pretas prontas.
    public var fotoSolta: Bool { tipoMidia(arquivo) == .imagem && pip == nil && (preencher || movimento != nil) }

    /// Divide o clipe a `corte` segundos do seu começo. O movimento continua de um pedaço para o outro.
    public func dividido(em corte: Double, foto: CGSize?, tela: CGSize) -> (Clipe, Clipe) {
        var a = self, b = self
        a.duracao = corte; a.fadeSaida = 0
        b.id = UUID().uuidString; b.inicio += corte; b.de += corte; b.duracao -= corte; b.fadeEntrada = 0
        if let m = movimento, let foto {
            let f = FotoNaTela(foto: foto, tela: tela, preencher: preencher), (q0, q1) = f.pontas(m), meio = f.entre(q0, q1, corte / duracao)
            a.movimento = Movimento(.livre, intensidade: m.intensidade, de: q0, ate: meio)
            b.movimento = Movimento(.livre, intensidade: m.intensidade, de: meio, ate: q1)
        }
        return (a, b)
    }
}
