import Foundation

/// O projeto inteiro, gravado como `projeto.json` legível (dá para editar à mão ou por script).
/// Tempos em segundos. Caminhos de mídia relativos à pasta do projeto (ou absolutos).
public struct Projeto: Codable, Equatable, Sendable {
    public var versao: Int = 1
    public var nome: String
    public var formato: Formato = Formato()
    public var trilhas: [Trilha] = []
    /// A biblioteca: mídias importadas, ainda fora ou já dentro da linha do tempo.
    public var midias: [String] = []
    /// Marcadores na linha do tempo (segundos): só referência para a edição, não aparecem no vídeo.
    public var marcadores: [Double] = []
    /// Legendas, uma lista por língua.
    public var legendas: [Legendas] = []
    /// Língua das legendas desenhadas no vídeo exportado (nil: nenhuma; os arquivos SRT/VTT saem sempre).
    public var legendaQueimada: String?
    /// Instante do vídeo que vira a miniatura (nil: o app escolhe).
    public var miniatura: Double?

    /// Textos na tela, desenhados por cima da imagem.
    public var titulos: [Titulo] = []
    public var narracoes: [Narracao] = []
    /// Gravações brutas em limpeza: a transcrição e os cortes de cada uma.
    public var gravacoes: [Gravacao] = []
    /// Língua em que se narra, quando ainda não há narração que a diga (vem dos slides importados).
    public var lingua: String?
    /// O .pptx de onde vieram os slides.
    public var apresentacao: String?
    /// O .pptx de uma aula gravada: de onde vieram a abertura e o fechamento, e os nomes para as legendas.
    public var slidesDaAula: String?

    public init(nome: String, formato: Formato = Formato(), trilhas: [Trilha] = [], midias: [String] = []) {
        self.nome = nome; self.formato = formato; self.trilhas = trilhas; self.midias = midias
    }

    enum CodingKeys: String, CodingKey { case versao, nome, formato, trilhas, midias, marcadores, legendas, titulos, narracoes, gravacoes, lingua, apresentacao, slidesDaAula = "slides_da_aula", legendaQueimada = "legenda_queimada", miniatura }
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        apresentacao = try c.decodeIfPresent(String.self, forKey: .apresentacao)
        slidesDaAula = try c.decodeIfPresent(String.self, forKey: .slidesDaAula)
        versao = try c.decodeIfPresent(Int.self, forKey: .versao) ?? 1
        nome = try c.decode(String.self, forKey: .nome)
        formato = try c.decodeIfPresent(Formato.self, forKey: .formato) ?? Formato()
        trilhas = try c.decodeIfPresent([Trilha].self, forKey: .trilhas) ?? []
        midias = try c.decodeIfPresent([String].self, forKey: .midias) ?? []
        marcadores = try c.decodeIfPresent([Double].self, forKey: .marcadores) ?? []
        legendas = try c.decodeIfPresent([Legendas].self, forKey: .legendas) ?? []
        titulos = try c.decodeIfPresent([Titulo].self, forKey: .titulos) ?? []
        narracoes = try c.decodeIfPresent([Narracao].self, forKey: .narracoes) ?? []
        gravacoes = try c.decodeIfPresent([Gravacao].self, forKey: .gravacoes) ?? []
        lingua = try c.decodeIfPresent(String.self, forKey: .lingua)
        legendaQueimada = try c.decodeIfPresent(String.self, forKey: .legendaQueimada)
        miniatura = try c.decodeIfPresent(Double.self, forKey: .miniatura)
    }

    /// Todas as mídias do projeto: as da biblioteca e as usadas nos clipes, sem repetir.
    public var todasAsMidias: [String] {
        var vistos = Set<String>(), r: [String] = []
        for a in midias + trilhas.flatMap({ $0.clipes.map(\.arquivo) }) where vistos.insert(a).inserted { r.append(a) }
        return r
    }

    /// Registra na biblioteca tudo o que está em uso, na ordem em que aparece: apagar um clipe não tira a mídia de lá.
    public mutating func guardarMidias() { midias = todasAsMidias }

    /// Fim do último clipe ou título (duração do vídeo exportado).
    public var duracao: Double { max(trilhas.flatMap(\.clipes).map(\.fim).max() ?? 0, titulos.map(\.fim).max() ?? 0) }

    public func trilha(com id: String) -> Trilha? { trilhas.first { $0.id == id } }

    public static func abrir(_ url: URL) throws -> Projeto {
        let dados = try Data(contentsOf: url)
        return try JSONDecoder().decode(Projeto.self, from: dados)
    }

    public func gravar(_ url: URL) throws {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try enc.encode(self).write(to: url, options: .atomic)
    }
}

public struct Formato: Codable, Equatable, Sendable {
    public var largura: Int = 1920
    public var altura: Int = 1080
    public var fps: Int = 30
    public init(largura: Int = 1920, altura: Int = 1080, fps: Int = 30) {
        self.largura = largura; self.altura = altura; self.fps = fps
    }
}

public enum TipoTrilha: String, Codable, Sendable { case video, audio }

/// Uma trilha. Trilhas de vídeo mais acima na lista ficam por cima na imagem.
/// Numa trilha de vídeo, dois clipes que se sobrepõem fazem uma fusão nesse trecho.
public struct Trilha: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var nome: String
    public var tipo: TipoTrilha
    public var volumeDB: Double = 0
    public var muda: Bool = false
    public var clipes: [Clipe] = []

    public init(id: String = UUID().uuidString, nome: String, tipo: TipoTrilha, volumeDB: Double = 0, muda: Bool = false, clipes: [Clipe] = []) {
        self.id = id; self.nome = nome; self.tipo = tipo; self.volumeDB = volumeDB; self.muda = muda; self.clipes = clipes
    }

    enum CodingKeys: String, CodingKey { case id, nome, tipo, volumeDB = "volume_db", muda, clipes }
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        nome = try c.decode(String.self, forKey: .nome)
        tipo = try c.decode(TipoTrilha.self, forKey: .tipo)
        volumeDB = try c.decodeIfPresent(Double.self, forKey: .volumeDB) ?? 0
        muda = try c.decodeIfPresent(Bool.self, forKey: .muda) ?? false
        clipes = try c.decodeIfPresent([Clipe].self, forKey: .clipes) ?? []
    }
}

