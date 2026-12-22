import AppKit
import EstudioCore

/// ESTUDIO_ANIMA=deck.pptx num projeto vazio em pasta: importa, narra (ESTUDIO_NARRA_N=slides), anima, muda, desfaz, salva e confere.
@MainActor func testarAnimacao(_ e: Estado, _ deck: String) async {
    let amb = ProcessInfo.processInfo.environment, fm = FileManager.default
    func diz(_ n: String, _ ok: Bool, _ x: String = "") { print("\(ok ? "ok  " : "FALHA") \(n)\(x.isEmpty ? "" : " — \(x)")") }
    func foto(_ w: NSWindow?, _ s: String) { if let v = w?.contentView, let f = amb["ESTUDIO_CAPTURA"], let r = v.bitmapImageRepForCachingDisplay(in: v.bounds) { v.cacheDisplay(in: v.bounds, to: r); try? r.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: f + s)) } }
    if e.imagensDoRoteiro.isEmpty { e.importarApresentacao(URL(fileURLWithPath: deck)); await e.tarefaNarracao?.value }
    else { e.mudar { p in for i in p.trilhas.indices { for j in p.trilhas[i].clipes.indices { p.trilhas[i].clipes[j].animacao = nil } } } }
    let nums = (amb["ESTUDIO_NARRA_N"] ?? "").split(separator: ",").compactMap { Int($0) }
    if !nums.isEmpty {
        let v = e.imagensDoRoteiro, fica = Set(nums.map { v[$0 - 1].id })
        e.mudar { p in
            for i in p.trilhas.indices { p.trilhas[i].clipes.removeAll { !fica.contains($0.id) }; var x = 0.0; for j in p.trilhas[i].clipes.indices { p.trilhas[i].clipes[j].inicio = x; x += p.trilhas[i].clipes[j].duracao } }
            p.narracoes.removeAll { !fica.contains($0.clipe ?? "") }
        }
        if amb["ESTUDIO_VOZ"] != nil { e.narrar(e.projeto.narracoes.map(\.id), tomadas: 1); await e.tarefaNarracao?.value; diz("voz", e.projeto.narracoes.allSatisfy { !$0.falta && $0.tempos != nil }, e.mensagem ?? "") }
    }
    let t0 = Date(), v = e.imagensDoRoteiro, base = e.projeto
    e.animar([v[0].id]); await e.tarefaNarracao?.value; diz("um slide só", e.imagensDoRoteiro.dropFirst().allSatisfy { $0.animacao == nil }, e.mensagem ?? "-")
    e.animar(v.map(\.id)); await e.tarefaNarracao?.value
    let com = e.imagensDoRoteiro.filter { $0.animacao != nil }
    diz("todos", com.count > 0, String(format: "%.0f s, %d de %d; ", Date().timeIntervalSince(t0), com.count, v.count) + (e.mensagem ?? ""))
    for (k, c) in e.imagensDoRoteiro.enumerated() { if let a = c.animacao { let ps = e.projeto.narracao(doClipe: c).map { Projeto.palavras($0.texto) } ?? []
        print("   \(k + 1) \(c.rotulo.prefix(40)): " + zip(a.passos, e.projeto.instantes(c)).map { p, t in String(format: "%.1f", t - c.inicio) + " \(p.nome.prefix(18))→\(Projeto.achar(p, ps).map { ps[$0.palavra] } ?? "-")\(p.bolinha ? "•" : "")" }.joined(separator: " | ")) } }
    let ps = com.flatMap { $0.animacao!.passos }
    diz("fundos prontos", ps.filter(\.aparece).allSatisfy { $0.fundo != nil && fm.fileExists(atPath: Projeto.url($0.fundo!, pasta: e.pasta).path) }, "\(ps.filter { $0.aparece && $0.fundo == nil }.count) sem fundo de \(ps.count)")
    e.desfazerUltima(); e.desfazerUltima(); diz("dois desfazer", e.projeto.trilhas == base.trilhas); e.refazerUltima(); e.refazerUltima()
    guard let c = e.imagensDoRoteiro.max(by: { ($0.animacao?.passos.count ?? 0) < ($1.animacao?.passos.count ?? 0) }), let a = c.animacao else { return }
    e.abrirAnimacao(c.id); try? await Task.sleep(for: .seconds(2)); foto(e.janelaAnimacao, ".anim.png")
    // mudar a palavra e uma área à mão
    if let n = e.projeto.narracao(doClipe: c) {
        let pal = Projeto.palavras(n.texto)
        e.mudarAnimacao(c.id) { Projeto.prender(&$0.passos[0], pal.count - 2, pal) }
        for _ in 0..<60 where e.projeto.fundosVelhos(e.clipe(c.id)!) { try? await Task.sleep(for: .milliseconds(250)) }
        diz("refaz os fundos", !e.projeto.fundosVelhos(e.clipe(c.id)!))
        diz("outra palavra", n.falta ? (e.clipe(c.id)!.inicio...e.clipe(c.id)!.fim).contains(e.projeto.instantes(e.clipe(c.id)!)[0]) : abs(e.projeto.instantes(e.clipe(c.id)!)[0] - e.projeto.tempos(n)[pal.count - 2]) < 0.35)
        e.desfazerUltima()
        e.editarNarracao(n.id) { $0.texto = "Bom dia a todos. " + $0.texto }; let i = Projeto.achar(e.clipe(c.id)!.animacao!.passos[1], Projeto.palavras("Bom dia a todos. " + n.texto))!, i0 = Projeto.achar(a.passos[1], pal)!
        diz("texto mudou: acha de novo", i.certo && i.palavra == i0.palavra + 4, "\(i0.palavra) → \(i.palavra)"); e.desfazerUltima()
    }
    var m = PassoAnimado(area: Area(x: 0.05, y: 0.02, w: 0.5, h: 0.12)); m.nome = "à mão"; m.segundo = 1
    e.mudarAnimacao(c.id) { $0.passos.append(m) }; for _ in 0..<40 where e.clipe(c.id)?.animacao?.passos.last?.escondidos == nil { try? await Task.sleep(for: .milliseconds(250)) }
    let f = e.clipe(c.id)?.animacao?.passos.last; diz("área à mão", f?.fundo != nil && (f?.lugarFundo?.w ?? 0) > 0.4, f?.fundo ?? "-"); e.desfazerUltima()
    await e.remontagem?.value; diz("remonta", e.erroMontagem == nil, e.erroMontagem ?? "")
    e.salvar(); let j = try? Projeto.abrir(e.pasta.appendingPathComponent("projeto.json")); diz("salva e lê", j?.trilhas == e.projeto.trilhas && (j?.fundosDeAnimacao.allSatisfy { $0.hasPrefix("midias/") } ?? false), "\(j?.fundosDeAnimacao.count ?? 0) imagens")
    if let d = amb["ESTUDIO_DEPOIS"] {
        let antes = Dictionary(e.imagensDoRoteiro.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        e.atualizarSlides(URL(fileURLWithPath: d)); await e.tarefaNarracao?.value; e.aplicarSlides(tirar: true); await e.completando?.value
        let v = e.imagensDoRoteiro, mud = v.filter { c in antes[c.id].map { $0.arquivo != c.arquivo } ?? false }
        diz("atualizar: os outros ficam", v.filter { c in antes[c.id].map { $0.arquivo == c.arquivo } ?? false }.allSatisfy { $0.animacao == antes[$0.id]!.animacao })
        diz("atualizar: os trocados", !mud.isEmpty && mud.allSatisfy { c in (c.animacao?.passos ?? []).allSatisfy { !$0.aparece || $0.fundo != nil } }, mud.map { "\($0.rotulo.prefix(25)): \(antes[$0.id]!.animacao?.passos.count ?? 0) → \($0.animacao?.passos.count ?? 0)" }.joined(separator: "; ") + " " + (e.mensagem ?? ""))
    }
    e.abrirRoteiro(); try? await Task.sleep(for: .seconds(2)); foto(e.janelaRoteiro, ".roteiro2.png")
    print("fim"); fflush(stdout); exit(0)
}
