import AppKit
import EstudioCore
import AVFoundation
import ImageIO
import SwiftUI

/// A biblioteca de mídias (como a do iMovie): vídeos, imagens e sons do projeto.
/// Arraste um item para uma trilha; clique duas vezes para pôr na trilha ativa, no cursor.
struct Biblioteca: View {
    @EnvironmentObject var e: Estado
    @StateObject private var filtro = Guarda<Int>(0)
    @StateObject private var alvo = Guarda<Bool>(false)
    @AppStorage("bibliotecaEmLista") private var emLista = false

    var itens: [String] {
        e.projeto.todasAsMidias.filter { a in
            switch filtro.v {
            case 1: return tipoMidia(a) == .video
            case 2: return tipoMidia(a) == .imagem
            case 3: return tipoMidia(a) == .som
            default: return true
            }
        }
    }

    /// As mídias dos clipes selecionados na linha do tempo.
    var marcadas: Set<String> { Set(e.grupo.map(\.clipe.arquivo)) }

    var body: some View {
        let marcadas = marcadas
        VStack(spacing: 0) {
            HStack {
                Text("Mídias").font(.headline)
                Spacer()
                Button { emLista.toggle() } label: { Image(systemName: emLista ? "square.grid.2x2" : "list.bullet") }
                    .buttonStyle(.borderless).help(emLista ? "Ver como miniaturas" : "Ver como lista compacta")
                Button { e.importar() } label: { Image(systemName: "plus") }.buttonStyle(.borderless).help("Importar mídia para a biblioteca (⌘I)")
            }
            .padding(.horizontal, 10).padding(.top, 8).padding(.bottom, 6)
            Picker("", selection: $filtro.v) {
                Text("Todas").tag(0)
                Image(systemName: "film").tag(1)
                Image(systemName: "photo").tag(2)
                Image(systemName: "waveform").tag(3)
            }
            .pickerStyle(.segmented).labelsHidden().padding(.horizontal, 8).padding(.bottom, 6)
            Divider()
            if itens.isEmpty {
                VStack(spacing: 8) {
                    Spacer()
                    Image(systemName: "square.and.arrow.down").font(.title).foregroundStyle(.secondary)
                    Text("Arraste vídeos, imagens e sons do Finder para cá, ou clique em +").font(.caption)
                        .foregroundStyle(.secondary).multilineTextAlignment(.center).padding(.horizontal, 16)
                    Spacer()
                }
                .frame(maxWidth: .infinity)
            } else {
                ScrollViewReader { rolagem in ScrollView {
                    if emLista {
                        LazyVStack(spacing: 2) {
                            ForEach(itens, id: \.self) { a in ItemMidia(arquivo: a, compacto: true, marcada: marcadas.contains(a)) }
                        }
                        .padding(.horizontal, 6).padding(.vertical, 6)
                    } else {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 8)], spacing: 10) {
                            ForEach(itens, id: \.self) { a in ItemMidia(arquivo: a, compacto: false, marcada: marcadas.contains(a)) }
                        }
                        .padding(8)
                    }
                }
                // clicar num clipe mostra a mídia dele, mesmo que esteja fora da vista
                .onChange(of: e.selecao) { _, _ in if let a = e.grupo.first(where: { $0.clipe.id == e.selecao })?.clipe.arquivo { withAnimation { rolagem.scrollTo(a) } } }
                }
            }
        }
        .background(alvo.v ? Color.accentColor.opacity(0.12) : Color(nsColor: .controlBackgroundColor))
        .dropDestination(for: URL.self) { urls, _ in
            Task { await e.importar(urls.filter { $0.pathExtension.lowercased() != "json" }) }
            return true
        } isTargeted: { alvo.v = $0 }
    }
}

struct ItemMidia: View {
    @EnvironmentObject var e: Estado
    let arquivo: String
    let compacto: Bool
    var marcada = false
    @StateObject private var miniatura = Guarda<NSImage?>(nil)

    var url: URL { Projeto.url(arquivo, pasta: e.pasta) }
    var nome: String { url.deletingPathExtension().lastPathComponent }
    var icone: String {
        switch tipoMidia(arquivo) { case .video: "film"; case .imagem: "photo"; case .som: "waveform" }
    }

