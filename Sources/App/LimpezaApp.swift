import AppKit
import AVFoundation
import EstudioCore
import SwiftUI
import UniformTypeIdentifiers

extension Corte.Motivo {
    var nome: String {
        switch self {
        case .pessoal: return "Pessoal"; case .avisos: return "Avisos"; case .tecnico: return "Técnico"; case .conversa: return "Conversa"
        case .pausa: return "Pausa"; case .repeticao: return "Repetição"; case .texto: return "Cortado no texto"
        }
    }
    var plural: String {
        switch self { case .pessoal: return "Pessoais"; case .tecnico: return "Técnicos"; case .conversa: return "Conversas"; case .pausa: return "Pausas"; case .repeticao: return "Repetições"; case .texto: return "No texto"; default: return nome }
    }
    var cor: Color {
        switch self { case .pessoal: return .red; case .avisos: return .orange; case .tecnico: return .purple; case .conversa: return .brown; case .pausa: return .blue; case .repeticao: return .teal; case .texto: return .gray }
    }
    var ajuda: String {
        switch self {
        case .pessoal: return "Alunos citados pelo nome, notas, contatos"; case .avisos: return "Prazos, grupos, a própria gravação"
        case .tecnico: return "Problemas de tela, som ou conexão"; case .conversa: return "Assuntos fora da aula"
        case .pausa: return "Mais de 2 s sem fala"; case .repeticao: return "Palavras ditas duas vezes seguidas"; case .texto: return "O que você marcou na transcrição"
        }
    }
}

/// m:ss, ou h:mm:ss numa gravação comprida.
func tempoCurto(_ t: Double) -> String {
    let s = max(0, Int(t.rounded(.down)))
    return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
}

extension Estado {
    /// Gravações na linha do tempo: vídeos e sons com mais de 20 s que não vieram do próprio app.
    var gravaveis: [String] {
        var v = Set<String>()
        return projeto.trilhas.flatMap(\.clipes).filter { tipoMidia($0.arquivo) != .imagem && !$0.arquivo.contains("/narracao-") && ($0.duracao > 20 || g($0.arquivo) != nil) }.map(\.arquivo).filter { v.insert($0).inserted }
    }
    private func g(_ a: String) -> Int? { projeto.gravacoes.firstIndex { $0.arquivo == a } }

    /// A gravação que a janela mostra. Ao salvar, o arquivo pode ter ido para a pasta do projeto: segue pelo nome.
    var limpandoAgora: String? {
        guard let l = limpando else { return nil }
        let usados = projeto.trilhas.flatMap(\.clipes).map(\.arquivo) + projeto.gravacoes.map(\.arquivo)
        if usados.contains(l) { return l }
        let n = (l as NSString).lastPathComponent
        return usados.first { ($0 as NSString).lastPathComponent == n }
    }
    var gravacao: Gravacao? { limpandoAgora.flatMap { a in projeto.gravacoes.first { $0.arquivo == a } } }

