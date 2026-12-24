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
    @StateObject private var rolagem = Guarda<ScrollPosition>(ScrollPosition(edge: .leading))
    @StateObject private var visivel = Guarda<CGRect>(.zero)       // parte da linha do tempo na tela (x e largura)

    var temTitulos: Bool { !e.projeto.titulos.isEmpty }
    var temLegendas: Bool { !e.projeto.legendas.isEmpty }
    var alturaCursor: CGFloat { alturaRegua + alturaTrilha * CGFloat(e.projeto.trilhas.count + (temLegendas ? 1 : 0) + (temTitulos ? 1 : 0)) }

    /// A linha do tempo acompanha o cursor: volta ao começo com ele e vira a página durante a reprodução.
    func seguir(_ t: Double) {
        let v = visivel.v
        guard v.width > 50 else { return }
        let x = CGFloat(t * e.zoom)
        if x < v.minX + 2 {
            rolagem.v.scrollTo(x: max(0, x - v.width * 0.1))
        } else if x > v.maxX - 30 {
            rolagem.v.scrollTo(x: max(0, x - (e.tocando ? 40 : v.width * 0.5)))
        }
    }

    var body: some View {
        ScrollView(.vertical) {
            HStack(alignment: .top, spacing: 0) {
                // cabeçalhos das trilhas
                VStack(spacing: 0) {
                    Color.clear.frame(height: alturaRegua)
                    ForEach(e.projeto.trilhas) { t in Cabecalho(trilha: t) }
                    if temTitulos { CabecalhoTitulos() }
                    if temLegendas { CabecalhoLegendas() }
                    Color.clear.frame(height: alturaTrilha)
                }
                .frame(width: larguraCabecalho)
                Divider()
                ScrollView(.horizontal) {
                    ZStack(alignment: .topLeading) {
                        VStack(spacing: 0) {
                            Regua(largura: largura)
                            ForEach(e.projeto.trilhas) { t in
                                Faixa(trilha: t, largura: largura).zIndex(e.arrastandoDe == t.id ? 1 : 0)
                            }
                            if temTitulos { FaixaTitulos(largura: largura) }
                            if temLegendas { FaixaLegendas(largura: largura) }
                            ZonaTrilhaNova(largura: largura)
                        }
                        // marcadores: linha tracejada laranja e uma bandeirinha na régua
                        ForEach(Array(e.projeto.marcadores.enumerated()), id: \.offset) { _, m in
                            LinhaMarcador().frame(width: 1.5, height: alturaCursor)
                                .offset(x: CGFloat(m * e.zoom))
                                .allowsHitTesting(false)
                            Bandeira(t: m).offset(x: CGFloat(m * e.zoom) - 1, y: alturaRegua - 12)
                        }
                        // cursor de reprodução
                        Rectangle().fill(Color.red).frame(width: 1.5)
                            .frame(height: alturaCursor)
                            .offset(x: CGFloat(e.cabeca * e.zoom))
                            .allowsHitTesting(false)
                        // retângulo de seleção
                        if let r = e.laco {
                            Rectangle().fill(Color.accentColor.opacity(0.15)).overlay(Rectangle().strokeBorder(Color.accentColor, lineWidth: 1))
                                .frame(width: r.width, height: r.height).offset(x: r.minX, y: r.minY).allowsHitTesting(false)
                        }
                    }
                    .coordinateSpace(name: "linha")
                    .frame(width: largura, alignment: .leading)
                }
                .scrollPosition($rolagem.v)
                .onScrollGeometryChange(for: CGRect.self, of: { g in
                    CGRect(x: g.contentOffset.x, y: 0, width: g.containerSize.width, height: 1)
                }) { _, n in visivel.v = n }
                .onChange(of: e.cabeca) { _, t in seguir(t) }
                .onChange(of: e.zoom) { _, _ in
                    // depois do zoom, o cursor fica no meio da tela
                    let v = visivel.v
                    if v.width > 50 { rolagem.v.scrollTo(x: max(0, CGFloat(e.cabeca * e.zoom) - v.width / 2)) }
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
        .onTapGesture { e.soltarFoco(); e.trilhaAtiva = trilha.id; e.selecao = nil; e.tituloSel = nil }
        .contextMenu {
            Button("Nova trilha de vídeo") { e.novaTrilha(.video, perto: trilha.id) }
            Button("Nova trilha de áudio") { e.novaTrilha(.audio, perto: trilha.id) }
            Divider()
            Button("Apagar trilha", role: .destructive) { e.apagarTrilha(trilha.id) }
        }
    }
}

struct Regua: View {
    @EnvironmentObject var e: Estado
    let largura: CGFloat
    @StateObject private var mouse = Guarda<Double>(0)   // tempo sob o mouse (para "pôr marcador aqui")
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
        .onContinuousHover { f in if case .active(let p) = f { mouse.v = Double(p.x) / e.zoom } }
        .contextMenu { MenuMarcadores(aqui: mouse.v) }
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
    @StateObject private var alvo = Guarda<Bool>(false)
    @StateObject private var mouse = Guarda<Double>(0)
    func soltar(_ urls: [URL], em t: Double, trilha id: String?) { soltarMidias(e, urls, em: t, trilha: id, inserir: NSEvent.modifierFlags.contains(.option)) }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Rectangle().fill(e.trilhaAtiva == trilha.id ? Color.accentColor.opacity(0.05) : Color.clear)
                .contentShape(Rectangle())
                .onTapGesture(coordinateSpace: .named("faixa")) { p in
                    e.soltarFoco(); e.trilhaAtiva = trilha.id; e.selecao = nil; e.tituloSel = nil
                    e.player.pause(); e.irPara(Double(p.x) / e.zoom)
                }
                .gesture(arrasteLaco(e))
            ForEach(trilha.clipes) { c in
                ClipeVista(clipe: c, trilha: trilha)
            }
            // fusões: onde um clipe se sobrepõe ao anterior
            if trilha.tipo == .video {
                ForEach(trilha.clipes) { c in
                    let f = Estado.fusao(trilha, c)
                    if f > 0.01 { MarcaFusao(largura: CGFloat(f * e.zoom)).offset(x: CGFloat(c.inicio * e.zoom), y: 3) }
                }
            }
        }
        .frame(width: largura, height: alturaTrilha)
        .coordinateSpace(name: "faixa")
        .onContinuousHover(coordinateSpace: .named("faixa")) { f in if case .active(let p) = f { mouse.v = Double(p.x) / e.zoom } }
        .overlay { if alvo.v { Rectangle().strokeBorder(Color.accentColor, lineWidth: 2).allowsHitTesting(false) } }
        .dropDestination(for: URL.self) { urls, ponto in
            soltar(urls, em: Double(ponto.x) / e.zoom, trilha: trilha.id); return true
        } isTargeted: { alvo.v = $0 }
        .contextMenu {
            Button("Colar no cursor") { e.trilhaAtiva = trilha.id; e.colar() }.keyboardShortcut("v")
            Button(e.tocando ? "Pausar" : "Tocar") { e.tocarPausar() }.keyboardShortcut(.space, modifiers: [])
            Divider()
            Button("Nova trilha de vídeo") { e.novaTrilha(.video, perto: trilha.id) }
            Button("Nova trilha de áudio") { e.novaTrilha(.audio, perto: trilha.id) }
            Divider()
            MenuMarcadores(aqui: mouse.v)
            Divider()
            Menu("Novo título") { MenuTitulos() }
            Button("Escrever narração no cursor…") { e.selecao = nil; e.novaNarracao() }
            MenuEspaco(e: e)
            MenuLegendas()
        }
        .overlay(alignment: .bottom) { Divider() }
        .opacity(trilha.muda ? 0.45 : 1)
    }
}

