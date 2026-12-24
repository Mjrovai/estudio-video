import AppKit
import EstudioCore

/// ESTUDIO_INSERE=1 (modo de captura): inserir mídia no projeto de prova.
@MainActor func testarInserir(_ e: Estado) async {
    func diz(_ nome: String, _ ok: Bool, _ extra: String = "") { FileHandle.standardError.write("\(ok ? "ok   " : "FALHA") \(nome) \(extra)\n".data(using: .utf8)!) }
    func perto(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 0.002 }
    let base = e.projeto, foto = base.midias.first { tipoMidia($0) == .imagem }!, video = base.midias.first { tipoMidia($0) == .video }!
    let dv = await e.duracao(video)
    func tr(_ n: String) -> Trilha { e.projeto.trilhas.first { $0.nome == n }! }
    func v() -> [Clipe] { tr("V").clipes }
    func volta(_ s: String) { e.desfazerUltima(); diz("um desfazer volta (\(s))", e.projeto == base) }
    let idV = tr("V").id
    // A 0–4, B 4–8, C 7,5–12 (fusão de 0,5 com B); som 4,5–7; música 0–12; legenda 4,5; título 1–2; miniatura 5
    await e.inserir([foto], trilha: idV, em: 0)
    diz("início", v().map(\.inicio) == [0, 5, 9, 12.5] && tr("S").clipes[0].inicio == 9.5 && e.projeto.legendas[0].itens[0].inicio == 9.5 && e.projeto.titulos[0].inicio == 6 && e.projeto.miniatura == 10, e.mensagem ?? ""); volta("início")
    await e.inserir([foto], trilha: idV, em: 4.1)
    diz("encaixa na emenda", v().map(\.inicio) == [0, 4, 9, 12.5] && v()[1].arquivo == foto && v()[0].fim == 4 && e.selecao == v()[1].id, e.mensagem ?? "")
    diz("a música é dividida e avisa", tr("M").clipes.count == 2 && e.mensagem!.contains("Dividido")); volta("emenda")
    await e.inserir([foto], trilha: idV, em: 7.8)
    diz("fusão continua dos dois lados", v().count == 4 && v()[1].fim == 8 && v()[2].inicio == 7.5 && perto(v()[2].fim, 12.5) && perto(v()[3].inicio, 12)); volta("fusão")
    await e.inserir([foto], trilha: idV, em: 2)
    diz("no meio divide a cena", v().map(\.inicio) == [0, 2, 7, 9, 12.5] && perto(v()[2].de, v()[0].de + 2)); volta("meio")
    await e.inserir([foto], trilha: idV, em: 12.1); diz("fim", v().last!.inicio == 12 && v().count == 4 && tr("M").clipes.count == 1); volta("fim")
    await e.inserir([foto, video], trilha: idV, em: 4); diz("duas de uma vez, vídeo com a duração exata", v()[2].inicio == 9 && perto(v()[3].inicio, 9 + dv) && v()[2].arquivo == video); volta("duas")
    await e.inserir([foto], trilha: tr("S").id, em: 4); diz("trilha de som ativa: vai para a de vídeo principal", v().count == 4 && e.projeto.trilhas.count == base.trilhas.count); volta("trilha")
    soltarMidias(e, [Projeto.url(foto, pasta: e.pasta)], em: 4.05, trilha: idV, inserir: true); try? await Task.sleep(for: .milliseconds(500))
    diz("soltar com ⌥", v().map(\.inicio) == [0, 4, 9, 12.5]); await e.remontagem?.value; diz("monta", e.erroMontagem == nil, e.erroMontagem ?? ""); volta("soltar")
    soltarMidias(e, [Projeto.url(foto, pasta: e.pasta)], em: 4, trilha: idV); try? await Task.sleep(for: .milliseconds(500))
    diz("soltar sem ⌥ continua por cima", v().map(\.inicio).sorted() == [0, 4, 4, 7.5]); volta("por cima")
    // apagar não tira a mídia da biblioteca
    e.mudar { $0.midias = [foto] }; let so = e.projeto, ordem = so.todasAsMidias
    e.selecionar(Set(v().map(\.id))); e.apagarSelecao(); diz("apagar clipes guarda as mídias, na mesma ordem", e.projeto.todasAsMidias == ordem && v().isEmpty && !e.emUso("base.mp4"))
    e.tirarDaBiblioteca("base.mp4"); diz("tirar da biblioteca ainda tira", !e.projeto.todasAsMidias.contains("base.mp4")); e.desfazerUltima()
    e.desfazerUltima(); diz("desfazer", e.projeto == so)
    e.apagarTrilha(idV); diz("apagar a trilha guarda as mídias", e.projeto.todasAsMidias == ordem); e.desfazerUltima()
    FileHandle.standardError.write("fim\n".data(using: .utf8)!); exit(0)
}
