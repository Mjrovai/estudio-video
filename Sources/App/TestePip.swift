import AppKit
import AVKit
import EstudioCore

/// ESTUDIO_PIP=1 (modo de captura): põe a primeira foto de baixo num canto e arrasta na tela.
@MainActor func testarPip(_ e: Estado, _ w: NSWindow) async {
    func diz(_ nome: String, _ ok: Bool, _ extra: String = "") { FileHandle.standardError.write("\(ok ? "ok   " : "FALHA") \(nome) \(extra)\n".data(using: .utf8)!) }
    func espera(_ s: Double = 0.4) async { try? await Task.sleep(for: .seconds(s)) }
    let raiz = w.contentView!, H = raiz.bounds.height
    func mouse(_ tipo: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat) {
        if let ev = NSEvent.mouseEvent(with: tipo, location: NSPoint(x: x, y: H - y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                       windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) { w.sendEvent(ev) }
    }
    func arrastar(_ a: CGPoint, _ b: CGPoint) async {
        mouse(.leftMouseDown, a.x, a.y)
        for k in 1...8 { await espera(0.025); mouse(.leftMouseDragged, a.x + (b.x - a.x) * CGFloat(k) / 8, a.y + (b.y - a.y) * CGFloat(k) / 8) }
        await espera(0.025); mouse(.leftMouseUp, b.x, b.y); await espera()
    }
    func achar(_ v: NSView) -> AVPlayerView? { (v as? AVPlayerView) ?? v.subviews.lazy.compactMap(achar).first }
    let base = e.projeto
    // o clipe a encolher está na trilha de baixo, coberto pelo vídeo de cima
    guard let baixo = e.projeto.trilhas.lastIndex(where: { $0.tipo == .video && !$0.clipes.isEmpty }), let c = e.projeto.trilhas[baixo].clipes.first else { return }
    func pip() -> Pip? { e.projeto.trilhas.flatMap(\.clipes).first { $0.id == c.id }?.pip }
    e.selecao = c.id; e.porPip(true); await espera(1)
    diz("vai para uma trilha por cima", e.projeto.trilhas[0].clipes.contains { $0.id == c.id } && pip() != nil, e.mensagem ?? "-")
    diz("continua selecionado", e.selecao == c.id)
    e.desfazerUltima(); diz("um desfazer volta", e.projeto == base)
    e.selecao = c.id; e.porPip(true); await espera(1); await e.remontagem?.value
    diz("remonta", e.erroMontagem == nil)
    guard let pv = achar(raiz), let m = await SobrePip.medir(e.projeto.url(de: c, pasta: e.pasta)) else { diz("player", false); return }
    var q = pv.convert(pv.bounds, to: nil); q.origin.y = H - q.maxY
    let s = min(q.width / e.tela.width, q.height / e.tela.height), ox = q.midX - e.tela.width * s / 2, oy = q.midY - e.tela.height * s / 2
    func naTela() -> CGRect { let r = pip()!.quadro(midia: m, tela: e.tela); return CGRect(x: ox + r.minX * s, y: oy + r.minY * s, width: r.width * s, height: r.height * s) }
    mouse(.leftMouseDown, 5, H - 5); mouse(.leftMouseUp, 5, H - 5); await espera(); e.selecao = c.id; await espera()
    FileHandle.standardError.write("janela ativa: \(w.isKeyWindow)\n".data(using: .utf8)!)
    let a = naTela(); await arrastar(CGPoint(x: a.midX, y: a.midY), CGPoint(x: a.midX - 150, y: a.midY - 60))
    let b = naTela(); diz("arrastar na tela", abs(b.midX - a.midX + 150) < 2 && abs(b.midY - a.midY + 60) < 2, "\(b)")
    await arrastar(CGPoint(x: b.maxX - 1, y: b.maxY - 1), CGPoint(x: b.maxX + 39, y: b.maxY + 39))
    let d = naTela(); diz("puxar a bolinha", d.height > b.height + 30 && abs(d.minX - b.minX) < 2 && abs(d.minY - b.minY) < 2, "\(d)")
    e.mudar { p in for i in p.trilhas.indices { for j in p.trilhas[i].clipes.indices where p.trilhas[i].clipes[j].id == c.id { p.trilhas[i].clipes[j].pip?.forma = .circulo; p.trilhas[i].clipes[j].pip?.borda = 0.8 } } }
    let u = FileManager.default.temporaryDirectory.appendingPathComponent("pip-teste.json"); try? e.projeto.gravar(u)
    diz("gravar e reabrir", (try? Projeto.abrir(u)) == e.projeto); try? FileManager.default.removeItem(at: u)
    e.selecao = c.id; await espera(1)
}
