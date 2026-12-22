import AppKit
import EstudioCore
import SwiftUI

/// ESTUDIO_RASCUNHO=apresentação sem notas (modo de captura): a IA escreve, a pessoa mexe, desfaz.
@MainActor func testarRascunho(_ e: Estado, _ u: URL, lingua: String) async {
    func diz(_ nome: String, _ ok: Bool, _ extra: String = "") { FileHandle.standardError.write("\(ok ? "ok   " : "FALHA") \(nome) \(extra)\n".data(using: .utf8)!) }
    func t(_ id: String) -> String { e.projeto.narracoes.first { $0.clipe == id }?.texto ?? "" }
    func r(_ id: String) -> Bool { e.projeto.narracoes.first { $0.clipe == id }?.rascunho == true }
    let d = UserDefaults.standard, guardado = ["rascunhoTamanho", "rascunhoOrientacao", "rascunhoModelo"].map { ($0, d.object(forKey: $0)) }
    defer { for (k, v) in guardado { d.set(v, forKey: k) } }
    for (k, _) in guardado { d.removeObject(forKey: k) }
    e.lerApresentacao(u); await e.tarefaNarracao?.value
    let v = e.imagensDoRoteiro
    diz("importar sem notas", !v.isEmpty && e.projeto.narracoes.isEmpty && e.semTexto.count == v.count, "\(v.count) slides; \(e.mensagem ?? "")")
    diz("língua pelo texto do slide", e.linguaDoRascunho == lingua, e.linguaDoRascunho)
    if let l = ProcessInfo.processInfo.environment["ESTUDIO_NARRA_EM"] { e.projeto.lingua = l }
    let lingua = e.linguaDoRascunho
    if let f = ProcessInfo.processInfo.environment["ESTUDIO_CAPTURA"] {
        let h = NSHostingView(rootView: OpcoesRascunho(fechar: {}).environmentObject(e).background(Color(nsColor: .windowBackgroundColor)))
        h.frame = NSRect(x: 0, y: 0, width: 420, height: 380)
        let w = NSWindow(contentRect: h.frame, styleMask: [.titled], backing: .buffered, defer: false); w.isReleasedWhenClosed = false; w.contentView = h; w.orderFront(nil)
        try? await Task.sleep(for: .seconds(1.5))
        if let rep = h.bitmapImageRepForCachingDisplay(in: h.bounds) { h.cacheDisplay(in: h.bounds, to: rep); try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: f + ".opcoes.png")) }
        w.close()
    }
    // a pessoa já escreveu o 2, e escreve o 5 enquanto o modelo trabalha
    e.escreverNarracao(clipe: v[1].id, "Texto meu."); e.edicaoTexto = nil
    let antes = e.projeto, t0 = Date()
    let digita = Task { @MainActor in while t(v[2].id).isEmpty { try? await Task.sleep(for: .milliseconds(30)) }; e.escreverNarracao(clipe: v[4].id, "Outro meu.") }
    e.rascunhar(e.semTexto.map(\.id)); await e.tarefaNarracao?.value; await digita.value
    diz("escrever todos", e.semTexto.isEmpty, String(format: "%d textos em %.0f s; ", e.projeto.narracoes.count, Date().timeIntervalSince(t0)) + (e.mensagem ?? ""))
    diz("não mexe no que é meu", t(v[1].id) == "Texto meu." && t(v[4].id) == "Outro meu." && !r(v[1].id) && !r(v[4].id))
    diz("marcados por revisar", v.indices.filter { $0 != 1 && $0 != 4 }.allSatisfy { r(v[$0].id) })
    diz("tudo por gerar", e.projeto.narracoes.allSatisfy(\.falta) && e.projeto.narracoes.allSatisfy { $0.lingua == lingua })
    let outra = e.projeto.narracoes.filter { $0.rascunho == true && Apresentacao.lingua($0.texto) != lingua }
    diz("língua de cada texto", outra.isEmpty, outra.map(\.texto).joined(separator: " // "))
    let lixo = e.projeto.narracoes.filter { $0.texto.range(of: #"[\[\]*#`_<>]|https?:"#, options: .regularExpression) != nil }
    diz("só texto falado", lixo.isEmpty, lixo.map(\.texto).joined(separator: " // "))
    let pal = e.projeto.narracoes.filter { $0.rascunho == true }.map { $0.texto.split(separator: " ").count }
    diz("tamanho", pal.allSatisfy { $0 < 110 }, "de \(pal.min()!) a \(pal.max()!) palavras, média \(pal.reduce(0, +) / pal.count); a maior: \(e.projeto.narracoes.filter { $0.rascunho == true }.map(\.texto).max { $0.count < $1.count } ?? "")")
    let cheio = e.projeto
    e.desfazerUltima(); e.desfazerUltima(); e.desfazerUltima()
    diz("três desfazer (IA, meu, IA)", e.projeto == antes); e.refazerUltima(); e.refazerUltima(); e.refazerUltima()
    diz("refazer", e.projeto == cheio)
    let velho = t(v[5].id); e.rascunhar([v[5].id], outra: true); await e.tarefaNarracao?.value
    diz("outra versão", t(v[5].id) != velho && r(v[5].id), "\n   antes: \(velho)\n   agora: \(t(v[5].id))")
    e.escreverNarracao(clipe: v[5].id, t(v[5].id) + " Fim.")
    diz("editar tira a marca", !r(v[5].id)); e.desfazerUltima(); diz("desfazer devolve a marca", r(v[5].id))
    let n = e.projeto.narracoes.count; e.rascunhar(v.map(\.id)); await e.tarefaNarracao?.value
    diz("de novo não troca nada", e.projeto.narracoes.count == n && t(v[1].id) == "Texto meu.")
    // não gostou: muda a orientação e refaz os rascunhos; depois tudo
    let ruim = e.projeto, meus = [v[1].id, v[4].id].map(t), crus = e.rascunhosDaIA.map(\.id)
    if let f = ProcessInfo.processInfo.environment["ESTUDIO_CAPTURA"] {
        let h = NSHostingView(rootView: OpcoesRascunho(fechar: {}).environmentObject(e).background(Color(nsColor: .windowBackgroundColor)))
        h.frame = NSRect(x: 0, y: 0, width: 420, height: 440)
        let w = NSWindow(contentRect: h.frame, styleMask: [.titled], backing: .buffered, defer: false); w.isReleasedWhenClosed = false; w.contentView = h; w.orderFront(nil)
        try? await Task.sleep(for: .seconds(1.5))
        if let rep = h.bitmapImageRepForCachingDisplay(in: h.bounds) { h.cacheDisplay(in: h.bounds, to: rep); try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: f + ".refazer.png")) }
        if let c = e.janelaRoteiro?.contentView, let rep = c.bitmapImageRepForCachingDisplay(in: c.bounds) { c.cacheDisplay(in: c.bounds, to: rep); try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: f + ".rot.png")) }
        w.close()
    }
    d.set("curta", forKey: "rascunhoTamanho")
    let parte = Array(crus.prefix(12)), pal0 = parte.map { t($0).count }.reduce(0, +)
    e.rascunhar(parte, refazer: true); await e.tarefaNarracao?.value
    diz("refazer os rascunhos", parte.allSatisfy { i in t(i) != ruim.narracoes.first { $0.clipe == i }?.texto && r(i) } && [v[1].id, v[4].id].map(t) == meus, "\(pal0) → \(parte.map { t($0).count }.reduce(0, +)) letras (pedi mais curto)")
    diz("os outros ficam", crus.dropFirst(12).allSatisfy { i in t(i) == ruim.narracoes.first { $0.clipe == i }?.texto })
    e.desfazerUltima(); diz("um desfazer para o refazer", e.projeto == ruim)
    e.rascunhar([v[1].id, v[2].id], refazer: true); await e.tarefaNarracao?.value
    diz("refazer também o meu, se pedido", t(v[1].id) != "Texto meu." && r(v[1].id)); e.desfazerUltima(); diz("e desfazer", e.projeto == ruim)
    let j = try? JSONDecoder().decode(Projeto.self, from: JSONEncoder().encode(e.projeto)); diz("salva e lê a marca", j == e.projeto)
    e.mudar { $0.narracoes.removeAll { $0.clipe == v[3].id || $0.clipe == v[6].id } }
    e.rascunhar([v[3].id, v[6].id]); try? await Task.sleep(for: .milliseconds(200)); e.tarefaNarracao?.cancel(); await e.tarefaNarracao?.value
    diz("parar", e.narrando == nil && t(v[6].id).isEmpty, e.mensagem ?? "-")
    for (i, c) in v.enumerated() where i < 14 { FileHandle.standardError.write("[\(c.nome ?? "")] \(t(c.id))\n".data(using: .utf8)!) }
}

