import AppKit
import EstudioCore

/// ESTUDIO_ATUALIZA="v1.pptx|v2.pptx" (modo de captura, pasta de projeto vazia). v2: slide 5 com outro texto, 8 fora, 9 novo, 12 em terceiro, nota do 10 mudada.
@MainActor func testarAtualizar(_ e: Estado, _ v: String) async {
    func diz(_ nome: String, _ ok: Bool, _ extra: String = "") { FileHandle.standardError.write("\(ok ? "ok   " : "FALHA") \(nome) \(extra)\n".data(using: .utf8)!) }
    let ps = v.split(separator: "|").map { URL(fileURLWithPath: String($0)) }, fm = FileManager.default
    e.lerApresentacao(ps[0]); await e.tarefaNarracao?.value; e.janelaRoteiro?.close()
    func slides() -> [Clipe] { e.projeto.trilhas.first { $0.tipo == .video }!.clipes }
    func txt(_ c: String) -> Narracao? { e.projeto.narracoes.first { $0.clipe == c } }
    let o = slides()      // originais 1-8, 10-15
    // vozes de mentira (sem o modelo): um som e uma legenda por slide; mais música, um título, um marcador e um vídeo entre slides
    let som = e.pasta.appendingPathComponent("midias/voz.wav"), wav = ProcessInfo.processInfo.environment["ESTUDIO_WAV"]!
    try? fm.copyItem(at: URL(fileURLWithPath: wav), to: som)
    e.mudar { p in
        if !p.trilhas.contains(where: { $0.nome == "Narração" }) { p.trilhas.append(Trilha(nome: "Narração", tipo: .audio)) }
        let t = p.trilhas.lastIndex { $0.nome == "Narração" }!
        var ls = Legendas(lingua: "es")
        for k in p.narracoes.indices {
            let c = o.first { $0.id == p.narracoes[k].clipe }!, s = Clipe(arquivo: "midias/voz.wav", inicio: c.inicio + 0.3, duracao: 2), l = Legenda(inicio: c.inicio + 0.3, fim: c.inicio + 2, texto: "voz de \(c.nome!)")
            p.trilhas[t].clipes.append(s); ls.itens.append(l); p.narracoes[k].som = s.id; p.narracoes[k].legendas = [l.id]; p.narracoes[k].gerado = p.narracoes[k].assinatura
        }
        p.legendas = [ls]
        p.trilhas.append(Trilha(nome: "Fundo", tipo: .audio, clipes: [Clipe(arquivo: "midias/voz.wav", inicio: 0, duracao: 30), Clipe(arquivo: "midias/voz.wav", inicio: o[9].inicio + 1, duracao: 1, nome: "efeito")]))
        var a = Titulo(); a.texto = "no 7"; a.inicio = o[6].inicio + 1; a.fim = a.inicio + 2; var b = Titulo(); b.texto = "no 8"; b.inicio = o[7].inicio + 1; b.fim = b.inicio + 2
        p.titulos = [a, b]; p.marcadores = [o[9].inicio + 0.5]
    }
    e.escreverNarracao(clipe: o[3].id, "Texto que eu mudei à mão no quarto slide.")
    let limpo = ProcessInfo.processInfo.environment["ESTUDIO_SEM_ID"] != nil
    if limpo { e.mudar { p in for i in p.trilhas.indices { for j in p.trilhas[i].clipes.indices { p.trilhas[i].clipes[j].slide = nil } }; for k in p.narracoes.indices { p.narracoes[k].nota = nil }; p.apresentacao = nil } }
    _ = e.salvar(); let antes = e.projeto

    e.atualizarSlides(ps[0]); await e.tarefaNarracao?.value
    if limpo { diz("iguais: só a nota que difere do meu texto", e.esperaSlides?.plano.mudados == 0 && e.esperaSlides?.plano.novos == 0 && e.esperaSlides?.plano.itens.filter { $0.nota != nil }.count == 1 && e.esperaSlides?.plano.itens.contains { $0.usarNota } == false) }
    else { diz("a mesma apresentação: nada a fazer", e.esperaSlides == nil && e.projeto == antes, e.mensagem ?? "") }
    e.fecharSlides()
    let t0 = Date(); e.atualizarSlides(ps[1]); await e.tarefaNarracao?.value
    guard let s = e.esperaSlides else { diz("plano", false, e.mensagem ?? ""); return }
    let p = s.plano, desc = p.itens.map { i in i.antigo.flatMap { a in o.firstIndex { $0.arquivo == a } }.map { "\($0 < 8 ? $0 + 1 : $0 + 2)\(i.mudou ? "*" : "")" } ?? "novo" }.joined(separator: " ")
    diz("reconhece", desc == "1 2 12 3 4 5* 6 7 novo 10 11 13 14 15" && p.saem.map(\.arquivo) == [o[7].arquivo] && p.foraDeOrdem && !p.estranha, desc + String(format: " · %.1f s", Date().timeIntervalSince(t0)))
    let i10 = p.itens[9]; diz("nota mudada", i10.nota?.contains("NOTA NUEVA") == true && i10.usarNota == !limpo, "usar: \(i10.usarNota)")
    diz("não mexeu no projeto", e.projeto == antes)
    if let c = ProcessInfo.processInfo.environment["ESTUDIO_CAPTURA"], let w = e.janelaSlides?.contentView {
        try? await Task.sleep(for: .seconds(1.5))
        if let rep = w.bitmapImageRepForCachingDisplay(in: w.bounds) { w.cacheDisplay(in: w.bounds, to: rep); try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: c + ".slides.png")) }
    }
    diz("na dúvida, pergunta", limpo ? p.duvidas == 1 && p.itens[8].duvida : p.duvidas == 0, "\(p.duvidas)")
    if limpo { e.aplicarSlides(tirar: true); diz("sem resposta, não aplica", e.projeto == antes && e.esperaSlides != nil); e.esperaSlides?.plano.trocar(p.itens[8].id, para: nil, e.projeto, lingua: "es"); e.esperaSlides?.plano.itens[9].usarNota = true }
    e.aplicarSlides(tirar: true)
    let n = slides(), q = e.projeto
    diz("aplicado", n.count == 14, e.mensagem ?? "")
    diz("em sequência", zip(n, n.dropFirst()).allSatisfy { abs($0.fim - $1.inicio) < 0.001 } && n[0].inicio == 0 && n.map(\.nome!).enumerated().allSatisfy { $1.hasPrefix("\($0 + 1). ") })
    diz("ordem", n.map(\.id).filter { i in o.contains { $0.id == i } } == [0, 1, 10, 2, 3, 4, 5, 6, 8, 9, 11, 12, 13].map { o[$0].id })
    diz("troca só a imagem do 5", n.filter { c in o.contains { $0.id == c.id && $0.arquivo != c.arquivo } }.map(\.id) == [o[4].id])
    let sons = Dictionary(uniqueKeysWithValues: q.trilhas.flatMap(\.clipes).map { ($0.id, $0) }), itens = Dictionary(uniqueKeysWithValues: q.legendas[0].itens.map { ($0.id, $0) })
    diz("cada voz e legenda com o seu slide", q.narracoes.filter { $0.som != nil }.count == 13 && q.narracoes.filter { $0.som != nil }.allSatisfy { k in
        let c = sons[k.clipe!]!; return abs(sons[k.som!]!.inicio - c.inicio - 0.3) < 0.01 && abs(itens[k.legendas[0]]!.inicio - c.inicio - 0.3) < 0.01 && itens[k.legendas[0]]!.texto == "voz de \(o.first { $0.id == c.id }!.nome!)" },
        "\(q.narracoes.filter { $0.som != nil }.count) vozes")
    diz("a do 8 saiu", !q.narracoes.contains { $0.clipe == o[7].id } && q.legendas[0].itens.count == 13 && !q.titulos.contains { $0.texto == "no 8" })
    diz("meu texto fica", txt(o[3].id)?.texto == "Texto que eu mudei à mão no quarto slide.")
    diz("5 por conferir, voz mantida", txt(o[4].id)?.slideMudou == true && txt(o[4].id)?.falta == false && q.narracoes.filter { $0.slideMudou == true }.count == 1)
    diz("10 com a nota nova, voz por gerar", txt(o[8].id)?.texto.contains("NOTA NUEVA") == true && txt(o[8].id)?.falta == true)
    diz("novo com a sua nota", (txt(n[8].id)?.texto.count ?? 0) > 10 && txt(n[8].id)?.falta == true && txt(n[8].id)?.lingua == "es", String((txt(n[8].id)?.texto ?? "").prefix(60)))
    let c7 = n.first { $0.id == o[6].id }!, c11 = n.first { $0.id == o[9].id }!, fundo = q.trilhas.first { $0.nome == "Fundo" }!.clipes
    diz("título, marcador, efeito e música", abs(q.titulos[0].inicio - c7.inicio - 1) < 0.01 && abs(q.marcadores[0] - c11.inicio - 0.5) < 0.01 && fundo.contains { $0.nome == "efeito" && abs($0.inicio - c11.inicio - 1) < 0.01 } && fundo.contains { $0.inicio == 0 && $0.duracao == 30 })
    diz("arquivos existem", q.todasAsMidias.allSatisfy { fm.fileExists(atPath: Projeto.url($0, pasta: e.pasta).path) } && !fm.fileExists(atPath: s.temp.path))
    e.desfazerUltima(); diz("um desfazer", e.projeto == antes); e.refazerUltima(); diz("refazer", e.projeto == q)
    diz("editar tira a marca", { e.escreverNarracao(clipe: o[4].id, "Novo texto do cinco."); return txt(o[4].id)?.slideMudou == nil }()); e.desfazerUltima()
    diz("salva e lê", e.salvar() && (try? Projeto.abrir(e.url!)) == e.projeto)
    e.atualizarSlides(ps[1]); await e.tarefaNarracao?.value; diz("de novo: nada a fazer", e.esperaSlides == nil, e.mensagem ?? ""); e.fecharSlides()
    // manter o que saiu, e ligar à mão
    e.mudar { $0 = antes }; e.atualizarSlides(ps[1]); await e.tarefaNarracao?.value
    let novo = e.esperaSlides!.plano.itens[8].id; e.esperaSlides!.plano.trocar(novo, para: nil, e.projeto, lingua: "es")
    e.aplicarSlides(tirar: false); diz("manter o que saiu", slides().count == 15 && slides()[8].id == o[7].id && zip(slides(), slides().dropFirst()).allSatisfy { abs($0.fim - $1.inicio) < 0.001 }, "\(slides().firstIndex { $0.id == o[7].id } ?? -1)")
    e.mudar { $0 = antes }; e.atualizarSlides(ps[1]); await e.tarefaNarracao?.value; _ = novo
    let k = e.esperaSlides!.plano.itens[8].id; e.esperaSlides!.plano.trocar(k, para: o[7].arquivo, e.projeto, lingua: "es"); e.esperaSlides!.plano.itens[8].usarNota = false
    e.aplicarSlides(tirar: true); diz("ligar à mão guarda texto e voz", slides().count == 14 && txt(o[7].id)?.som != nil && txt(o[7].id)?.slideMudou == true)
}