/// Mídias soltas na linha do tempo (da biblioteca ou do Finder): uma depois da outra, a partir de t.
/// Inserir (⌥ apertado ao soltar) empurra o que vem depois; sem isso, entram por cima.
@MainActor func soltarMidias(_ e: Estado, _ urls: [URL], em t: Double, trilha id: String?, inserir: Bool = false) {
    if let a = urls.first(where: Apresentacao.eh) { e.importarApresentacao(a); return }
    Task {
        if inserir { await e.inserir(urls.filter { $0.pathExtension.lowercased() != "json" }.map(e.caminho), trilha: id, em: max(0, t), tolerancia: 14 / e.zoom); return }
        var t = max(0, t)
        for u in urls where u.pathExtension.lowercased() != "json" {
            let a = e.caminho(u)
            await e.colocar(a, trilha: id, em: t)
            t += await e.duracao(a)
        }
    }
}

/// Faixa vazia embaixo das trilhas: soltar uma mídia aqui cria uma trilha nova.
struct ZonaTrilhaNova: View {
    @EnvironmentObject var e: Estado
    let largura: CGFloat
    @StateObject private var alvo = Guarda<Bool>(false)
    var body: some View {
        ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: 4)
                .strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
                .foregroundStyle(alvo.v ? Color.accentColor : Color.secondary.opacity(0.4))
                .background(alvo.v ? Color.accentColor.opacity(0.1) : Color.clear)
            Text("Solte uma mídia aqui para criar uma trilha nova  ·  botão direito: nova trilha")
                .font(.caption).foregroundStyle(.secondary).padding(.leading, 10)
                .offset(x: max(0, CGFloat(e.cabeca * e.zoom) - 300))
        }
        .padding(3)
        .frame(width: largura, height: alturaTrilha)
        .contentShape(Rectangle())
        .dropDestination(for: URL.self) { urls, ponto in
            soltarMidias(e, urls, em: Double(ponto.x) / e.zoom, trilha: nil); return true
        } isTargeted: { alvo.v = $0 }
        .contextMenu {
            Button("Nova trilha de vídeo") { e.novaTrilha(.video) }
            Button("Nova trilha de áudio") { e.novaTrilha(.audio) }
        }
    }
}