/// ESTUDIO_TRADUZTEXTOS=apresentação com notas (modo de captura): narrar noutra língua que não a das notas.
@MainActor func testarTraducaoDosTextos(_ e: Estado, _ u: URL) async {
    func diz(_ nome: String, _ ok: Bool, _ extra: String = "") { FileHandle.standardError.write("\(ok ? "ok   " : "FALHA") \(nome) \(extra)\n".data(using: .utf8)!) }
    e.lerApresentacao(u); await e.tarefaNarracao?.value
    guard let l0 = e.projeto.lingua else { diz("língua", false); return }
    let para = l0 == "pt" ? "en" : "pt"
    diz("na língua das notas, sem aviso", e.textosNoutraLingua.isEmpty, "\(l0); \(e.textosNoutraLingua.map(\.texto).prefix(3))")
    e.mudar { $0.narracoes.removeLast(max(0, $0.narracoes.count - 12)); $0.narracoes[1].texto = "[pausa 2] " + $0.narracoes[1].texto }
    let ns = e.projeto.narracoes; e.narrarEm(para)
    let fora = e.textosNoutraLingua.count
    diz("aviso ao trocar", fora > 8 && e.projeto.narracoes.allSatisfy { $0.lingua == para && Voz.com($0.voz)!.idiomas.contains(para) } && e.projeto.narracoes.map(\.texto) == ns.map(\.texto), "\(fora) de \(ns.count)")
    try? await Task.sleep(for: .seconds(1))
    if let v = e.janelaRoteiro?.contentView, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds), let f = ProcessInfo.processInfo.environment["ESTUDIO_CAPTURA"] { v.cacheDisplay(in: v.bounds, to: rep); try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: f + ".aviso.png")) }
    let antes = e.projeto, t0 = Date()
    e.traduzirTextos(); await e.tarefaNarracao?.value
    diz("traduzir", e.textosNoutraLingua.isEmpty, String(format: "%.0f s; ", Date().timeIntervalSince(t0)) + (e.mensagem ?? ""))
    diz("marca da voz no lugar", e.projeto.narracoes[1].texto.hasPrefix("[pausa 2]"))
    diz("por revisar", e.projeto.narracoes.filter { $0.rascunho == true }.count == fora)
    for k in 0..<4 { FileHandle.standardError.write("[de] \(ns[k].texto)\n[para] \(e.projeto.narracoes[k].texto)\n".data(using: .utf8)!) }
    e.desfazerUltima(); diz("um desfazer", e.projeto == antes); e.refazerUltima()
}
