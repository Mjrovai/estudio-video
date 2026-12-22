import CoreGraphics
import Foundation
import ImageIO

/// Primeiro rascunho da narração, escrito por um modelo deste Mac que olha a imagem do slide.
public enum Rascunho {
    public enum Tamanho: String, CaseIterable, Sendable {
        case curta, media, longa
        public var nome: String { ["curta": "Curta (uns 15 s)", "media": "Média (uns 30 s)", "longa": "Longa (uns 60 s)"][rawValue]! }
        var maximo: Int { switch self { case .curta: return 40; case .media: return 75; case .longa: return 150 } }
        var pedido: String {
            switch self {
            case .curta: return "1 to 3 short sentences, about 30 words and never more than 40"
            case .media: return "3 to 4 short sentences, about 60 words and never more than 75"
            case .longa: return "6 to 9 short sentences, about 120 words and never more than 150"
            }
        }
    }

    static func sistema(_ lingua: String, _ t: Tamanho, _ orientacao: String) -> String {
        var s = """
        You write the spoken narration for a video made of slides or pictures, in \(Traducao.lingua(lingua)), in the first person, as the presenter talking to an audience. The user sends one image at a time, with the titles of all slides and what was just said.
        Write only the words to be spoken for the CURRENT slide: \(t.pedido). A title or divider slide gets 1 or 2 sentences.
        Explain the point of the slide the way a good teacher would, and connect it to what was just said when that is natural. Do not read it item by item, do not start with "In this slide", and do not begin the way the previous text began.
        Use only facts, names, and numbers that are visible in the image, in the notes from the presenter, or in what was just said. Never invent data, examples, anecdotes, opinions, or biographical details, and do not state a link between two facts unless the slide shows it. If something is unreadable, leave it out.
        The slide may be in another language: the narration is always entirely in \(Traducao.lingua(lingua)), with correct accents, and only proper names stay as they are.
        Greet the audience only on slide 1. No headings, lists, markdown, quotation marks, brackets, or stage directions. Say symbols and units as words. Ignore URLs, page numbers, logos, and QR codes.
        """
        if !orientacao.isEmpty { s += "\nNotes from the presenter about audience, tone, or content: \(orientacao)" }
        return s
    }

    /// `titulos`: todos os slides, em ordem. `antes`: o que se diz nos dois anteriores.
    public static func escrever(imagem: URL, numero: Int, titulos: [String], antes: [String], lingua: String, tamanho: Tamanho, orientacao: String,
                                evitar: String? = nil, com a: Assistente) async throws -> String {
        guard let jpg = jpeg(imagem) else { throw ErroTraducao.resposta("não consegui abrir a imagem \(imagem.lastPathComponent).") }
        var t = "All slides:\n" + titulos.joined(separator: "\n")
        if !antes.isEmpty { t += "\n\nWhat was just said:\n" + antes.joined(separator: "\n") }
        if let e = evitar, !e.isEmpty { t += "\n\nThe presenter did not like this version; write a clearly different one:\n" + e }
        t += "\n\nCURRENT slide: \(numero) of \(titulos.count). Write in \(Traducao.lingua(lingua))."
        var r = limpar(try await a.perguntar(sistema(lingua, tamanho, orientacao), t, imagem: jpg, temperatura: evitar == nil ? 0.4 : 0.8))
        // saiu na língua do slide, ou metade em cada uma: pede de novo, uma vez
        if !so(r, lingua) {
            let s = limpar(try await a.perguntar(sistema(lingua, tamanho, orientacao), t + "\nYour last answer mixed languages. Every sentence must be in \(Traducao.lingua(lingua)).", imagem: jpg, temperatura: 0.6))
            if so(s, lingua) || r.isEmpty { r = s }
        }
        func conta(_ s: String) -> Int { s.split(whereSeparator: \.isWhitespace).count }
        for k in 0..<2 where conta(r) > tamanho.maximo * 13 / 10 {
            let c = limpar(try await a.perguntar("You shorten spoken narration in \(Traducao.lingua(lingua)). Keep it entirely in that language. Keep only the main point and one or two key facts, and drop lists and secondary details; add nothing. Reply only with the text.",
                                                 "This has \(conta(r)) words. Rewrite it in \(k == 0 ? 3 : 2) sentences, at most \(tamanho.maximo - 15 * k) words in total:\n" + r, temperatura: 0.3))
            if so(c, lingua), c.contains(where: \.isLetter), conta(c) < conta(r) { r = c }
        }
        guard r.contains(where: \.isLetter) else { throw ErroTraducao.resposta("o modelo não escreveu nada para o slide \(numero).") }
        return r
    }

    /// A mesma narração noutra língua, frase por frase, com as marcas da voz ("[pausa]") no lugar.
    public static func traduzir(_ texto: String, para lingua: String, com a: Assistente) async throws -> String {
        let s = """
        You translate the spoken narration of one presentation slide into \(Traducao.lingua(lingua)). Translate everything, faithfully, in natural spoken language; add nothing and leave nothing out. Keep line breaks, proper names, and product names.
        Copy any tag in square brackets, such as [pausa 2], exactly as it is, in the same place. Reply only with the translation.
        """
        var r = "", certo = false
        for t in [0.2, 0.5] where !certo {
            r = try await a.perguntar(s, texto, temperatura: t).trimmingCharacters(in: .whitespacesAndNewlines)
            certo = so(Expressao.semMarcas(r), lingua) && r.contains(where: \.isLetter)
        }
        guard certo else { throw ErroTraducao.resposta("a tradução não saiu em \(Traducao.nomeDaLingua(lingua)).") }
        return r
    }
    /// Língua do texto, ou nil se é curto demais para saber.
    public static func lingua(de s: String) -> String? {
        let f = Expressao.semMarcas(s); return f.split(whereSeparator: \.isWhitespace).count < 5 ? nil : Apresentacao.lingua(f)
    }

    /// Todas as frases (das que têm tamanho para se saber) estão na língua pedida.
    static func so(_ s: String, _ lingua: String) -> Bool {
        s.components(separatedBy: CharacterSet(charactersIn: ".!?\n")).filter { $0.split(separator: " ").count > 6 }.allSatisfy { Apresentacao.lingua($0) == String(lingua.prefix(2)) }
    }

    /// Só o que se fala: sem títulos, marcadores, negrito nem aspas em volta.
    static func limpar(_ s: String) -> String {
        var r = s.components(separatedBy: .newlines).map {
            $0.replacingOccurrences(of: #"^\s*(#+|[-*•]|\d+[.)])\s+"#, with: "", options: .regularExpression)
                .replacingOccurrences(of: #"\*\*|__|`"#, with: "", options: .regularExpression).trimmingCharacters(in: .whitespaces)
        }.filter { !$0.isEmpty }.joined(separator: "\n")
        r = Expressao.semDesconhecidas(r).trimmingCharacters(in: .whitespacesAndNewlines)
        if let a = r.first, let b = r.last, r.count > 2, "\"“".contains(a), "\"”".contains(b) { r = String(r.dropFirst().dropLast()) }
        return r
    }

    static func jpeg(_ u: URL) -> Data? {
        guard let s = CGImageSourceCreateWithURL(u as CFURL, nil),
              let i = CGImageSourceCreateThumbnailAtIndex(s, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 1280] as CFDictionary) else { return nil }
        let d = NSMutableData()
        guard let o = CGImageDestinationCreateWithData(d, "public.jpeg" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(o, i, [kCGImageDestinationLossyCompressionQuality: 0.88] as CFDictionary)
        return CGImageDestinationFinalize(o) ? d as Data : nil
    }
}
