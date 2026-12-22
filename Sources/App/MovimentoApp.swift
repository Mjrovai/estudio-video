import AppKit
import EstudioCore
import SwiftUI

extension Movimento.Tipo {
    var nome: String {
        switch self {
        case .aproximar: return "Aproximar"; case .afastar: return "Afastar"
        case .direita: return "Deslizar para a direita"; case .esquerda: return "Deslizar para a esquerda"
        case .cima: return "Deslizar para cima"; case .baixo: return "Deslizar para baixo"
        case .livre: return "Do meu jeito"
        }
    }
}

extension Estado {
    var fotosSelecionadas: [Clipe] { grupo.filter { $0.trilha.tipo == .video && tipoMidia($0.clipe.arquivo) == .imagem }.map(\.clipe) }
    var tela: CGSize { CGSize(width: projeto.formato.largura, height: projeto.formato.altura) }

    /// Muda as fotos selecionadas (na ordem em que aparecem), com um só desfazer.
    func mudarFotos(_ f: (inout Clipe, Int) -> Void) {
        let ids = fotosSelecionadas.map(\.id)
        guard !ids.isEmpty else { mensagem = "Selecione uma foto na linha do tempo."; return }
        mudar { p in
            for i in p.trilhas.indices { for j in p.trilhas[i].clipes.indices {
                if let n = ids.firstIndex(of: p.trilhas[i].clipes[j].id) { f(&p.trilhas[i].clipes[j], n) }
            } }
        }
    }
    func movimentar(_ t: Movimento.Tipo?) {
        let fotos = fotosSelecionadas, pasta = pasta, tela = tela
        mudarFotos { c, _ in
            guard let t else { c.movimento = nil; return }
            var m = Movimento(t, intensidade: c.movimento?.intensidade ?? 0.2)
            // do meu jeito: começa do que já se via
            if t == .livre, let s = Imagens.tamanho(self.projeto.url(de: c, pasta: pasta)) {
                (m.de, m.ate) = FotoNaTela(foto: s, tela: tela, preencher: c.preencher).pontas(c.movimento ?? Movimento(.aproximar))
            }
            c.movimento = m
        }
        if t != nil, let f = fotos.first { mensagem = fotos.count == 1 ? "Movimento: \(t!.nome). Aperte espaço para ver." : "Movimento em \(fotos.count) fotos."; irPara(f.inicio) }
    }
    /// Uma aproxima, a seguinte afasta, e assim por diante.
    func alternarMovimento() {
        mudarFotos { c, n in c.movimento = Movimento(n % 2 == 0 ? .aproximar : .afastar, intensidade: c.movimento?.intensidade ?? 0.2) }
        mensagem = "Uma foto se aproxima, a seguinte se afasta."
    }
    func verMovimento(_ c: Clipe) {
        soltarFoco(); irPara(c.inicio); if !tocando { tocarPausar() }
    }
}

/// Menu de movimento para as fotos selecionadas.
struct MenuMovimento: View {
    let e: Estado
    var antes: () -> Void = {}
    var body: some View {
        Menu("Movimento da foto") {
            Button("Parada") { antes(); e.movimentar(nil) }
            Divider()
            ForEach(Movimento.Tipo.allCases.filter { $0 != .livre }, id: \.self) { t in Button(t.nome) { antes(); e.movimentar(t) } }
            Divider()
            Button("Preencher a tela") { antes(); e.mudarFotos { c, _ in c.preencher = true } }
            Button("Mostrar a foto inteira") { antes(); e.mudarFotos { c, _ in c.preencher = false } }
        }
    }
}

// MARK: - Inspetor

struct PainelFoto: View {
    @EnvironmentObject var e: Estado
    let i: Int, j: Int

    var body: some View {
        let c = e.projeto.trilhas[i].clipes[j]
        Text("Foto na tela").font(.subheadline.bold())
        Picker("", selection: Binding(get: { c.preencher }, set: { v in e.mudar { $0.trilhas[i].clipes[j].preencher = v } })) {
            Text("Inteira").tag(false); Text("Preencher a tela").tag(true)
        }.pickerStyle(.segmented).labelsHidden()
        Picker("Movimento", selection: Binding(get: { c.movimento?.tipo }, set: { e.movimentar($0) })) {
            Text("Parada").tag(Movimento.Tipo?.none)
            ForEach(Movimento.Tipo.allCases, id: \.self) { Text($0.nome).tag(Movimento.Tipo?.some($0)) }
        }
        if let m = c.movimento {
            QuadrosDaFoto(i: i, j: j, url: e.projeto.url(de: c, pasta: e.pasta)).id(c.id)
            // depois dos quadros: assim, ao sumir no "do meu jeito", não desloca o quadro que está sendo arrastado
            if m.tipo != .livre {
                HStack {
                    Text("Quanto se move").foregroundStyle(.secondary)
                    Slider(value: Binding(get: { m.intensidade }, set: { v in e.arrastar { $0.trilhas[i].clipes[j].movimento?.intensidade = v } }), in: 0.05...0.6) { ed in
                        if ed { e.comecarArraste() } else { e.terminarArraste() }
                    }
                    Text("\(Int((m.intensidade * 100).rounded()))%").font(.system(.caption, design: .monospaced)).frame(width: 36, alignment: .trailing)
                }.help("A força do movimento: quanto a foto se aproxima, se afasta ou desliza")
            }
            HStack(alignment: .top) {
                Text("Verde: onde começa. Laranja: onde termina. Arraste um quadro para mudar o lugar; puxe o canto para mudar o tamanho.").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button { e.verMovimento(c) } label: { Label("Ver", systemImage: "play.fill") }
            }
        }
    }
}

