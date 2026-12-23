import AppKit
import EstudioCore
import SwiftUI

/// ESTUDIO_NOMES=slides.pptx, com uma gravação já transcrita: cria as legendas, procura nomes, corrige e desfaz.
@MainActor func testarNomes(_ e: Estado, _ pptx: URL, _ destino: String) async {
    func ok(_ b: Bool, _ s: String) { print(b ? "ok   \(s)" : "FALHA \(s)") }
    func foto(_ v: NSView?, _ f: String) async { try? await Task.sleep(for: .seconds(1)); if let v, let r = v.bitmapImageRepForCachingDisplay(in: v.bounds) { v.cacheDisplay(in: v.bounds, to: r); try? r.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: destino + f)) } }
    let ud = UserDefaults.standard, tinha = ud.object(forKey: "nomesDasLegendas"); ud.removeObject(forKey: "nomesDasLegendas")
    let h = NSHostingView(rootView: FolhaFala().environmentObject(e).background(Color(nsColor: .windowBackgroundColor)))
    let w = NSWindow(contentRect: NSRect(origin: .zero, size: h.fittingSize), styleMask: [.titled], backing: .buffered, defer: false)
    w.isReleasedWhenClosed = false; w.contentView = h; w.orderFront(nil); await foto(h, ".fala.png"); w.close()

    e.projeto.slidesDaAula = pptx.path
    e.legendasDaGravacao(); let ls = e.projeto.legendas.first?.itens ?? []
    ok(ls.count > 100 && e.janelaLimpeza == nil, "legendas sem abrir a limpeza: \(e.mensagem ?? "-")")
    if let c = e.projeto.cartao(.abertura), let f = e.projeto.cartao(.fechamento) { ok(ls.first!.inicio >= c.fim - 0.51 && ls.last!.fim <= f.inicio + 0.05, "legendas só na aula, fora dos cartões") }
    let t0 = Date(); e.abrirNomes(procurar: true); let m = e.nomesAbertos!; await m.tarefa?.value
    ok(m.trocas.count > 5, String(format: "%d sugestões, %d marcadas, em %.0f s. %@", m.trocas.count, m.trocas.filter(\.usar).count, -t0.timeIntervalSinceNow, m.aviso ?? ""))
    for t in m.trocas { print("     \(t.usar ? "[x]" : "[ ]") \(t.errado) -> \(t.certo) (\(t.onde.count))") }
    await foto(e.janelaNomes?.contentView, ".nomes.png")
    let antes = e.projeto
    e.trocarNomes(m.trocas, lingua: m.lingua); let ds = e.projeto.legendas[0].itens
    ok(ds != ls && ds.count == ls.count && zip(ds, ls).allSatisfy { $0.inicio == $1.inicio && $0.fim == $1.fim && $0.id == $1.id }, "corrigir muda só o texto: \(e.mensagem ?? "-")")
    let tocadas = Set(m.trocas.filter(\.usar).flatMap(\.onde)); ok(zip(ds, ls).allSatisfy { $0 == $1 || tocadas.contains($1.id) }, "as outras legendas não mudam")
    let av = { (x: [Legenda]) in x.filter { Traducao.aviso($0)?.hasPrefix("linha") == true || Traducao.aviso($0)?.hasPrefix("mais") == true }.count }; ok(av(ds) <= av(ls) + 5, "linhas continuam curtas: \(av(ls)) antes, \(av(ds)) depois")
    e.desfazerUltima(); ok(e.projeto == antes, "um desfazer volta tudo")
    m.errado = "Arduino"; m.certo = "ARDUINO"; let k = m.trocas.count; m.acrescentar(e); ok(m.trocas.count == k + 1 && m.trocas[0].onde.count > 5, "troca à mão acha \(m.trocas[0].onde.count) legendas")
    m.errado = "zzz"; m.certo = "a"; m.acrescentar(e); ok(m.trocas.count == k + 1 && m.aviso != nil, "avisa quando não aparece")
    e.janelaNomes?.close(); ud.set(tinha, forKey: "nomesDasLegendas"); print("fim"); fflush(stdout); exit(0)
}