    func abrirLimpeza(_ arquivo: String? = nil) {
        let lista = gravaveis, sel = selecao.flatMap { id in projeto.trilhas.flatMap(\.clipes).first { $0.id == id }?.arquivo }
        guard let a = arquivo ?? (sel.flatMap { lista.contains($0) ? $0 : nil }) ?? lista.first(where: { a in projeto.gravacoes.contains { $0.arquivo == a } }) ?? lista.first(where: { tipoMidia($0) == .video }) ?? lista.first else {
            mensagem = "Ponha primeiro a gravação na linha do tempo."; return
        }
        limpando = a
        if let w = janelaLimpeza { w.makeKeyAndOrderFront(nil); return }
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1320, height: 800), styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
        w.title = "Limpar gravação"; w.isReleasedWhenClosed = false
        w.identifier = NSUserInterfaceItemIdentifier("revisao-limpeza")
        w.contentView = NSHostingView(rootView: JanelaLimpeza().environmentObject(self))
        w.center(); w.makeKeyAndOrderFront(nil); janelaLimpeza = w
    }

    /// Da tela de início: escolhe a gravação, cria o projeto na pasta e abre a limpeza.
    func deGravacao() {
        let painel = NSOpenPanel()
        painel.allowedContentTypes = [.movie, .audio]
        painel.message = "Escolha a aula ou reunião gravada. O arquivo original não muda."
        guard painel.runModal() == .OK, let u = painel.url else { return }
        novoComPasta(u.deletingPathExtension().lastPathComponent)
        guard projeto.trilhas.allSatisfy({ $0.clipes.isEmpty }) else { return }
        Task {
            let a = caminho(u); await colocar(a, trilha: nil, em: 0)
            guard !projeto.trilhas.allSatisfy({ $0.clipes.isEmpty }) else { return }
            if url != nil { salvar() }
            abrirLimpeza(projeto.trilhas.flatMap(\.clipes).first?.arquivo)
        }
    }

    func analisar(lingua: String, nomes: String) {
        guard tarefaNarracao == nil, let a = limpandoAgora else { return }
        let u = Projeto.url(a, pasta: pasta), deQuem = projeto.nome
        narrando = (0, "lendo o som"); mensagem = nil
        tarefaNarracao = Task {
            defer { narrando = nil; tarefaNarracao = nil }
            do {
                let ms = await Assistente.disponiveis(), id = UserDefaults.standard.string(forKey: "rascunhoModelo")
                let modelo = ms.first { $0.id == id } ?? ms.first
                var g = try await Limpeza.analisar(u, arquivo: a, lingua: lingua, nomes: nomes, com: modelo) { f, e in Task { @MainActor in if self.narrando != nil { self.narrando = (f, e) } } }
                guard projeto.nome == deQuem, let agora = limpandoAgora else { return }
                g.arquivo = agora
                guard !g.palavras.isEmpty else { mensagem = "Não encontrei fala nesta gravação."; return }
                anotar { p in p.gravacoes.removeAll { $0.arquivo == agora }; p.gravacoes.append(g) }
                mensagem = "\(g.cortes.count) cortes sugeridos. Nada foi cortado ainda." + (modelo == nil ? " Sem um modelo local aberto (Splash ou Ollama), só procurei pausas e repetições." : "")
            } catch { mensagem = Task.isCancelled ? "Análise cancelada." : error.localizedDescription }
        }
    }

    /// Mudança que não mexe no vídeo: pode ser desfeita, mas não remonta o player.
    func anotar(_ f: (inout Projeto) -> Void) { comecarArraste(); arrastar(f) }

    func decidir(_ ids: Set<String>, _ v: Bool?) {
        guard let a = limpandoAgora, let k = g(a) else { return }
        anotar { p in for i in p.gravacoes[k].cortes.indices where ids.contains(p.gravacoes[k].cortes[i].id) { p.gravacoes[k].cortes[i].cortar = v } }
    }

    func ajustar(_ id: String, inicio: Double = 0, fim: Double = 0) {
        guard let a = limpandoAgora, let k = g(a), let i = projeto.gravacoes[k].cortes.firstIndex(where: { $0.id == id }) else { return }
        anotar { p in
            var c = p.gravacoes[k].cortes[i]
            c.inicio = max(0, min(c.inicio + inicio, c.fim - 0.1)); c.fim = max(c.inicio + 0.1, c.fim + fim); p.gravacoes[k].cortes[i] = c
        }
    }

    /// Marca para cortar as palavras i…j da transcrição.
    func cortarTexto(_ r: ClosedRange<Int>) {
        guard let a = limpandoAgora, let k = g(a) else { return }
        let ps = projeto.gravacoes[k].palavras, n = Limpeza.nivelGuardado(Projeto.url(a, pasta: pasta))
        var (x, y) = Limpeza.limites(ps, r.lowerBound, r.upperBound)
        x = Limpeza.quieto(x, n, 0.08); y = Limpeza.quieto(y, n, 0.08)
        guard y - x > 0.05 else { return }
        anotar { p in p.gravacoes[k].cortes.append(Corte(x, y, .texto, cortar: true)); p.gravacoes[k].cortes.sort { $0.inicio < $1.inicio } }
    }

    /// Desmarca ou traz de volta tudo o que toca as palavras i…j.
    func manterTexto(_ r: ClosedRange<Int>) {
        guard let a = limpandoAgora, let k = g(a) else { return }
        let ps = projeto.gravacoes[k].palavras, x = ps[r.lowerBound].inicio, y = ps[r.upperBound].fim
        let tocam = projeto.gravacoes[k].cortes.filter { $0.cortar == true && $0.inicio < y - 0.02 && $0.fim > x + 0.02 }
        let fora = tocam.filter { projeto.cortado(a, $0) }
        if fora.isEmpty { decidir(Set(tocam.map(\.id)), false) } else { trazer(tocam) }
    }

    var pendentes: [Corte] { guard let a = limpandoAgora else { return [] }; return (gravacao?.cortes ?? []).filter { $0.cortar == true && !projeto.cortado(a, $0) } }

    /// Quanto sai com os cortes marcados (trechos que se cruzam contam uma vez).
    func soma(_ cs: [Corte]) -> Double {
        limpandoAgora.map { projeto.resta($0, cs) } ?? 0
    }

    func aplicarCortes() {
        guard let a = limpandoAgora else { return }
        let cs = pendentes; guard !cs.isEmpty else { return }
        pararTrecho()
        let onde = projeto.naFonte(a, cabeca)
        var s = 0.0
        mudar { p in s = p.cortar(a, cs.map { $0.inicio...$0.fim }, pasta: pasta) }
        if let o = onde { irPara(lugar(o) ?? 0) } else { irPara(min(cabeca, projeto.duracao)) }
        let pes = (gravacao?.cortes ?? []).filter { $0.motivo == .pessoal && $0.cortar == nil && !projeto.cortado(a, $0) }.count
        mensagem = "\(cs.count) corte\(cs.count == 1 ? " feito" : "s feitos"): saíram \(tempoCurto(s)). ⌘Z desfaz tudo." + (pes > 0 ? " Ainda há \(pes) trecho\(pes == 1 ? "" : "s") pessoa\(pes == 1 ? "l" : "is") por decidir." : "")
    }

    func trazer(_ cs: [Corte]) {
        guard let a = limpandoAgora, let k = g(a) else { return }
        pararTrecho()
        mudar { p in
            for c in cs {
                if p.cortado(a, c) { p.devolver(a, c.inicio, c.fim, pasta: pasta) }
                if let i = p.gravacoes[k].cortes.firstIndex(where: { $0.id == c.id }) { p.gravacoes[k].cortes[i].cortar = false }
            }
        }
        mensagem = "Trecho de volta no lugar."
    }

    /// Onde o instante s da gravação está na linha do tempo; se foi cortado, o primeiro ponto que ficou depois dele.
    func lugar(_ s: Double) -> Double? {
        guard let a = limpandoAgora else { return nil }
        if let t = projeto.naLinha(a, s) { return t }
        let cs = projeto.trilhas.flatMap(\.clipes).filter { $0.arquivo == a }
        return cs.filter { $0.de >= s }.min { $0.de < $1.de }?.inicio ?? cs.map(\.fim).max()
    }

    // MARK: ouvir

    func pararTrecho() {
        if let o = vigia { player.removeTimeObserver(o); vigia = nil }
        player.pause(); tocando = false
    }
    func pararEm(_ t: Double) { quando(t) { self.pararTrecho() } }
    private func quando(_ t: Double, _ f: @escaping @MainActor () -> Void) {
        if let o = vigia { player.removeTimeObserver(o) }
        vigia = player.addBoundaryTimeObserver(forTimes: [NSValue(time: CMTime(seconds: t, preferredTimescale: 600))], queue: .main) { MainActor.assumeIsolated { f() } }
    }
    /// Toca de a até b da gravação.
    func ouvir(_ a: Double, _ b: Double) {
        pararTrecho()
        guard let x = lugar(max(0, a)), let y = lugar(b), y > x else { return }
        irPara(x); quando(min(y, projeto.duracao - 0.05)) { self.pararTrecho() }
        player.play(); tocando = true
    }
    /// Toca o que vem antes do corte e pula para o que vem depois, como vai ficar.
    func comoFica(_ c: Corte) {
        pararTrecho()
        guard let a = lugar(c.inicio), let b = lugar(c.fim), b > a else { return }
        irPara(max(0, a - 3))
        func depois() {
            irPara(b); quando(min(b + 3, projeto.duracao - 0.05)) { self.pararTrecho() }; player.play(); tocando = true
        }
        if a < 0.1 { depois(); return }
        quando(a) { depois() }
        player.play(); tocando = true
    }

    /// Legendas do que ficou, com as palavras já ouvidas.
    func legendasDaGravacao() {
        guard let g = gravacao ?? transcrita else { return }
        let a = g.arquivo
        let itens = projeto.legendasDaFala(g, a)
        guard !itens.isEmpty else { return }
        let tinha = projeto.legendas.contains { $0.lingua == g.lingua && !$0.itens.isEmpty }
        if tinha {
            let q = NSAlert(); q.messageText = "Trocar as legendas em \(g.lingua) que já existem?"; q.informativeText = "⌘Z desfaz."
            q.addButton(withTitle: "Trocar"); q.addButton(withTitle: "Cancelar"); if q.runModal() != .alertFirstButtonReturn { return }
        }
        mudar { p in p.legendas.removeAll { $0.lingua == g.lingua }; p.legendas.append(Legendas(lingua: g.lingua, itens: itens)) }
        linguaVista = g.lingua; mensagem = "\(itens.count) legendas em \(g.lingua) criadas. Confira os nomes e os números."
    }
}

