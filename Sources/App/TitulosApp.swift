import AppKit
import EstudioCore
import SwiftUI

enum ModeloTitulo: String, CaseIterable {
    case abertura = "Título de abertura", letreiro = "Letreiro com nome e cargo", creditos = "Créditos finais"
}

extension Estado {
    var tituloSelecionado: Int? { tituloSel.flatMap { s in projeto.titulos.firstIndex { $0.id == s } } }

    func novoTitulo(_ m: ModeloTitulo) {
        let t: Titulo
        switch m {
        case .abertura: t = .abertura(em: cabeca)
        case .letreiro: t = .letreiro(em: cabeca)
        case .creditos: t = .creditos(em: projeto.duracao)      // depois do fim do vídeo
        }
        mudar { $0.titulos.append(t) }
        tituloSel = t.id
        player.pause(); irPara(t.inicio + t.transicao + 0.05)
        mensagem = "\(m.rawValue): escreva o texto no painel da direita."
    }

    /// Título de abertura antes do vídeo: empurra tudo e põe o título no espaço aberto.
    func tituloAntes() {
        var t = Titulo.abertura(em: 0); t.fundo = .tela; t.entrada = .suave
        mudar { $0.abrirEspaco(em: 0, de: t.duracao, pasta: pasta); $0.titulos.append(t) }
        tituloSel = t.id
        player.pause(); irPara(t.transicao + 0.05)
        mensagem = "O vídeo, os sons e as legendas foram 4 s para a frente. Escreva o título no painel da direita."
    }

    func abrirEspaco(_ d: Double) {
        let t = cabeca
        mudar { $0.abrirEspaco(em: t, de: d, pasta: pasta) }
        mensagem = "Tudo depois do cursor foi \(String(format: "%g", d)) s para a frente, em todas as trilhas."
    }

    func fecharEspaco() {
        let t = cabeca
        guard projeto.vazio(em: t) != nil else { mensagem = "Não há espaço vazio em todas as trilhas no cursor."; return }
        var d = 0.0
        mudar { d = $0.fecharEspaco(em: t) }
        mensagem = "Espaço de \(String(format: "%.1f", d)) s fechado."
    }

    /// Muda um título. `juntar`: teclas ou movimentos seguidos viram um só desfazer.
    func mudarTitulo(_ id: String, juntar: Bool = false, _ f: (inout Titulo) -> Void) {
        guard let i = projeto.titulos.firstIndex(where: { $0.id == id }) else { return }
        if !(juntar && edicaoTexto == id) { comecarArraste() }
        edicaoTexto = juntar ? id : nil
        let antes = projeto.duracao
        arrastar { f(&$0.titulos[i]) }
        if projeto.duracao != antes { remontar() }
    }

    func apagarTitulo() {
        guard let i = tituloSelecionado else { return }
        mudar { $0.titulos.remove(at: i) }
        tituloSel = nil
    }

    /// Cópia logo depois do original (ou no cursor, ao colar).
    func porCopiaTitulo(_ t: Titulo, em inicio: Double) {
        var n = t; n.id = UUID().uuidString; n.inicio = inicio; n.fim = inicio + t.duracao
        mudar { $0.titulos.append(n) }
        tituloSel = n.id
    }
}

struct MenuTitulos: View {
    @EnvironmentObject var e: Estado
    var body: some View {
        Button("Título antes do vídeo (empurra tudo)") { e.tituloAntes() }
        Divider()
        ForEach(ModeloTitulo.allCases, id: \.self) { m in Button(m == .creditos ? m.rawValue : "\(m.rawValue), no cursor") { e.novoTitulo(m) } }
    }
}

/// Empurrar ou puxar todas as trilhas a partir do cursor.
struct MenuEspaco: View {
    let e: Estado
    var body: some View {
        Menu("Empurrar tudo a partir do cursor") { ForEach([1.0, 2, 4, 5, 10], id: \.self) { d in Button("\(Int(d)) s") { e.abrirEspaco(d) } } }
        Button("Fechar o espaço vazio no cursor") { e.fecharEspaco() }
    }
}

