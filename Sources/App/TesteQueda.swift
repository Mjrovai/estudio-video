import EstudioCore
import Foundation

/// ESTUDIO_QUEDA=1: o que está selecionado some do projeto (desfazer, aplicar cortes, apagar) com o painel da direita aberto.
@MainActor func testarQueda(_ e: Estado) async {
    func passo() async { try? await Task.sleep(for: .milliseconds(400)) }
    let v = e.projeto.trilhas.firstIndex { $0.tipo == .video }!
    e.abrirLimpeza()
    guard let g = e.gravacao else { print("FALHA sem análise"); exit(1) }
    for volta in 1...3 {
        e.decidir(Set(g.cortes.map(\.id)), true); e.aplicarCortes(); await passo()
        e.selecao = e.projeto.trilhas[v].clipes.last?.id; await passo()
        e.desfazerUltima(); await passo()
        e.refazerUltima(); await passo()
        e.selecao = e.projeto.trilhas[v].clipes.last?.id; await passo()
        e.apagarSelecao(); await passo(); e.desfazerUltima(); await passo()
        e.desfazerUltima(); e.desfazerUltima(); await passo()
        print("ok cortes, volta \(volta)")
    }
    e.novoTitulo(.abertura); await passo(); e.desfazerUltima(); await passo(); print("ok título")
    e.legendasDaGravacao(); await passo()
    e.legendaSel = e.projeto.legendas.first?.itens.last?.id; await passo(); e.desfazerUltima(); await passo(); print("ok legenda")
    print("fim"); exit(0)
}

/// ESTUDIO_COPIA=cai: analisa marcações, espera a cópia automática e derruba o app. =volta: recupera e confere.
@MainActor func testarCopia(_ e: Estado, _ fase: String) async {
    func diz(_ n: String, _ ok: Bool, _ x: String = "") { print(ok ? "ok  " : "FALHA", n, x) }
    if fase == "cai" {
        diz("sem mudança, sem cópia", e.arquivoCopia == nil)
        e.abrirLimpeza(); let cs = e.gravacao!.cortes
        e.decidir(Set(cs.map(\.id)), true); e.aplicarCortes(); e.selecao = nil
        try? await Task.sleep(for: .seconds(3))
        diz("cópia gravada", e.arquivoCopia != nil, "\(e.projeto.trilhas.flatMap(\.clipes).count) clipes")
        fflush(stdout); abort()
    }
    let d = Copia.deixadas(); diz("achou a cópia", d.count == 1)
    guard let (f, c) = d.first else { exit(1) }
    let salvo = try? Data(contentsOf: c.url!)
    e.recuperar(f, c); try? await Task.sleep(for: .seconds(3))
    diz("voltou tudo", e.projeto == c.projeto && e.modificado && (e.gravacao ?? e.projeto.gravacoes.first)?.cortes.contains { $0.cortar == true } == true, "\(e.projeto.trilhas.flatMap(\.clipes).count) clipes, \(e.projeto.gravacoes.first?.palavras.count ?? 0) palavras")
    diz("projeto salvo não mudou", salvo != nil && salvo == (try? Data(contentsOf: c.url!)))
    diz("salvar apaga a cópia", { e.modificado = false; return !FileManager.default.fileExists(atPath: f.path) }())
    print("fim"); exit(0)
}
