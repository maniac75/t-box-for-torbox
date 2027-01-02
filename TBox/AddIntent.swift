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
                Diagnostics.log("SHORTCUT add \(item.kind) failed: \(lastError)")
            }
        }
        guard added > 0 else { throw AddIntentError.rejected(lastError) }
        var message = added == 1 ? L("Enviado a TorBox.") : String(format: L("%d enviados a TorBox."), added)
        if added < links.count {
            message += " " + String(format: L("No se aceptaron %d: %@"), links.count - added, lastError)
        }
        return .result(dialog: "\(message)")
    }
}

/// Acción para la app Atajos y para Siri: dice qué está bajando TorBox y cuánto hay listo, sin abrir T-Box.
struct TorBoxStatusIntent: AppIntent {
    static var title: LocalizedStringResource = "Estado de TorBox"
    static var description: IntentDescription? = IntentDescription("Dice qué está bajando TorBox ahora y cuántas descargas tienes listas.")
    static var openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        guard let key = Keychain.load(account: AppState.keyAccount), !key.isEmpty else {
            throw AddIntentError.noSession
        }
        let api = TorBoxAPI(apiKey: key)
        var all: [Torrent] = []
        var missing: [ItemKind] = []
        var lastError = ""
        for kind in ItemKind.allCases {
            do {
                all += try await api.items(kind)
            } catch {
                missing.append(kind)
                lastError = error.localizedDescription
            }
        }
        guard missing.count < ItemKind.allCases.count else { throw AddIntentError.noAnswer(lastError) }
        var text = Self.summary(of: all)
        // Con una lista sin respuesta, el resumen es solo de la otra: se dice antes que nada.
        if let kind = missing.first {
            text = L(kind == .torrent ? "TorBox no entregó la lista de torrents, así que esto es solo una parte."
                                      : "TorBox no entregó la lista de descargas web, así que esto es solo una parte.") + " " + text
        }
        return .result(value: text, dialog: "\(text)")
    }

    /// "2 bajando en TorBox: Nombre (42 %), Otro (10 %). 12 listos."
    static func summary(of items: [Torrent]) -> String {
        let ready = items.filter { $0.isReady }.count
        let active = items.filter(\.isInProgress).sorted { $0.progress > $1.progress }
        guard !active.isEmpty else {
            return String(format: L("Nada bajando en TorBox. %d listos."), ready)
        }
        let names = active.prefix(3).map { "\($0.name) (\(Int(min(max($0.progress, 0), 1) * 100)) %)" }
        return String(format: L("%d bajando en TorBox: %@. %d listos."), active.count, names.joined(separator: ", "), ready)
    }
}

enum AddIntentError: Error, CustomLocalizedStringResourceConvertible {
    case noSession
    case noLink
    case rejected(String)
    case noAnswer(String)

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .noSession: return "Abre T-Box e inicia sesión primero."
        case .noLink: return "No encontré un magnet ni un enlace en lo que recibí."
        case .rejected(let reason): return "TorBox no lo aceptó: \(reason)"
        case .noAnswer(let reason): return "TorBox no respondió: \(reason)"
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
        AppShortcut(intent: TorBoxStatusIntent(),
                    phrases: ["Estado de \(.applicationName)", "\(.applicationName) status"],
                    shortTitle: "Estado de TorBox",
                    systemImageName: "arrow.down.circle")
    }
}
