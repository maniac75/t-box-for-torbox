import Foundation

/// Cuándo hay que preguntar antes de bajar algo con datos móviles.
enum CellularRule {
    /// Tamaños que se ofrecen en Ajustes, en bytes. 0 = no preguntar nunca.
    /// En decimal, igual que los tamaños que muestra la app (100 MB, 500 MB, 1 GB, 2 GB).
    static let choices: [Int64] = [0, 100_000_000, 500_000_000, 1_000_000_000, 2_000_000_000]

    /// Lleva un valor guardado a la opción más cercana (los primeros builds de la 0.10 guardaban tamaños binarios).
    static func nearestChoice(_ value: Int64) -> Int64 {
        guard value > 0 else { return 0 }
        return choices.dropFirst().min { abs($0 - value) < abs($1 - value) } ?? 0
    }

    /// Si un archivo de este tamaño necesita permiso con la red actual.
    static func needsPrompt(size: Int64, threshold: Int64, wifiOnly: Bool, onCellular: Bool) -> Bool {
        threshold > 0 && !wifiOnly && onCellular && size > threshold
    }
}

/// Fechas de la cuenta de TorBox.
enum AccountDates {
    /// Fecha de TorBox (ISO 8601, con o sin fracción de segundo).
    static func date(_ iso: String) -> Date? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: iso) { return d }
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: iso)
    }

    /// Días completos que faltan para una fecha; nil si ya pasó.
    static func daysLeft(until date: Date, from now: Date = Date()) -> Int? {
        let seconds = date.timeIntervalSince(now)
        return seconds > 0 ? Int(seconds / 86_400) : nil
    }
}

/// Cuándo se muestra la tarjeta que invita a apoyar el proyecto: tras la décima descarga, una vez por
/// versión grande, con al menos tres meses entre una y otra, y nunca más a quien ya abrió una de sus opciones.
enum SupportRule {
    static let minDownloads = 10
    static let minGap: TimeInterval = 90 * 86_400
    static let tappedKey = "support.tapped"

    static func shouldAsk(completed: Int, tapped: Bool, askedEdition: String, edition: String,
                          lastAsked: Date?, now: Date) -> Bool {
        guard completed >= minDownloads, !tapped, askedEdition != edition else { return false }
        if let lastAsked, now.timeIntervalSince(lastAsked) < minGap { return false }
        return true
    }

    /// La persona abrió una opción de apoyo (desde cualquier pantalla): no se le vuelve a pedir.
    static func markTapped() { UserDefaults.standard.set(true, forKey: tappedKey) }
}

/// Qué ve quien actualiza: las novedades completas o solo el aviso corto.
enum WelcomeRule {
    /// true si ya vio otra edición de la misma versión grande ("0.10.0" al llegar la "0.10.1"):
    /// no repite las novedades, ve solo el aviso corto.
    static func isNoticeOnly(seen: String, edition: String) -> Bool {
        guard !seen.isEmpty, seen != edition else { return false }
        let major = edition.split(separator: ".").prefix(2).joined(separator: ".")
        return seen.hasPrefix(major + ".")
    }
}

/// Cuándo avisar que el plan está por vencer: tres días antes, una sola vez por fecha de vencimiento.
enum PlanAlertRule {
    static let daysBefore = 3

    enum Plan: Equatable { case clear, keep, schedule(Date) }

    /// Marca de un vencimiento, para no avisar dos veces del mismo.
    static func tag(_ expiry: Date) -> Int { Int(expiry.timeIntervalSince1970) }

    /// `handled` es la marca del último vencimiento para el que ya se programó un aviso.
    static func plan(expiry: Date?, isFree: Bool, handled: Int?, now: Date = Date()) -> Plan {
        guard let expiry, !isFree, expiry > now else { return .clear }
        let wanted = expiry.addingTimeInterval(-Double(daysBefore) * 86_400)
        if wanted > now { return .schedule(wanted) }
        // Ya faltan menos de tres días: se avisa una vez, apenas se sabe.
        return handled == tag(expiry) ? .keep : .schedule(now.addingTimeInterval(60))
    }
}
