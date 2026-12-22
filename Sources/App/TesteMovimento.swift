import AppKit
import EstudioCore

/// ESTUDIO_MOVE=1 (modo de captura): movimento das fotos no projeto de três imagens de 5 s.
@MainActor func testarMovimento(_ e: Estado, _ w: NSWindow) async {
    func diz(_ nome: String, _ ok: Bool, _ extra: String = "") { FileHandle.standardError.write("\(ok ? "ok   " : "FALHA") \(nome) \(extra)\n".data(using: .utf8)!) }
    func espera(_ s: Double = 0.4) async { try? await Task.sleep(for: .seconds(s)) }
    let H = w.contentView!.bounds.height
    func mouse(_ tipo: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat) {
        if let ev = NSEvent.mouseEvent(with: tipo, location: NSPoint(x: x, y: H - y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                       windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) { w.sendEvent(ev) }
    }
    func arrastar(_ a: CGPoint, _ b: CGPoint) async {
        mouse(.leftMouseDown, a.x, a.y)
        for k in 1...8 { await espera(0.025); mouse(.leftMouseDragged, a.x + (b.x - a.x) * CGFloat(k) / 8, a.y + (b.y - a.y) * CGFloat(k) / 8) }
        await espera(0.025); mouse(.leftMouseUp, b.x, b.y); await espera()
    }
    func clipes() -> [Clipe] { e.projeto.trilhas[0].clipes.sorted { $0.inicio < $1.inicio } }
    let base = e.projeto, ids = clipes().map(\.id)
    e.selecionar(Set(ids)); e.alternarMovimento()
    diz("alternar no grupo", clipes().map { $0.movimento?.tipo } == [.aproximar, .afastar, .aproximar])
    e.desfazerUltima(); diz("um desfazer volta", e.projeto == base)
    e.selecao = ids[0]; e.movimentar(.aproximar)
    let t0 = Date(); await e.remontagem?.value
    diz("remontar com a foto preparada", e.erroMontagem == nil, String(format: "%.1f s", -t0.timeIntervalSinceNow))
    // dividir no meio continua o movimento
    e.irPara(2.5); e.cortarNoCursor()
    let d = clipes(); diz("dividir continua o movimento", d.count == 4 && d[0].movimento?.ate == d[1].movimento?.de && abs((d[0].movimento?.ate.zoom ?? 0) - 1.1) < 0.001, "zoom no corte \(d[0].movimento?.ate.zoom ?? 0)")
    e.desfazerUltima()
    let u = FileManager.default.temporaryDirectory.appendingPathComponent("mov-teste.json"); try? e.projeto.gravar(u)
    diz("gravar e reabrir", (try? Projeto.abrir(u)) == e.projeto); try? FileManager.default.removeItem(at: u)
    // arrastar o quadro laranja na foto do painel
    e.selecao = ids[0]; await espera(0.8)
    mouse(.leftMouseDown, 5, H - 5); mouse(.leftMouseUp, 5, H - 5); await espera(); e.selecao = ids[0]; await espera()
    // o 1º clique numa janela sem foco só a ativa: repete o aquecimento, agora no próprio painel, num ponto sem controle
    FileHandle.standardError.write("janela ativa: \(w.isKeyWindow), app ativo: \(NSApp.isActive)\n".data(using: .utf8)!)
    if let s = ProcessInfo.processInfo.environment["ESTUDIO_MOVE"], let k = s.split(separator: ",").map({ Double($0) ?? 0 }) as [Double]?, k.count == 2 {
        mouse(.leftMouseDown, 1480, 60); mouse(.leftMouseUp, 1480, 60); await espera()
        await arrastar(CGPoint(x: k[0], y: k[1]), CGPoint(x: k[0] - 6, y: k[1] - 8))
        let m = clipes()[0].movimento
        diz("arrastar o quadro do fim", m?.tipo == .livre && abs((m?.ate.y ?? 1) - 0.449) < 0.01 && m?.de == Quadro(), "\(String(describing: m?.ate))")
        // puxar o canto: quadro menor = mais perto
        await arrastar(CGPoint(x: 1385, y: 429), CGPoint(x: 1345, y: 410))
        let z = clipes()[0].movimento?.ate.zoom ?? 0
        diz("puxar o canto do quadro", z > 1.5 && z < 2.2, "zoom \(z)")
    }
    await espera(0.5)
}