/// Arrastar numa área vazia desenha um retângulo que seleciona os clipes que ele toca (⌘ ou ⇧: soma aos já selecionados).
@MainActor func arrasteLaco(_ e: Estado) -> some Gesture {
    DragGesture(minimumDistance: 4, coordinateSpace: .named("linha"))
        .onChanged { g in
            if e.laco == nil { e.soltarFoco() }
            e.laco = CGRect(x: min(g.startLocation.x, g.location.x), y: min(g.startLocation.y, g.location.y),
                            width: abs(g.translation.width), height: abs(g.translation.height))
        }
        .onEnded { _ in
            guard let r = e.laco else { return }
            e.laco = nil
            let somar = !NSEvent.modifierFlags.intersection([.command, .shift]).isEmpty
            e.selecionar(clipesNoLaco(e.projeto, r, zoom: e.zoom).union(somar ? e.selecoes : []))
        }
}

/// Os clipes que um retângulo da linha do tempo toca.
func clipesNoLaco(_ p: Projeto, _ r: CGRect, zoom: Double) -> Set<String> {
    var ids = Set<String>()
    for (i, t) in p.trilhas.enumerated() {
        let y = alturaRegua + CGFloat(i) * alturaTrilha + 3
        for c in t.clipes where r.intersects(CGRect(x: c.inicio * zoom, y: y, width: max(2, c.duracao * zoom), height: alturaTrilha - 6)) { ids.insert(c.id) }
    }
    return ids
}

/// Sinal de fusão sobre os dois clipes: um X claro no trecho em que um se mistura ao outro.
struct MarcaFusao: View {
    let largura: CGFloat
    var body: some View {
        Canvas { ctx, s in
            ctx.fill(Path(CGRect(origin: .zero, size: s)), with: .color(.white.opacity(0.28)))
            var p = Path()
            p.move(to: .zero); p.addLine(to: CGPoint(x: s.width, y: s.height))
            p.move(to: CGPoint(x: 0, y: s.height)); p.addLine(to: CGPoint(x: s.width, y: 0))
            ctx.stroke(p, with: .color(.white), lineWidth: 1.5)
        }
        .frame(width: max(4, largura), height: alturaTrilha - 6)
        .allowsHitTesting(false)
    }
}

enum Pegada { case mover, pontaEsquerda, pontaDireita }

struct ClipeVista: View {
    @EnvironmentObject var e: Estado
    let clipe: Clipe
    let trilha: Trilha
    @StateObject private var original = Guarda<Clipe?>(nil)
    @StateObject private var juntos = Guarda<[String: Double]>([:])   // início de cada clipe do grupo que se move
    @StateObject private var pegada = Guarda<Pegada>(.mover)
    @StateObject private var linhas = Guarda<Int>(0)     // quantas trilhas para cima (−) ou para baixo (+)

