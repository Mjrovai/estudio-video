import AppKit
import EstudioCore
import SwiftUI

final class Delegado: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ n: Notification) {
        // rodando fora de um .app (swift run), o processo precisa virar app comum para ter janela e menu
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        // teste: ESTUDIO_CAPTURA=arquivo.png abre a interface numa janela AppKit (funciona com a tela bloqueada),
        // grava a imagem dela e fecha o app. ESTUDIO_ZOOM e ESTUDIO_CURSOR ajustam a vista.
        if let destino = ProcessInfo.processInfo.environment["ESTUDIO_CAPTURA"] { capturar(destino) }
    }

    var janelaTeste: NSWindow?
    @MainActor func capturar(_ destino: String) {
        let estado = Estado()
        let amb = ProcessInfo.processInfo.environment
        if let a = CommandLine.arguments.dropFirst().first(where: { $0.hasSuffix(".json") }) { estado.abrir(URL(fileURLWithPath: a)) }
        if let z = amb["ESTUDIO_ZOOM"].flatMap(Double.init) { estado.zoom = z }
        if let c = amb["ESTUDIO_CURSOR"].flatMap(Double.init) { estado.irPara(c) }
        if let s = amb["ESTUDIO_SELECIONA"].flatMap(Int.init), estado.projeto.trilhas.indices.contains(0) {
            let todos = estado.projeto.trilhas.flatMap(\.clipes); if todos.indices.contains(s) { estado.selecao = todos[s].id }
        }
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1500, height: 900), styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        w.contentView = NSHostingView(rootView: JanelaPrincipal().environmentObject(estado))
        w.makeKeyAndOrderFront(nil); janelaTeste = w
        if let c = estado.projeto.trilhas.flatMap(\.clipes).first(where: { $0.arquivo.hasSuffix(".wav") }) {
            let u = estado.projeto.url(de: c, pasta: estado.pasta)
            Task.detached { let t0 = Date(); let p = await Ondas.compartilhado.picos(u); FileHandle.standardError.write("teste direto: \(p.count) picos em \(Date().timeIntervalSince(t0)) s\n".data(using: .utf8)!) }
        }
        let espera = amb["ESTUDIO_ESPERA"].flatMap(Double.init) ?? 5
        DispatchQueue.main.asyncAfter(deadline: .now() + espera) {
            if let v = w.contentView, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) {
                v.cacheDisplay(in: v.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: destino))
            }
            FileHandle.standardError.write("captura: \(destino); mensagem: \(estado.mensagem ?? "-"); duração \(estado.projeto.duracao)\n".data(using: .utf8)!)
            exit(0)
        }
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ app: NSApplication) -> Bool { true }
}

@main
struct EstudioApp: App {
    @NSApplicationDelegateAdaptor(Delegado.self) var delegado
    @StateObject private var estado = Estado()

    var body: some Scene {
        WindowGroup("Estúdio") {
            JanelaPrincipal()
                .environmentObject(estado)
                .frame(minWidth: 1000, minHeight: 640)
                .onAppear {
                    // Estudio caminho/projeto.json abre direto
                    if let a = CommandLine.arguments.dropFirst().first(where: { $0.hasSuffix(".json") }) {
                        estado.abrir(URL(fileURLWithPath: a))
                    } else { estado.remontar() }
                }
        }
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Novo projeto") { estado.novo() }.keyboardShortcut("n")
                Button("Abrir…") { estado.abrir() }.keyboardShortcut("o")
                Divider()
                Button("Importar mídia…") { estado.importar() }.keyboardShortcut("i")
            }
            CommandGroup(replacing: .saveItem) {
                Button("Salvar") { estado.salvar() }.keyboardShortcut("s")
                Button("Salvar como…") { estado.salvar(como: true) }.keyboardShortcut("s", modifiers: [.command, .shift])
                Divider()
                ForEach(Predefinicao.todas, id: \.nome) { pre in
                    Button("Exportar \(pre.nome)…") { estado.exportar(pre) }.disabled(estado.exportando != nil)
                }
            }
            CommandGroup(replacing: .undoRedo) {
                Button("Desfazer") { estado.desfazerUltima() }.keyboardShortcut("z").disabled(!estado.podeDesfazer)
                Button("Refazer") { estado.refazerUltima() }.keyboardShortcut("z", modifiers: [.command, .shift]).disabled(!estado.podeRefazer)
            }
            CommandMenu("Linha do tempo") {
                Button(estado.tocando ? "Pausar" : "Tocar") { estado.tocarPausar() }.keyboardShortcut(.space, modifiers: [])
                Button("Voltar ao início") { estado.irPara(0) }.keyboardShortcut(.home, modifiers: [])
                Button("Recuar 1 quadro") { estado.irPara(estado.cabeca - 1.0 / Double(estado.projeto.formato.fps)) }.keyboardShortcut(.leftArrow, modifiers: [])
                Button("Avançar 1 quadro") { estado.irPara(estado.cabeca + 1.0 / Double(estado.projeto.formato.fps)) }.keyboardShortcut(.rightArrow, modifiers: [])
                Divider()
                Button("Cortar no cursor") { estado.cortarNoCursor() }.keyboardShortcut("b")
                Button("Apagar clipe") { estado.apagarSelecao() }.keyboardShortcut(.delete, modifiers: []).disabled(estado.selecao == nil)
                Button("Fusão com o clipe anterior (0,5 s)") { estado.fusaoComAnterior(0.5) }.keyboardShortcut("d").disabled(estado.selecao == nil)
                Divider()
                Button("Nova trilha de vídeo") { estado.adicionarTrilha(.video) }
                Button("Nova trilha de áudio") { estado.adicionarTrilha(.audio) }
                Divider()
                Button("Aproximar") { estado.zoom = min(estado.zoom * 1.5, 400) }.keyboardShortcut("=")
                Button("Afastar") { estado.zoom = max(estado.zoom / 1.5, 1) }.keyboardShortcut("-")
            }
        }
    }
}
