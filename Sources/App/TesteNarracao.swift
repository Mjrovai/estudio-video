import AppKit
import EstudioCore

/// ESTUDIO_NARRA=1 (modo de captura): narra a primeira foto e um trecho solto, com a voz de verdade.
@MainActor func testarNarracao(_ e: Estado, _ w: NSWindow) async {
    func diz(_ nome: String, _ ok: Bool, _ extra: String = "") { FileHandle.standardError.write("\(ok ? "ok   " : "FALHA") \(nome) \(extra)\n".data(using: .utf8)!) }
    func espera(_ s: Double = 0.3) async { try? await Task.sleep(for: .seconds(s)) }
    guard let i = e.projeto.trilhas.firstIndex(where: { $0.tipo == .video && $0.clipes.count > 1 }) else { diz("projeto com fotos", false); return }
    let fotos = e.projeto.trilhas[i].clipes.sorted { $0.inicio < $1.inicio }, foto = fotos[0], base = e.projeto
    func clipe(_ id: String?) -> Clipe? { e.projeto.trilhas.flatMap(\.clipes).first { $0.id == id } }
    func n() -> Narracao { e.projeto.narracoes[0] }
    func leg() -> [Legenda] { e.projeto.legendas.flatMap(\.itens).filter { n().legendas.contains($0.id) } }
    e.selecao = foto.id; e.novaNarracao(); await espera()
    diz("cria presa à foto", e.projeto.narracoes.count == 1 && n().clipe == foto.id)
    let campo = w.firstResponder as? NSTextView
    diz("texto pronto para digitar", campo != nil)
    campo?.insertText("Esta mandala foi desenhada com régua e compasso, a partir de um único círculo. O MJRoBot contou 52 triângulos. Você consegue achar todos?", replacementRange: NSRange(location: 0, length: 0))
    await espera(); diz("digitar", n().texto.hasSuffix("todos?"))
    if n().vazia { return }
    e.narrar([n().id]); await e.tarefaNarracao?.value; await espera(1); await e.remontagem?.value
    guard let som = clipe(n().som), let f = clipe(foto.id) else { diz("voz", false, e.mensagem ?? ""); return }
    diz("voz na foto", abs(som.inicio - foto.inicio - 0.3) < 0.01 && !n().falta, String(format: "%.2f s; ", som.duracao) + (e.mensagem ?? ""))
    diz("foto espera a fala", f.fim >= som.fim + 0.59, String(format: "foto de %.2f para %.2f s", foto.duracao, f.duracao))
    let d = f.duracao - foto.duracao
    diz("a foto seguinte andou junto", abs(clipe(fotos[1].id)!.inicio - fotos[1].inicio - d) < 0.001)
    diz("legendas", leg().count >= 3 && leg().allSatisfy { $0.inicio >= som.inicio - 0.01 } && leg().map(\.texto).joined(separator: " ").contains("MJRoBot"), leg().map { String(format: "[%.2f-%.2f] ", $0.inicio, $0.fim) + $0.texto.replacingOccurrences(of: "\n", with: " / ") }.joined(separator: " "))
    diz("remonta", e.erroMontagem == nil)
    let antes = e.projeto, l0 = leg()[0].inicio
    e.comecarArraste(); e.arrastar { p in for t in p.trilhas.indices { for j in p.trilhas[t].clipes.indices where p.trilhas[t].clipes[j].id == foto.id { p.trilhas[t].clipes[j].inicio += 2 } } }; e.terminarArraste()
    diz("mover a foto leva voz e legendas", abs(clipe(n().som)!.inicio - som.inicio - 2) < 0.001 && abs(leg()[0].inicio - l0 - 2) < 0.001)
    e.desfazerUltima(); diz("desfazer", e.projeto == antes)
    e.mudar { $0.abrirEspaco(em: 0, de: 3, pasta: e.pasta) }
    diz("empurrar tudo não move duas vezes", abs(clipe(n().som)!.inicio - som.inicio - 3) < 0.001 && abs(leg()[0].inicio - l0 - 3) < 0.001)
    e.desfazerUltima()
    e.selecao = nil; e.irPara(clipe(fotos[1].id)!.inicio + 1); e.novaNarracao()
    let solta = e.projeto.narracoes[1].id; e.editarNarracao(solta) { $0.texto = "E aqui começa outra história."; $0.voz = "mjrobot" }
    let t0 = Date(); e.narrar([solta]); await e.tarefaNarracao?.value
    diz("trecho solto, voz do robô", clipe(e.projeto.narracoes[1].som).map { abs($0.inicio - e.cabeca) < 0.01 } ?? false, String(format: "em %.1f s; ", Date().timeIntervalSince(t0)) + (e.mensagem ?? ""))
    let u = FileManager.default.temporaryDirectory.appendingPathComponent("narra-teste.json"); try? e.projeto.gravar(u)
    diz("gravar e reabrir", (try? Projeto.abrir(u)) == e.projeto); try? FileManager.default.removeItem(at: u)
    let comVoz = e.projeto, qtd = e.projeto.legendas.flatMap(\.itens).count, som1 = e.projeto.narracoes[1].som, q = e.projeto.narracoes[1].legendas.count
    e.selecao = som1; e.apagarSelecao()
    diz("apagar a voz tira as legendas dela", e.projeto.legendas.flatMap(\.itens).count == qtd - q && q > 0 && e.projeto.narracoes[1].som == nil)
    e.desfazerUltima(); diz("desfazer o apagar", e.projeto == comVoz)
    e.narrar([solta], outra: true); await espera(1.5); e.tarefaNarracao?.cancel(); await e.tarefaNarracao?.value
    diz("cancelar não muda nada", e.projeto == comVoz, e.mensagem ?? "")
    diz("projeto base sem narração", base.narracoes.isEmpty)
    if let s = ProcessInfo.processInfo.environment["ESTUDIO_GUARDA"] { try? e.projeto.gravar(URL(fileURLWithPath: s)) }
    e.selecao = foto.id; diz("painel da foto mostra o texto dela", e.narracaoSelecionada == 0)
    e.selecao = nil; diz("sem seleção volta ao projeto", e.narracaoSelecionada == nil)
    e.selecao = foto.id; e.irPara(2); await espera(1)
}

/// ESTUDIO_VOZES=1 (modo de captura): trocar a voz de uma cena não mexe nas outras.
@MainActor func testarVozes(_ e: Estado) {
    func diz(_ nome: String, _ ok: Bool, _ extra: String = "") { FileHandle.standardError.write("\(ok ? "ok   " : "FALHA") \(nome) \(extra)\n".data(using: .utf8)!) }
    let ns = e.projeto.narracoes, antes = e.projeto
    guard ns.count > 2, let k = ns.indices.first(where: { ns[$0].voz == "rovai" }) else { diz("projeto com narrações", false); return }
    e.editarNarracao(ns[k].id) { $0.trocarVoz("mjrobot") }; e.terminarArraste()
    diz("só uma cena muda", e.projeto.narracoes.indices.allSatisfy { e.projeto.narracoes[$0].voz == ($0 == k ? "mjrobot" : ns[$0].voz) })
    diz("a cena mudada pede outra voz", e.projeto.narracoes[k].falta)
    e.desfazerUltima(); diz("desfazer", e.projeto == antes)
    e.editarNarracao(ns[k].id) { $0.lingua = "en"; $0.trocarVoz("mjrobot") }; e.terminarArraste()
    diz("a língua acompanha a voz", e.projeto.narracoes[k].lingua == "pt")
    e.desfazerUltima()
}