struct JanelaLimpeza: View {
    @EnvironmentObject var e: Estado
    @StateObject private var filtro = Guarda<Corte.Motivo?>(nil)
    @StateObject private var soAbertos = Guarda(false)
    @StateObject private var corteSel = Guarda<String?>(nil)
    @StateObject private var sel = Guarda<ClosedRange<Int>?>(nil)
    @StateObject private var ancora = Guarda(0)
    @StateObject private var frases = Guarda<(String, [Range<Int>])>(("", []))
    @StateObject private var rolar = Guarda<Int?>(nil)
    @StateObject private var refazer = Guarda(false)
    @AppStorage("linguaDaGravacao") private var lingua = "pt"
    @AppStorage("nomesDaFala") private var nomes = ""

    var body: some View {
        VStack(spacing: 0) {
            if let a = e.limpandoAgora {
                if let g = e.gravacao, !refazer.v { cabecalho(a, g); Divider(); corpo(a, g) } else { comeco(a) }
            } else { Text("A gravação não está mais na linha do tempo.").foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity) }
            Divider()
            HStack { Text(e.mensagem ?? " ").font(.callout).foregroundStyle(.secondary).lineLimit(1); Spacer() }.padding(.horizontal, 14).padding(.vertical, 6)
        }
        .frame(minWidth: 1000, minHeight: 560)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    // MARK: antes da análise

