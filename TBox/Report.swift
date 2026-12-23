import Foundation

// MARK: - Reportar una descarga a TorBox (downloads/report, TorBox v9.4.1)

/// Motivos que acepta TorBox. `rawValue` es el valor que espera la API.
enum ReportReason: String, CaseIterable, Identifiable {
    case notWorking = "not_working"
    case missingFiles = "missing_files"
    case slow = "slow_download"
    case malware
    case illicit = "illicit_content"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .notWorking: return L("No funciona")
        case .missingFiles: return L("Faltan archivos")
        case .slow: return L("Baja muy lento")
        case .malware: return L("Tiene virus o malware")
        case .illicit: return L("Contenido ilegal")
        }
    }
}

enum ReportRules {
    static let commentLimit = 500

    /// Recorta al máximo de TorBox, que cuenta puntos de código y no letras visibles (un emoji puede valer varios).
    static func clip(_ text: String) -> String {
        guard text.unicodeScalars.count > commentLimit else { return text }
        var out = "", used = 0
        for ch in text {
            used += ch.unicodeScalars.count
            if used > commentLimit { break }
            out.append(ch)
        }
        return out
    }

    /// Cuerpo de la petición. El comentario vacío no se manda.
    static func body(kind: ItemKind, id: Int, reason: ReportReason, comment: String) -> [String: Any] {
        var body: [String: Any] = ["id": id, "type": kind.reportType, "reason": reason.rawValue]
        let clean = clip(comment.trimmingCharacters(in: .whitespacesAndNewlines))
        if !clean.isEmpty { body["comment"] = clean }
        return body
    }

    static func message(for error: Error) -> String {
        if case APIError.http(let code, _) = error {
            if code == 409 { return L("Ya tienes un reporte pendiente de esta descarga. Podrás enviar otro cuando TorBox lo revise.") }
            if code == 404 { return L("TorBox no encontró esta descarga en tu cuenta.") }
        }
        return error.localizedDescription
    }
}
