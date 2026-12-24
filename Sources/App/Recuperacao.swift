import AppKit
import EstudioCore
import Foundation

/// Cópia automática do trabalho não salvo, fora da pasta do projeto. Só serve se o app fechar de repente:
/// salvar, abrir outro projeto ou sair respondendo à pergunta apaga a cópia. O projeto.json nunca é tocado.
struct Copia: Codable {
    var url: URL?
    var pid: Int32
    var data: Date
    var projeto: Projeto

    static var pasta: URL {
        if let p = ProcessInfo.processInfo.environment["ESTUDIO_RECUPERA"] { return URL(fileURLWithPath: p) }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Estudio/recuperacao")
    }
    /// Nos testes só com uma pasta própria, para não oferecer projetos de teste a quem usa o app.
    static var ligada: Bool { let a = ProcessInfo.processInfo.environment; return a["ESTUDIO_CAPTURA"] == nil || a["ESTUDIO_RECUPERA"] != nil }

    /// Cópias deixadas por um Video Editor Studio que já não está rodando, da mais nova para a mais antiga.
    static func deixadas() -> [(arquivo: URL, copia: Copia)] {
        guard ligada else { return [] }
        let fs = (try? FileManager.default.contentsOfDirectory(at: pasta, includingPropertiesForKeys: nil)) ?? []
        return fs.filter { $0.pathExtension == "json" }.compactMap { f in
            guard let d = try? Data(contentsOf: f), let c = try? JSONDecoder().decode(Copia.self, from: d) else { return nil }
            return c.pid != getpid() && viva(c.pid) ? nil : (f, c)
        }.sorted { $0.1.data > $1.1.data }
    }
    /// O número do processo pode ter sido reaproveitado por outro programa: só conta se for um Video Editor Studio.
    private static func viva(_ p: pid_t) -> Bool { kill(p, 0) == 0 && NSRunningApplication(processIdentifier: p)?.localizedName?.hasPrefix("Est") == true }
}

extension Estado {
    /// Grava a cópia pouco depois da última mudança; numa edição contínua, no máximo a cada 5 s.
    func agendarCopia() {
        guard Copia.ligada, tarefaCopia == nil else { return }
        tarefaCopia = Task { try? await Task.sleep(for: .seconds(2)); tarefaCopia = nil; if !Task.isCancelled { guardarCopia() } }
    }
    func guardarCopia() {
        guard modificado, projeto.duracao > 0 || !projeto.titulos.isEmpty || !projeto.narracoes.isEmpty || !projeto.legendas.isEmpty || !projeto.midias.isEmpty else { return }
        let u = arquivoCopia ?? Copia.pasta.appendingPathComponent(UUID().uuidString + ".json")
        do {
            try FileManager.default.createDirectory(at: Copia.pasta, withIntermediateDirectories: true)
            try JSONEncoder().encode(Copia(url: url, pid: getpid(), data: Date(), projeto: projeto)).write(to: u, options: .atomic)
            arquivoCopia = u
        } catch { mensagem = "Não consegui guardar a cópia de segurança (\(error.localizedDescription)). Salve com ⌘S." }
    }
    func apagarCopia() {
        tarefaCopia?.cancel(); tarefaCopia = nil
        if let u = arquivoCopia { try? FileManager.default.removeItem(at: u); arquivoCopia = nil }
    }

    /// Volta ao trabalho da cópia. Fica como "editado": só ⌘S grava no projeto.
    func recuperar(_ f: URL, _ c: Copia) {
        apagarCopia()
        projeto = c.projeto; url = c.url
        selecao = nil; narracaoSel = nil; legendaSel = nil; tituloSel = nil; linguaVista = nil; esquecerPassos()
        trilhaAtiva = projeto.trilhas.first?.id; cabeca = 0; telaInicio = false
        modificado = true; arquivoCopia = f; guardarCopia(); remontar()
        mensagem = "Trabalho recuperado. Confira e salve com ⌘S."
    }

    /// Ao abrir o app: oferece o que ficou de um fechamento repentino.
    func oferecerCopia() {
        guard ProcessInfo.processInfo.environment["ESTUDIO_CAPTURA"] == nil, !modificado, let (f, c) = Copia.deixadas().first else { return }
        let nome = c.url.map { Estado.nome(do: $0) } ?? c.projeto.nome
        let h = DateFormatter(); h.locale = Locale(identifier: "pt_BR"); h.dateFormat = "dd/MM 'às' HH:mm"
        let a = NSAlert()
        a.messageText = "Recuperar o trabalho em \(nome)?"
        a.informativeText = "O Video Editor Studio fechou sem salvar. Há uma cópia automática de \(h.string(from: c.data)). Recuperar não muda o projeto salvo até você usar ⌘S."
        a.addButton(withTitle: "Recuperar"); a.addButton(withTitle: "Agora não"); a.addButton(withTitle: "Apagar a cópia")
        switch a.runModal() {
        case .alertFirstButtonReturn: recuperar(f, c)
        case .alertThirdButtonReturn: try? FileManager.default.removeItem(at: f)
        default: break
        }
    }
}
