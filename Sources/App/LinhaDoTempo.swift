import AVFoundation
import EstudioCore
import SwiftUI

let alturaTrilha: CGFloat = 54
let alturaRegua: CGFloat = 24
let larguraCabecalho: CGFloat = 150

/// A linha do tempo: régua, uma faixa por trilha, clipes que se arrastam e se aparam pelas pontas.
struct LinhaDoTempo: View {
    @EnvironmentObject var e: Estado

    var largura: CGFloat { CGFloat(max(e.projeto.duracao + 30, 60) * e.zoom) }

    var body: some View {
        ScrollView(.vertical) {
            HStack(alignment: .top, spacing: 0) {
                // cabeçalhos das trilhas
                VStack(spacing: 0) {
                    Color.clear.frame(height: alturaRegua)
                    ForEach(e.projeto.trilhas) { t in Cabecalho(trilha: t) }
                }
                .frame(width: larguraCabecalho)
                Divider()
                ScrollView(.horizontal) {
                    ZStack(alignment: .topLeading) {
                        VStack(spacing: 0) {
                            Regua(largura: largura)
                            ForEach(e.projeto.trilhas) { t in Faixa(trilha: t, largura: largura) }
                        }
                        // cursor de reprodução
                        Rectangle().fill(Color.red).frame(width: 1.5)
                            .frame(height: alturaRegua + alturaTrilha * CGFloat(e.projeto.trilhas.count))
                            .offset(x: CGFloat(e.cabeca * e.zoom))
                            .allowsHitTesting(false)
                    }
                    .frame(width: largura, alignment: .leading)
                }
            }
        }
        .background(Color(nsColor: .underPageBackgroundColor))
    }
}

struct Cabecalho: View {
    @EnvironmentObject var e: Estado
    let trilha: Trilha
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: trilha.tipo == .video ? "film" : "waveform").foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(trilha.nome).font(.callout).lineLimit(1)
                Text(trilha.volumeDB == 0 ? "\(trilha.clipes.count) clipes" : String(format: "%+.1f dB", trilha.volumeDB))
                    .font(.caption2).foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                e.mudar { p in if let i = p.trilhas.firstIndex(where: { $0.id == trilha.id }) { p.trilhas[i].muda.toggle() } }
            } label: {
                Image(systemName: trilha.muda ? (trilha.tipo == .video ? "eye.slash" : "speaker.slash.fill") : (trilha.tipo == .video ? "eye" : "speaker.wave.2"))
            }
            .buttonStyle(.borderless).help(trilha.tipo == .video ? "Esconder a trilha" : "Silenciar a trilha")
        }
        .padding(.horizontal, 8)
        .frame(height: alturaTrilha)
        .background(e.trilhaAtiva == trilha.id ? Color.accentColor.opacity(0.18) : Color(nsColor: .controlBackgroundColor))
        .overlay(alignment: .bottom) { Divider() }
        .contentShape(Rectangle())
        .onTapGesture { e.soltarFoco(); e.trilhaAtiva = trilha.id; e.selecao = nil }
        .contextMenu {
            Button("Apagar trilha", role: .destructive) { e.apagarTrilha(trilha.id) }
        }
    }
}

struct Regua: View {
    @EnvironmentObject var e: Estado
    let largura: CGFloat
    var body: some View {
        Canvas { ctx, size in
            // passo das marcas conforme o zoom
            let passos: [Double] = [0.5, 1, 2, 5, 10, 15, 30, 60, 120, 300]
            let passo = passos.first { $0 * e.zoom >= 70 } ?? 600
            var t = 0.0
            while CGFloat(t * e.zoom) < size.width {
                let x = CGFloat(t * e.zoom)
                ctx.fill(Path(CGRect(x: x, y: size.height - 8, width: 1, height: 8)), with: .color(.secondary))
                ctx.draw(Text(rotuloTempo(t)).font(.system(size: 10, design: .monospaced)).foregroundColor(.secondary), at: CGPoint(x: x + 3, y: 2), anchor: .topLeading)
                let sub = passo / 5
                for k in 1..<5 { ctx.fill(Path(CGRect(x: CGFloat((t + sub * Double(k)) * e.zoom), y: size.height - 4, width: 1, height: 4)), with: .color(.secondary.opacity(0.5))) }
                t += passo
            }
        }
        .frame(width: largura, height: alturaRegua)
        .background(Color(nsColor: .controlBackgroundColor))
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0).onChanged { g in e.soltarFoco(); e.player.pause(); e.irPara(Double(g.location.x) / e.zoom) })
    }

    func rotuloTempo(_ t: Double) -> String {
        let m = Int(t) / 60, s = t - Double(m * 60)
        return t.truncatingRemainder(dividingBy: 1) == 0 ? String(format: "%d:%02d", m, Int(s)) : String(format: "%d:%04.1f", m, s)
    }
}

