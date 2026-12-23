import AppKit
import EstudioCore
import SwiftUI

/// ESTUDIO_CARTOES=slides.pptx, com um projeto já analisado: põe, troca e tira a abertura e o fechamento, e corta a aula depois.
@MainActor func testarCartoes(_ e: Estado, _ pptx: URL, _ destino: String) async {
    func ok(_ b: Bool, _ s: String) { print(b ? "ok   \(s)" : "FALHA \(s)") }
    func perto(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 0.002 }
    // guarda e devolve as preferências da pessoa
    let ud = UserDefaults.standard, chaves = ["abertura", "fechamento"].flatMap { t in ["passagem", "duracao", "gesto"].map { "cartao-\(t)-\($0)" } }, tinha = chaves.map { ud.object(forKey: $0) }
    func fim() -> Never { for (k, v) in zip(chaves, tinha) { ud.set(v, forKey: k) }; print("fim"); fflush(stdout); exit(0) }
    chaves.forEach { ud.removeObject(forKey: $0) }

    let m = CartoesEmEdicao(); m.comecar(e)
    ok(m.ab == EscolhaCartao(imagem: nil) && m.fe.passagem == .seco && m.fe.duracao == 4, "começa com o padrão das aulas")
    let h = NSHostingView(rootView: FolhaCartoes(m: m).environmentObject(e).background(Color(nsColor: .windowBackgroundColor)))
    let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 760, height: 520), styleMask: [.titled], backing: .buffered, defer: false)
    w.isReleasedWhenClosed = false; w.contentView = h; w.orderFront(nil)
    func foto(_ f: String) async { try? await Task.sleep(for: .seconds(1)); w.setContentSize(h.fittingSize); try? await Task.sleep(for: .milliseconds(300)); if let r = h.bitmapImageRepForCachingDisplay(in: h.bounds) { h.cacheDisplay(in: h.bounds, to: r); try? r.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: destino + f)) } }
    await foto(".vazia.png")
    let t0 = Date(); await m.ler(pptx).value
    ok(m.ab.imagem != nil && m.fe.imagem != nil && m.ab.imagem != m.fe.imagem, "lê o primeiro e o último slide: \(m.ab.imagem?.lastPathComponent ?? "-"), \(m.fe.imagem?.lastPathComponent ?? "-") \(m.erro ?? "")" + String(format: " em %.0f s", -t0.timeIntervalSinceNow))
    await foto(".cheia.png"); w.close()

    e.abrirLimpeza()
    guard let g = e.gravacao, let a = e.limpandoAgora else { print("FALHA sem gravação analisada"); fim() }
    let p0 = e.projeto, d0 = p0.duracao
    func aula() -> [Clipe] { e.projeto.trilhas.flatMap(\.clipes).filter { $0.arquivo == a } }
    func firme(_ s: String) {
        let cs = aula(), x = e.projeto.cartao(.abertura), y = e.projeto.cartao(.fechamento)
        ok(x.map { $0.inicio == 0 && perto($0.duracao, 4) && perto(cs[0].inicio, 3.5) } ?? false, "abertura no lugar \(s)")
        ok(y.map { perto($0.inicio, cs.map(\.fim).max()!) && perto($0.duracao, 4) } ?? false, "fechamento encostado \(s)")
        ok(zip(cs, cs.dropFirst()).allSatisfy { perto($0.fim, $1.inicio) }, "aula sem buracos \(s)")
    }
    e.legendasDaGravacao(); let l0 = e.projeto.legendas[0].itens[0].inicio
    e.porCartoes(m.ab, m.fe); m.fechar(); firme("ao pôr")
    ok(perto(e.projeto.duracao, d0 + 7.5) && perto(e.projeto.legendas[0].itens[0].inicio, l0 + 3.5), "legendas acompanham; +7,5 s")
    ok(e.projeto.todasAsMidias.filter { $0.contains("slide") }.allSatisfy { FileManager.default.fileExists(atPath: Projeto.url($0, pasta: e.pasta).path) }, "imagens guardadas")
    await e.remontagem?.value; ok(e.erroMontagem == nil, "monta \(e.erroMontagem ?? "")")
    try? e.projeto.gravar(e.pasta.appendingPathComponent("com-cartoes.json"))

    let marcados = Set(g.cortes.map(\.id)); e.decidir(marcados, true); e.aplicarCortes(); firme("depois de \(marcados.count) cortes")
    let c0 = aula()[0], c1 = aula().last!
    let pontas = [Corte(c0.de, c0.de + min(2, c0.duracao / 2), .texto), Corte(c1.de + c1.duracao - min(2, c1.duracao / 2), c1.de + c1.duracao, .texto)]
    let antes = e.projeto.duracao
    e.mudar { $0.cortar(a, pontas.map { $0.inicio...$0.fim }, pasta: e.pasta) }; firme("ao cortar as duas pontas")
    e.mudar { p in for c in pontas { p.devolver(a, c.inicio, c.fim, pasta: e.pasta) } }; firme("ao trazer as pontas de volta")
    ok(abs(e.projeto.duracao - antes) < 0.1, "mesma duração depois de trazer")

    let n = CartoesEmEdicao(); n.comecar(e)
    ok(n.ab.gesto == .aulas && n.fe.passagem == .seco && n.ab.imagem != nil, "reabrir mostra o que está no vídeo")
    let k = e.projeto.trilhas.flatMap(\.clipes).count, da = e.projeto.duracao
    n.ab.duracao = 6; n.ab.gesto = .suave; n.fe.passagem = .fusao; e.porCartoes(n.ab, n.fe)
    let junto = aula().map(\.fim).max()! - e.projeto.cartao(.fechamento)!.inicio      // meio segundo, ou menos se o último clipe for mais curto
    ok(e.projeto.trilhas.flatMap(\.clipes).count == k && perto(aula()[0].inicio, 5.5) && junto > 0.1 && junto <= 0.5 && perto(e.projeto.duracao, da + 2 - junto), "trocar não duplica")
    n.ab.usar = false; n.fe.usar = false; e.porCartoes(n.ab, n.fe)
    ok(e.projeto.cartao(.abertura) == nil && e.projeto.cartao(.fechamento) == nil && perto(aula()[0].inicio, 0), "tirar os dois")
    while e.podeDesfazer { e.desfazerUltima() }
    ok(e.projeto.trilhas == p0.trilhas, "desfazer tudo volta ao começo")
    await e.remontagem?.value; fim()
}