func corHex(_ c: Color) -> String? {
    guard let n = NSColor(c).usingColorSpace(.deviceRGB) else { return nil }
    return String(format: "#%02X%02X%02X", Int((n.redComponent * 255).rounded()), Int((n.greenComponent * 255).rounded()), Int((n.blueComponent * 255).rounded()))
}

/// Cores prontas, com um clique, e o seletor do macOS para as outras.
struct EscolhaCor: View {
    let nome: String
    let atual: String
    let livre: Binding<Color>
    let escolher: (String) -> Void
    static let prontas = [("Branco", "#FFFFFF"), ("Preto", "#000000"), ("Cinza", "#8E8E93"), ("Azul-marinho", "#0B2A4A"), ("Azul", "#1E88E5"), ("Verde", "#2E9E5B"),
                          ("Amarelo", "#FFD60A"), ("Laranja", "#F28C28"), ("Vermelho", "#E03131"), ("Rosa", "#E64980"), ("Roxo", "#7048E8"), ("Marrom", "#8A5A2B")]
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack { Text(nome); Spacer(); ColorPicker("Outra", selection: livre, supportsOpacity: false).font(.caption) }
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(24), spacing: 6), count: 6), alignment: .leading, spacing: 6) {
                ForEach(Self.prontas, id: \.1) { c in
                    let sel = c.1 == atual.uppercased()
                    Button { escolher(c.1) } label: {
                        RoundedRectangle(cornerRadius: 5).fill(Color(cgColor: DesenhoTitulo.cor(c.1)))
                            .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(sel ? Color.accentColor : Color.secondary.opacity(0.5), lineWidth: sel ? 3 : 1))
                            .frame(width: 24, height: 20)
                    }.buttonStyle(.plain).help(c.0).accessibilityLabel("\(nome): \(c.0)")
                }
            }
        }
    }
}

// MARK: - Linha do tempo

let corTitulo = Color(red: 0.55, green: 0.42, blue: 0.78)

struct CabecalhoTitulos: View {
    @EnvironmentObject var e: Estado
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "textformat").foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text("Títulos").font(.callout)
                Text(e.projeto.titulos.count == 1 ? "1 texto" : "\(e.projeto.titulos.count) textos").font(.caption2).foregroundStyle(.secondary)
            }
            Spacer()
            Menu { MenuTitulos() } label: { Image(systemName: "plus") }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("Novo título")
        }
        .padding(.horizontal, 8).frame(height: alturaTrilha)
        .background(Color(nsColor: .controlBackgroundColor))
        .overlay(alignment: .bottom) { Divider() }
        .contextMenu { MenuTitulos() }
    }
}

struct FaixaTitulos: View {
    @EnvironmentObject var e: Estado
    let largura: CGFloat
    var body: some View {
        ZStack(alignment: .topLeading) {
            Rectangle().fill(Color.clear).contentShape(Rectangle())
                .onTapGesture(coordinateSpace: .named("titulos")) { p in
                    e.soltarFoco(); e.tituloSel = nil; e.player.pause(); e.irPara(Double(p.x) / e.zoom)
                }
            ForEach(e.projeto.titulos) { t in BlocoTitulo(titulo: t).zIndex(e.tituloSel == t.id ? 1 : 0) }
        }
        .frame(width: largura, height: alturaTrilha)
        .coordinateSpace(name: "titulos")
        .overlay(alignment: .bottom) { Divider() }
        .contextMenu { MenuTitulos() }
    }
}

struct BlocoTitulo: View {
    @EnvironmentObject var e: Estado
    let titulo: Titulo
    @StateObject private var original = Guarda<Titulo?>(nil)
    @StateObject private var pegada = Guarda<Pegada>(.mover)

