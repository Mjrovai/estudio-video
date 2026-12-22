import AppKit
import EstudioCore

/// ESTUDIO_SLIDES=arquivo.pptx (modo de captura): importa a apresentação e narra dois slides encurtados.
@MainActor func testarSlides(_ e: Estado, _ u: URL) async {
    func diz(_ nome: String, _ ok: Bool, _ extra: String = "") { FileHandle.standardError.write("\(ok ? "ok   " : "FALHA") \(nome) \(extra)\n".data(using: .utf8)!) }
    let t0 = Date(); e.lerApresentacao(u); await e.tarefaNarracao?.value
    let v = e.projeto.trilhas.first { $0.tipo == .video }!.clipes, ns = e.projeto.narracoes
    diz("importar", !v.isEmpty, String(format: "%d slides, %d com notas, língua %@, %.1f s; ", v.count, ns.count, ns.first?.lingua ?? "-", Date().timeIntervalSince(t0)) + (e.mensagem ?? ""))
    guard ns.count > 2 else { return }
    diz("cada nota no seu slide", ns.allSatisfy { n in v.contains { $0.id == n.clipe } } && Set(ns.compactMap(\.clipe)).count == ns.count)
    diz("em sequência", zip(v, v.dropFirst()).allSatisfy { abs($0.fim - $1.inicio) < 0.001 })
    diz("janela do roteiro", e.janelaRoteiro?.isVisible == true)
    diz("tudo por confirmar", ns.allSatisfy(\.falta))
    // dois slides: um texto comprido, depois o mesmo mais curto
    func corta(_ s: String, _ n: Int) -> String { s.components(separatedBy: ". ").prefix(n).joined(separator: ". ") + "." }
    let a = ns[0], b = ns[1], longo = corta(a.texto, 2)
    e.escreverNarracao(clipe: a.clipe!, longo); e.escreverNarracao(clipe: b.clipe!, corta(b.texto, 1))
    let antes = e.projeto, t1 = Date()
    e.narrar([a.id, b.id], tomadas: 1); await e.tarefaNarracao?.value
    func c(_ id: String?) -> Clipe { e.projeto.trilhas.flatMap(\.clipes).first { $0.id == id }! }
    func n(_ id: String) -> Narracao { e.projeto.narracoes.first { $0.id == id }! }
    diz("gerar dois slides", !n(a.id).falta && !n(b.id).falta, String(format: "%.1f s de fala em %.1f s; ", c(n(a.id).som).duracao + c(n(b.id).som).duracao, Date().timeIntervalSince(t1)) + (e.mensagem ?? ""))
    if n(a.id).falta || n(b.id).falta { return }
    diz("cada fala no seu slide", [a, b].allSatisfy { let s = c(n($0.id).som), f = c($0.clipe); return abs(s.inicio - f.inicio - 0.3) < 0.01 && s.fim <= f.fim })
    diz("legendas", e.projeto.legendas.first.map { $0.lingua == a.lingua && $0.itens.count > 1 } ?? false, e.projeto.legendas.first?.itens.map(\.texto).joined(separator: " | ").replacingOccurrences(of: "\n", with: " / ") ?? "")
    let w = e.projeto.trilhas.first { $0.tipo == .video }!.clipes
    diz("slides continuam em sequência", zip(w, w.dropFirst()).allSatisfy { abs($0.fim - $1.inicio) < 0.001 })
    let d1 = c(a.clipe).duracao, comVoz = e.projeto
    e.desfazerUltima(); diz("um desfazer para o lote", e.projeto == antes); e.refazerUltima(); diz("refazer", e.projeto == comVoz)
    e.escreverNarracao(clipe: a.clipe!, corta(longo, 1)); e.narrar([a.id], tomadas: 1); await e.tarefaNarracao?.value
    let w2 = e.projeto.trilhas.first { $0.tipo == .video }!.clipes
    diz("texto mais curto encurta o slide", c(a.clipe).duracao < d1 && c(a.clipe).duracao >= 4.99 && zip(w2, w2.dropFirst()).allSatisfy { abs($0.fim - $1.inicio) < 0.001 }, String(format: "%.2f → %.2f s", d1, c(a.clipe).duracao))
    if ProcessInfo.processInfo.environment["ESTUDIO_TUDO"] != nil {   // o que falta, em 3 tomadas
        for x in e.projeto.narracoes where x.falta { e.escreverNarracao(clipe: x.clipe!, corta(x.texto, 2)) }
        let f = e.projeto.narracoes.filter(\.falta), t2 = Date(), prev = Roteiro.espera(f, 3)
        e.narrar(f.map(\.id)); await e.tarefaNarracao?.value
        diz("gerar o resto", e.projeto.narracoes.allSatisfy { !$0.falta }, String(format: "previsto %.0f s, levou %.0f s; ", prev, Date().timeIntervalSince(t2)) + (e.mensagem ?? ""))
    }
    // salvar numa pasta leva imagens e vozes
    if let s = ProcessInfo.processInfo.environment["ESTUDIO_GUARDA"] {
        let nova = URL(fileURLWithPath: s)
        do { let j = try PastaProjeto.juntar(e.projeto, de: e.pasta, em: nova); try PastaProjeto.gravar(j.projeto, em: nova); diz("juntar numa pasta", j.faltam.isEmpty, "\(j.copiadas) arquivos") } catch { diz("juntar numa pasta", false, "\(error)") }
    }
    // desmarcar todos e gerar só um
    if ProcessInfo.processInfo.environment["ESTUDIO_UM"] != nil {
        e.semNarrar = Set(e.projeto.narracoes.map(\.id)); let x = e.projeto.narracoes[2]
        e.escreverNarracao(clipe: x.clipe!, corta(x.texto, 1)); let outros = e.projeto.narracoes.filter { $0.id != x.id && $0.falta }.count
        e.narrar([x.id], tomadas: 1); await e.tarefaNarracao?.value
        diz("gerar só um", !n(x.id).falta && e.projeto.narracoes.filter(\.falta).count == outros, "\(outros) continuam por gerar")
    }
    e.selecao = nil; try? await Task.sleep(for: .seconds(1))
}
