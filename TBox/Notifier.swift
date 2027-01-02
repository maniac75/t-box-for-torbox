import Foundation
import SwiftUI
import UIKit
import UserNotifications

/// Avisos: dentro de la app un mensaje breve arriba; con la app en segundo plano, una notificación del sistema.
@MainActor
final class Toaster: ObservableObject {
    static let shared = Toaster()

    struct Toast: Identifiable, Equatable {
        let id = UUID()
        let title: String
        let detail: String?
        var isError = false
    }

    @Published var current: Toast?
    private var hideTask: Task<Void, Never>?

    /// `isError` cambia el visto por un signo de advertencia.
    func show(_ title: String, detail: String? = nil, isError: Bool = false) {
        current = Toast(title: title, detail: detail, isError: isError)
        hideTask?.cancel()
        hideTask = Task {
            try? await Task.sleep(nanoseconds: 3_500_000_000)
            if !Task.isCancelled { withAnimation { self.current = nil } }
        }
    }
}

enum Notifier {
    private static let enabledKey = "notifications.enabled"

    /// Preferencia del usuario (por defecto activadas; iOS igual pide permiso la primera vez).
    static var enabled: Bool {
        get { UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: enabledKey) }
    }

    @discardableResult
    static func requestPermission() async -> Bool {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral: return true
        case .denied: return false
        default:
            return (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        }
    }

    /// Aviso único: dentro de la app si está activa, notificación del sistema si no.
    static func announce(_ title: String, detail: String?, id: String = UUID().uuidString, ready: ItemRef? = nil,
                         isError: Bool = false) {
        Task { @MainActor in
            if UIApplication.shared.applicationState == .active {
                Toaster.shared.show(title, detail: detail, isError: isError)
            } else {
                post(title, detail: detail, id: id, ready: ready)
            }
        }
    }

    /// Categoría de los avisos de «Listo en TorBox», con sus dos botones.
    static let readyCategory = "ready"
    static let downloadAction = "ready.download"
    static let openAction = "ready.open"

    /// Declara los botones de los avisos. Se llama al abrir la app.
    static func registerCategories() {
        let download = UNNotificationAction(identifier: downloadAction, title: L("Descargar al iPhone"), options: [])
        let open = UNNotificationAction(identifier: openAction, title: L("Abrir"), options: [.foreground])
        let ready = UNNotificationCategory(identifier: readyCategory, actions: [download, open], intentIdentifiers: [])
        UNUserNotificationCenter.current().setNotificationCategories([ready])
    }

    /// `ready` es la descarga que quedó lista: el aviso lleva los botones «Descargar al iPhone» y «Abrir».
    static func post(_ title: String, detail: String?, id: String, ready: ItemRef? = nil) {
        guard enabled else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        if let detail { content.body = detail }
        content.sound = .default
        if let ready {
            content.categoryIdentifier = readyCategory
            content.userInfo = ["kind": ready.kind.rawValue, "id": ready.id]
        }
        let request = UNNotificationRequest(identifier: id, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }
}

/// Lo que hacen los botones del aviso de «Listo en TorBox».
enum ReadyAction {
    static let didOpen = Notification.Name("tbox.ready.open")
    /// La descarga que el usuario pidió abrir desde un aviso; la app la muestra apenas puede.
    @MainActor static var pending: ItemRef?

    /// La descarga a la que se refiere un aviso, si es uno de «Listo en TorBox».
    static func ref(from userInfo: [AnyHashable: Any]) -> ItemRef? {
        guard let raw = userInfo["kind"] as? String, let kind = ItemKind(rawValue: raw),
              let id = userInfo["id"] as? Int else { return nil }
        return ItemRef(kind: kind, id: id)
    }

    @MainActor
    static func open(_ ref: ItemRef) {
        pending = ref
        NotificationCenter.default.post(name: didOpen, object: nil)
    }

    /// Baja la descarga completa al iPhone sin abrir la app.
    static func download(_ ref: ItemRef) async {
        guard let key = Keychain.load(account: AppState.keyAccount), !key.isEmpty else { return }
        do {
            let item = try await TorBoxAPI(apiKey: key).item(ref.kind, id: ref.id)
            await MainActor.run { DownloadManager.shared.startWhole(item) }
            Diagnostics.log("READY action: download \(ref.kind.rawValue)-\(ref.id) to the iPhone")
            // La descarga todavía tiene que conseguir su enlace y crear sus tareas antes de que iOS duerma la app.
            try? await Task.sleep(nanoseconds: 8_000_000_000)
        } catch {
            Diagnostics.log("READY action failed: \(error.localizedDescription)")
            Notifier.post(L("No se pudo descargar"), detail: error.localizedDescription, id: "ready-fail-\(ref.kind.rawValue)-\(ref.id)")
        }
    }
}