    var body: some View {
        let w = max(2, CGFloat(titulo.duracao * e.zoom)), sel = e.tituloSel == titulo.id
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 4).fill(corTitulo.opacity(0.9))
            if w > 20 {
                VStack(alignment: .leading, spacing: 1) {
                    Text(titulo.texto.isEmpty ? titulo.apoio : titulo.texto).font(.system(size: 11, weight: .semibold))
                    Text(titulo.apoio.replacingOccurrences(of: "\n", with: " / ")).font(.system(size: 9)).opacity(0.85)
                }.foregroundStyle(.white).lineLimit(1).padding(.horizontal, 5).padding(.vertical, 4)
            }
            RoundedRectangle(cornerRadius: 4).strokeBorder(sel ? Color.yellow : Color.black.opacity(0.35), lineWidth: sel ? 2 : 1)
        }
        .frame(width: w, height: alturaTrilha - 6)
        .clipShape(RoundedRectangle(cornerRadius: 4)).contentShape(Rectangle())
        .offset(x: CGFloat(titulo.inicio * e.zoom), y: 3)
        .gesture(arraste(w))
        .onTapGesture(coordinateSpace: .named("titulos")) { p in
            e.soltarFoco(); e.tituloSel = titulo.id; e.player.pause(); e.irPara(Double(p.x) / e.zoom)
        }
        .help("\(titulo.texto)\n\(relogio(titulo.inicio)) – \(relogio(titulo.fim))")
        .contextMenu {
            Button("Duplicar") { e.porCopiaTitulo(titulo, em: titulo.fim) }
            Button("Apagar título") { e.tituloSel = titulo.id; e.apagarTitulo() }
            Divider()
            MenuTitulos()
        }
    }

    func arraste(_ w: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: .named("titulos"))
            .onChanged { g in
                if original.v == nil {
                    original.v = titulo
                    let local = g.startLocation.x - CGFloat(titulo.inicio * e.zoom)
                    pegada.v = local < 6 ? .pontaEsquerda : (local > w - 6 ? .pontaDireita : .mover)
                    e.soltarFoco(); e.tituloSel = titulo.id; e.comecarArraste()
                }
                guard let o = original.v, let i = e.projeto.titulos.firstIndex(where: { $0.id == titulo.id }) else { return }
                let dt = Double(g.translation.width) / e.zoom
                e.arrastar { p in
                    switch pegada.v {
                    case .mover: p.titulos[i].inicio = max(0, ima(o.inicio + dt)); p.titulos[i].fim = p.titulos[i].inicio + o.duracao
                    case .pontaEsquerda: p.titulos[i].inicio = min(o.fim - 0.3, max(0, ima(o.inicio + dt)))
                    case .pontaDireita: p.titulos[i].fim = max(o.inicio + 0.3, ima(o.fim + dt))
                    }
                }
            }
            .onEnded { _ in original.v = nil; e.terminarArraste() }
    }

    /// Gruda no cursor, nos marcadores e nas pontas dos clipes de vídeo.
    func ima(_ t: Double) -> Double {
        let alvos = [0, e.cabeca] + e.projeto.marcadores + e.projeto.trilhas.filter { $0.tipo == .video }.flatMap(\.clipes).flatMap { [$0.inicio, $0.fim] }
            + e.projeto.titulos.filter { $0.id != titulo.id }.flatMap { [$0.inicio, $0.fim] }
        return alvos.min { abs($0 - t) < abs($1 - t) }.flatMap { abs($0 - t) < 6 / e.zoom ? $0 : nil } ?? t
    }
}

// MARK: - Preview

/// Os títulos do cursor por cima do player, com o mesmo desenho do vídeo exportado. O selecionado se arrasta com o mouse.
struct SobreTitulos: View {
    @EnvironmentObject var e: Estado
    @StateObject private var cache = Guarda<[String: (Titulo, CGImage)]>([:])
    @StateObject private var pego = Guarda<Titulo?>(nil)

