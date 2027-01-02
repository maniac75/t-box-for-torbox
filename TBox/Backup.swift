import Foundation
import UserNotifications

/// Respaldo de los ajustes de T-Box en un archivo, para recuperarlos después de reinstalar la app.
/// Lleva solo lo de la lista de abajo: nunca la API key de TorBox ni las de otros servicios, ni el tema de ntfy,
/// ni el bloqueo de la app, ni los archivos bajados.
enum Backup {
    static let format = 1
    static let app = "T-Box"

    enum Kind { case bool, int, string, strings, numbers }

    /// Lo único que se guarda y lo único que se acepta al restaurar.
    static let keys: [(name: String, kind: Kind)] = [
        ("notifications.enabled", .bool),
        ("plan.expiryAlert", .bool),
        ("status.outageAlerts", .bool),
        ("seeding.alert", .bool),
        ("downloads.multipart", .bool),
        ("downloads.wifiOnly", .bool),
        ("downloads.autoTagged", .bool),
        ("downloads.autoTag", .string),
        ("downloads.deleteAfter", .bool),
        ("downloads.unzip", .bool),
        ("downloads.cellularAskOver", .int),
        ("library.cleanTitles", .bool),
        ("library.hideNames", .bool),
        ("library.scope", .string),
        ("library.filter", .string),
        ("library.sort", .string),
        ("library.type", .string),
        ("player.preferred", .string),
        ("player.hidden", .string),
        ("assistant.show", .bool),
        ("hosters.showAdult", .bool),
        ("favorites", .strings),
        ("playback.positions", .numbers)
    ]

    enum Failure: Error, Equatable { case notABackup, newerFormat }

    /// Lo que dice un respaldo antes de aplicarlo.
    struct Summary: Equatable {
        let created: Date?
        let version: String?
        let settings: Int
        let favorites: Int
    }

    // MARK: Crear

    static func export(from store: UserDefaults, version: String, now: Date = Date()) -> Data {
        var settings: [String: Any] = [:]
        for (name, kind) in keys {
            guard let raw = store.object(forKey: name), let value = clean(raw, kind) else { continue }
            settings[name] = value
        }
        let file: [String: Any] = [
            "app": app, "format": format, "version": version,
            "created": ISO8601DateFormatter().string(from: now), "settings": settings
        ]
        do {
            return try JSONSerialization.data(withJSONObject: file, options: [.prettyPrinted, .sortedKeys])
        } catch {
            Diagnostics.log("BACKUP could not be created: \(error.localizedDescription)")
            return Data()
        }
    }