    func comeco(_ a: String) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Limpar gravação").font(.title2.bold())
            Text((a as NSString).lastPathComponent).foregroundStyle(.secondary).lineLimit(2)
            Text("O Video Editor Studio ouve a gravação e sugere o que cortar: pausas, repetições, avisos, problemas técnicos e trechos pessoais. Você decide cada um. Nada sai para a internet, e o arquivo original não muda.")
                .fixedSize(horizontal: false, vertical: true)
            if e.gravaveis.count > 1 { Picker("Gravação", selection: Binding(get: { a }, set: { e.limpando = $0 })) { ForEach(e.gravaveis, id: \.self) { Text(($0 as NSString).lastPathComponent).tag($0) } } }
            Picker("Língua falada", selection: $lingua) { Text("Português").tag("pt"); Text("Inglês").tag("en"); Text("Espanhol").tag("es") }.pickerStyle(.segmented)
            VStack(alignment: .leading, spacing: 4) {
                TextField("Nomes e termos (opcional): TinyML, Edge Impulse, XIAO", text: $nomes)
                Text("Ajuda a escrever certo na transcrição. Separe com vírgulas.").font(.caption).foregroundStyle(.secondary)
            }
            if let n = e.narrando {
                ProgressView(value: n.0)
                HStack { Text(n.1).font(.callout).foregroundStyle(.secondary); Spacer(); Button("Cancelar") { e.tarefaNarracao?.cancel() } }
            } else {
                HStack {
                    if e.gravacao != nil { Button("Voltar") { refazer.v = false }; Text("As decisões atuais serão perdidas (⌘Z desfaz).").font(.caption).foregroundStyle(.orange) }
                    Spacer()
                    Button("Analisar a gravação") { e.analisar(lingua: lingua, nomes: nomes.trimmingCharacters(in: .whitespacesAndNewlines)); vigiar() }.keyboardShortcut(.defaultAction).disabled(e.tarefaNarracao != nil)
                }
            }
        }
        .padding(30).frame(width: 600).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    /// Volta à lista quando a análise acabar.
    func vigiar() { guard let t = e.tarefaNarracao else { return }; Task { await t.value; refazer.v = false } }

    // MARK: cabeçalho

    func cabecalho(_ a: String, _ g: Gravacao) -> some View {
        let p = e.pendentes, s = e.soma(p), d = e.projeto.duracao
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text((a as NSString).lastPathComponent).font(.headline).lineLimit(1).truncationMode(.middle)
                Text(p.isEmpty ? "Vídeo com \(tempoCurto(d)). Marque o que quer cortar." : "\(p.count) corte\(p.count == 1 ? " marcado" : "s marcados"): o vídeo passa de \(tempoCurto(d)) para \(tempoCurto(d - s))").font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            Button { e.desfazerUltima() } label: { Image(systemName: "arrow.uturn.backward") }.disabled(!e.podeDesfazer).help("Desfazer (⌘Z)")
            Button { e.refazerUltima() } label: { Image(systemName: "arrow.uturn.forward") }.disabled(!e.podeRefazer).help("Refazer")
            Menu("Mais") {
                Button("Criar legendas do que ficou") { e.legendasDaGravacao() }
                Button("Corrigir nomes nas legendas…") { e.abrirNomes() }.disabled(e.projeto.legendas.isEmpty)
                Button("Analisar de novo…") { refazer.v = true }
            }.fixedSize()
            if p.isEmpty { Button("Aplicar cortes") {}.disabled(true).help("Marque primeiro o que cortar") }
            else { Button("Aplicar \(p.count) corte\(p.count == 1 ? "" : "s")") { e.aplicarCortes() }.buttonStyle(.borderedProminent).help("Tira da linha do tempo o que está marcado como Cortar. Um ⌘Z traz tudo de volta.") }
        }.padding(.horizontal, 14).padding(.vertical, 10)
    }

    // MARK: lista e texto

    func corpo(_ a: String, _ g: Gravacao) -> some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                Player(player: e.player).frame(height: 235).background(Color.black)
                    .overlay(alignment: .bottomTrailing) {
                        Text(tempoCurto(e.projeto.naFonte(a, e.cabeca) ?? 0)).font(.system(.caption, design: .monospaced)).padding(4).background(.black.opacity(0.6)).foregroundStyle(.white).padding(6)
                    }
                HStack {
                    Button { if e.tocando { e.pararTrecho() } else { e.pararTrecho(); e.tocarPausar() } } label: { Image(systemName: e.tocando ? "pause.fill" : "play.fill").frame(width: 18) }.keyboardShortcut(.space, modifiers: []).help("Tocar ou pausar (espaço)")
                    Text("Os tempos são os da gravação original.").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                }.padding(8)
                Divider()
                filtros(a, g)
                Divider()
                lista(a, g)
            }.frame(width: 500)
            Divider()
            transcricao(a, g)
        }
    }

    func visiveis(_ a: String, _ g: Gravacao) -> [Corte] {
        g.cortes.filter { (filtro.v == nil || $0.motivo == filtro.v) && (!soAbertos.v || $0.cortar == nil) }
    }

    func filtros(_ a: String, _ g: Gravacao) -> some View {
        let v = visiveis(a, g)
        return VStack(alignment: .leading, spacing: 8) {
            Fluxo(espaco: 6) {
                chip("Todos", g.cortes.count, .accentColor, nil)
                ForEach(Corte.Motivo.allCases, id: \.self) { m in
                    let n = g.cortes.filter { $0.motivo == m }.count
                    if n > 0 { chip(m.plural, n, m.cor, m).help(m.ajuda) }
                }
            }
            HStack {
                Toggle("Só por decidir", isOn: $soAbertos.v).toggleStyle(.checkbox)
                Spacer()
                Menu("Nestes \(v.count)") {
                    let livres = v.filter { !$0.atencao && $0.cortar == nil }
                    Button("Cortar todos") { e.decidir(Set(v.map(\.id)), true) }
                    if livres.count < v.count { Button("Cortar só os que não têm aviso e estão por decidir (\(livres.count))") { e.decidir(Set(livres.map(\.id)), true) } }
                    Button("Manter todos") { manter(a, v) }
                    Button("Deixar todos por decidir") { e.decidir(Set(v.filter { !e.projeto.cortado(a, $0) }.map(\.id)), nil) }
                }.fixedSize().disabled(v.isEmpty)
            }.font(.callout)
        }.padding(10)
    }
    /// Manter vale para o que ainda não foi cortado; o que já saiu tem o seu próprio botão.
    func manter(_ a: String, _ v: [Corte]) { e.decidir(Set(v.filter { !e.projeto.cortado(a, $0) }.map(\.id)), false) }

    func chip(_ t: String, _ n: Int, _ cor: Color, _ m: Corte.Motivo?) -> some View {
        Button { filtro.v = m } label: {
            Text("\(t) \(n)").font(.callout).padding(.horizontal, 9).padding(.vertical, 3)
                .background(Capsule().fill(cor.opacity(filtro.v == m ? 0.9 : 0.15))).foregroundStyle(filtro.v == m ? Color.white : Color.primary)
        }.buttonStyle(.plain)
    }

    func lista(_ a: String, _ g: Gravacao) -> some View {
        ScrollViewReader { r in
            ScrollView {
                LazyVStack(spacing: 0) {
                    let v = visiveis(a, g)
                    if v.isEmpty { Text(soAbertos.v ? "Tudo decidido aqui." : "Nada deste tipo.").foregroundStyle(.secondary).padding(30) }
                    ForEach(v) { c in linha(a, g, c).id(c.id); Divider() }
                }
            }
            .onChange(of: corteSel.v) { _, n in if let n { r.scrollTo(n) } }
        }
    }

    func palavrasDe(_ g: Gravacao, _ c: Corte) -> ClosedRange<Int>? {
        let ps = g.palavras
        guard let i = primeira(ps, depoisDe: c.inicio - 0.06), ps[i].inicio < c.fim - 0.02 else { return nil }
        var j = i; while j + 1 < ps.count, ps[j + 1].inicio < c.fim - 0.02 { j += 1 }
        return i...j
    }
    func primeira(_ ps: [Palavra], depoisDe t: Double) -> Int? {
        var a = 0, b = ps.count; while a < b { let m = (a + b) / 2; if ps[m].inicio < t { a = m + 1 } else { b = m } }
        return a < ps.count ? a : nil
    }
    func resumo(_ g: Gravacao, _ c: Corte) -> String {
        guard c.motivo != .pausa, let r = palavrasDe(g, c) else {
            guard let i = primeira(g.palavras, depoisDe: c.inicio) else { return "depois da última fala" }
            return (i > 0 ? "… " + g.palavras[max(0, i - 4)..<i].map(\.texto).joined(separator: " ") : "") + "  ▸  " + g.palavras[i..<min(g.palavras.count, i + 4)].map(\.texto).joined(separator: " ") + " …"
        }
        let t = g.palavras[r].map(\.texto)
        return t.count <= 26 ? t.joined(separator: " ") : t.prefix(15).joined(separator: " ") + " … " + t.suffix(9).joined(separator: " ")
    }

    func linha(_ a: String, _ g: Gravacao, _ c: Corte) -> some View {
        let fora = e.projeto.cortado(a, c), aberta = corteSel.v == c.id, daIA = c.motivo == .tecnico || c.motivo == .conversa
        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                Text(tempoCurto(c.inicio)).font(.system(.callout, design: .monospaced)).bold()
                Text(c.duracao < 10 ? String(format: "%.1f s", c.duracao).replacingOccurrences(of: ".", with: ",") : c.duracao < 60 ? "\(Int(c.duracao)) s" : tempoCurto(c.duracao) + " min").font(.callout).foregroundStyle(.secondary)
                Text(c.motivo.nome).font(.caption).padding(.horizontal, 6).padding(.vertical, 1).background(Capsule().fill(c.motivo.cor.opacity(0.2)))
                if c.atencao { Label(daIA ? "pode ser demonstração" : c.nota, systemImage: "eye").font(.caption).foregroundStyle(.orange).help("Pode ser parte da aula: veja antes de cortar") }
                Spacer()
                if fora { Text("já cortado").font(.caption).foregroundStyle(.secondary); Button("Trazer de volta") { e.trazer([c]) }.controlSize(.small) }
                else {
                    Button { escolher(g, c); e.decidir([c.id], c.cortar == true ? nil : true) } label: { Text("Cortar") }.controlSize(.small).buttonStyle(Escolha(ligado: c.cortar == true, cor: .red))
                    Button { escolher(g, c); e.decidir([c.id], c.cortar == false ? nil : false) } label: { Text("Manter") }.controlSize(.small).buttonStyle(Escolha(ligado: c.cortar == false, cor: .green))
                }
            }
            if !c.nota.isEmpty && (!c.atencao || daIA) { Text(c.nota).font(.callout) }
            Text(resumo(g, c)).font(.callout).foregroundStyle(.secondary).lineLimit(aberta ? 4 : 2)
            if aberta && !fora {
                HStack(spacing: 8) {
                    Button { e.ouvir(c.inicio - 1.5, c.fim + 1.5) } label: { Label("Ouvir", systemImage: "play") }.help("O trecho, com um pouco antes e depois")
                    Button { e.comoFica(c) } label: { Label("Como fica", systemImage: "scissors") }.help("Toca como se o trecho já estivesse cortado")
                    Spacer()
                    passo("Início", { e.ajustar(c.id, inicio: -0.5) }, { e.ajustar(c.id, inicio: 0.5) })
                    passo("Fim", { e.ajustar(c.id, fim: -0.5) }, { e.ajustar(c.id, fim: 0.5) })
                }.controlSize(.small)
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background(aberta ? Color.accentColor.opacity(0.1) : Color.clear).contentShape(Rectangle())
        .onTapGesture { escolher(g, c); if let t = e.lugar(c.inicio) { e.pararTrecho(); e.irPara(t) } }
    }
    func passo(_ t: String, _ menos: @escaping () -> Void, _ mais: @escaping () -> Void) -> some View {
        HStack(spacing: 2) { Text(t).font(.caption).foregroundStyle(.secondary); Button("−", action: menos).help("Meio segundo antes"); Button("+", action: mais).help("Meio segundo depois") }
    }
    func escolher(_ g: Gravacao, _ c: Corte) {
        corteSel.v = c.id
        if let i = primeira(g.palavras, depoisDe: c.inicio - 0.06) { rolar.v = frases.v.1.firstIndex { $0.contains(i) } }
    }

    // MARK: transcrição

    func transcricao(_ a: String, _ g: Gravacao) -> some View {
        let agora = e.projeto.naFonte(a, e.cabeca)
        let ativa = agora.flatMap { t in primeira(g.palavras, depoisDe: t + 0.01) ?? g.palavras.count }.map { max(0, $0 - 1) }
        return VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text("Transcrição").font(.headline)
                Text("Clique numa frase e aperte Delete para cortar. ⇧clique pega várias; depois do primeiro clique, dá para escolher só uma palavra.").font(.caption).foregroundStyle(.secondary).lineLimit(2)
                Spacer()
                if let s = sel.v, s.upperBound < g.palavras.count {
                    Button { e.ouvir(g.palavras[s.lowerBound].inicio, g.palavras[s.upperBound].fim + 0.2) } label: { Label("Ouvir", systemImage: "play") }
                    Button("Cortar") { e.cortarTexto(s) }.keyboardShortcut(.delete, modifiers: [])
                    Button("Manter") { e.manterTexto(s) }.help("Desmarca o corte, ou traz de volta o que já saiu")
                }
            }.padding(10)
            Divider()
            ScrollViewReader { r in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 1) {
                        ForEach(frases.v.1.indices, id: \.self) { k in if frases.v.1[k].upperBound <= g.palavras.count { frase(a, g, k, ativa) } }
                    }.padding(.vertical, 6)
                }
                .onChange(of: rolar.v) { _, n in if let n { r.scrollTo(n, anchor: .center); rolar.v = nil } }
            }
        }
        .onAppear { contar(a, g) }.onChange(of: a + "\(g.palavras.count)") { _, _ in contar(a, g) }
    }
    func contar(_ a: String, _ g: Gravacao) { frases.v = (a, Limpeza.frases(g.palavras)); sel.v = nil }

    /// Como cada palavra aparece: 0 fica, 1 sugerida, 2 marcada para cortar, 3 já cortada.
    func situacao(_ a: String, _ cs: [Corte], _ w: Palavra) -> Int {
        let m = (w.inicio + w.fim) / 2
        if e.projeto.naLinha(a, m) == nil { return 3 }
        let t = cs.filter { $0.inicio <= m && m <= $0.fim }
        return t.contains { $0.cortar == true } ? 2 : t.contains { $0.cortar == nil } ? 1 : 0
    }

    func frase(_ a: String, _ g: Gravacao, _ k: Int, _ ativa: Int?) -> some View {
        let r = frases.v.1[k], ps = g.palavras
        let cs = g.cortes.filter { $0.inicio < ps[r.upperBound - 1].fim && $0.fim > ps[r.lowerBound].inicio && $0.motivo != .pausa }
        let dentro = sel.v.map { $0.overlaps(r.lowerBound...(r.upperBound - 1)) } ?? false
        let so = dentro && sel.v!.lowerBound >= r.lowerBound && sel.v!.upperBound < r.upperBound
        return HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(tempoCurto(ps[r.lowerBound].inicio)).font(.system(.caption, design: .monospaced)).foregroundStyle(.secondary).frame(width: 52, alignment: .trailing)
            if so {
                Fluxo(espaco: 3) { ForEach(Array(r), id: \.self) { i in
                    Text(pintar(ps[i].texto, situacao(a, cs, ps[i]), ativa == i)).padding(.horizontal, 3).padding(.vertical, 1)
                        .background(RoundedRectangle(cornerRadius: 4).fill(sel.v!.contains(i) ? Color.accentColor.opacity(0.3) : Color.gray.opacity(0.12)))
                        .onTapGesture { palavra(i) }
                } }.frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Text(r.reduce(into: AttributedString()) { t, i in t += pintar(ps[i].texto + " ", situacao(a, cs, ps[i]), ativa == i) })
                    .frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 3)
        .background(dentro ? Color.accentColor.opacity(0.12) : Color.clear).contentShape(Rectangle())
        .onTapGesture { clicar(g, r) }.id(k)
    }
    func pintar(_ s: String, _ v: Int, _ ativa: Bool) -> AttributedString {
        var t = AttributedString(s)
        switch v {
        case 1: t.backgroundColor = Color.orange.opacity(0.22)
        case 2: t.foregroundColor = .red; t.strikethroughStyle = .single
        case 3: t.foregroundColor = Color.gray.opacity(0.6); t.strikethroughStyle = .single
        default: break
        }
        if ativa { t.underlineStyle = .single; t.font = .body.bold() }
        return t
    }
    func clicar(_ g: Gravacao, _ r: Range<Int>) {
        NSApp.keyWindow?.makeFirstResponder(nil)
        if NSEvent.modifierFlags.contains(.shift), let s = sel.v { sel.v = min(s.lowerBound, r.lowerBound)...max(s.upperBound, r.upperBound - 1) }
        else { sel.v = r.lowerBound...(r.upperBound - 1); ancora.v = r.lowerBound; e.pararTrecho(); if let t = e.lugar(g.palavras[r.lowerBound].inicio) { e.irPara(t) } }
    }
    func palavra(_ i: Int) {
        if NSEvent.modifierFlags.contains(.shift) { sel.v = min(ancora.v, i)...max(ancora.v, i) } else { sel.v = i...i; ancora.v = i }
    }
}

/// Botão de duas posições: cheio quando é a escolha feita.
struct Escolha: ButtonStyle {
    var ligado: Bool, cor: Color
    func makeBody(configuration c: Configuration) -> some View {
        c.label.font(.callout).padding(.horizontal, 10).padding(.vertical, 3)
            .background(RoundedRectangle(cornerRadius: 5).fill(ligado ? cor : Color.gray.opacity(c.isPressed ? 0.35 : 0.18))).foregroundStyle(ligado ? Color.white : Color.primary)
    }
}