    var body: some View {
        let ativos = e.projeto.titulos.filter { $0.inicio <= e.cabeca && e.cabeca < $0.fim }.sorted { $0.inicio < $1.inicio }
        GeometryReader { g in
            let f = e.projeto.formato
            let s = min(g.size.width / CGFloat(f.largura), g.size.height / CGFloat(f.altura))
            let w = CGFloat(f.largura) * s, h = CGFloat(f.altura) * s
            ZStack(alignment: .topLeading) {
                ForEach(ativos) { t in
                    let k = t.estado(em: e.cabeca)
                    if let img = imagem(t) {
                        Image(decorative: img, scale: 1).resizable().frame(width: w, height: h)
                            .offset(y: h * k.falta * DesenhoTitulo.subida).opacity(k.alfa).allowsHitTesting(false)
                    }
                    let b = DesenhoTitulo.bloco(t, largura: f.largura, altura: f.altura)
                    Rectangle().fill(Color.white.opacity(0.001))
                        .overlay { if e.tituloSel == t.id && !e.tocando { Rectangle().strokeBorder(Color.yellow, style: StrokeStyle(lineWidth: 1, dash: [4, 3])) } }
                        .frame(width: max(10, b.width * s), height: max(10, b.height * s)).offset(x: b.minX * s, y: b.minY * s)
                        .gesture(DragGesture(minimumDistance: 2, coordinateSpace: .named("tela"))
                            .onChanged { m in
                                if pego.v == nil { pego.v = t; e.soltarFoco(); e.player.pause(); e.tituloSel = t.id; e.comecarArraste() }
                                guard let o = pego.v, let i = e.projeto.titulos.firstIndex(where: { $0.id == o.id }) else { return }
                                let (nx, ny) = SobreTitulos.lugar(o, b.size, CGSize(width: f.largura, height: f.altura), m.translation.width / s, m.translation.height / s)
                                e.arrastar { $0.titulos[i].x = nx; $0.titulos[i].y = ny }
                            }
                            .onEnded { _ in pego.v = nil })
                        .onTapGesture { e.soltarFoco(); e.player.pause(); e.tituloSel = t.id }
                }
            }
            .frame(width: w, height: h).clipped()
            .coordinateSpace(name: "tela")
            .position(x: g.size.width / 2, y: g.size.height / 2)
        }
    }

    /// Novo lugar (0 a 1) depois de mover dx, dy pixels do vídeo; gruda no centro.
    static func lugar(_ o: Titulo, _ b: CGSize, _ tela: CGSize, _ dx: CGFloat, _ dy: CGFloat) -> (Double, Double) {
        func um(_ v: Double, _ d: CGFloat, _ livre: CGFloat) -> Double {
            guard livre > 1 else { return v }
            let n = min(1, max(0, v + Double(d / livre)))
            return abs(n - 0.5) * Double(livre) < 12 ? 0.5 : n
        }
        return (um(o.x, dx, tela.width * 0.88 - b.width), um(o.y, dy, tela.height * 0.86 - b.height))
    }

    func imagem(_ t: Titulo) -> CGImage? {
        let d = t.desenho
        if let c = cache.v[t.id], c.0 == d { return c.1 }
        guard let img = DesenhoTitulo.imagem(t, largura: e.projeto.formato.largura, altura: e.projeto.formato.altura) else { return nil }
        DispatchQueue.main.async { cache.v[t.id] = (d, img) }
        return img
    }
}

// MARK: - Inspetor

struct PainelTitulo: View {
    @EnvironmentObject var e: Estado
    let i: Int