    var selecionado: Bool { e.selecoes.contains(clipe.id) }
    var cor: Color { trilha.tipo == .video ? Color(red: 0.30, green: 0.45, blue: 0.75) : Color(red: 0.25, green: 0.58, blue: 0.45) }

    var body: some View {
        let w = max(2, CGFloat(clipe.duracao * e.zoom))
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 4).fill(cor.opacity(0.85))
            if tipoMidia(clipe.arquivo) != .imagem && (trilha.tipo == .audio || w > 40) {
                OndaVista(clipe: clipe, pasta: e.pasta).padding(.top, 14).padding(.bottom, 2).opacity(0.7)
            }
            Fades(clipe: clipe, zoom: e.zoom).allowsHitTesting(false)
            if w > 24 {
                (clipe.pip == nil && clipe.movimento == nil ? Text(clipe.rotulo) : Text(Image(systemName: clipe.pip != nil ? "pip" : "plus.magnifyingglass")) + Text(" \(clipe.rotulo)")).font(.system(size: 10, weight: .medium)).foregroundStyle(.white)
                    .lineLimit(1).padding(.horizontal, 4).padding(.top, 2)
            }
            RoundedRectangle(cornerRadius: 4).strokeBorder(selecionado ? Color.yellow : Color.black.opacity(0.35), lineWidth: selecionado ? 2 : 1)
        }
        .frame(width: w, height: alturaTrilha - 6)
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .contentShape(Rectangle())
        .pointerStyle(original.v != nil && pegada.v == .mover ? .grabActive : .grabIdle)
        .overlay(alignment: .leading) { alca(w, .leading) }
        .overlay(alignment: .trailing) { alca(w, .trailing) }
        .opacity(linhas.v != 0 ? 0.8 : 1)
        .shadow(radius: linhas.v != 0 ? 4 : 0)
        .offset(x: CGFloat(clipe.inicio * e.zoom), y: 3 + CGFloat(linhas.v) * alturaTrilha)
        .gesture(arraste(w))
        .onTapGesture(coordinateSpace: .named("faixa")) { p in
            let m = NSEvent.modifierFlags
            e.soltarFoco(); e.trilhaAtiva = trilha.id
            e.clicar(clipe.id, trilha: trilha, comando: m.contains(.command), shift: m.contains(.shift))
            if m.intersection([.command, .shift]).isEmpty { e.player.pause(); e.irPara(Double(p.x) / e.zoom) }
        }
        .help("\(clipe.rotulo)\n\(relogio(clipe.inicio)) – \(relogio(clipe.fim))")
        .contextMenu { MenuClipe(clipe: clipe, trilha: trilha) }
    }

    /// Largura da ponta que apara o clipe. Num clipe estreito ela diminui, e num muito estreito some: arrastar sempre move.
    static func ponta(_ w: CGFloat) -> CGFloat { w < 24 ? 0 : min(7, w / 6) }
    @ViewBuilder func alca(_ w: CGFloat, _ lado: HorizontalEdge) -> some View {
        let p = Self.ponta(w)
        if p > 0 { Color.clear.frame(width: p).contentShape(Rectangle()).pointerStyle(.frameResize(position: lado == .leading ? .leading : .trailing)) }
    }

    func arraste(_ w: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: .named("faixa"))
            .onChanged { g in
                if original.v == nil {
                    original.v = clipe
                    let local = g.startLocation.x - CGFloat(clipe.inicio * e.zoom)   // onde, no clipe, o toque começou
                    let p = Self.ponta(w)
                    pegada.v = local < p ? .pontaEsquerda : (local > w - p ? .pontaDireita : .mover)
                    e.soltarFoco(); e.trilhaAtiva = trilha.id
                    if pegada.v == .mover { e.focar(clipe.id) } else { e.selecao = clipe.id }
                    juntos.v = e.selecoes.count > 1 ? Dictionary(uniqueKeysWithValues: e.grupo.map { ($0.clipe.id, $0.clipe.inicio) }) : [:]
                    e.comecarArraste()
                }
                guard let o = original.v else { return }
                let dt = Double(g.translation.width) / e.zoom
                if !juntos.v.isEmpty {
                    // o grupo inteiro anda junto, sem passar do zero
                    let passo = max(-(juntos.v.values.min() ?? 0), ima(o.inicio + dt, fim: o.duracao, trilha: trilha) - o.inicio)
                    e.arrastar { p in Estado.deslocar(&p, juntos.v, passo) }
                    return
                }
                if pegada.v == .mover {
                    // para outra trilha do mesmo tipo (ou para a faixa de trilha nova, embaixo de todas)
                    let i = e.projeto.trilhas.firstIndex { $0.id == trilha.id } ?? 0
                    let n = Int((g.translation.height / alturaTrilha).rounded())
                    let alvo = i + n
                    let ok = alvo == e.projeto.trilhas.count || (e.projeto.trilhas.indices.contains(alvo) && e.projeto.trilhas[alvo].tipo == trilha.tipo)
                    linhas.v = ok ? n : 0
                    e.arrastandoDe = trilha.id
                }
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
                        // não passa do fim do arquivo (imagens: até 10 minutos)
                        let limite = tipoMidia(o.arquivo) == .imagem ? Imagens.duracaoMaxima : (e.duracoes[o.arquivo] ?? .infinity)
                        let fim = min(o.inicio + limite - o.de, max(o.inicio + 0.05, ima(o.fim + dt, fim: 0, trilha: p.trilhas[i])))
                        c.duracao = fim - o.inicio
                    }
                    p.trilhas[i].clipes[j] = c
                }
            }
            .onEnded { _ in
                original.v = nil; juntos.v = [:]
                let n = linhas.v
                linhas.v = 0
                e.arrastandoDe = nil
                if n != 0, let i = e.projeto.trilhas.firstIndex(where: { $0.id == trilha.id }) {
                    let alvo = i + n
                    if alvo == e.projeto.trilhas.count {
                        // embaixo de todas: trilha nova do mesmo tipo
                        let nova = Trilha(nome: (trilha.tipo == .video ? "Vídeo " : "Áudio ") + "\(e.projeto.trilhas.filter { $0.tipo == trilha.tipo }.count + 1)", tipo: trilha.tipo)
                        e.arrastar { p in p.trilhas.append(nova); Estado.passar(&p, clipe: clipe.id, de: trilha.id, para: nova.id) }
                        e.trilhaAtiva = nova.id
                    } else if e.projeto.trilhas.indices.contains(alvo) {
                        let para = e.projeto.trilhas[alvo].id
                        e.arrastar { p in Estado.passar(&p, clipe: clipe.id, de: trilha.id, para: para) }
                        e.trilhaAtiva = para
                    }
                }
                e.terminarArraste()
            }
    }

    /// Ímã: gruda no cursor e nas pontas dos outros clipes quando chega a 8 pixels.
    func ima(_ t: Double, fim d: Double, trilha: Trilha) -> Double {
        var alvos = [0, e.cabeca] + e.projeto.marcadores
        for tr in e.projeto.trilhas { for c in tr.clipes where c.id != clipe.id && juntos.v[c.id] == nil { alvos.append(c.inicio); alvos.append(c.fim) } }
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
    func sel() { e.focar(clipe.id); e.trilhaAtiva = trilha.id }
    var body: some View {
        Button(e.tocando ? "Pausar" : "Tocar") { e.tocarPausar() }.keyboardShortcut(.space, modifiers: [])
        Divider()
        Button("Recortar") { sel(); e.recortar() }.keyboardShortcut("x")
        Button("Copiar") { sel(); e.copiar() }.keyboardShortcut("c")
        Button("Colar no cursor") { e.trilhaAtiva = trilha.id; e.colar() }.keyboardShortcut("v")
        Button("Duplicar") { sel(); e.duplicar() }.keyboardShortcut("d")
        Button("Apagar") { sel(); e.apagarSelecao() }.keyboardShortcut(.delete, modifiers: [])
        Divider()
        Button("Dividir em dois no cursor") { sel(); e.cortarNoCursor() }.keyboardShortcut("b")
        if trilha.tipo == .video {
            Button("Separar o som") { sel(); e.separarSom() }.keyboardShortcut("b", modifiers: [.command, .option])
        }
        Button("Aparar até o cursor") { sel(); e.aparar() }.keyboardShortcut("/", modifiers: [.option])
        Button("Mover para uma trilha nova") { e.moverParaTrilhaNova(clipe.id, de: trilha.id) }
        Button("Marcador no cursor") { e.marcarNoCursor() }.keyboardShortcut("m", modifiers: [])
        Divider()
        if trilha.tipo == .video {
            Button(clipe.pip == nil ? "Pequeno num canto (PIP)" : "Tela cheia") { sel(); e.porPip(clipe.pip == nil) }
            if tipoMidia(clipe.arquivo) == .imagem { MenuMovimento(e: e, antes: { if !e.selecoes.contains(clipe.id) { sel() } }) }
            Button("Fusão com o clipe anterior") { sel(); e.fusaoComAnterior(0.5) }.keyboardShortcut("t")
        }
        Button("Volume normal (0 dB)") { sel(); e.mudar { p in mudarClipe(&p) { $0.volumeDB = 0 } } }
        if trilha.tipo == .video { Button("Abertura e fechamento…") { sel(); e.folhaCartoes = true } }
        if e.gravaveis.contains(clipe.arquivo) { Button("Limpar gravação…") { sel(); e.abrirLimpeza(clipe.arquivo) } }
        Button("Silenciar o clipe") { sel(); e.mudar { p in mudarClipe(&p) { $0.volumeDB = -100 } } }
        Button("Tirar entrada e saída suaves") { sel(); e.mudar { p in mudarClipe(&p) { $0.fadeEntrada = 0; $0.fadeSaida = 0 } } }
    }
    func mudarClipe(_ p: inout Projeto, _ f: (inout Clipe) -> Void) {
        guard let i = p.trilhas.firstIndex(where: { $0.id == trilha.id }), let j = p.trilhas[i].clipes.firstIndex(where: { $0.id == clipe.id }) else { return }
        f(&p.trilhas[i].clipes[j])
    }
}

