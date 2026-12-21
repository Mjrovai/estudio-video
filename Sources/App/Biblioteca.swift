import AppKit
import EstudioCore
import QuickLookThumbnailing
import SwiftUI

/// A biblioteca de mídias (como a do iMovie): vídeos, imagens e sons do projeto.
/// Arraste um item para uma trilha; clique duas vezes para pôr na trilha ativa, no cursor.
struct Biblioteca: View {
    @EnvironmentObject var e: Estado
    @StateObject private var filtro = Guarda<Int>(0)
    @StateObject private var alvo = Guarda<Bool>(false)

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

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Mídias").font(.headline)
                Spacer()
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
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 8)], spacing: 10) {
                        ForEach(itens, id: \.self) { a in ItemMidia(arquivo: a) }
                    }
                    .padding(8)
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
    @StateObject private var miniatura = Guarda<NSImage?>(nil)

    var url: URL { Projeto.url(arquivo, pasta: e.pasta) }
    var nome: String { url.deletingPathExtension().lastPathComponent }
    var icone: String {
        switch tipoMidia(arquivo) { case .video: "film"; case .imagem: "photo"; case .som: "waveform" }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            ZStack(alignment: .bottomTrailing) {
                Group {
                    if let m = miniatura.v {
                        Image(nsImage: m).resizable().aspectRatio(contentMode: .fill)
                    } else {
                        Image(systemName: icone).font(.title2).foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .frame(height: 58).frame(maxWidth: .infinity)
                .background(tipoMidia(arquivo) == .som ? Color(red: 0.25, green: 0.58, blue: 0.45).opacity(0.5) : Color.black.opacity(0.6))
                .clipShape(RoundedRectangle(cornerRadius: 4))
                if let d = e.duracoes[arquivo], tipoMidia(arquivo) != .imagem {
                    Text(relogio(d)).font(.system(size: 9, design: .monospaced)).foregroundStyle(.white)
                        .padding(.horizontal, 3).background(Color.black.opacity(0.6)).padding(3)
                }
            }
            HStack(spacing: 3) {
                if e.emUso(arquivo) { Image(systemName: "checkmark.circle.fill").font(.system(size: 9)).foregroundStyle(.green).help("Em uso na linha do tempo") }
                Text(nome).font(.system(size: 10)).lineLimit(1).truncationMode(.middle)
            }
        }
        .contentShape(Rectangle())
        .help("\(url.path)\nArraste para uma trilha, ou clique duas vezes para pôr na trilha ativa, no cursor.")
        .draggable(url) {
            HStack { Image(systemName: icone); Text(nome) }.padding(6).background(.regularMaterial)
        }
        .onTapGesture(count: 2) { Task { await e.colocar(arquivo, trilha: e.trilhaAtiva, em: e.cabeca) } }
        .contextMenu {
            Button("Pôr na trilha ativa, no cursor") { Task { await e.colocar(arquivo, trilha: e.trilhaAtiva, em: e.cabeca) } }
            Button("Pôr numa trilha nova, no cursor") { Task { await e.colocar(arquivo, trilha: nil, em: e.cabeca) } }
            Divider()
            Button("Mostrar no Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
            Button("Tirar da biblioteca") { e.tirarDaBiblioteca(arquivo) }.disabled(e.emUso(arquivo))
        }
        .task(id: arquivo) {
            _ = await e.duracao(arquivo)
            if tipoMidia(arquivo) != .som {
                let pedido = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: 208, height: 116), scale: 2, representationTypes: .thumbnail)
                if let r = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: pedido) { miniatura.v = r.nsImage }
            }
        }
    }
}
