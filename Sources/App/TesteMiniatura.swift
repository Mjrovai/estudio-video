import AppKit
import EstudioCore

/// ESTUDIO_MINIATURA=pasta (modo de captura): miniatura automática, escolhida no cursor, e o que a edição faz com ela.
@MainActor func testarMiniatura(_ e: Estado, _ pasta: String) async {
    func diz(_ nome: String, _ ok: Bool, _ extra: String = "") { FileHandle.standardError.write("\(ok ? "ok   " : "FALHA") \(nome) \(extra)\n".data(using: .utf8)!) }
    func exporta(_ n: String, _ pre: Predefinicao) async -> URL {
        let u = URL(fileURLWithPath: pasta).appendingPathComponent(n + ".mp4")
        e.mensagem = nil; e.exportar(pre, para: u, legenda: nil, mostrar: false)
        for _ in 0..<1200 { try? await Task.sleep(for: .milliseconds(100)); if e.mensagem?.contains("miniatura") ?? false || e.mensagem?.contains("falhou") ?? false { break } }
        return FotoDoVideo.nomeMiniatura(u)
    }
    func dados(_ u: URL) -> Data { (try? Data(contentsOf: u)) ?? Data() }
    if e.projeto.miniatura != nil { e.escolherMiniatura(nil) }
    var autos: [Data] = []
    for (k, pre) in Predefinicao.todas.enumerated() { let u = await exporta("auto\(k)", pre); autos.append(dados(u)); diz("sai com \(pre.nome)", autos[k].count > 10_000 && autos[k].count < 2_000_000, e.mensagem ?? "") }
    diz("igual nos três formatos", Set(autos).count == 1)
    let base = e.projeto
    e.irPara(5); e.escolherMiniatura(e.cabeca)
    diz("guarda o cursor", abs((e.projeto.miniatura ?? 0) - 5) < 0.05 && e.modificado, e.mensagem ?? "")
    let m = await exporta("escolhida", .celular); diz("a escolhida é outra imagem", dados(m) != autos[0] && !dados(m).isEmpty)
    _ = await exporta("escolhida", .celular); diz("exportar de novo por cima", !dados(m).isEmpty)
    let j = FileManager.default.temporaryDirectory.appendingPathComponent("mini.json"); try? e.projeto.gravar(j)
    diz("vai para o projeto e volta", (try? Projeto.abrir(j))?.miniatura == e.projeto.miniatura)
    var p = e.projeto; p.titulos = []; p.legendas = []; p.abrirEspaco(em: 2, de: 3, pasta: e.pasta); diz("espaço antes empurra", abs((p.miniatura ?? 0) - 8) < 0.05)
    p.fecharEspaco(em: 3); diz("fechar o espaço puxa", abs((p.miniatura ?? 0) - 5) < 0.05)
    p.abrirEspaco(em: 9, de: 3, pasta: e.pasta); diz("espaço depois não mexe", abs((p.miniatura ?? 0) - 5) < 0.05)
    e.desfazerUltima(); diz("desfazer", e.projeto == base)
    FileHandle.standardError.write("fim\n".data(using: .utf8)!); exit(0)
}
