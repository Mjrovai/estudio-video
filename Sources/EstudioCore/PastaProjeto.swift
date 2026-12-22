import Foundation

/// Um projeto numa pasta só:
///   Nome do projeto/
///     projeto.json   a montagem
///     midias/        cópia de tudo o que o projeto usa (os originais não são mexidos)
///     legendas/      um .srt por língua, atualizado ao salvar
///     videos/        lugar sugerido para os vídeos exportados
public enum PastaProjeto {

    /// O arquivo é de um projeto que mora na sua própria pasta?
    public static func eh(_ url: URL?) -> Bool {
        guard let url, url.lastPathComponent == "projeto.json" else { return false }
        return existePasta(url.deletingLastPathComponent().appendingPathComponent("midias"))
    }
    /// O projeto.json de uma pasta escolhida, ou o próprio arquivo.
    public static func arquivo(_ u: URL) -> URL { existePasta(u) ? u.appendingPathComponent("projeto.json") : u }

    /// Para um projeto antigo (.json solto): a pasta nova do mesmo projeto, se já existir em `dentro`.
    public static func versaoEmPasta(de u: URL, dentro: URL) -> URL? {
        guard !eh(u), let p = try? Projeto.abrir(u), p.nome != "Sem título" else { return nil }
        let itens = (try? FileManager.default.contentsOfDirectory(at: dentro, includingPropertiesForKeys: nil)) ?? []
        return itens.map { $0.appendingPathComponent("projeto.json") }.first { eh($0) && (try? Projeto.abrir($0))?.nome == p.nome }
    }

    static func existePasta(_ u: URL) -> Bool {
        var d: ObjCBool = false
        return FileManager.default.fileExists(atPath: u.path, isDirectory: &d) && d.boolValue
    }

    public struct Resultado { public var projeto: Projeto; public var troca: [String: String]; public var copiadas: Int; public var faltam: [String] }

    /// Traz para `nova` as mídias que estão fora dela e devolve o projeto com os caminhos novos. Não grava o projeto nem apaga nada.
    public static func juntar(_ p: Projeto, de antiga: URL, em nova: URL) throws -> Resultado {
        let fm = FileManager.default
        for d in ["midias", "legendas", "videos"] { try fm.createDirectory(at: nova.appendingPathComponent(d), withIntermediateDirectories: true) }
        let base = nova.standardizedFileURL.path + "/", dir = nova.appendingPathComponent("midias")
        var r = Resultado(projeto: p, troca: [:], copiadas: 0, faltam: [])
        for a in p.todasAsMidias + p.fundosDeAnimacao {
            let o = Projeto.url(a, pasta: antiga).standardizedFileURL
            var novo = o.path
            if o.path.hasPrefix(base) { novo = String(o.path.dropFirst(base.count)) }
            else if !fm.fileExists(atPath: o.path) { r.faltam.append(o.lastPathComponent) }
            else {
                let (destino, jaTem) = lugar(para: o, em: dir)
                if !jaTem { try fm.copyItem(at: o, to: destino); r.copiadas += 1 }   // no mesmo disco o macOS clona: não gasta espaço
                novo = "midias/" + destino.lastPathComponent
            }
            if novo != a { r.troca[a] = novo }
        }
        r.projeto.trocar(r.troca)
        return r
    }

    /// Nome livre em midias/; reaproveita o arquivo se já houver um igual.
    static func lugar(para o: URL, em dir: URL) -> (URL, Bool) {
        let nome = o.deletingPathExtension().lastPathComponent, ext = o.pathExtension
        var k = 1
        while true {
            let d = dir.appendingPathComponent(nome + (k > 1 ? " \(k)" : "") + (ext.isEmpty ? "" : "." + ext))
            if !FileManager.default.fileExists(atPath: d.path) { return (d, false) }
            if FileManager.default.contentsEqual(atPath: d.path, andPath: o.path) { return (d, true) }
            k += 1
        }
    }

    /// Grava o projeto e as legendas na pasta.
    public static func gravar(_ p: Projeto, em pasta: URL) throws {
        try p.gravar(pasta.appendingPathComponent("projeto.json"))
        for ls in p.legendas where !ls.itens.isEmpty {
            try ArquivoLegenda.srt(ls.itens).write(to: pasta.appendingPathComponent("legendas/\(pasta.lastPathComponent).\(ls.lingua).srt"), atomically: true, encoding: .utf8)
        }
    }
}

extension Projeto {
    /// Troca caminhos de mídias (chave: caminho antigo).
    public mutating func trocar(_ t: [String: String]) {
        if t.isEmpty { return }
        midias = midias.map { t[$0] ?? $0 }
        for i in gravacoes.indices { if let n = t[gravacoes[i].arquivo] { gravacoes[i].arquivo = n } }
        for i in trilhas.indices { for j in trilhas[i].clipes.indices { if let n = t[trilhas[i].clipes[j].arquivo] { trilhas[i].clipes[j].arquivo = n }
            for k in (trilhas[i].clipes[j].animacao?.passos ?? []).indices { if let f = trilhas[i].clipes[j].animacao!.passos[k].fundo, let n = t[f] { trilhas[i].clipes[j].animacao!.passos[k].fundo = n } } } }
    }
}
