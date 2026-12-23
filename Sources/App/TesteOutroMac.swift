import AppKit
import EstudioCore
import SwiftUI

/// ESTUDIO_OUTROMAC=pasta, com ESTUDIO_PROGRAMAS=pasta de programas: faz o que a pessoa faria num Mac novo.
/// Grava as janelas; com ESTUDIO_AMOSTRA=gravação, cria uma voz a partir dela e narra uma frase.
@MainActor func testarOutroMac(_ e: Estado, _ pasta: String) async {
    let d = URL(fileURLWithPath: pasta); func diz(_ s: String) { print(s); fflush(stdout) }
    func folha(_ n: String, _ v: some View, _ meio: () async -> Void = {}) async {
        let h = NSHostingView(rootView: v.environmentObject(e).background(Color(nsColor: .windowBackgroundColor)))
        h.frame = NSRect(origin: .zero, size: h.fittingSize)
        let w = NSWindow(contentRect: h.frame, styleMask: [.titled], backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false; w.contentView = h; w.orderFront(nil)
        try? await Task.sleep(for: .seconds(3)); await meio(); try? await Task.sleep(for: .seconds(0.7))
        w.setContentSize(h.fittingSize); h.layoutSubtreeIfNeeded()
        Telas.gravar(h, d.appendingPathComponent(n + ".png")); w.close()
    }
    diz("programa de voz: \(Ferramentas.temVoz) · slides: \(Ferramentas.temSlides) · ia: \(await Ferramentas.temIA()) · vozes: \(Voz.todas.map(\.nome))")
    await folha("inicio", TelaInicio()); await folha("preparar", FolhaPreparar()); await folha("vozes", FolhaVozes())
    guard let a = ProcessInfo.processInfo.environment["ESTUDIO_AMOSTRA"] else { exit(0) }
    let m = VozNova(); m.nome = "Voz de Teste"; m.preparar(URL(fileURLWithPath: a), lida: false)
    while m.preparando { try? await Task.sleep(for: .milliseconds(200)) }
    guard let x = m.amostra else { diz("FALHA amostra: \(m.aviso ?? "-")"); exit(1) }
    diz(String(format: "ok amostra: %.1f s, ruído %.0f dB, ouvi “%@”, aviso %@", x.duracao, x.ruido, x.ouvi, m.aviso ?? "-"))
    await folha("vozes-pronta", FolhaVozes(m: m))
    m.autorizada = true; m.guardar()
    guard Voz.com("voz-voz-de-teste") != nil else { diz("FALHA guardar: \(m.aviso ?? "-")"); exit(1) }
    var n = Narracao(inicio: 0); n.texto = "Este é um teste da minha voz no Estúdio. A legenda aparece junto."
    e.criar(n); let id = e.projeto.narracoes.last!.id
    diz(e.projeto.narracoes.last!.voz == Voz.padrao("pt") ? "ok voz sugerida" : "FALHA voz sugerida: \(e.projeto.narracoes.last!.voz)")
    e.editarNarracao(id) { $0.voz = "voz-voz-de-teste" }
    let t = Date(); e.narrar([id]); await e.tarefaNarracao?.value
    diz(String(format: "narração em %.0f s: %@ · %d legendas · %@", Date().timeIntervalSince(t), e.mensagem ?? "-", e.projeto.legendas.first?.itens.count ?? 0, e.projeto.narracoes.contains(where: \.falta) ? "FALHA" : "ok"))
    diz("ficou em \(e.pastaDasVozes.path)")
    exit(0)
}
