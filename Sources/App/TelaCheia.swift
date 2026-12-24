import AppKit
import AVKit
import EstudioCore
import SwiftUI

/// Janela sem borda que recebe o teclado.
final class JanelaCheia: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

extension Estado {
    /// Assistir em tela cheia, no monitor onde está o app. F ou Esc volta.
    func alternarTelaCheia() { telaCheia ? sairDaTelaCheia() : entrarNaTelaCheia() }

    func entrarNaTelaCheia() {
        guard !telaCheia, projeto.duracao > 0 else { return }
        soltarFoco()
        let origem = NSApp.mainWindow ?? NSApp.keyWindow
        guard let tela = origem?.screen ?? NSScreen.main else { return }
        let w = JanelaCheia(contentRect: tela.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        w.identifier = NSUserInterfaceItemIdentifier("telaCheia")
        w.isReleasedWhenClosed = false; w.backgroundColor = .black; w.animationBehavior = .none
        w.collectionBehavior = [.fullScreenAuxiliary, .moveToActiveSpace]
        telaCheia = true                                  // a janelinha solta o vídeo antes de a grande pegar
        w.contentView = NSHostingView(rootView: Assistir().environmentObject(self))
        w.setFrame(tela.frame, display: true); w.acceptsMouseMovedEvents = true
        antesDaTelaCheia = origem; janelaCheia = w
        NSApp.presentationOptions = [.autoHideDock, .autoHideMenuBar]
        w.makeKeyAndOrderFront(nil)
        if player.rate == 0 { tocarPausar() }
    }

    func sairDaTelaCheia() {
        guard telaCheia else { return }
        NSApp.presentationOptions = []
        NSCursor.setHiddenUntilMouseMoves(false)
        janelaCheia?.orderOut(nil); janelaCheia?.contentView = nil; janelaCheia = nil
        telaCheia = false
        antesDaTelaCheia?.makeKeyAndOrderFront(nil); antesDaTelaCheia = nil
    }

    /// Só as teclas de assistir: nenhuma mexe no projeto. As com ⌘ esperam a volta (menos ⌘Q e ⌘H).
    func teclaNaTelaCheia(_ ev: NSEvent) -> Bool {
        let mods = ev.modifierFlags.intersection([.command, .option, .control]), t = ev.charactersIgnoringModifiers?.lowercased() ?? ""
        if mods.contains(.command) { return t != "q" && t != "h" }
        let s = ev.modifierFlags.contains(.shift) ? 5.0 : 1.0
        switch ev.keyCode {
        case 49: tocarPausar()
        case 123: irPara(cabeca - s)
        case 124: irPara(cabeca + s)
        case 115: irPara(0)
        case 119: player.pause(); irPara(projeto.duracao)
        case 53: sairDaTelaCheia()
        default: if t == "f" { sairDaTelaCheia() }
        }
        return true
    }
}

/// O vídeo na tela toda, com uma barra que some quando o mouse para.
struct Assistir: View {
    @EnvironmentObject var e: Estado
    @StateObject private var barra = Guarda(true)
    @StateObject private var ultimo = Guarda(Date())
    @StateObject private var ponto = Guarda(CGPoint.zero)
    @StateObject private var tocava = Guarda(false)
    @AppStorage("legendaNaTelaCheia") private var legenda = true

    var body: some View {
        ZStack(alignment: .bottom) {
            Color.black
            Player(player: e.player).overlay { if legenda { SobreLegenda() } }
            Color.clear.contentShape(Rectangle())
                .onTapGesture(count: 2) { e.sairDaTelaCheia() }
                .onTapGesture { e.tocarPausar(); acordar() }
            if barra.v || !e.tocando { controles.transition(.opacity) }
        }
        .ignoresSafeArea()
        .onContinuousHover { f in if case .active(let p) = f, p != ponto.v { ponto.v = p; acordar() } }
        .task { while !Task.isCancelled { try? await Task.sleep(for: .seconds(0.5)); adormecer() } }
    }

    func acordar() { ultimo.v = Date(); if !barra.v { withAnimation(.easeOut(duration: 0.15)) { barra.v = true } } }
    func adormecer() {
        guard barra.v, e.tocando, Date().timeIntervalSince(ultimo.v) > 2.5 else { return }
        withAnimation(.easeIn(duration: 0.3)) { barra.v = false }
        NSCursor.setHiddenUntilMouseMoves(true)
    }

