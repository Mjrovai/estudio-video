import AVFoundation
import EstudioCore
import SwiftUI

extension Estado {
    /// Põe o clipe selecionado pequeno num canto (ou de volta na tela cheia).
    /// Se algum vídeo o cobre, ele vai para uma trilha por cima.
    func porPip(_ sim: Bool) {
        guard let (i, j) = clipeSelecionado, projeto.trilhas[i].tipo == .video else { mensagem = "Selecione um vídeo ou uma foto na linha do tempo."; return }
        let c = projeto.trilhas[i].clipes[j]
        func junto(_ o: Clipe) -> Bool { o.id != c.id && o.inicio < c.fim - 0.01 && o.fim > c.inicio + 0.01 }
        let video = projeto.trilhas.enumerated().filter { $0.element.tipo == .video }
        let coberto = video.contains { $0.offset < i && $0.element.clipes.contains { junto($0) && $0.pip == nil } }
        let temEmbaixo = video.contains { $0.offset != i && $0.element.clipes.contains(where: junto) }
        mudar { p in
            p.trilhas[i].clipes[j].pip = sim ? (c.pip ?? Pip()) : nil
            guard sim, coberto else { return }
            let m = p.trilhas[i].clipes.remove(at: j)
            if let k = p.trilhas.firstIndex(where: { $0.tipo == .video }), k < i, !p.trilhas[k].clipes.contains(where: junto) { p.trilhas[k].clipes.append(m) }
            else { p.trilhas.insert(Trilha(nome: "Pequeno", tipo: .video, clipes: [m]), at: 0) }
        }
        selecao = c.id
        if sim {
            if cabeca < c.inicio || cabeca >= c.fim { irPara(c.inicio + min(0.5, c.duracao / 2)) }
            mensagem = !temEmbaixo ? "Não há outro vídeo neste trecho: ponha um numa trilha abaixo, para aparecer atrás."
                : coberto ? "O clipe foi para uma trilha por cima das outras. Arraste-o na tela do vídeo para mudar o lugar." : "Arraste-o na tela do vídeo para mudar o lugar; puxe a bolinha para mudar o tamanho."
        }
    }
}

struct PainelPip: View {
    @EnvironmentObject var e: Estado
    let i: Int, j: Int

    func liga<T>(_ k: WritableKeyPath<Pip, T>) -> Binding<T> {
        let p = e.projeto.trilhas[i].clipes[j].pip ?? Pip()
        return Binding(get: { p[keyPath: k] }, set: { v in e.mudar { $0.trilhas[i].clipes[j].pip?[keyPath: k] = v } })
    }
    func controle(_ nome: String, _ k: WritableKeyPath<Pip, Double>, _ faixa: ClosedRange<Double>, _ texto: String) -> some View {
        HStack {
            Text(nome).foregroundStyle(.secondary).frame(width: 62, alignment: .leading)
            Slider(value: Binding(get: { e.projeto.trilhas[i].clipes[j].pip?[keyPath: k] ?? 0 }, set: { v in e.arrastar { $0.trilhas[i].clipes[j].pip?[keyPath: k] = v } }), in: faixa) { ed in
                if ed { e.comecarArraste() } else { e.terminarArraste() }
            }
            Text(texto).font(.system(.caption, design: .monospaced)).frame(width: 40, alignment: .trailing)
        }
    }

    var body: some View {
        let c = e.projeto.trilhas[i].clipes[j]
        Text("Lugar na tela").font(.subheadline.bold())
        Picker("", selection: Binding(get: { c.pip != nil }, set: { e.porPip($0) })) {
            Text("Tela cheia").tag(false); Text("Pequeno num canto").tag(true)
        }.pickerStyle(.segmented).labelsHidden()
        if let p = c.pip {
            HStack(alignment: .top, spacing: 14) {
                Grid(horizontalSpacing: 3, verticalSpacing: 3) {
                    ForEach([0, 0.5, 1.0], id: \.self) { y in
                        GridRow {
                            ForEach([0, 0.5, 1.0], id: \.self) { x in
                                Button { e.mudar { $0.trilhas[i].clipes[j].pip?.x = x; $0.trilhas[i].clipes[j].pip?.y = y } } label: {
                                    RoundedRectangle(cornerRadius: 2).fill(abs(p.x - x) < 0.01 && abs(p.y - y) < 0.01 ? Color.accentColor : Color.secondary.opacity(0.3)).frame(width: 26, height: 16)
                                }.buttonStyle(.plain)
                            }
                        }
                    }
                }
                Text("Ou arraste na tela do vídeo; a bolinha muda o tamanho.").font(.caption).foregroundStyle(.secondary)
            }
            controle("Tamanho", \.tamanho, 0.1...0.9, "\(Int((p.tamanho * 100).rounded()))%")
            Picker("Forma", selection: liga(\.forma)) {
                Text("Reta").tag(Pip.Forma.retangulo); Text("Redonda").tag(Pip.Forma.arredondado); Text("Círculo").tag(Pip.Forma.circulo)
            }.pickerStyle(.segmented)
            controle("Borda", \.borda, 0...3, p.borda < 0.1 ? "sem" : String(format: "%.1f", p.borda))
            if p.borda >= 0.1 {
                EscolhaCor(nome: "Cor da borda", atual: p.corBorda, livre: Binding(get: { Color(cgColor: DesenhoTitulo.cor(p.corBorda)) }, set: { n in
                    if let h = corHex(n), h != p.corBorda { e.mudar { $0.trilhas[i].clipes[j].pip?.corBorda = h } }
                })) { h in e.mudar { $0.trilhas[i].clipes[j].pip?.corBorda = h } }
            }
        }
    }
}

