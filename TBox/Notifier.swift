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
    }

    @Published var current: Toast?
    private var hideTask: Task<Void, Never>?

    func show(_ title: String, detail: String? = nil) {
        current = Toast(title: title, detail: detail)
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
    static func announce(_ title: String, detail: String?, id: String = UUID().uuidString) {
        Task { @MainActor in
            if UIApplication.shared.applicationState == .active {
                Toaster.shared.show(title, detail: detail)
            } else {
                post(title, detail: detail, id: id)
            }
        }
    }

    static func post(_ title: String, detail: String?, id: String) {
        guard enabled else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        if let detail { content.body = detail }
        content.sound = .default
        let request = UNNotificationRequest(identifier: id, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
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
        set { d.set(newValue, forKey: "downloads.autoTagged") }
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

    /// Notificar cuando la página de estado de TorBox marca una caída que afecta a la app (desactivado por omisión).
    static var outageAlerts: Bool {
        get { d.bool(forKey: "status.outageAlerts") }
        set { d.set(newValue, forKey: "status.outageAlerts") }
    }

    static var ntfyTopic: String? {
        get { d.string(forKey: "ntfy.topic") }
        set { d.set(newValue, forKey: "ntfy.topic") }
    }
}

/// Dónde quedó cada video visto en el reproductor de T-Box, para seguir desde ahí.
enum PlaybackPositions {
    private static let key = "playback.positions"
    private static let limit = 200

    static func get(_ id: String) -> Double {
        (UserDefaults.standard.dictionary(forKey: key) as? [String: Double])?[id] ?? 0
    }

    static func set(_ id: String, _ seconds: Double) {
        var all = (UserDefaults.standard.dictionary(forKey: key) as? [String: Double]) ?? [:]
        // Lista acotada: al llenarse se parte de nuevo en vez de crecer sin fin.
        if all[id] == nil, all.count >= limit { all.removeAll() }
        all[id] = seconds
        UserDefaults.standard.set(all, forKey: key)
    }

    static func clear(_ id: String) {
        var all = (UserDefaults.standard.dictionary(forKey: key) as? [String: Double]) ?? [:]
        all.removeValue(forKey: id)
        UserDefaults.standard.set(all, forKey: key)
    }
}
