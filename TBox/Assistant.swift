import Foundation

// MARK: - Asistente de TorBox (rutas assistant/, TorBox v9.4, 08-dic-2026)
// Forma de las respuestas según api.torbox.app/openapi.json; sin probar contra una cuenta real.

/// Cuánto del uso diario del asistente se ha gastado (0 a 1) y cuándo se renueva.
struct AssistantUsage: Decodable, Equatable {
    let used: Double
    let resetsAt: Date?

    enum CodingKeys: String, CodingKey { case used, resets_at }

    init(used: Double, resetsAt: Date?) { self.used = used; self.resetsAt = resetsAt }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        used = min(max(c.flexDouble(.used) ?? 0, 0), 1)
        resetsAt = c.flexString(.resets_at).flatMap(AssistantUsage.parseDate)
    }

    static func parseDate(_ s: String) -> Date? {
        let f = ISO8601DateFormatter()
        if let d = f.date(from: s) { return d }
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.date(from: s)
    }
}

/// Una conversación guardada en TorBox (se conservan 30 días desde el último mensaje).
struct AssistantConversation: Decodable, Identifiable, Equatable {
    let id: String
    let title: String
    let updatedAt: Date?
    let messageCount: Int
    /// Estado del caso de soporte si la conversación pasó al equipo de TorBox ("open", …).
    let supportState: String?

    enum CodingKeys: String, CodingKey { case id, title, updated_at, created_at, messages, support }
    enum SupportKeys: String, CodingKey { case id, state }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.flexString(.id) ?? ""
        title = (c.flexString(.title) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let ts = c.flexDouble(.updated_at) ?? c.flexDouble(.created_at)
        updatedAt = ts.flatMap { $0 > 0 ? Date(timeIntervalSince1970: $0) : nil }
        messageCount = c.flexInt(.messages) ?? 0
        if let s = try? c.nestedContainer(keyedBy: SupportKeys.self, forKey: .support) {
            supportState = s.flexString(.state) ?? "open"
        } else {
            supportState = nil
        }
    }
}

/// Un mensaje del chat.
struct AssistantMessage: Decodable, Identifiable, Equatable {
    enum Role: String { case user, assistant }
    let id: String
    let role: Role
    var text: String

    enum CodingKeys: String, CodingKey { case id, role, text }

    init(id: String = UUID().uuidString, role: Role, text: String) {
        self.id = id; self.role = role; self.text = text
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.flexString(.id) ?? UUID().uuidString
        role = (c.flexString(.role)?.lowercased() == "user") ? .user : .assistant
        text = c.flexString(.text) ?? ""
    }
}

/// Una conversación completa (GET assistant/conversations/{id}).
struct AssistantThread: Decodable {
    let id: String
    let title: String
    let messages: [AssistantMessage]
    let inSupport: Bool

    enum CodingKeys: String, CodingKey { case id, title, messages, support }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.flexString(.id) ?? ""
        title = c.flexString(.title) ?? ""
        messages = ((try? c.decodeIfPresent([AssistantMessage].self, forKey: .messages)) ?? nil)?
            .filter { !$0.text.isEmpty } ?? []
        inSupport = ((try? c.decodeNil(forKey: .support)) == false) && c.contains(.support)
    }
}

/// Lo que llega mientras el asistente responde (eventos del servidor, `Accept: text/event-stream`).
enum AssistantEvent: Equatable {
    case text(String)
    case tool(String)
    case support(String)
    case usage(AssistantUsage)
    case failure(String)
    case done
}

/// Lee los eventos línea a línea. Cada evento trae `event: nombre` y luego `data: {json}`; se emite al llegar
/// la línea `data`, así que no depende de las líneas en blanco que separan eventos.
struct AssistantEventParser {
    private var name = "message"

    mutating func feed(_ rawLine: String) -> AssistantEvent? {
        let line = rawLine.hasSuffix("\r") ? String(rawLine.dropLast()) : rawLine
        if line.isEmpty { name = "message"; return nil }
        if line.hasPrefix(":") { return nil }   // comentario o latido
        if line.hasPrefix("event:") {
            name = line.dropFirst(6).trimmingCharacters(in: .whitespaces)
            return nil
        }
        guard line.hasPrefix("data:") else { return nil }
        var payload = String(line.dropFirst(5))
        if payload.hasPrefix(" ") { payload.removeFirst() }
        let event = Self.event(name: name, payload: payload)
        name = "message"
        return event
    }

    static func event(name: String, payload: String) -> AssistantEvent? {
        let json = (try? JSONSerialization.jsonObject(with: Data(payload.utf8))) as? [String: Any] ?? [:]
        switch name {
        case "text", "message":
            if let t = json["text"] as? String { return .text(t) }
            return json.isEmpty && !payload.isEmpty && name == "message" ? .text(payload) : nil
        case "tool":
            return .tool(json["name"] as? String ?? "")
        case "support":
            return .support(json["id"].map { "\($0)" } ?? "")
        case "usage":
            let used = (json["used"] as? NSNumber)?.doubleValue ?? Double(json["used"] as? String ?? "") ?? 0
            let resets = (json["resets_at"] as? String).flatMap(AssistantUsage.parseDate)
            return .usage(AssistantUsage(used: min(max(used, 0), 1), resetsAt: resets))
        case "error":
            let msg = (json["error"] as? String) ?? (json["detail"] as? String) ?? (json["message"] as? String)
            return .failure(msg ?? payload)
        case "done":
            return .done
        default:
            return nil
        }
    }
}

/// Mensajes claros para los rechazos conocidos del asistente (códigos de error de TorBox).
enum AssistantErrorText {
    static func message(code: String?, detail: String?, status: Int) -> String {
        switch code {
        case "AI_DISABLED":
            return L("Las funciones de IA están apagadas en tu cuenta de TorBox. Puedes activarlas en torbox.app › Settings.")
        case "PLAN_RESTRICTED_FEATURE":
            return L("El asistente no está disponible en el plan gratis de TorBox.")
        case "ASSISTANT_DAILY_LIMIT", "ASSISTANT_FREE_LIMIT":
            return L("Usaste el límite de hoy del asistente. Se renueva a las 00:00 UTC.")
        case "RATE_LIMIT_EXCEEDED":
            return L("Demasiados mensajes seguidos. Espera un minuto y vuelve a intentar.")
        case "ITEM_NOT_FOUND":
            return L("Esa conversación ya no existe. TorBox las guarda 30 días.")
        case "NO_AUTH", "BAD_TOKEN":
            return L("TorBox rechazó tu API key. Vuelve a iniciar sesión.")
        default:
            if let detail, !detail.isEmpty { return detail }
            return String(format: L("Error HTTP %d."), status)
        }
    }
}
