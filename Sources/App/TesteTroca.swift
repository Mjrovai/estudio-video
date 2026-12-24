import AppKit
import EstudioCore
import SwiftUI

/// ESTUDIO_TROCA=1 escreve a fala; =voz troca também o texto do 2º trecho e gera tudo com ESTUDIO_VOZ (padrão mjrobot). Só em cópias.
@MainActor func testarTroca(_ e: Estado, _ modo: String, _ destino: String) async {
    func diz(_ nome: String, _ ok: Bool, _ extra: String = "") { FileHandle.standardError.write("\(ok ? "ok   " : "FALHA") \(nome) \(extra)\n".data(using: .utf8)!) }
    func foto(_ v: NSView, _ f: String) { if let r = v.bitmapImageRepForCachingDisplay(in: v.bounds) { v.cacheDisplay(in: v.bounds, to: r); try? r.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: destino + f)) } }
    let amb = ProcessInfo.processInfo.environment, voz = amb["ESTUDIO_VOZ"] ?? "mjrobot", lg = amb["ESTUDIO_LINGUA"] ?? "pt"
    let h = NSHostingView(rootView: FolhaTrocarVoz().environmentObject(e).background(Color(nsColor: .windowBackgroundColor)))
    h.frame = NSRect(origin: .zero, size: h.fittingSize)
    let w = NSWindow(contentRect: h.frame, styleMask: [.titled], backing: .buffered, defer: false); w.isReleasedWhenClosed = false; w.contentView = h; w.orderFront(nil)
    try? await Task.sleep(for: .seconds(1)); foto(h, ".folha.png"); w.close()
    let antes = e.projeto, ids = e.trilhasGravadasDeFala
    diz("trilhas sugeridas", !ids.isEmpty, "\(ids.count)")
    e.escreverFala(trilhas: ids, lingua: lg, nomes: "", voz: voz); await e.tarefaFala?.value
    let ts = e.projeto.narracoes.filter { $0.trecho == true }
    diz("trechos", !ts.isEmpty, e.mensagem ?? "")
    for n in ts { FileHandle.standardError.write(String(format: "   %6.2f cabe %5.2f fala ~%5.2f  %@\n", n.inicio, e.projeto.cabe(n) ?? -1, n.estimativa, n.texto).data(using: .utf8)!) }
    diz("o som gravado continua até gerar", ts.allSatisfy { e.projeto.ouveOriginal($0) })
    diz("em ordem e sem cavalgar", zip(ts, ts.dropFirst()).allSatisfy { $0.inicio < $1.inicio })
    try? await Task.sleep(for: .seconds(2.5)); if let v = e.janelaRoteiro?.contentView { foto(v, ".roteiro.png") }
    e.desfazerUltima(); diz("desfazer", e.projeto == antes); e.refazerUltima()
    guard modo == "voz", ts.count > 1 else { return }
    e.editarNarracao(ts[1].id, texto: true) { $0.texto = amb["ESTUDIO_TEXTO"] ?? "Este trecho agora diz outra coisa." }; e.terminarArraste()
    e.narrar(ts.map(\.id), tomadas: 1); await e.tarefaNarracao?.value
    let ps = e.projeto.narracoes.filter { $0.trecho == true }, cs = e.projeto.trilhas.flatMap(\.clipes)
    diz("todas geradas", ps.allSatisfy { !$0.falta }, e.mensagem ?? "")
    for n in ps { if let s = cs.first(where: { $0.id == n.som }) { FileHandle.standardError.write(String(format: "   %6.2f-%6.2f passa %.2f  %@\n", s.inicio, s.fim, e.projeto.passa(n), n.duvida ?? "").data(using: .utf8)!) } }
    diz("cada uma no lugar", zip(ts, ps).allSatisfy { a, b in cs.first { $0.id == b.som }.map { abs($0.inicio - a.inicio) < 0.01 } ?? false })
    diz("som gravado mudo", ps.allSatisfy { !e.projeto.ouveOriginal($0) })
    let l = e.projeto.legendas.first { $0.lingua.hasPrefix(lg) }?.itens ?? []
    diz("legendas novas, sem repetir", !l.isEmpty && zip(l, l.dropFirst()).allSatisfy { $0.fim <= $1.inicio + 0.01 }, "\(l.count)")
    await e.remontagem?.value; diz("remonta", e.erroMontagem == nil)
    try? await Task.sleep(for: .seconds(1)); if let v = e.janelaRoteiro?.contentView { foto(v, ".pronto.png") }
    if let g = amb["ESTUDIO_GUARDA"] { try? e.projeto.gravar(URL(fileURLWithPath: g)) }
}