/// Um pedaço de mídia posto na linha do tempo.
public struct Clipe: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var arquivo: String
    /// Onde o clipe começa na linha do tempo.
    public var inicio: Double
    /// De que ponto do arquivo ele começa.
    public var de: Double = 0
    public var duracao: Double
    public var volumeDB: Double = 0
    /// Vídeo: entra e sai pelo preto. Áudio: sobe e desce o volume.
    public var fadeEntrada: Double = 0
    public var fadeSaida: Double = 0
    public var nome: String?
    /// Fotos: preencher a tela (cortando o que sobra) em vez de mostrar a foto inteira, e o movimento lento.
    public var preencher = false
    public var movimento: Movimento?
    /// Pequeno, por cima do resto; nil = tela cheia.
    public var pip: Pip?
    /// De que slide da apresentação veio (número interno do PowerPoint, que não muda com a ordem).
    public var slide: Int?
    /// Partes que aparecem, ganham destaque ou recebem a bolinha com a fala.
    public var animacao: Animacao?
    /// É o cartão de abertura ou de fechamento.
    public var cartao: Cartao?

    public var fim: Double { inicio + duracao }

    public init(id: String = UUID().uuidString, arquivo: String, inicio: Double, de: Double = 0, duracao: Double,
                volumeDB: Double = 0, fadeEntrada: Double = 0, fadeSaida: Double = 0, nome: String? = nil) {
        self.id = id; self.arquivo = arquivo; self.inicio = inicio; self.de = de; self.duracao = duracao
        self.volumeDB = volumeDB; self.fadeEntrada = fadeEntrada; self.fadeSaida = fadeSaida; self.nome = nome
    }

    enum CodingKeys: String, CodingKey { case id, arquivo, inicio, de, duracao, volumeDB = "volume_db", fadeEntrada = "fade_entrada", fadeSaida = "fade_saida", nome, preencher, movimento, pip, slide, animacao, cartao }
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        arquivo = try c.decode(String.self, forKey: .arquivo)
        inicio = try c.decode(Double.self, forKey: .inicio)
        de = try c.decodeIfPresent(Double.self, forKey: .de) ?? 0
        duracao = try c.decode(Double.self, forKey: .duracao)
        slide = try c.decodeIfPresent(Int.self, forKey: .slide)
        volumeDB = try c.decodeIfPresent(Double.self, forKey: .volumeDB) ?? 0
        fadeEntrada = try c.decodeIfPresent(Double.self, forKey: .fadeEntrada) ?? 0
        fadeSaida = try c.decodeIfPresent(Double.self, forKey: .fadeSaida) ?? 0
        nome = try c.decodeIfPresent(String.self, forKey: .nome)
        preencher = try c.decodeIfPresent(Bool.self, forKey: .preencher) ?? false
        movimento = try c.decodeIfPresent(Movimento.self, forKey: .movimento)
        pip = try c.decodeIfPresent(Pip.self, forKey: .pip)
        animacao = try c.decodeIfPresent(Animacao.self, forKey: .animacao)
        cartao = try c.decodeIfPresent(Cartao.self, forKey: .cartao)
    }

    /// Nome curto para mostrar no clipe.
    public var rotulo: String { nome ?? URL(fileURLWithPath: arquivo).deletingPathExtension().lastPathComponent }
}

/// Decibéis para ganho linear. O AVFoundation não amplifica: o ganho fica entre 0 e 1 (até 0 dB).
public func ganho(_ db: Double) -> Float { db <= -80 ? 0 : Float(min(1, pow(10, db / 20))) }

public extension Projeto {
    /// Resolve o caminho de um clipe em relação à pasta do projeto.
    func url(de clipe: Clipe, pasta: URL) -> URL { Projeto.url(clipe.arquivo, pasta: pasta) }
    public static func url(_ arquivo: String, pasta: URL) -> URL {
        arquivo.hasPrefix("/") ? URL(fileURLWithPath: arquivo) : pasta.appendingPathComponent(arquivo)
    }
}

/// Que tipo de mídia é um arquivo, pela extensão.
public enum TipoMidia: Sendable { case video, imagem, som }
public func tipoMidia(_ arquivo: String) -> TipoMidia {
    switch (arquivo as NSString).pathExtension.lowercased() {
    case "png", "jpg", "jpeg", "heic", "heif", "tif", "tiff", "gif", "bmp", "webp": return .imagem
    case "wav", "mp3", "m4a", "aac", "aif", "aiff", "caf", "flac": return .som
    default: return .video
    }
}

extension Projeto {
    /// Muda um clipe pelo id. Se ele já não existe, não faz nada (posições mudam ao cortar e desfazer).
    public mutating func noClipe(_ id: String, _ f: (inout Clipe) -> Void) {
        for i in trilhas.indices { if let j = trilhas[i].clipes.firstIndex(where: { $0.id == id }) { f(&trilhas[i].clipes[j]); return } }
    }
    public mutating func naTrilha(_ id: String, _ f: (inout Trilha) -> Void) { if let i = trilhas.firstIndex(where: { $0.id == id }) { f(&trilhas[i]) } }
}