    func liga<T>(_ k: WritableKeyPath<Titulo, T>, juntar: Bool = false) -> Binding<T> {
        let t = e.projeto.titulos[i]
        return Binding(get: { t[keyPath: k] }, set: { v in e.mudarTitulo(t.id, juntar: juntar) { $0[keyPath: k] = v } })
    }
    func cor(_ k: WritableKeyPath<Titulo, String>) -> Binding<Color> {
        let t = e.projeto.titulos[i]
        return Binding(get: { Color(cgColor: DesenhoTitulo.cor(t[keyPath: k])) }, set: { c in
            guard let h = corHex(c) else { return }
            if h != t[keyPath: k] { e.mudarTitulo(t.id, juntar: true) { $0[keyPath: k] = h } }
        })
    }
    func campo(_ k: WritableKeyPath<Titulo, String>, _ alt: CGFloat) -> some View {
        let id = e.projeto.titulos[i].id
        return CampoTexto(ler: { e.projeto.titulos.first { $0.id == id }?[keyPath: k] ?? "" }, gravar: { v in e.mudarTitulo(id, juntar: true) { $0[keyPath: k] = v } })
            .id(id).frame(height: alt)
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.secondary.opacity(0.3)))
    }

    var body: some View {
        let t = e.projeto.titulos[i]
        Text("Título").font(.headline)
        Text("Texto").font(.caption).foregroundStyle(.secondary)
        campo(\.texto, 44)
        Text("Texto menor, embaixo (opcional)").font(.caption).foregroundStyle(.secondary)
        campo(\.apoio, 70)
        Divider()
        Picker("Letra", selection: liga(\.fonte)) { ForEach(DesenhoTitulo.fontes, id: \.nome) { Text($0.nome).tag($0.nome) } }
        HStack {
            Text("Tamanho"); Slider(value: liga(\.tamanho, juntar: true), in: 3...20)
            Text(String(format: "%.0f", t.tamanho)).font(.system(.caption, design: .monospaced)).frame(width: 22)
        }
        EscolhaCor(nome: "Cor da letra", atual: t.cor, livre: cor(\.cor)) { c in e.mudarTitulo(t.id) { $0.cor = c } }
        Picker("Fundo", selection: liga(\.fundo)) {
            Text("Nenhum").tag(Titulo.Fundo.nenhum); Text("Caixa").tag(Titulo.Fundo.caixa); Text("Tela toda").tag(Titulo.Fundo.tela)
        }.pickerStyle(.segmented)
        if t.fundo != .nenhum { EscolhaCor(nome: "Cor do fundo", atual: t.corFundo, livre: cor(\.corFundo)) { c in e.mudarTitulo(t.id) { $0.corFundo = c } } }
        if t.fundo == .caixa { HStack { Text("Opacidade"); Slider(value: liga(\.opacidadeFundo, juntar: true), in: 0.1...1) } }
        Divider()
        Text("Lugar na tela").font(.subheadline.bold())
        HStack(alignment: .top, spacing: 14) {
            Grid(horizontalSpacing: 3, verticalSpacing: 3) {
                ForEach([0, 0.5, 1.0], id: \.self) { y in
                    GridRow {
                        ForEach([0, 0.5, 1.0], id: \.self) { x in
                            let aqui = abs(t.x - x) < 0.01 && abs(t.y - y) < 0.01
                            Button {
                                e.mudarTitulo(t.id) { $0.x = x; $0.y = y; $0.alinhamento = x == 0 ? .esquerda : (x == 1 ? .direita : .centro) }
                            } label: { RoundedRectangle(cornerRadius: 2).fill(aqui ? Color.accentColor : Color.secondary.opacity(0.3)).frame(width: 26, height: 16) }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            Text("Ou arraste o texto na tela do vídeo.").font(.caption).foregroundStyle(.secondary)
        }
        Picker("Alinhar", selection: liga(\.alinhamento)) {
            Image(systemName: "text.alignleft").tag(Titulo.Alinhamento.esquerda)
            Image(systemName: "text.aligncenter").tag(Titulo.Alinhamento.centro)
            Image(systemName: "text.alignright").tag(Titulo.Alinhamento.direita)
        }.pickerStyle(.segmented)
        Divider()
        Picker("Entrada", selection: liga(\.entrada)) {
            Text("Corte").tag(Titulo.Entrada.corte); Text("Suave").tag(Titulo.Entrada.suave); Text("Subindo").tag(Titulo.Entrada.subir)
        }.pickerStyle(.segmented)
        if t.entrada != .corte {
            HStack { Text("Dura"); Slider(value: liga(\.transicao, juntar: true), in: 0.1...2); Text(String(format: "%.1f s", t.transicao)).font(.system(.caption, design: .monospaced)) }
        }
        Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 8) {
            GridRow { Text("Início").foregroundStyle(.secondary); CampoSegundos(valor: t.inicio) { v in e.mudarTitulo(t.id) { let d = $0.duracao; $0.inicio = max(0, v); $0.fim = $0.inicio + d } } }
            GridRow { Text("Duração").foregroundStyle(.secondary); CampoSegundos(valor: t.duracao) { v in e.mudarTitulo(t.id) { $0.fim = $0.inicio + max(0.3, v) } } }
        }
        HStack {
            Button("Duplicar") { e.porCopiaTitulo(t, em: t.fim) }
            Button("Apagar", role: .destructive) { e.apagarTitulo() }
        }
    }
}