/// Uma trilha na linha do tempo.
struct Faixa: View {
    @EnvironmentObject var e: Estado
    let trilha: Trilha
    let largura: CGFloat

    var body: some View {
        ZStack(alignment: .topLeading) {
            Rectangle().fill(e.trilhaAtiva == trilha.id ? Color.accentColor.opacity(0.05) : Color.clear)
                .contentShape(Rectangle())
                .onTapGesture(coordinateSpace: .named("faixa")) { p in
                    e.soltarFoco(); e.trilhaAtiva = trilha.id; e.selecao = nil
                    e.player.pause(); e.irPara(Double(p.x) / e.zoom)
                }
            ForEach(trilha.clipes) { c in
                ClipeVista(clipe: c, trilha: trilha)
            }
        }
        .frame(width: largura, height: alturaTrilha)
        .coordinateSpace(name: "faixa")
        .contextMenu {
            Button("Colar no cursor") { e.trilhaAtiva = trilha.id; e.colar() }.keyboardShortcut("v")
            Button(e.tocando ? "Pausar" : "Tocar") { e.tocarPausar() }.keyboardShortcut(.space, modifiers: [])
        }
        .overlay(alignment: .bottom) { Divider() }
        .opacity(trilha.muda ? 0.45 : 1)
    }
}

enum Pegada { case mover, pontaEsquerda, pontaDireita }

struct ClipeVista: View {
    @EnvironmentObject var e: Estado
    let clipe: Clipe
    let trilha: Trilha
    @StateObject private var original = Guarda<Clipe?>(nil)
    @StateObject private var pegada = Guarda<Pegada>(.mover)

    var selecionado: Bool { e.selecao == clipe.id }
    var cor: Color { trilha.tipo == .video ? Color(red: 0.30, green: 0.45, blue: 0.75) : Color(red: 0.25, green: 0.58, blue: 0.45) }

    var body: some View {
        let w = max(2, CGFloat(clipe.duracao * e.zoom))
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 4).fill(cor.opacity(0.85))
            if trilha.tipo == .audio || w > 40 {
                OndaVista(clipe: clipe, pasta: e.pasta).padding(.top, 14).padding(.bottom, 2).opacity(0.7)
            }
            Fades(clipe: clipe, zoom: e.zoom).allowsHitTesting(false)
            if w > 24 {
                Text(clipe.rotulo).font(.system(size: 10, weight: .medium)).foregroundStyle(.white)
                    .lineLimit(1).padding(.horizontal, 4).padding(.top, 2)
            }
            RoundedRectangle(cornerRadius: 4).strokeBorder(selecionado ? Color.yellow : Color.black.opacity(0.35), lineWidth: selecionado ? 2 : 1)
        }
        .frame(width: w, height: alturaTrilha - 6)
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .contentShape(Rectangle())
        .offset(x: CGFloat(clipe.inicio * e.zoom), y: 3)
        .gesture(arraste(w))
        .onTapGesture(coordinateSpace: .named("faixa")) { p in
            e.soltarFoco(); e.selecao = clipe.id; e.trilhaAtiva = trilha.id
            e.player.pause(); e.irPara(Double(p.x) / e.zoom)
        }
        .help("\(clipe.rotulo)\n\(relogio(clipe.inicio)) – \(relogio(clipe.fim))")
        .contextMenu { MenuClipe(clipe: clipe, trilha: trilha) }
    }

    func arraste(_ w: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: .named("faixa"))
            .onChanged { g in
                if original.v == nil {
                    original.v = clipe
                    let local = g.startLocation.x - CGFloat(clipe.inicio * e.zoom)   // onde, no clipe, o toque começou
                    pegada.v = local < 7 ? .pontaEsquerda : (local > w - 7 ? .pontaDireita : .mover)
                    e.soltarFoco(); e.selecao = clipe.id; e.trilhaAtiva = trilha.id
                    e.comecarArraste()
                }
                guard let o = original.v else { return }
                let dt = Double(g.translation.width) / e.zoom
                e.arrastar { p in
                    guard let i = p.trilhas.firstIndex(where: { $0.id == trilha.id }),
                          let j = p.trilhas[i].clipes.firstIndex(where: { $0.id == clipe.id }) else { return }
                    var c = p.trilhas[i].clipes[j]
                    switch pegada.v {
                    case .mover:
                        c.inicio = max(0, ima(o.inicio + dt, fim: o.duracao, trilha: p.trilhas[i]))
                    case .pontaEsquerda:
                        // apara o começo: avança no arquivo junto
                        let novo = min(o.fim - 0.05, max(o.inicio - o.de, ima(o.inicio + dt, fim: 0, trilha: p.trilhas[i])))
                        c.inicio = max(0, novo); c.de = o.de + (c.inicio - o.inicio); c.duracao = o.fim - c.inicio
                    case .pontaDireita:
                        let fim = max(o.inicio + 0.05, ima(o.fim + dt, fim: 0, trilha: p.trilhas[i]))
                        c.duracao = fim - o.inicio
                    }
                    p.trilhas[i].clipes[j] = c
                }
            }
            .onEnded { _ in
                original.v = nil
                e.terminarArraste()
            }
    }

    /// Ímã: gruda no cursor e nas pontas dos outros clipes quando chega a 8 pixels.
    func ima(_ t: Double, fim d: Double, trilha: Trilha) -> Double {
        var alvos = [0, e.cabeca]
        for tr in e.projeto.trilhas { for c in tr.clipes where c.id != clipe.id { alvos.append(c.inicio); alvos.append(c.fim) } }
        let tol = 8 / e.zoom
        for a in alvos {
            if abs(t - a) < tol { return a }
            if d > 0, abs(t + d - a) < tol { return a - d }
        }
        return t
    }
}

