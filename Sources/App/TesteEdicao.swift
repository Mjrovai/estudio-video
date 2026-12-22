import AppKit
import EstudioCore

/// ESTUDIO_TESTE=1 (modo de captura): exercita seleção, arraste em grupo e fusão numa janela de teste,
/// com eventos de mouse enviados só a ela. Espera o projeto de três imagens de 5 s encostadas, com zoom 30.
@MainActor func testarEdicao(_ e: Estado, _ w: NSWindow) async {
    func diz(_ nome: String, _ ok: Bool, _ extra: String = "") {
        FileHandle.standardError.write("\(ok ? "ok   " : "FALHA") \(nome) \(extra)\n".data(using: .utf8)!)
    }
    func clipes() -> [Clipe] { e.projeto.trilhas[0].clipes.sorted { $0.inicio < $1.inicio } }
    func inicios() -> String { clipes().map { String(format: "%.2f–%.2f", $0.inicio, $0.fim) }.joined(separator: " ") }
    let H = w.contentView!.bounds.height
    func mouse(_ tipo: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat) {
        if let ev = NSEvent.mouseEvent(with: tipo, location: NSPoint(x: x, y: H - y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                       windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) { w.sendEvent(ev) }
    }
    func arrastar(_ a: CGPoint, _ b: CGPoint) async {
        mouse(.leftMouseDown, a.x, a.y)
        for k in 1...8 {
            try? await Task.sleep(for: .milliseconds(25))
            mouse(.leftMouseDragged, a.x + (b.x - a.x) * CGFloat(k) / 8, a.y + (b.y - a.y) * CGFloat(k) / 8)
        }
        try? await Task.sleep(for: .milliseconds(25))
        mouse(.leftMouseUp, b.x, b.y)
        try? await Task.sleep(for: .milliseconds(200))
    }
    let x0: CGFloat = 151, y1 = CGFloat(Double(ProcessInfo.processInfo.environment["ESTUDIO_TESTE"]!) ?? 501)   // meio da primeira trilha
    let c = clipes(); let ids = c.map(\.id)

    FileHandle.standardError.write("janela ativa: \(w.isKeyWindow), app ativo: \(NSApp.isActive)\n".data(using: .utf8)!)
    // o primeiro clique numa janela inativa só a ativa: um clique de aquecimento na área vazia
    mouse(.leftMouseDown, x0 + 20 * 30, y1); mouse(.leftMouseUp, x0 + 20 * 30, y1)
    try? await Task.sleep(for: .milliseconds(400))
    // laço: da área vazia à direita até o meio do segundo clipe
    await arrastar(CGPoint(x: x0 + 15.8 * 30, y: y1 + 4), CGPoint(x: x0 + 7 * 30, y: y1 - 10))
    diz("laço seleciona o 2º e o 3º", e.selecoes == Set(ids[1...]), "\(e.selecoes.count) selecionados")

    await arrastar(CGPoint(x: x0 + 15.8 * 30, y: y1 + 58), CGPoint(x: x0 + 12 * 30, y: y1))
    diz("laço de baixo para cima pega só o 3º", e.selecoes == [ids[2]], "\(e.selecoes.count)")
    await arrastar(CGPoint(x: x0 + 17 * 30, y: y1), CGPoint(x: x0 + 16 * 30, y: y1 + 10))
    diz("laço no vazio desfaz a seleção", e.selecoes.isEmpty, "\(e.selecoes.count)")
    await arrastar(CGPoint(x: x0 + 15.8 * 30, y: y1 + 4), CGPoint(x: x0 + 7 * 30, y: y1 - 10))
    diz("laço de novo", e.selecoes == Set(ids[1...]), "\(e.selecoes.count)")

    // arrastar um do grupo move os dois; o primeiro fica
    if e.selecoes.count != 2 { e.selecionar(Set(ids[1...])) }
    await arrastar(CGPoint(x: x0 + 12 * 30, y: y1), CGPoint(x: x0 + 14 * 30, y: y1))
    diz("arraste em grupo (+2 s)", abs(clipes()[0].inicio) < 0.01 && abs(clipes()[1].inicio - 7) < 0.1 && abs(clipes()[2].inicio - 12) < 0.1, inicios())
    diz("o grupo continua selecionado", e.selecoes.count == 2)
    e.desfazerUltima()
    diz("um desfazer volta tudo", abs(clipes()[1].inicio - 5) < 0.01 && abs(clipes()[2].inicio - 10) < 0.01, inicios())

    // ⌘clique e ⇧clique
    let tr = e.projeto.trilhas[0]
    e.clicar(ids[0], trilha: tr, comando: false, shift: false); e.clicar(ids[2], trilha: tr, comando: true, shift: false)
    diz("⌘clique soma", e.selecoes == [ids[0], ids[2]])
    e.clicar(ids[0], trilha: tr, comando: false, shift: false); e.clicar(ids[2], trilha: tr, comando: false, shift: true)
    diz("⇧clique pega do 1º ao 3º", e.selecoes.count == 3)

    // fusão no grupo, depois mudar a duração e desfazer com corte seco
    func espera() async { try? await Task.sleep(for: .milliseconds(150)) }
    func f(_ k: Int) -> Double { Estado.fusao(e.projeto.trilhas[0], clipes()[k]) }
    e.fusaoComAnterior(0.5); await espera()
    diz("fusão 0,5 s no grupo", abs(f(1) - 0.5) < 0.01 && abs(f(2) - 0.5) < 0.01, inicios() + " · " + (e.mensagem ?? "-"))
    e.fusaoComAnterior(1); await espera()
    diz("muda para 1 s", abs(f(1) - 1) < 0.01 && abs(f(2) - 1) < 0.01, inicios())
    e.fusaoComAnterior(0); await espera()
    diz("corte seco", f(1) < 0.01 && f(2) < 0.01, inicios())

    // copiar e colar, duplicar e apagar em grupo
    e.selecionar(Set(ids[1...])); e.copiar(); e.irPara(15); e.colar()
    diz("colar o grupo", clipes().count == 5 && e.selecoes.count == 2, inicios())
    e.apagarSelecao()
    diz("apagar o grupo", clipes().count == 3)
    e.selecao = ids[2]; e.fusaoComAnterior(1); await espera()
    let alvo = FileManager.default.temporaryDirectory.appendingPathComponent("meu-teste.json")
    e.url = alvo; e.projeto.nome = "Sem título"
    diz("salvar avisa e dá o nome", e.salvar() && !e.modificado && e.nomeProjeto == "meu-teste" && e.projeto.nome == "meu-teste"
        && (try? Projeto.abrir(alvo)) == e.projeto, (e.mensagem ?? "-") + " · título: " + w.title)
    try? FileManager.default.removeItem(at: alvo)
    e.irPara(10.5)
    if let l = e.projeto.legendas.first?.itens.first { e.legendaSel = l.id }
}
