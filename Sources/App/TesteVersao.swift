import AppKit
import EstudioCore
import SwiftUI

/// ESTUDIO_VERSAO=en (modo de captura): narra dois slides, põe um título e uma legenda, e cria a versão noutra língua.
@MainActor func testarVersao(_ e: Estado, _ para: String) async {
    func diz(_ nome: String, _ ok: Bool, _ extra: String = "") { FileHandle.standardError.write("\(ok ? "ok   " : "FALHA") \(nome) \(extra)\n".data(using: .utf8)!) }
    let velho = e.url!, fm = FileManager.default, antesDisco = try? Data(contentsOf: velho)
    let a = await Assistente.disponiveis().first!, de = e.linguaDoRascunho
    e.mudar { p in
        var t = Titulo(); t.texto = "Bem-vindos à aula"; t.apoio = "Marcelo Rovai\nUNIFEI"; p.titulos = [t]
        p.legendas.append(Legendas(lingua: "it", itens: [Legenda(inicio: 0.5, fim: 1.5, texto: "Ciao a tutti")]))   // por cima da fala 1: tem de sair
        p.legendaQueimada = de
    }
    let sujo = e.projeto, d = e.lugarDaVersao("Versao " + para)
    if let f = ProcessInfo.processInfo.environment["ESTUDIO_CAPTURA"] {
        let h = NSHostingView(rootView: FolhaVersao().environmentObject(e).background(Color(nsColor: .windowBackgroundColor))); h.frame = NSRect(x: 0, y: 0, width: 480, height: 420)
        let w = NSWindow(contentRect: h.frame, styleMask: [.titled], backing: .buffered, defer: false); w.isReleasedWhenClosed = false; w.contentView = h; w.orderFront(nil)
        try? await Task.sleep(for: .seconds(1.5))
        if let rep = h.bitmapImageRepForCachingDisplay(in: h.bounds) { h.cacheDisplay(in: h.bounds, to: rep); try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: f + ".versao.png")) }
        w.close()
    }
    // cancelar não deixa nada
    e.criarVersao(para: para, nome: d.lastPathComponent, titulos: true, com: a); try? await Task.sleep(for: .milliseconds(500)); e.tarefaNarracao?.cancel(); await e.tarefaNarracao?.value
    let restos = (try? fm.contentsOfDirectory(atPath: d.deletingLastPathComponent().path))?.filter { $0.contains("Versao") } ?? []
    diz("cancelar não cria nada", restos.isEmpty && e.projeto == sujo && e.url == velho, "\(restos) \(e.mensagem ?? "")")
    // com mudanças por salvar: cria, mas não fecha o original
    e.criarVersao(para: para, nome: d.lastPathComponent, titulos: true, com: a); await e.tarefaNarracao?.value
    diz("não fecha o original com mudanças", e.url == velho && e.modificado && fm.fileExists(atPath: d.path), e.mensagem ?? "")
    diz("não troca pasta que existe", { e.criarVersao(para: para, nome: d.lastPathComponent, titulos: true, com: a); return e.tarefaNarracao == nil }())
    diz("original no disco não mudou", (try? Data(contentsOf: velho)) == antesDisco)
    _ = e.salvar(); let salvo = try? Data(contentsOf: velho), vozes = e.projeto.narracoes.compactMap(\.som).count
    let d2 = e.lugarDaVersao("Versao2 " + para), t0 = Date()
    e.criarVersao(para: para, nome: d2.lastPathComponent, titulos: true, com: a); await e.tarefaNarracao?.value
    diz("cria e abre a versão", e.url?.deletingLastPathComponent().lastPathComponent == d2.lastPathComponent && !e.modificado && (e.mensagem ?? "").contains("Versão em"), String(format: "%.0f s; ", Date().timeIntervalSince(t0)) + (e.mensagem ?? ""))
    diz("original intacto", (try? Data(contentsOf: velho)) == salvo)
    let p = e.projeto
    diz("tinha \(vozes) vozes; a versão começa sem", vozes > 0 && p.narracoes.allSatisfy { $0.som == nil && $0.lingua == para && ($0.falta || $0.vazia) } && !p.midias.contains { $0.contains("narracao-") })
    diz("textos na língua", p.narracoes.allSatisfy { (Rascunho.lingua(de: $0.texto) ?? para) == para } && p.narracoes.filter { !$0.vazia }.allSatisfy { $0.rascunho == true || $0.texto.count < 30 })
    diz("título", p.titulos[0].texto != "Bem-vindos à aula" && p.titulos[0].apoio == "Marcelo Rovai\nUNIFEI", "\(p.titulos[0].texto) / \(p.titulos[0].apoio)")
    diz("legendas antigas fora", !p.legendas.contains { $0.lingua == de || $0.lingua == "it" } && p.legendaQueimada == para)
    diz("mídias na pasta", p.todasAsMidias.allSatisfy { $0.hasPrefix("midias/") && fm.fileExists(atPath: d2.appendingPathComponent($0).path) }, "\(p.todasAsMidias.count)")
    diz("mesmos slides", p.trilhas[0].clipes.map(\.id) == sujo.trilhas[0].clipes.map(\.id))
    let dois = Array(p.narracoes.filter { !$0.vazia }.prefix(2).map(\.id)); e.narrar(dois, tomadas: 1); await e.tarefaNarracao?.value
    let v = e.projeto.trilhas.first { $0.tipo == .video }!.clipes
    diz("gerar a voz nova", e.projeto.narracoes.filter { dois.contains($0.id) }.allSatisfy { !$0.falta } && zip(v, v.dropFirst()).allSatisfy { abs($0.fim - $1.inicio) < 0.001 }, e.mensagem ?? "")
    diz("legendas novas", e.projeto.legendas.map(\.lingua) == [para], e.projeto.legendas.first?.itens.map(\.texto).joined(separator: " | ").replacingOccurrences(of: "\n", with: " / ") ?? "")
    diz("salvar", e.salvar() && fm.fileExists(atPath: d2.appendingPathComponent("legendas/\(d2.lastPathComponent).\(para).srt").path))
}