/// Rampas de entrada e saída desenhadas sobre o clipe.
struct Fades: View {
    let clipe: Clipe
    let zoom: Double
    var body: some View {
        Canvas { ctx, s in
            let fe = CGFloat(clipe.fadeEntrada * zoom), fs = CGFloat(clipe.fadeSaida * zoom)
            if fe > 1 {
                var p = Path(); p.move(to: .zero); p.addLine(to: CGPoint(x: fe, y: 0)); p.addLine(to: CGPoint(x: 0, y: s.height)); p.closeSubpath()
                ctx.fill(p, with: .color(.black.opacity(0.35)))
            }
            if fs > 1 {
                var p = Path(); p.move(to: CGPoint(x: s.width, y: 0)); p.addLine(to: CGPoint(x: s.width - fs, y: 0)); p.addLine(to: CGPoint(x: s.width, y: s.height)); p.closeSubpath()
                ctx.fill(p, with: .color(.black.opacity(0.35)))
            }
        }
    }
}

/// Menu do botão direito sobre um clipe, com os nomes e atalhos do iMovie.
struct MenuClipe: View {
    @EnvironmentObject var e: Estado
    let clipe: Clipe
    let trilha: Trilha
    func sel() { e.selecao = clipe.id; e.trilhaAtiva = trilha.id }
    var body: some View {
        Button(e.tocando ? "Pausar" : "Tocar") { e.tocarPausar() }.keyboardShortcut(.space, modifiers: [])
        Divider()
        Button("Recortar") { sel(); e.recortar() }.keyboardShortcut("x")
        Button("Copiar") { sel(); e.copiar() }.keyboardShortcut("c")
        Button("Colar no cursor") { e.trilhaAtiva = trilha.id; e.colar() }.keyboardShortcut("v")
        Button("Duplicar") { sel(); e.duplicar() }.keyboardShortcut("d")
        Button("Apagar") { sel(); e.apagarSelecao() }.keyboardShortcut(.delete, modifiers: [])
        Divider()
        Button("Dividir clipe no cursor") { sel(); e.cortarNoCursor() }.keyboardShortcut("b")
        if trilha.tipo == .video {
            Button("Separar o som") { sel(); e.separarSom() }.keyboardShortcut("b", modifiers: [.command, .option])
        }
        Button("Aparar até o cursor") { sel(); e.aparar() }.keyboardShortcut("/", modifiers: [.option])
        Divider()
        if trilha.tipo == .video {
            Button("Fusão com o clipe anterior") { sel(); e.fusaoComAnterior(0.5) }.keyboardShortcut("t")
        }
        Button("Volume normal (0 dB)") { sel(); e.mudar { p in mudarClipe(&p) { $0.volumeDB = 0 } } }
        Button("Silenciar o clipe") { sel(); e.mudar { p in mudarClipe(&p) { $0.volumeDB = -100 } } }
        Button("Tirar entrada e saída suaves") { sel(); e.mudar { p in mudarClipe(&p) { $0.fadeEntrada = 0; $0.fadeSaida = 0 } } }
    }
    func mudarClipe(_ p: inout Projeto, _ f: (inout Clipe) -> Void) {
        guard let i = p.trilhas.firstIndex(where: { $0.id == trilha.id }), let j = p.trilhas[i].clipes.firstIndex(where: { $0.id == clipe.id }) else { return }
        f(&p.trilhas[i].clipes[j])
    }
}