    /// Miniatura: quadro do vídeo, a imagem, ou a forma de onda do som inteiro.
    var figura: some View {
        Group {
            if tipoMidia(arquivo) == .som {
                OndaArquivo(url: url).padding(.vertical, 3)
            } else if let m = miniatura.v {
                Image(nsImage: m).resizable().aspectRatio(contentMode: .fill)
            } else {
                Image(systemName: icone).font(compacto ? .caption : .title2).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(tipoMidia(arquivo) == .som ? Color(red: 0.25, green: 0.58, blue: 0.45).opacity(0.85) : Color.black.opacity(0.6))
    }

    var emUso: some View {
        Image(systemName: "checkmark.circle.fill").font(.system(size: 9)).foregroundStyle(.green).help("Em uso na linha do tempo")
    }

    var duracaoTexto: String? {
        guard tipoMidia(arquivo) != .imagem, let d = e.duracoes[arquivo] else { return nil }
        return relogio(d)
    }

    @ViewBuilder var conteudo: some View {
        if compacto {
            HStack(spacing: 6) {
                figura.frame(width: 46, height: 24).clipShape(RoundedRectangle(cornerRadius: 3))
                Text(nome).font(.system(size: 11)).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 2)
                if e.emUso(arquivo) { emUso }
                if let d = duracaoTexto { Text(d).font(.system(size: 9, design: .monospaced)).foregroundStyle(.secondary) }
            }
            .padding(.horizontal, 4).padding(.vertical, 2)
        } else {
            VStack(alignment: .leading, spacing: 3) {
                ZStack(alignment: .bottomTrailing) {
                    figura.frame(height: 58).frame(maxWidth: .infinity).clipShape(RoundedRectangle(cornerRadius: 4))
                    if let d = duracaoTexto {
                        Text(d).font(.system(size: 9, design: .monospaced)).foregroundStyle(.white)
                            .padding(.horizontal, 3).background(Color.black.opacity(0.6)).padding(3)
                    }
                }
                HStack(spacing: 3) {
                    if e.emUso(arquivo) { emUso }
                    Text(nome).font(.system(size: 10)).lineLimit(1).truncationMode(.middle)
                }
            }
        }
    }

    var body: some View {
        conteudo
        .padding(3)
        .background { if marcada { RoundedRectangle(cornerRadius: 6).fill(Color.accentColor.opacity(0.28)) } }
        .overlay { if marcada { RoundedRectangle(cornerRadius: 6).strokeBorder(Color.accentColor, lineWidth: 2) } }
        .accessibilityAddTraits(marcada ? .isSelected : [])
        .contentShape(Rectangle())
        .help("\(url.path)\nArraste para uma trilha, ou clique duas vezes para pôr na trilha ativa, no cursor.\nCom ⌥ apertado, insere: empurra o que vem depois.")
        .draggable(url) {
            HStack { Image(systemName: icone); Text(nome) }.padding(6).background(.regularMaterial)
        }
        .onTapGesture(count: 2) {
            let insere = NSEvent.modifierFlags.contains(.option)
            Task { if insere { await e.inserir([arquivo], trilha: e.trilhaAtiva, em: e.cabeca) } else { await e.colocar(arquivo, trilha: e.trilhaAtiva, em: e.cabeca) } }
        }
        .contextMenu {
            Button("Inserir no cursor, empurrando o resto") { Task { await e.inserir([arquivo], trilha: e.trilhaAtiva, em: e.cabeca) } }
            Button("Pôr por cima, na trilha ativa, no cursor") { Task { await e.colocar(arquivo, trilha: e.trilhaAtiva, em: e.cabeca) } }
            Button("Pôr numa trilha nova, no cursor") { Task { await e.colocar(arquivo, trilha: nil, em: e.cabeca) } }
            Divider()
            Button("Mostrar no Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
            Button("Tirar da biblioteca") { e.tirarDaBiblioteca(arquivo) }.disabled(e.emUso(arquivo))
        }
        .task(id: arquivo) {
            _ = await e.duracao(arquivo)
            if tipoMidia(arquivo) != .som {
                if let m = await Miniatura.fazer(url, tipo: tipoMidia(arquivo)) { miniatura.v = NSImage(cgImage: m, size: .zero) }
            }
        }
    }
}

/// Miniaturas feitas pelo próprio app (ImageIO e AVFoundation), sem depender do serviço de miniaturas do sistema.
enum Miniatura {
    static func fazer(_ u: URL, tipo: TipoMidia) async -> CGImage? {
        if tipo == .imagem {
            return await Task.detached(priority: .utility) {
                guard let f = CGImageSourceCreateWithURL(u as CFURL, nil) else { return nil }
                return CGImageSourceCreateThumbnailAtIndex(f, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 420] as CFDictionary)
            }.value
        }
        let a = AVURLAsset(url: u)
        let d = (try? await a.load(.duration).seconds) ?? 0
        let g = AVAssetImageGenerator(asset: a)
        g.appliesPreferredTrackTransform = true; g.maximumSize = CGSize(width: 420, height: 420)
        return try? await g.image(at: CMTime(seconds: d * 0.1, preferredTimescale: 600)).image
    }
}