/// Aviso de que un torrent está por dejar de sembrar. Queda programado en el iPhone con la fecha que informa TorBox.
enum SeedingAlert {
    static let prefix = "seed-end-"

    static func update(_ torrents: [Torrent]) {
        let center = UNUserNotificationCenter.current()
        let wanted = Notifier.enabled && AppSettings.seedingAlert ? SeedingAlertRule.plan(torrents) : []
        center.getPendingNotificationRequests { pending in
            let keep = Set(wanted.map { prefix + String($0.id) })
            let stale = pending.map(\.identifier).filter { $0.hasPrefix(prefix) && !keep.contains($0) }
            if !stale.isEmpty { center.removePendingNotificationRequests(withIdentifiers: stale) }
            for item in wanted {
                let content = UNMutableNotificationContent()
                content.title = L("Un torrent deja de sembrar pronto")
                content.body = String(format: L("%@ deja de sembrar a las %@."), item.name,
                                      item.end.formatted(date: .omitted, time: .shortened))
                content.sound = .default
                let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(item.fire.timeIntervalSinceNow, 1), repeats: false)
                center.add(UNNotificationRequest(identifier: prefix + String(item.id), content: content, trigger: trigger))
            }
        }
    }
}

/// Aviso de que el plan de TorBox está por vencer. Queda programado en el iPhone, así que llega aunque
/// no se abra la app.
enum PlanAlert {
    static let id = "plan-expiry"
    private static var allIDs: [String] { [id] + PlanAlertRule.stages.map { "\(id)-\($0)" } }
    private static let handledKey = "plan.alertHandled"

    static func update(user: UserInfo?) {
        let center = UNUserNotificationCenter.current()
        let store = UserDefaults.standard
        let expiry = user?.premiumExpiresAt.flatMap(AccountDates.date)
        guard Notifier.enabled, AppSettings.planAlert, let user else {
            center.removePendingNotificationRequests(withIdentifiers: allIDs)
            return
        }
        let handled = store.object(forKey: handledKey) as? Int
        // Se quita lo programado y se vuelve a programar con la fecha de hoy: si el plan se renovó, los avisos se mueven solos.
        // (El aviso inmediato, de identificador simple, no se quita: está por salir.)
        center.removePendingNotificationRequests(withIdentifiers: allIDs.filter { $0 != id })
        guard let expiry, let plan = PlanAlertRule.schedule(expiry: expiry, isFree: user.isFree, handled: handled) else {
            center.removePendingNotificationRequests(withIdentifiers: [id])
            store.removeObject(forKey: handledKey)
            return
        }
        // Se da por atendido solo cuando iOS aceptó el aviso y hay permiso; si no, se intenta de nuevo la próxima vez.
        func markHandled(_ error: Error?) {
            if let error {
                Diagnostics.logOnce("plan.alert", "PLAN alert not scheduled: \(error.localizedDescription)")
                return
            }
            center.getNotificationSettings { settings in
                guard [.authorized, .provisional, .ephemeral].contains(settings.authorizationStatus) else {
                    Diagnostics.logOnce("plan.alert", "PLAN alert not scheduled: notifications are not allowed")
                    return
                }
                store.set(PlanAlertRule.tag(expiry), forKey: handledKey)
            }
        }
        func add(_ identifier: String, title: String, at date: Date, decides: Bool) {
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = String(format: L("Vence el %@. Si se renueva solo, no tienes que hacer nada."),
                                  expiry.formatted(date: .abbreviated, time: .omitted))
            content.sound = .default
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(date.timeIntervalSinceNow, 1), repeats: false)
            center.add(UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)) { error in
                if decides { markHandled(error) }
            }
        }
        for entry in plan.upcoming {
            let title = entry.daysBefore == 0 ? L("Tu plan de TorBox vence hoy")
                : entry.daysBefore == 1 ? L("Tu plan de TorBox vence mañana") : L("Tu plan de TorBox vence pronto")
            add("\(id)-\(entry.daysBefore)", title: title, at: entry.date, decides: !plan.soonNow && entry == plan.upcoming.first)
        }
        if plan.soonNow {
            add(id, title: L("Tu plan de TorBox vence pronto"), at: Date().addingTimeInterval(60), decides: true)
        }
    }
}

/// Ajustes locales de la app.
enum AppSettings {
    private static let d = UserDefaults.standard

