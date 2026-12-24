import AppKit
import EstudioCore
import SwiftUI

/// Aceitam os cliques simulados mesmo atrás das outras janelas: o teste não depende de quem está na frente.
final class JanelaDeTeste: NSWindow { override var isKeyWindow: Bool { true }; override var isMainWindow: Bool { true } }
final class VistaDeTeste<V: View>: NSHostingView<V> { override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true } }

/// ESTUDIO_DURAR=y da trilha (modo de captura): a duração digitada fica no clipe certo, e arrastar um clipe estreito não muda o tamanho.
/// Espera três imagens de 5 s encostadas, com zoom 30.
@MainActor func testarDurar(_ e: Estado, _ w: NSWindow) async {
    func diz(_ nome: String, _ ok: Bool, _ extra: String = "") { FileHandle.standardError.write("\(ok ? "ok   " : "FALHA") \(nome) \(extra)\n".data(using: .utf8)!) }
    func espera(_ s: Double = 0.4) async { try? await Task.sleep(for: .seconds(s)) }
    let H = w.contentView!.bounds.height, x0: CGFloat = 151, y = CGFloat(Double(ProcessInfo.processInfo.environment["ESTUDIO_DURAR"]!) ?? 501)
    func mouse(_ tipo: NSEvent.EventType, _ x: CGFloat) {
        if let ev = NSEvent.mouseEvent(with: tipo, location: NSPoint(x: x, y: H - y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) { w.sendEvent(ev) }
    }
    func arrastar(_ a: CGFloat, _ b: CGFloat) async {
        mouse(.leftMouseDown, a); for k in 1...8 { await espera(0.025); mouse(.leftMouseDragged, a + (b - a) * CGFloat(k) / 8) }
        await espera(0.025); mouse(.leftMouseUp, b); await espera()
    }
    func campos(_ v: NSView) -> [NSTextField] { (v as? NSTextField).map { [$0] } ?? [] + v.subviews.flatMap(campos) }
    let ids = e.projeto.trilhas[0].clipes.sorted { $0.inicio < $1.inicio }.map(\.id)
    func d(_ k: Int) -> Double { e.projeto.trilhas[0].clipes.first { $0.id == ids[k] }?.duracao ?? -1 }
    func i(_ k: Int) -> Double { e.projeto.trilhas[0].clipes.first { $0.id == ids[k] }?.inicio ?? -1 }
    func digitar(_ s: String) async -> Bool {
        guard let c = campos(w.contentView!).first(where: { $0.isEditable && $0.stringValue == "5.000" && !$0.isHiddenOrHasHiddenAncestor }) else { FileHandle.standardError.write("campos: \(campos(w.contentView!).map { "\($0.stringValue)|\($0.isEditable)" })\n".data(using: .utf8)!); return false }
        w.makeFirstResponder(c); await espera(0.2)
        guard let t = w.firstResponder as? NSTextView else { FileHandle.standardError.write("sem editor \(String(describing: w.firstResponder))\n".data(using: .utf8)!); return false }
        t.selectAll(nil); t.insertText(s, replacementRange: t.selectedRange()); await espera(0.2); return true
    }
    mouse(.leftMouseDown, x0 + 600); mouse(.leftMouseUp, x0 + 600); await espera()
    diz("janela na frente", w.isKeyWindow && NSApp.isActive)
    // digita e clica no clipe seguinte, sem Enter
    e.selecao = ids[0]; await espera()
    diz("campo de duração", await digitar("8"))
    mouse(.leftMouseDown, x0 + 7.5 * 30); mouse(.leftMouseUp, x0 + 7.5 * 30); await espera()
    diz("clicar no clipe seguinte: só o primeiro muda", d(0) == 8 && d(1) == 5 && d(2) == 5, "\(d(0)) \(d(1)) \(d(2)) sel \(e.selecao == ids[1])")
    e.mudar { p in for k in p.trilhas[0].clipes.indices { p.trilhas[0].clipes[k].duracao = 5 } }
    // a troca direta de seleção, sem tirar o cursor do campo
    e.selecao = ids[0]; await espera(); _ = await digitar("7"); e.selecao = ids[1]; await espera()
    diz("troca direta: só o primeiro muda", d(0) == 7 && d(1) == 5, "\(d(0)) \(d(1))")
    if let c = campos(w.contentView!).first(where: { $0.stringValue == "7.000" || $0.stringValue == "7" }) { diz("campo mostra o clipe novo", false, c.stringValue) }
    e.mudar { p in for k in p.trilhas[0].clipes.indices { p.trilhas[0].clipes[k].duracao = 5 } }
    e.selecao = nil; await espera()
    // arrastar
    e.selecao = ids[0]; await arrastar(x0 + 148, x0 + 148 - 60)
    diz("ponta do clipe largo ainda encurta", abs(d(0) - 3) < 0.15 && i(0) == 0, "\(d(0))"); e.desfazerUltima()
    e.mudar { p in for k in p.trilhas[0].clipes.indices where p.trilhas[0].clipes[k].id == ids[2] { p.trilhas[0].clipes[k].duracao = 0.6 } }; await espera()
    await arrastar(x0 + 302, x0 + 392)
    diz("clipe estreito: arrastar pela ponta esquerda move", abs(d(2) - 0.6) < 0.001 && abs(i(2) - 13) < 0.2, "início \(i(2)) dura \(d(2))")
    let a = i(2); await arrastar(x0 + CGFloat(a) * 30 + 16, x0 + CGFloat(a) * 30 + 76)
    diz("clipe estreito: pela ponta direita também", abs(d(2) - 0.6) < 0.001 && abs(i(2) - a - 2) < 0.2, "início \(i(2)) dura \(d(2))")
    // em grupo, com calma entre um gesto e outro
    e.mudar { p in for k in p.trilhas[0].clipes.indices { p.trilhas[0].clipes[k].inicio = Double(ids.firstIndex(of: p.trilhas[0].clipes[k].id)!) * 5; p.trilhas[0].clipes[k].duracao = 5 } }
    await espera(1); await arrastar(x0 + 15.8 * 30, x0 + 7 * 30); await espera(1)
    diz("laço pega dois", e.selecoes == Set(ids[1...]), "\(e.selecoes.count)")
    e.selecionar(Set(ids[1...])); await espera(1)
    await arrastar(x0 + 12 * 30, x0 + 14 * 30); await espera(0.5)
    diz("grupo de dois anda junto", abs(i(0)) < 0.01 && abs(i(1) - 7) < 0.1 && abs(i(2) - 12) < 0.1, "\(i(0)) \(i(1)) \(i(2))")
}