/// Contorno do clipe pequeno sobre o player, para arrastar e mudar o tamanho. A imagem acompanha quando se solta.
struct SobrePip: View {
    @EnvironmentObject var e: Estado
    @StateObject private var medidas = Guarda<[String: CGSize]>([:])
    @StateObject private var pego = Guarda<(Pip, CGRect)?>(nil)

    var ativos: [Clipe] {
        // o de cima por último, para ser o primeiro a receber o clique
        e.projeto.trilhas.filter { $0.tipo == .video && !$0.muda }.reversed().flatMap { $0.clipes.filter { $0.pip != nil && $0.inicio <= e.cabeca && e.cabeca < $0.fim } }
    }

    var body: some View {
        let lista = ativos
        GeometryReader { g in
            let s = min(g.size.width / e.tela.width, g.size.height / e.tela.height)
            ZStack(alignment: .topLeading) {
                Color.clear.allowsHitTesting(false)
                ForEach(lista) { c in
                    if let pip = c.pip, let m = medidas.v[c.arquivo] {
                        let q = pip.quadro(midia: m, tela: e.tela), sel = e.selecao == c.id && !e.tocando
                        Rectangle().fill(Color.white.opacity(0.001))
                            .overlay { if sel { Rectangle().strokeBorder(Color.yellow, style: StrokeStyle(lineWidth: 1.5, dash: [5, 3])) } }
                            .frame(width: q.width * s, height: q.height * s)
                            .overlay(alignment: .bottomTrailing) {
                                if sel {
                                    Circle().fill(Color.yellow).overlay(Circle().stroke(Color.black.opacity(0.5))).frame(width: 14, height: 14).offset(x: 5, y: 5)
                                        .gesture(arraste(c, s) { p, q0, d in
                                            // o canto de cima à esquerda fica parado
                                            let h = min(e.tela.height - q0.minY - Pip.margem * e.tela.height, max(0.08 * e.tela.height, q0.height + max(d.height, d.width * q0.height / q0.width)))
                                            p.tamanho = min(0.9, h / e.tela.height); lugar(&p, q0.origin, p.quadro(midia: m, tela: e.tela).size)
                                        })
                                }
                            }
                            .offset(x: q.minX * s, y: q.minY * s)
                            .gesture(arraste(c, s) { p, q0, d in lugar(&p, CGPoint(x: q0.minX + d.width, y: q0.minY + d.height), q0.size) })
                            .onTapGesture { e.soltarFoco(); e.player.pause(); e.selecao = c.id }
                    }
                }
            }
            .frame(width: e.tela.width * s, height: e.tela.height * s)
            .coordinateSpace(name: "pip")
            .position(x: g.size.width / 2, y: g.size.height / 2)
        }
        .task(id: lista.map(\.arquivo)) {
            for c in lista where medidas.v[c.arquivo] == nil { medidas.v[c.arquivo] = await SobrePip.medir(e.projeto.url(de: c, pasta: e.pasta)) }
        }
    }

    func lugar(_ p: inout Pip, _ o: CGPoint, _ t: CGSize) {
        let m = Pip.margem * e.tela.height
        func um(_ v: CGFloat, _ livre: CGFloat) -> Double { livre < 1 ? 0.5 : min(1, max(0, Double((v - m) / livre))) }
        p.x = um(o.x, e.tela.width - 2 * m - t.width); p.y = um(o.y, e.tela.height - 2 * m - t.height)
    }

    func arraste(_ c: Clipe, _ s: CGFloat, _ f: @escaping (inout Pip, CGRect, CGSize) -> Void) -> some Gesture {
        DragGesture(minimumDistance: 2, coordinateSpace: .named("pip")).onChanged { g in
            if pego.v == nil, let p = c.pip, let m = medidas.v[c.arquivo] {
                pego.v = (p, p.quadro(midia: m, tela: e.tela)); e.soltarFoco(); e.player.pause(); e.selecao = c.id; e.comecarArraste()
            }
            guard let (p0, q0) = pego.v else { return }
            var p = p0; f(&p, q0, CGSize(width: g.translation.width / s, height: g.translation.height / s))
            e.arrastar { proj in
                for i in proj.trilhas.indices { if let j = proj.trilhas[i].clipes.firstIndex(where: { $0.id == c.id }) { proj.trilhas[i].clipes[j].pip = p } }
            }
        }.onEnded { _ in if pego.v != nil { pego.v = nil; e.terminarArraste() } }
    }

    static func medir(_ u: URL) async -> CGSize? {
        if tipoMidia(u.path) == .imagem { return Imagens.tamanho(u) }
        guard let f = try? await AVURLAsset(url: u).loadTracks(withMediaType: .video).first, let (t, m) = try? await f.load(.naturalSize, .preferredTransform) else { return nil }
        let r = CGRect(origin: .zero, size: t).applying(m); return CGSize(width: abs(r.width), height: abs(r.height))
    }
}