    /// Bajar archivos grandes en varias partes a la vez (activado por omisión).
    static var multipartDownloads: Bool {
        get { d.object(forKey: "downloads.multipart") as? Bool ?? true }
        set { d.set(newValue, forKey: "downloads.multipart") }
    }

    /// Mostrar en la biblioteca títulos limpios en vez del nombre técnico del release (activado por omisión).
    static var cleanTitles: Bool {
        get { d.object(forKey: "library.cleanTitles") as? Bool ?? true }
        set { d.set(newValue, forKey: "library.cleanTitles") }
    }

    /// Descargar al iPhone solo con wifi (se aplica a las descargas nuevas y a las que se reanudan).
    static var wifiOnly: Bool {
        get { d.bool(forKey: "downloads.wifiOnly") }
        set { d.set(newValue, forKey: "downloads.wifiOnly") }
    }

    /// Bajar solo al iPhone lo que tenga la etiqueta "iphone" en TorBox (desactivado por omisión).
    static var autoDownloadTagged: Bool {
        get { d.bool(forKey: "downloads.autoTagged") }
        set {
            d.set(newValue, forKey: "downloads.autoTagged")
            d.removeObject(forKey: Backup.skipTaggedKey)   // cambiada a mano: ya se preguntó qué hacer con lo etiquetado
        }
    }

    /// La etiqueta de TorBox que dispara la descarga automática.
    static var autoDownloadTag: String {
        get { Torrent.phoneTag }
        set { UserDefaults.standard.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Torrent.autoTagKey) }
    }

    /// Borrar de TorBox lo que se bajó completo al iPhone (desactivado por omisión).
    static var deleteAfterDownload: Bool {
        get { d.bool(forKey: "downloads.deleteAfter") }
        set { d.set(newValue, forKey: "downloads.deleteAfter") }
    }

    static var unzipAfterDownload: Bool {
        get { d.bool(forKey: "downloads.unzip") }
        set { d.set(newValue, forKey: "downloads.unzip") }
    }

    /// Avisar dos horas antes de que TorBox deje de sembrar un torrent (desactivado por omisión).
    static var seedingAlert: Bool {
        get { d.bool(forKey: "seeding.alert") }
        set { d.set(newValue, forKey: "seeding.alert") }
    }

    /// Notificar cuando la página de estado de TorBox marca una caída que afecta a la app (desactivado por omisión).
    static var outageAlerts: Bool {
        get { d.bool(forKey: "status.outageAlerts") }
        set { d.set(newValue, forKey: "status.outageAlerts") }
    }

    /// Avisar antes de que venza el plan de TorBox: a siete días, a un día y el mismo día (activado por omisión).
    static var planAlert: Bool {
        get { d.object(forKey: "plan.expiryAlert") as? Bool ?? true }
        set { d.set(newValue, forKey: "plan.expiryAlert") }
    }

    static var ntfyTopic: String? {
        get { d.string(forKey: "ntfy.topic") }
        set { d.set(newValue, forKey: "ntfy.topic") }
    }
}

/// Dónde quedó cada video visto en el reproductor de T-Box, para seguir desde ahí.
enum PlaybackPositions {
    private static let key = "playback.positions"
    /// Los vistos hace poco, del más antiguo al más nuevo: dice cuál olvidar cuando la lista se llena.
    private static let recentKey = "playback.recent"

    static func get(_ id: String) -> Double {
        (UserDefaults.standard.dictionary(forKey: key) as? [String: Double])?[id] ?? 0
    }

    static func set(_ id: String, _ seconds: Double) {
        var all = (UserDefaults.standard.dictionary(forKey: key) as? [String: Double]) ?? [:]
        all[id] = seconds
        var recent = (UserDefaults.standard.stringArray(forKey: recentKey) ?? []).filter { $0 != id && all[$0] != nil } + [id]
        // Lista acotada: al llenarse se olvida lo más antiguo; primero, lo que no se sabe cuándo se vio.
        if all.count > Backup.positionsLimit {
            let known = Set(recent)
            for old in (all.keys.filter { !known.contains($0) } + recent).prefix(all.count - Backup.positionsLimit) { all[old] = nil }
            recent.removeAll { all[$0] == nil }
        }
        UserDefaults.standard.set(all, forKey: key)
        UserDefaults.standard.set(recent, forKey: recentKey)
    }

    static func clear(_ id: String) {
        var all = (UserDefaults.standard.dictionary(forKey: key) as? [String: Double]) ?? [:]
        all.removeValue(forKey: id)
        UserDefaults.standard.set(all, forKey: key)
    }
}
