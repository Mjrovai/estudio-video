import EstudioCore
import SwiftUI

extension Estado {
    /// Projeto novo que já nasce com nome e pasta. Se a pessoa cancelar o nome, começa sem salvar.
    func novoComPasta(_ nome: String = "Sem título") {
        guard novo() else { return }
        projeto.nome = nome
        salvar(como: true)
    }
}

/// O que aparece ao abrir o Video Editor Studio sem um projeto.
struct TelaInicio: View {
    @EnvironmentObject var e: Estado
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Video Editor Studio").font(.title.bold())
            HStack(spacing: 12) {
                cartao("Projeto novo", "plus.rectangle", "Vazio, com nome e pasta própria") { e.novoComPasta() }
                cartao("De um PowerPoint", "rectangle.on.rectangle.angled", "Slides e notas viram um vídeo narrado") { e.importarApresentacao() }
                cartao("De uma gravação", "scissors", "Aula ou reunião: sugere o que cortar") { e.deGravacao() }
                cartao("Trocar a voz", "person.wave.2", "Vídeo pronto: outra voz diz o texto, que você pode mudar") { e.deVideoPronto() }
                cartao("Abrir projeto…", "folder", "Escolher a pasta de um projeto") { e.abrir() }
            }
            AvisoPreparar { fechar { e.folhaPreparar = true } }
            let rs = Array(Estado.recentes.prefix(6))
            if !rs.isEmpty {
                Text("Recentes").font(.headline)
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(rs, id: \.path) { u in
                        Button { fechar { e.abrir(u) } } label: {
                            HStack {
                                Image(systemName: "film.stack").foregroundStyle(.secondary)
                                Text(Estado.nome(do: u))
                                Text(PastaProjeto.eh(u) ? "" : "antigo, sem pasta").font(.caption).foregroundStyle(.orange)
                                Spacer()
                                Text(Estado.curto(u.deletingLastPathComponent())).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                            }.padding(.vertical, 4).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    }
                }
            }
            HStack { Spacer(); Button("Fechar") { e.telaInicio = false }.keyboardShortcut(.cancelAction).help("Ir para o Video Editor Studio com um projeto vazio, ainda sem salvar") }
        }
        .padding(24).frame(width: 940)
        .task { await Preparo.unico.ver() }   // aqui, e não na faixa: vazia, ela nem chega a aparecer
    }

    /// Fecha esta folha antes de abrir outra janela por cima.
    func fechar(_ f: @escaping () -> Void) {
        e.telaInicio = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: f)
    }
    func cartao(_ t: String, _ icone: String, _ d: String, _ f: @escaping () -> Void) -> some View {
        Button { fechar(f) } label: {
            VStack(spacing: 8) {
                Image(systemName: icone).font(.system(size: 28)).foregroundStyle(Color.accentColor)
                Text(t).font(.headline)
                Text(d).font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }.padding(12).frame(maxWidth: .infinity, minHeight: 120)
                .background(RoundedRectangle(cornerRadius: 10).fill(Color.gray.opacity(0.1))).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}