/// Linha tracejada laranja de um marcador.
struct LinhaMarcador: View {
    var body: some View {
        GeometryReader { g in
            Path { p in p.move(to: CGPoint(x: g.size.width / 2, y: 0)); p.addLine(to: CGPoint(x: g.size.width / 2, y: g.size.height)) }
                .stroke(Color.orange, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
        }
    }
}

/// Bandeirinha do marcador na régua: clique leva o cursor até ele; botão direito tira.
struct Bandeira: View {
    @EnvironmentObject var e: Estado
    let t: Double
    var body: some View {
        Path { p in p.move(to: .zero); p.addLine(to: CGPoint(x: 10, y: 0)); p.addLine(to: CGPoint(x: 10, y: 7)); p.addLine(to: CGPoint(x: 0, y: 12)); p.closeSubpath() }
            .fill(Color.orange)
            .frame(width: 10, height: 12)
            .contentShape(Rectangle())
            .onTapGesture { e.soltarFoco(); e.player.pause(); e.irPara(t) }
            .help("Marcador em \(relogio(t, fps: e.projeto.formato.fps)): clique para levar o cursor até aqui")
            .contextMenu {
                Button("Levar o cursor até aqui") { e.player.pause(); e.irPara(t) }
                Button("Tirar este marcador") { e.tirarMarcador(t) }
            }
    }
}

/// Itens de marcador nos menus do botão direito (régua e trilhas).
struct MenuMarcadores: View {
    @EnvironmentObject var e: Estado
    let aqui: Double
    var body: some View {
        Button("Pôr marcador aqui") { e.marcar(aqui) }
        Button("Marcador no cursor") { e.marcarNoCursor() }.keyboardShortcut("m", modifiers: [])
        if !e.projeto.marcadores.isEmpty {
            Button("Marcador anterior") { e.irMarcador(proximo: false) }.keyboardShortcut(.leftArrow, modifiers: [.option])
            Button("Próximo marcador") { e.irMarcador(proximo: true) }.keyboardShortcut(.rightArrow, modifiers: [.option])
            Button("Tirar todos os marcadores") { e.tirarTodosMarcadores() }
        }
    }
}
