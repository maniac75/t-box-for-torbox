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

/// La ventana de novedades que sale una vez después de actualizar.
enum WelcomeRule {
    /// La versión a la que corresponden las novedades de `WelcomeView`. Cambia con cada versión que se publica.
    static let edition = "2.2.1"

    /// Cómo se nombra una versión en la ventana: «2.2» para la 2.2.0 y «2.2.1» para la 2.2.1.
    static func name(_ version: String) -> String {
        let parts = version.split(separator: ".")
        return parts.count == 3 && parts[2] == "0" ? parts.prefix(2).joined(separator: ".") : version
    }
}

/// Cuándo avisar que el plan está por vencer: siete días antes, el día anterior y el día que vence.
enum PlanAlertRule {
    /// Días antes del vencimiento en que se avisa (0 = el mismo día).
    static let stages = [7, 1, 0]

    struct Schedule: Equatable {
        /// Avisos que quedan por delante: cuántos días antes y en qué momento.
        var upcoming: [Entry]
        /// Ya pasó el primer aviso sin que se hubiera programado (la app se instaló tarde): se avisa una vez, ahora.
        var soonNow: Bool
    }
    struct Entry: Equatable {
        let daysBefore: Int
        let date: Date
    }

    /// Marca de un vencimiento, para no avisar dos veces del mismo.
    static func tag(_ expiry: Date) -> Int { Int(expiry.timeIntervalSince1970) }

    /// `handled` es la marca del último vencimiento para el que ya se avisó o programó. nil = no hay nada que avisar.
    static func schedule(expiry: Date?, isFree: Bool, handled: Int?, now: Date = Date()) -> Schedule? {
        guard let expiry, !isFree, expiry > now else { return nil }
        let all = stages.map { Entry(daysBefore: $0, date: expiry.addingTimeInterval(-Double($0) * 86_400)) }
        let late = all[0].date <= now && handled != tag(expiry)
        return Schedule(upcoming: all.filter { $0.date > now }, soonNow: late)
    }
}

/// Cómo se nombra una pista en el menú: idioma, título y formato.
enum EngineTrackLabel {
    static var preferredLanguages: [String] {
        var seen: [String] = []
        for id in Locale.preferredLanguages {
            if let code = Locale(identifier: id).language.languageCode?.identifier, !seen.contains(code) { seen.append(code) }
        }
        return seen
    }

    static func text(name: String, language: String?, codec: String, channels: Int, locale: Locale = .current) -> String {
        var parts: [String] = []
        if let language, !language.isEmpty, language != "und" {
            parts.append(locale.localizedString(forLanguageCode: language)?.capitalized(with: locale) ?? language)
        }
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !clean.isEmpty, !parts.contains(where: { $0.caseInsensitiveCompare(clean) == .orderedSame }) { parts.append(clean) }
        var tech = codec.uppercased()
        switch channels {
        case 0: break
        case 1: tech += " 1.0"
        case 2: tech += " 2.0"
        case 6: tech += " 5.1"
        case 8: tech += " 7.1"
        default: tech += " \(channels)ch"
        }
        if !tech.isEmpty { parts.append(tech) }
        return parts.joined(separator: " · ")
    }
}
