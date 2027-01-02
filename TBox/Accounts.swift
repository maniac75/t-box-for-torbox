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
        text.flatMap(read) ?? []
    }

    /// Como `decode`, pero nil si el texto está dañado: eso no es lo mismo que no tener cuentas.
    static func read(_ text: String) -> [SavedAccount]? {
        (try? JSONDecoder().decode([SavedAccount].self, from: Data(text.utf8)))?.filter { !$0.key.isEmpty }
    }

    /// Junta lo guardado con lo que la app tiene en memoria (cuando al abrir no se pudo leer lo guardado).
    static func merge(saved: [SavedAccount], current: [SavedAccount]) -> [SavedAccount] {
        current.reduce(saved) { upsert($0, key: $1.key, email: $1.email, plan: $1.plan) }
    }
}

/// El tema de ntfy de cada cuenta. El webhook sigue activo en TorBox aunque se cambie de cuenta, así que al
/// volver hay que saber cuál es. Se guarda por la huella de la cuenta (`LibraryCache.owner`), nunca por su llave.
enum AccountTopics {
    private static let key = "ntfy.topics"

    static func topic(for owner: String, in store: UserDefaults = .standard) -> String? {
        (store.dictionary(forKey: key) as? [String: String])?[owner]
    }

    /// El tema que queda al entrar a una cuenta: el suyo o, si no hay ninguno anotado, el que ya estaba.
    /// Al dejar una cuenta el vigente se borra, así que aquí nunca llega el de otra.
    static func entering(_ owner: String, current: String?, in store: UserDefaults = .standard) -> String? {
        topic(for: owner, in: store) ?? current
    }

    /// nil borra el tema de esa cuenta (se desactivó).
    static func set(_ topic: String?, for owner: String, in store: UserDefaults = .standard) {
        var all = (store.dictionary(forKey: key) as? [String: String]) ?? [:]
        all[owner] = topic
        store.set(all, forKey: key)
    }

    /// El tema, si el webhook que la cuenta tiene en TorBox lo puso T-Box. nil si es de otra cosa.
    static func topic(inWebhook url: String) -> String? {
        guard let link = URL(string: url), link.host == "ntfy.sh" else { return nil }
        let topic = link.lastPathComponent
        return topic.hasPrefix("tbox-") ? topic : nil
    }
}