/// A foto pequena com os quadros de início e fim, para arrastar.
struct QuadrosDaFoto: View {
    @EnvironmentObject var e: Estado
    let i: Int, j: Int, url: URL
    @StateObject private var foto = Guarda<NSImage?>(nil)
    @StateObject private var pego = Guarda<(Int, Bool, Quadro, Quadro)?>(nil)     // qual quadro, pelo canto?, início e fim ao pegar

    var body: some View {
        let c = e.projeto.trilhas[i].clipes[j]
        let f = FotoNaTela(foto: Imagens.tamanho(url) ?? e.tela, tela: e.tela, preencher: c.preencher)
        let (q0, q1) = f.pontas(c.movimento)
        // área mostrada: a foto e, se ela não enche a tela, também as barras pretas
        let area = f.janela(Quadro()).union(CGRect(x: 0, y: 0, width: 1, height: 1))
        let prop = area.width * f.foto.width / (area.height * f.foto.height)
        let w = min(280, 210 * prop), h = w / prop
        let ex = w / area.width, ey = h / area.height
        let r = [q0, q1].map { q in let v = f.janela(q); return CGRect(x: (v.minX - area.minX) * ex, y: (v.minY - area.minY) * ey, width: v.width * ex, height: v.height * ey) }
        ZStack(alignment: .topLeading) {
            Color.black
            if let n = foto.v { Image(nsImage: n).resizable().frame(width: ex, height: ey).offset(x: -area.minX * ex, y: -area.minY * ey) }
            ForEach([1, 0], id: \.self) { k in
                let cor = k == 0 ? Color.green : Color.orange
                ZStack(alignment: .bottomTrailing) {
                    Rectangle().strokeBorder(cor, lineWidth: 2)
                    Rectangle().fill(cor).frame(width: 9, height: 9)
                }
                .overlay(alignment: k == 0 ? .topLeading : .topTrailing) {
                    Text(k == 0 ? "início" : "fim").font(.system(size: 9, weight: .bold)).foregroundStyle(.black).padding(.horizontal, 3).background(cor)
                }
                .frame(width: r[k].width, height: r[k].height).offset(x: r[k].minX, y: r[k].minY)
            }
        }
        .frame(width: w, height: h).clipped().contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 1).onChanged { g in
            if pego.v == nil {
                let p = g.startLocation
                func canto(_ k: Int) -> Bool { hypot(p.x - min(w, r[k].maxX) + 4, p.y - min(h, r[k].maxY) + 4) < 14 }
                // o canto ganha do meio; se o ponto está nos dois quadros, vale o menor
                let ordem = r[0].width <= r[1].width ? [0, 1] : [1, 0]
                guard let k = ordem.first(where: canto) ?? ordem.first(where: { r[$0].contains(p) }) else { return }
                pego.v = (k, canto(k), q0, q1); e.soltarFoco(); e.player.pause(); e.comecarArraste()
            }
            guard let (k, peloCanto, a, b) = pego.v else { return }
            var q = k == 0 ? a : b
            if peloCanto {
                let v = f.janela(q), cx = (v.midX - area.minX) * ex, cy = (v.midY - area.minY) * ey
                let d0 = hypot(g.startLocation.x - cx, g.startLocation.y - cy), d1 = hypot(g.location.x - cx, g.location.y - cy)
                q.zoom = q.zoom * d0 / max(4, d1)
            } else { q.x += g.translation.width / ex; q.y += g.translation.height / ey }
            q = f.preso(q)
            e.arrastar { p in
                guard let m = p.trilhas[i].clipes[j].movimento else { return }
                p.trilhas[i].clipes[j].movimento = Movimento(.livre, intensidade: m.intensidade, de: k == 0 ? q : a, ate: k == 1 ? q : b)
            }
        }.onEnded { _ in if pego.v != nil { pego.v = nil; e.terminarArraste() } })
        .task(id: url) { if let m = await Miniatura.fazer(url, tipo: .imagem) { foto.v = NSImage(cgImage: m, size: .zero) } }
    }
}

struct PainelGrupoFotos: View {
    @EnvironmentObject var e: Estado
    var body: some View {
        let n = e.fotosSelecionadas.count
        Text(n == 1 ? "Movimento da foto" : "Movimento das \(n) fotos").font(.subheadline.bold())
        HStack { Button("Alternar") { e.alternarMovimento() }; Button("Aproximar") { e.movimentar(.aproximar) }; Button("Afastar") { e.movimentar(.afastar) }; Button("Paradas") { e.movimentar(nil) } }
        HStack { Button("Preencher a tela") { e.mudarFotos { c, _ in c.preencher = true } }; Button("Inteiras") { e.mudarFotos { c, _ in c.preencher = false } } }
        Text("Alternar: uma se aproxima, a seguinte se afasta.").font(.caption).foregroundStyle(.secondary)
    }
}
