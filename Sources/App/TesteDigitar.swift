import AppKit
import EstudioCore

/// ESTUDIO_DIGITA=1 (modo de captura): digita letra por letra no meio dos textos, no Roteiro e nos painéis.
@MainActor func testarDigitacao(_ e: Estado, _ w: NSWindow) async {
    func diz(_ nome: String, _ ok: Bool, _ extra: String = "") { FileHandle.standardError.write("\(ok ? "ok   " : "FALHA") \(nome) \(extra)\n".data(using: .utf8)!) }
    func campos(_ v: NSView) -> [NSTextView] { ((v as? NSTextView).map { $0.isEditable ? [$0] : [] } ?? []) + v.subviews.flatMap(campos) }
    func testar(_ onde: String, _ jan: NSWindow, _ ler: () -> String) async {
        guard let antes = Optional(ler()), let t = campos(jan.contentView!).first(where: { $0.string == antes }) else { diz(onde, false, "campo não achado"); return }
        jan.makeFirstResponder(t)
        let meio = (antes as NSString).length / 2, novo = "professor é "
        t.setSelectedRange(NSRange(location: meio, length: 0))
        for c in novo { t.insertText(String(c), replacementRange: NSRange(location: NSNotFound, length: 0)); try? await Task.sleep(for: .milliseconds(60)) }
        let ns = antes as NSString, esperado = ns.substring(to: meio) + novo + ns.substring(from: meio)
        diz("\(onde): digitar no meio", ler() == esperado && t.string == esperado, ler() == esperado ? "" : ler())
        diz("\(onde): cursor fica no lugar", t.selectedRange().location == meio + (novo as NSString).length)
        for _ in 0..<3 { t.deleteBackward(nil); try? await Task.sleep(for: .milliseconds(60)) }
        diz("\(onde): apagar no meio", ler() == ns.substring(to: meio) + "professor" + ns.substring(from: meio))
        // acento composto: ´ e depois a
        t.setMarkedText("´", selectedRange: NSRange(location: 1, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0)); try? await Task.sleep(for: .milliseconds(80))
        t.insertText("á", replacementRange: NSRange(location: NSNotFound, length: 0)); try? await Task.sleep(for: .milliseconds(80))
        diz("\(onde): acento", ler() == ns.substring(to: meio) + "professorá" + ns.substring(from: meio), "")
        e.desfazerUltima(); try? await Task.sleep(for: .milliseconds(300))
        diz("\(onde): um desfazer", ler() == antes && t.string == antes)
    }
    guard let n = e.projeto.narracoes.first, let c = n.clipe else { diz("projeto com narração", false); return }
    func narr() -> String { e.projeto.narracoes.first { $0.id == n.id }?.texto ?? "" }
    e.abrirRoteiro(); try? await Task.sleep(for: .seconds(1.5))
    await testar("Roteiro", e.janelaRoteiro!, narr)
    do {
        let t = campos(e.janelaRoteiro!.contentView!).first { $0.string == narr() }!, a = narr() as NSString
        t.setSelectedRange(NSRange(location: 3, length: 0)); CampoTexto.inserir("[risada]", em: c); try? await Task.sleep(for: .milliseconds(200))
        diz("menu Expressão no cursor", narr() == a.substring(to: 3) + " [risada]" + a.substring(from: 3), narr())
        diz("legenda sem a marca", e.projeto.narracoes[0].falado == a as String)
        e.desfazerUltima(); try? await Task.sleep(for: .milliseconds(200))
    }
    e.janelaRoteiro?.close(); e.selecao = c; try? await Task.sleep(for: .seconds(0.7))
    await testar("Painel da narração", w, narr)
    if let l = e.projeto.legendas.first?.itens.first {
        e.legendaSel = l.id; try? await Task.sleep(for: .seconds(0.7))
        await testar("Legenda", w) { e.projeto.legendas.first?.itens.first { $0.id == l.id }?.texto ?? "" }
    }
    e.abrirRevisao(original: "pt", traducao: "en"); try? await Task.sleep(for: .seconds(1))
    if let r = e.janelaRevisao { await testar("Revisão", r) { e.projeto.legendas.first { $0.lingua == "en" }?.itens.first?.texto ?? "" }; r.close() }
    e.novoTitulo(.abertura); try? await Task.sleep(for: .seconds(0.7))
    if let k = e.tituloSelecionado { let id = e.projeto.titulos[k].id; await testar("Título", w) { e.projeto.titulos.first { $0.id == id }?.texto ?? "" } }
}
