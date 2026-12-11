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
