import Foundation

/// Una cuenta de TorBox guardada en el iPhone. La que está en uso sigue en su lugar de siempre en el
/// llavero (lo leen los widgets, Compartir y la revisión en segundo plano); esta lista vive al lado.
struct SavedAccount: Codable, Equatable, Identifiable {
    var key: String
    var email: String?
    var plan: Int?

    var id: String { key }
}

/// Reglas de la lista de cuentas, sin tocar el llavero.
enum AccountList {
    /// Agrega la cuenta o actualiza sus datos. Si llega la misma cuenta (mismo correo) con otra API key,
    /// la key nueva reemplaza a la anterior: TorBox la cambió.
    static func upsert(_ list: [SavedAccount], key: String, email: String?, plan: Int?) -> [SavedAccount] {
        var list = list
        let mail = email?.trimmingCharacters(in: .whitespaces).lowercased()
        if let i = list.firstIndex(where: { $0.key == key }) {
            if let email, !email.isEmpty { list[i].email = email }
            if let plan { list[i].plan = plan }
        } else if let mail, !mail.isEmpty, let i = list.firstIndex(where: { $0.email?.lowercased() == mail }) {
            list[i] = SavedAccount(key: key, email: email, plan: plan ?? list[i].plan)
        } else {
            list.append(SavedAccount(key: key, email: email, plan: plan))
        }
        // La misma cuenta no queda dos veces.
        var seen = Set<String>()
        return list.filter { seen.insert($0.key).inserted }
    }

    static func removing(_ list: [SavedAccount], key: String) -> [SavedAccount] {
        list.filter { $0.key != key }
    }

    static func planName(_ plan: Int?) -> String? {
        switch plan {
        case 0: return "Free"
        case 1: return "Essential"
        case 2: return "Pro"
        case 3: return "Standard"
        default: return nil
        }
    }

    static func encode(_ list: [SavedAccount]) -> String {
        (try? JSONEncoder().encode(list)).map { String(decoding: $0, as: UTF8.self) } ?? "[]"
    }

    static func decode(_ text: String?) -> [SavedAccount] {
        guard let text, let list = try? JSONDecoder().decode([SavedAccount].self, from: Data(text.utf8)) else { return [] }
        return list.filter { !$0.key.isEmpty }
    }
}
