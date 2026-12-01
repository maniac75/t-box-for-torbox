import AppIntents
import Foundation

/// Acción para la app Atajos y para Siri: manda un magnet o un enlace a TorBox sin abrir T-Box.
struct AddToTorBoxIntent: AppIntent {
    static var title: LocalizedStringResource = "Agregar a TorBox"
    static var description: IntentDescription? = IntentDescription("Envía un magnet, un enlace a un .torrent o un enlace web a tu cuenta de TorBox.")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "Enlace o magnet")
    var link: String

    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let key = Keychain.load(account: AppState.keyAccount), !key.isEmpty else {
            throw AddIntentError.noSession
        }
        let links = LinkParser.parse(link).links
        guard !links.isEmpty else { throw AddIntentError.noLink }
        let api = TorBoxAPI(apiKey: key)
        var added = 0
        var lastError = ""
        for item in links {
            do {
                switch item.kind {
                case .magnet:
                    _ = try await api.addMagnet(item.value, onlyIfCached: false)
                case .torrentURL:
                    _ = try await api.addTorrentURL(item.value, onlyIfCached: false)
                case .web:
                    _ = try await api.addWebDownload(link: item.value, password: nil, name: nil, onlyIfCached: false)
                }
                added += 1
            } catch {
                lastError = error.localizedDescription
            }
        }
        guard added > 0 else { throw AddIntentError.rejected(lastError) }
        let message = added == 1 ? L("Enviado a TorBox.") : String(format: L("%d enviados a TorBox."), added)
        return .result(dialog: "\(message)")
    }
}

enum AddIntentError: Error, CustomLocalizedStringResourceConvertible {
    case noSession
    case noLink
    case rejected(String)

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .noSession: return "Abre T-Box e inicia sesión primero."
        case .noLink: return "No encontré un magnet ni un enlace en lo que recibí."
        case .rejected(let reason): return "TorBox no lo aceptó: \(reason)"
        }
    }
}

/// Deja la acción a la vista en Atajos y en Spotlight sin que haya que crearla a mano.
struct TBoxShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: AddToTorBoxIntent(),
                    phrases: ["Agregar a \(.applicationName)", "Add to \(.applicationName)"],
                    shortTitle: "Agregar a TorBox",
                    systemImageName: "plus.circle")
    }
}