    var controles: some View {
        HStack(spacing: 16) {
            Button { e.tocarPausar(); acordar() } label: { Image(systemName: e.tocando ? "pause.fill" : "play.fill").font(.title2).frame(width: 26) }.help("Tocar ou pausar (espaço)")
            Text(hora(e.cabeca)).monospacedDigit()
            Slider(value: Binding(get: { min(e.cabeca, e.projeto.duracao) }, set: { e.irPara($0); acordar() }), in: 0...max(0.1, e.projeto.duracao)) { mexendo in
                if mexendo { tocava.v = e.player.rate != 0; e.player.pause() } else if tocava.v { e.player.play() }
            }
            Text(hora(e.projeto.duracao)).monospacedDigit()
            if e.legendasVistas != nil { Button { legenda.toggle(); acordar() } label: { Image(systemName: legenda ? "captions.bubble.fill" : "captions.bubble").font(.title3) }.help(legenda ? "Esconder as legendas" : "Mostrar as legendas") }
            Button { e.sairDaTelaCheia() } label: { Image(systemName: "arrow.down.right.and.arrow.up.left").font(.title3) }.help("Voltar à edição (F ou Esc)")
        }
        .buttonStyle(.plain).foregroundStyle(.white).tint(.white)
        .padding(.horizontal, 20).padding(.vertical, 12)
        .background(.black.opacity(0.65), in: RoundedRectangle(cornerRadius: 14))
        .environment(\.colorScheme, .dark)
        .frame(maxWidth: 900).padding(.horizontal, 40).padding(.bottom, 28)
    }
    func hora(_ t: Double) -> String { let s = Int(max(0, t)); return String(format: "%d:%02d", s / 60, s % 60) }
}

/// ESTUDIO_CHEIA=1 (modo de captura): entra, confere e volta. Não toca som: o volume do player fica em zero.
@MainActor func testarTelaCheia(_ e: Estado, _ w: NSWindow, _ destino: String) async {
    func diz(_ n: String, _ ok: Bool, _ x: String = "") { FileHandle.standardError.write("\(ok ? "ok   " : "FALHA") \(n) \(x)\n".data(using: .utf8)!) }
    func espera(_ s: Double) async { try? await Task.sleep(for: .seconds(s)) }
    func tecla(_ c: UInt16, _ s: String) { if let k = e.janelaCheia ?? Optional(w), let ev = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: k.windowNumber, context: nil, characters: s, charactersIgnoringModifiers: s, isARepeat: false, keyCode: c) { _ = e.telaCheia ? e.teclaNaTelaCheia(ev) : false } }
    func visores(_ v: NSView) -> [AVPlayerView] { (v as? AVPlayerView).map { [$0] } ?? v.subviews.flatMap(visores) }
    e.player.volume = 0; let antes = e.projeto; e.irPara(1)
    e.alternarTelaCheia(); await espera(1.5)
    let g = e.janelaCheia
    diz("cobre a tela", g != nil && g!.frame == g!.screen?.frame, "\(g?.frame.size ?? .zero)")
    diz("começa a tocar", e.player.rate != 0 && e.cabeca > 1.2, "\(e.cabeca)")
    diz("só a tela grande tem o vídeo", visores(w.contentView!).allSatisfy { $0.player == nil } && visores(g!.contentView!).first?.player === e.player)
    diz("imagem pronta", visores(g!.contentView!).first?.isReadyForDisplay == true)
    FileHandle.standardError.write("janela \(g?.windowNumber ?? 0)\n".data(using: .utf8)!); await espera(2)
    tecla(49, " "); await espera(0.4); diz("espaço pausa", e.player.rate == 0)
    if let v = g?.contentView, let r = v.bitmapImageRepForCachingDisplay(in: v.bounds) { v.cacheDisplay(in: v.bounds, to: r); try? r.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: destino + ".cheia.png")) }
    let c = e.cabeca; tecla(124, ""); await espera(0.3); diz("→ avança 1 s", abs(e.cabeca - c - 1) < 0.1)
    tecla(51, "\u{7f}"); tecla(11, "b"); await espera(0.2); diz("Delete e B não mexem no projeto", e.projeto == antes)
    tecla(53, "\u{1b}"); await espera(0.6)
    diz("Esc volta", !e.telaCheia && e.janelaCheia == nil && visores(w.contentView!).first?.player === e.player)
}
