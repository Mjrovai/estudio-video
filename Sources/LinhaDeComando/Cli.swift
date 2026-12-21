import Foundation
import EstudioCore

// Linha de comando do Estúdio: conferir e exportar um projeto sem abrir o app.
//   estudio info projeto.json
//   estudio exporta projeto.json saida.mp4 [--celular]

func uso() -> Never {
    print("Uso:\n  estudio info projeto.json\n  estudio exporta projeto.json saida.mp4 [--celular]")
    exit(2)
}

final class Contador: @unchecked Sendable { var v = -1 }

@main struct CLI {
    static func main() async {
        let args = Array(CommandLine.arguments.dropFirst())
        guard args.count >= 2 else { uso() }
        let url = URL(fileURLWithPath: args[1]).standardizedFileURL
        let pasta = url.deletingLastPathComponent()

        do {
            let p = try Projeto.abrir(url)
            switch args[0] {
            case "info":
                print("\(p.nome): \(p.formato.largura)×\(p.formato.altura), \(p.formato.fps) fps, \(String(format: "%.2f", p.duracao)) s")
                for t in p.trilhas {
                    print(String(format: "  %-6@ %-22@ %3d clipes  volume %+.1f dB%@", t.tipo.rawValue as NSString, t.nome as NSString, t.clipes.count, t.volumeDB, t.muda ? "  (muda)" : ""))
                }
                let m = try await Montador.montar(p, pasta: pasta)
                print("montagem ok: \(m.composicao.tracks.count) faixas, \(m.video?.instructions.count ?? 0) instruções de imagem")
            case "exporta":
                guard args.count >= 3 else { uso() }
                let saida = URL(fileURLWithPath: args[2]).standardizedFileURL
                let pre: Predefinicao = args.contains("--celular") ? .celular : .original
                let t0 = Date()
                let ultimo = Contador()
                let r = try await Exportador.exportar(p, pasta: pasta, para: saida, predefinicao: pre) { f in
                    let pct = Int(f * 100)
                    if pct / 10 != ultimo.v / 10 { ultimo.v = pct; FileHandle.standardError.write("  \(pct)%\n".data(using: .utf8)!) }
                }
                print(String(format: "exportado: %@ (%@) em %.0f s; pico do som %.1f dBFS, reforço %.1f dB", saida.path, pre.nome, Date().timeIntervalSince(t0), r.picoDB, r.reforcoDB))
                if let a = r.aviso { print(a) }
            default: uso()
            }
        } catch {
            FileHandle.standardError.write("erro: \(error.localizedDescription)\n".data(using: .utf8)!)
            exit(1)
        }
    }
}
