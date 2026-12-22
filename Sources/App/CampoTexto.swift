import AppKit
import EstudioCore
import SwiftUI

/// Campo de várias linhas. O TextEditor do SwiftUI, ligado ao projeto, redesenhava com o texto de antes da tecla
/// e jogava o cursor para o fim. Aqui o texto do campo só é trocado quando o projeto mudou por outro caminho.
struct CampoTexto: NSViewRepresentable {
    /// Lê o valor atual direto do projeto (não o da última vez que a tela foi desenhada).
    let ler: () -> String
    let gravar: (String) -> Void
    var tamanho: CGFloat = 13
    /// Quando este número muda, o cursor de texto vem para cá.
    var pedirFoco = 0
    var focoAoAbrir = false
    /// Nome para outros botões escreverem neste campo.
    var chave: String?
    @MainActor static let campos = NSMapTable<NSString, NSTextView>.strongToWeakObjects()

    /// Escreve onde está o cursor do campo, com espaço em volta.
    @MainActor static func inserir(_ s: String, em chave: String) {
        guard let t = campos.object(forKey: chave as NSString) else { return }
        let r = t.selectedRange(), ns = t.string as NSString
        func branco(_ i: Int) -> Bool { i < 0 || i >= ns.length || CharacterSet.whitespacesAndNewlines.contains(UnicodeScalar(ns.character(at: i)) ?? " ") }
        t.window?.makeFirstResponder(t)
        t.insertText((branco(r.location - 1) ? "" : " ") + s + (branco(r.location + r.length) && r.location + r.length < ns.length ? "" : " "), replacementRange: r)
    }

    func makeCoordinator() -> C { C(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let s = NSTextView.scrollableTextView(), t = s.documentView as! NSTextView
        t.delegate = context.coordinator
        t.string = ler()
        t.font = .systemFont(ofSize: tamanho); t.textColor = .textColor
        t.isRichText = false; t.importsGraphics = false
        t.allowsUndo = false          // ⌘Z é o do projeto
        t.isAutomaticQuoteSubstitutionEnabled = false; t.isAutomaticDashSubstitutionEnabled = false
        t.textContainerInset = NSSize(width: 1, height: 4)
        s.hasVerticalScroller = true; s.autohidesScrollers = true; s.borderType = .noBorder
        context.coordinator.foco = pedirFoco
        if let k = chave { Self.campos.setObject(t, forKey: k as NSString) }
        if focoAoAbrir { DispatchQueue.main.async { t.window?.makeFirstResponder(t) } }
        return s
    }

    func updateNSView(_ s: NSScrollView, context: Context) {
        let t = s.documentView as! NSTextView, c = context.coordinator
        c.campo = self
        if let k = chave { Self.campos.setObject(t, forKey: k as NSString) }
        if c.foco != pedirFoco { c.foco = pedirFoco; DispatchQueue.main.async { t.window?.makeFirstResponder(t) } }
        let v = ler()
        if t.string != v && !t.hasMarkedText() {      // no meio de um acento (´ + a) o campo é de quem digita
            let r = t.selectedRange()
            t.string = v
            t.setSelectedRange(NSRange(location: min(r.location, (v as NSString).length), length: 0))
        }
    }

    final class C: NSObject, NSTextViewDelegate {
        var campo: CampoTexto, foco = 0
        init(_ c: CampoTexto) { campo = c }
        func textDidChange(_ n: Notification) {
            guard let t = n.object as? NSTextView, !t.hasMarkedText(), t.string != campo.ler() else { return }
            campo.gravar(t.string)
        }
    }
}

/// Menu "Expressão": põe uma pausa ou um som no ponto do cursor.
struct MenuExpressao: View {
    let chave: String
    var body: some View {
        Menu {
            ForEach(Expressao.pausas, id: \.marca) { x in Button("\(x.nome)   \(x.marca)") { CampoTexto.inserir(x.marca, em: chave) } }
            Divider()
            ForEach(Expressao.sons, id: \.marca) { x in Button("\(x.nome)   \(x.marca)") { CampoTexto.inserir(x.marca, em: chave) } }
        } label: { Label("Expressão", systemImage: "face.smiling") }
            .fixedSize().help("Põe uma pausa ou um som no ponto do cursor. A legenda não mostra a marca.")
    }
}