    static func fileName(now: Date = Date()) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return "T-Box-backup-\(f.string(from: now)).json"
    }

    // MARK: Restaurar

    /// Los ajustes válidos de un respaldo. Lo que no está en la lista o trae otro tipo de dato se descarta.
    static func read(_ data: Data) throws -> [String: Any] {
        guard let file = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              file["app"] as? String == app, let raw = file["settings"] as? [String: Any] else { throw Failure.notABackup }
        guard let version = file["format"] as? Int, version <= format else { throw Failure.newerFormat }
        var out: [String: Any] = [:]
        for (name, kind) in keys {
            if let value = raw[name].flatMap({ clean($0, kind) }) { out[name] = value }
        }
        return out
    }

    static func summary(_ data: Data) throws -> Summary {
        let settings = try read(data)
        let file = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        let created = (file["created"] as? String).flatMap { ISO8601DateFormatter().date(from: $0) }
        let favorites = (settings["favorites"] as? [String])?.count ?? 0
        let others = settings.keys.filter { $0 != "favorites" && $0 != "playback.positions" }.count
        return Summary(created: created, version: file["version"] as? String, settings: others, favorites: favorites)
    }

    /// Aplica un respaldo. Los ajustes se reemplazan; los favoritos y los puntos de reproducción se suman
    /// a los que ya hay. Devuelve cuántos datos escribió.
    @discardableResult
    static func restore(_ data: Data, into store: UserDefaults) throws -> Int {
        let settings = try read(data)
        let autoBefore = autoDownload(in: store)
        for (name, value) in settings {
            switch name {
            case "favorites":
                let old = store.stringArray(forKey: name) ?? []
                store.set(Array(Set(old).union(value as? [String] ?? [])).sorted(), forKey: name)
            case "playback.positions":
                var all = (store.dictionary(forKey: name) as? [String: Double]) ?? [:]
                // Los de este iPhone mandan; los del respaldo entran hasta completar el tope.
                let extra = (value as? [String: Double] ?? [:]).filter { all[$0.key] == nil }.sorted { $0.key < $1.key }
                for (id, seconds) in extra.prefix(max(positionsLimit - all.count, 0)) { all[id] = seconds }
                store.set(all, forKey: name)
            default:
                store.set(value, forKey: name)
            }
        }
        // Activarla a mano pregunta qué hacer con lo que ya tiene la etiqueta. Aquí no se puede preguntar:
        // se baja solo lo que se etiquete desde ahora (ver `AutoDownload.run`).
        if let auto = autoDownload(in: store), auto != autoBefore {
            store.set(ItemKind.allCases.map(\.rawValue), forKey: skipTaggedKey)
        }
        // Lo mismo que al encender un aviso a mano: iOS pregunta solo si todavía no se le ha respondido.
        if store === UserDefaults.standard, turnsOnAlerts(settings) {
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { allowed, _ in
                if !allowed { Diagnostics.log("BACKUP restored with alerts on, but iOS does not allow notifications") }
            }
        }
        return settings.count
    }

    /// Tipos de descarga cuyo contenido ya etiquetado falta dar por atendido después de restaurar.
    static let skipTaggedKey = "auto.skipTagged"
    /// Cuántos puntos de reproducción se guardan como máximo.
    static let positionsLimit = 200

    /// La etiqueta que se baja sola, o nil si la descarga automática está apagada.
    private static func autoDownload(in store: UserDefaults) -> String? {
        guard store.bool(forKey: "downloads.autoTagged") else { return nil }
        let tag = (store.string(forKey: "downloads.autoTag") ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return tag.isEmpty ? "iphone" : tag.lowercased()
    }

    /// true si un respaldo deja encendido algún aviso, para pedir el permiso de iOS al restaurarlo.
    static func turnsOnAlerts(_ settings: [String: Any]) -> Bool {
        guard settings["notifications.enabled"] as? Bool != false else { return false }
        return ["notifications.enabled", "plan.expiryAlert", "status.outageAlerts", "seeding.alert"]
            .contains { settings[$0] as? Bool == true }
    }

    /// El valor con el tipo que corresponde a su ajuste, o nil si trae otra cosa.
    private static func clean(_ raw: Any, _ kind: Kind) -> Any? {
        switch kind {
        case .bool:
            // Un número cualquiera no es un sí o un no: solo se aceptan verdadero y falso.
            guard let n = raw as? NSNumber, CFGetTypeID(n) == CFBooleanGetTypeID() else { return nil }
            return n.boolValue
        case .int:
            guard let n = raw as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(),
                  n.doubleValue == n.doubleValue.rounded(), abs(n.doubleValue) < 1e15 else { return nil }
            return n.intValue
        case .string:
            guard let s = raw as? String, s.count <= 200 else { return nil }
            return s
        case .strings:
            guard let list = raw as? [String], list.count <= 20_000 else { return nil }
            return list.filter { $0.count <= 100 }
        case .numbers:
            guard let dict = raw as? [String: Any], dict.count <= 1_000 else { return nil }
            var out: [String: Double] = [:]
            for (key, value) in dict {
                guard key.count <= 300, let n = value as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(),
                      n.doubleValue.isFinite, n.doubleValue >= 0 else { continue }
                out[key] = n.doubleValue
            }
            return out
        }
    }
}
