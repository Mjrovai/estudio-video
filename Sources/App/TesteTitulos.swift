import AppKit
import AVKit
import EstudioCore
import SwiftUI

private func Projeto_semUltimoTitulo(_ p: Projeto) -> Projeto { var q = p; q.titulos.removeLast(); return q }

/// ESTUDIO_TITULO=1 (modo de captura): cria títulos, edita e arrasta na tela e na linha do tempo, só na janela de teste.
@MainActor func testarTitulos(_ e: Estado, _ w: NSWindow) async {
    func diz(_ nome: String, _ ok: Bool, _ extra: String = "") {
        FileHandle.standardError.write("\(ok ? "ok   " : "FALHA") \(nome) \(extra)\n".data(using: .utf8)!)
    }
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
    guard let pv = achar(raiz) else { diz("achar o player", false); return }
    var q = pv.convert(pv.bounds, to: nil); q.origin.y = H - q.maxY          // do alto da janela
    let f = e.projeto.formato, s = min(q.width / CGFloat(f.largura), q.height / CGFloat(f.altura))
    let ox = q.midX - CGFloat(f.largura) * s / 2, oy = q.midY - CGFloat(f.altura) * s / 2
    func naTela(_ t: Titulo) -> CGPoint { let b = DesenhoTitulo.bloco(t, largura: f.largura, altura: f.altura); return CGPoint(x: ox + b.midX * s, y: oy + b.midY * s) }

    FileHandle.standardError.write("player \(q)\n".data(using: .utf8)!)
    let dur = e.projeto.duracao
    e.irPara(1); e.novoTitulo(.abertura); await espera()
    diz("abertura no cursor", e.projeto.titulos.count == 1 && e.projeto.titulos[0].inicio == 1 && e.tituloSelecionado == 0)
    let id = e.projeto.titulos[0].id, n0 = e.desfazer.count
    for t in ["D", "Da", "Da Terra à Lua"] { e.mudarTitulo(id, juntar: true) { $0.texto = t } }
    diz("digitar é um só desfazer", e.desfazer.count == n0 + 1 && e.projeto.titulos[0].texto == "Da Terra à Lua")
    await espera()
    mouse(.leftMouseDown, 5, H - 5); mouse(.leftMouseUp, 5, H - 5); await espera()     // ativa a janela
    e.tituloSel = id; e.irPara(2.5); await espera()
    let a = naTela(e.projeto.titulos[0])
    await arrastar(a, CGPoint(x: a.x - 120, y: a.y - 60))
    let depois = naTela(e.projeto.titulos[0])
    diz("arrastar na tela", abs(depois.x - (a.x - 120)) < 3 && abs(depois.y - (a.y - 60)) < 3, String(format: "x %.2f y %.2f", e.projeto.titulos[0].x, e.projeto.titulos[0].y))
    e.desfazerUltima()
    diz("desfazer volta ao centro", e.projeto.titulos[0].x == 0.5 && e.projeto.titulos[0].y == 0.5 && e.projeto.titulos[0].texto == "Da Terra à Lua")
    e.irPara(6); e.novoTitulo(.letreiro)
    e.mudarTitulo(e.projeto.titulos[1].id) { $0.texto = "Marcelo Rovai"; $0.apoio = "Universidade Federal de Itajubá" }
    e.novoTitulo(.creditos); await espera()
    diz("créditos depois do fim", abs(e.projeto.titulos[2].inicio - dur) < 0.01 && abs(e.projeto.duracao - dur - 6) < 0.01)
    e.copiar(); e.irPara(12); e.colar()
    diz("copiar e colar", e.projeto.titulos.count == 4 && e.projeto.titulos[3].inicio == 12)
    e.apagarSelecao()
    diz("apagar com Delete", e.projeto.titulos.count == 3 && e.tituloSel == nil)
    let u = FileManager.default.temporaryDirectory.appendingPathComponent("titulos-teste.json")
    try? e.projeto.gravar(u)
    diz("gravar e reabrir", (try? Projeto.abrir(u))?.titulos == e.projeto.titulos); try? FileManager.default.removeItem(at: u)
    e.tituloSel = e.projeto.titulos[1].id; e.irPara(8); await espera(1)
    // cor: aciona o seletor como o painel de cores do macOS faz
    func pocos(_ v: NSView) -> [NSColorWell] { ((v as? NSColorWell).map { [$0] } ?? []) + v.subviews.flatMap(pocos) }
    let ps = pocos(raiz)
    diz("seletores de cor na tela", ps.count >= 1, "\(ps.count)")
    if let p = ps.first {
        // o amarelo é o 1º da 2ª fila, abaixo do nome; clica de verdade e lê a cor do título e a do desenho
        let r = p.convert(p.bounds, to: nil), px = pv.convert(pv.bounds, to: nil).maxX + 14 + 12
        let y0 = H - r.minY + 5 + 10
        mouse(.leftMouseDown, px, y0 + 26); mouse(.leftMouseUp, px, y0 + 26); await espera()
        diz("clique no amarelo", e.projeto.titulos[1].cor == "#FFD60A", e.projeto.titulos[1].cor)
    }
    // empurrar tudo
    func tempos(_ p: Projeto) -> [Double] { p.trilhas.flatMap(\.clipes).map(\.inicio) + p.titulos.map(\.inicio) + p.legendas.flatMap(\.itens).map(\.inicio) }
    let base = e.projeto; e.tituloAntes()
    let dep = e.projeto
    diz("título antes empurra tudo 4 s", zip(tempos(base), tempos(Projeto_semUltimoTitulo(dep))).allSatisfy { abs($1 - $0 - 4) < 0.001 } && dep.titulos.last?.inicio == 0 && abs(dep.duracao - base.duracao - 4) < 0.001)
    e.desfazerUltima(); diz("um desfazer volta", e.projeto == base)
    e.irPara(9); e.abrirEspaco(5)
    let c0 = base.trilhas[0].clipes.count, c1 = e.projeto.trilhas[0].clipes.count
    diz("empurrar no meio divide o clipe do cursor", c1 == c0 + 1 && abs(e.projeto.duracao - base.duracao - 5) < 0.001, "\(c0) → \(c1) clipes")
    e.desfazerUltima()
    e.irPara(0); e.abrirEspaco(5); e.irPara(2); e.fecharEspaco()
    diz("fechar o espaço volta ao que era", zip(tempos(base), tempos(e.projeto)).allSatisfy { abs($0 - $1) < 1.6 }, "duração \(e.projeto.duracao)")
    e.desfazerUltima(); e.desfazerUltima(); diz("desfazer os dois", e.projeto == base)
    if ProcessInfo.processInfo.environment["ESTUDIO_TITULO"] == "2" { e.tituloAntes(); try? e.projeto.gravar(URL(fileURLWithPath: ProcessInfo.processInfo.environment["ESTUDIO_CAPTURA"]! + ".json")) }
    await espera(0.5)
    // a barra de botões, sozinha (na captura da janela o player a cobre), na largura mínima do meio e numa folgada
    for larg in [560.0, 700, 800] {
        let h = NSHostingView(rootView: Transporte().environmentObject(e).frame(width: larg).background(Color(nsColor: .windowBackgroundColor)))
        h.frame = NSRect(x: 0, y: 0, width: larg, height: 60)
        let j = NSWindow(contentRect: h.frame, styleMask: [.titled], backing: .buffered, defer: false); j.isReleasedWhenClosed = false; j.contentView = h; j.orderFront(nil)
        await espera(0.5)
        if let rep = h.bitmapImageRepForCachingDisplay(in: h.bounds) { h.cacheDisplay(in: h.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: (ProcessInfo.processInfo.environment["ESTUDIO_CAPTURA"] ?? "/dev/null") + ".barra\(Int(larg)).png")) }
        j.close()
    }
    let livre = NSHostingView(rootView: Transporte().environmentObject(e).fixedSize()).fittingSize
    diz("largura da barra", livre.width < 900, "\(livre)")
}
