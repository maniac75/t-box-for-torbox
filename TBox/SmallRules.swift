import Foundation

/// Cuándo hay que preguntar antes de bajar algo con datos móviles.
enum CellularRule {
    /// Tamaños que se ofrecen en Ajustes, en bytes. 0 = no preguntar nunca.
    static let choices: [Int64] = [0, 100 << 20, 500 << 20, 1 << 30, 2 << 30]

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
