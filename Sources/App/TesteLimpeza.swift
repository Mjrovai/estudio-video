import AppKit
import EstudioCore

/// Com um projeto já analisado: decide, aplica, desfaz, traz de volta e corta pelo texto.
@MainActor func testarLimpeza(_ e: Estado, _ destino: String) async {
    func ok(_ b: Bool, _ s: String) { print(b ? "ok  \(s)" : "FALHA \(s)") }
    func foto(_ f: String) { if let v = e.janelaLimpeza?.contentView, let r = v.bitmapImageRepForCachingDisplay(in: v.bounds) { v.cacheDisplay(in: v.bounds, to: r); try? r.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: destino + f)) } }
    func dorme(_ s: Double) async { try? await Task.sleep(for: .seconds(s)) }
    /// Clipes da gravação em ordem, encostados e sem repetir trecho do arquivo.
    func inteiro(_ a: String) -> Bool {
        e.projeto.trilhas.allSatisfy { t in let cs = t.clipes.filter { $0.arquivo == a }
            return zip(cs, cs.dropFirst()).allSatisfy { abs($0.fim - $1.inicio) < 0.002 && $1.de >= $0.de + $0.duracao - 0.002 } }
    }
    e.abrirLimpeza(); await dorme(1.5)
    if e.gravacao == nil {      // projeto ainda sem análise: faz pela janela
        foto(".0.png"); e.analisar(lingua: "pt", nomes: "TinyML"); await e.tarefaNarracao?.value; await dorme(1)
        ok(e.gravacao?.palavras.isEmpty == false, "analisar pelo app: \(e.mensagem ?? "-")"); foto(".1.png")
        if let c = e.gravacao?.cortes.first(where: { $0.motivo == .tecnico || $0.motivo == .repeticao }) { e.decidir([c.id], true); await dorme(0.5); foto(".2.png"); e.desfazerUltima() }
        let nova = URL(fileURLWithPath: destino + "-pasta"); e.decidir(Set(e.gravacao!.cortes.map(\.id)), true)
        let n = e.pendentes.count, d = e.projeto.duracao; ok(e.salvar(naPasta: nova) && e.gravacao != nil && e.pendentes.count == n, "salvar na pasta não perde a gravação")
        e.abrir(nova); e.abrirLimpeza(); ok(e.pendentes.count == n && n > 0, "abrir de novo guarda \(n) cortes marcados"); e.aplicarCortes(); ok(e.projeto.duracao < d, "aplicar depois de abrir: \(e.mensagem ?? "-")")
        print("fim"); fflush(stdout); exit(0)
    }
    guard let g = e.gravacao, let a = e.limpandoAgora else { print("FALHA sem gravação analisada"); return }
    let d0 = e.projeto.duracao, p0 = e.projeto
    ok(e.janelaLimpeza != nil && e.pendentes.isEmpty, "abre com \(g.cortes.count) sugestões e nada marcado")
    foto(".1.png")
    let pes = g.cortes.filter { $0.motivo == .pessoal }
    let pausas = g.cortes.filter { $0.motivo == .pausa && !$0.atencao }
    e.decidir(Set(pausas.map(\.id)), true); let previsto = e.soma(e.pendentes)
    ok(e.pendentes.count == pausas.count && e.projeto.duracao == d0, "marcar \(pausas.count) pausas não muda o vídeo")
    e.desfazerUltima(); ok(e.pendentes.isEmpty, "desfazer a marcação"); e.refazerUltima()
    e.aplicarCortes(); await dorme(2)
    ok(abs(d0 - e.projeto.duracao - previsto) < Double(pausas.count) / 25, "aplicar: saíram \(String(format: "%.1f de %.1f", d0 - e.projeto.duracao, previsto)) s")
    ok(inteiro(a), "clipes encostados e em ordem (\(e.projeto.trilhas[0].clipes.count))"); ok(e.pendentes.isEmpty, "nada pendente depois de aplicar")
    let w = g.palavras.filter { p in !pausas.contains { $0.inicio < p.fim - 0.03 && $0.fim > p.inicio + 0.03 } }
    let sumidas = w.filter { e.projeto.naLinha(a, ($0.inicio + $0.fim) / 2) == nil }.count
    ok(sumidas == 0, "nenhuma palavra fora das pausas se perdeu (\(sumidas) de \(w.count))")
    ok(e.erroMontagem == nil && e.player.currentItem.map { abs($0.duration.seconds - e.projeto.duracao) < 0.1 } == true, "o player tem a duração nova")
    // trazer uma de volta e juntar os clipes
    let n = e.projeto.trilhas[0].clipes.count, c = pausas[pausas.count / 2], d1 = e.projeto.duracao
    e.trazer([c]); ok(abs(e.projeto.duracao - d1 - c.duracao) < 0.05 && e.projeto.trilhas[0].clipes.count == n - 1 && inteiro(a), "trazer uma pausa de volta")
    e.desfazerUltima(); e.desfazerUltima()
    ok(e.projeto.duracao == d0 && e.projeto.trilhas == p0.trilhas, "um desfazer traz tudo")
    // pelo texto
    let fr = Limpeza.frases(g.palavras), f = fr[fr.count / 2], d2 = e.projeto.duracao
    e.cortarTexto(f.lowerBound...(f.upperBound - 1)); ok(e.pendentes.filter { $0.motivo == .texto }.count == 1, "cortar uma frase marca o trecho")
    e.decidir(Set(e.pendentes.filter { $0.motivo != .texto }.map(\.id)), nil)
    e.aplicarCortes()
    let fora = g.palavras[f].allSatisfy { e.projeto.naLinha(a, ($0.inicio + $0.fim) / 2) == nil }, fica = [f.lowerBound - 1, f.upperBound].allSatisfy { e.projeto.naLinha(a, (g.palavras[$0].inicio + g.palavras[$0].fim) / 2) != nil }
    ok(fora && fica && e.projeto.duracao < d2, "a frase saiu e as vizinhas ficaram")
    e.manterTexto(f.lowerBound...(f.upperBound - 1)); ok(abs(e.projeto.duracao - d2) < 0.05 && inteiro(a), "manter traz a frase de volta")
    // primeiro e último trecho
    e.trazer([]); let ini = Corte(0, g.palavras[20].inicio, .texto, cortar: true), fim = Corte(g.palavras[g.palavras.count - 20].inicio, d0, .texto, cortar: true)
    e.anotar { $0.gravacoes[0].cortes += [ini, fim] }; e.aplicarCortes()
    ok(abs(e.projeto.duracao - (d2 - ini.duracao - fim.duracao)) < 0.1 && e.projeto.trilhas[0].clipes[0].inicio == 0, "cortar começo e fim")
    e.trazer([ini, fim]); ok(abs(e.projeto.duracao - d2) < 0.05 && inteiro(a) && e.projeto.trilhas[0].clipes.count == 1, "trazer começo e fim de volta (\(e.projeto.trilhas[0].clipes.count) clipe)")
    // tudo marcado, com legendas
    let seguros = g.cortes.filter { !$0.atencao }
    e.decidir(Set(seguros.map(\.id)), true); await dorme(0.8); foto(".2.png")
    e.aplicarCortes(); ok(e.pendentes.isEmpty, "com tudo aplicado, nada pendente (\(e.pendentes.map { "\($0.inicio)–\($0.fim)" }))"); e.legendasDaGravacao(); await dorme(1.5)
    let ls = e.projeto.legendas.first?.itens ?? []
    ok(!ls.isEmpty && zip(ls, ls.dropFirst()).allSatisfy { $0.fim <= $1.inicio + 0.001 } && ls.last!.fim <= e.projeto.duracao + 1, "\(ls.count) legendas do que ficou")
    ok(pes.allSatisfy { e.projeto.cortado(a, $0) }, "trechos pessoais fora (\(pes.count))")
    let q = try? JSONDecoder().decode(Projeto.self, from: JSONEncoder().encode(e.projeto)); ok(q?.gravacoes.first?.cortes == e.gravacao?.cortes && q?.gravacoes.first?.palavras.count == g.palavras.count, "gravar e abrir guarda as decisões")
    await dorme(0.5); foto(".3.png")
    // prévia do corte: toca antes, pula, toca depois e para
    e.desfazerUltima(); e.desfazerUltima(); await dorme(1)
    e.player.isMuted = true
    if let x = pausas.first(where: { $0.inicio > 60 }) {
        e.comoFica(x); await dorme(2); let antes = e.cabeca; await dorme(6.5)
        ok(antes < x.inicio && e.cabeca > x.fim + 2 && e.cabeca < x.fim + 4 && e.player.rate == 0, "Como fica pula o trecho e para (\(String(format: "%.1f → %.1f; corte %.1f–%.1f", antes, e.cabeca, x.inicio, x.fim)))")
    }
    try? e.projeto.gravar(URL(fileURLWithPath: destino + ".json"))
    print("fim"); fflush(stdout); exit(0)
}
