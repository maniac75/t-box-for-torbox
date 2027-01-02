import Foundation
import Security

/// Guarda la API key de TorBox en el llavero del iPhone (nunca en UserDefaults).
enum Keychain {
    private static let service = "io.github.maniac75.tbox"

    private static func baseQuery(_ account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
    }

    /// Actualiza lo que haya o lo crea si no existe. Nunca borra antes: si falla, queda el valor anterior.
    fileprivate static func write(_ value: String, query: [String: Any]) -> OSStatus {
        let values: [String: Any] = [
            kSecValueData as String: Data(value.utf8),
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock
        ]
        let status = SecItemUpdate(query as CFDictionary, values as CFDictionary)
        guard status == errSecItemNotFound else { return status }
        return SecItemAdd(query.merging(values) { $1 } as CFDictionary, nil)
    }

    /// Devuelve false si no se pudo guardar (queda en el diagnóstico, sin el valor).
    @discardableResult
    static func save(_ value: String, account: String) -> Bool {
        let status = write(value, query: baseQuery(account))
        if status != errSecSuccess { Diagnostics.log("KEYCHAIN save \(account) failed: status \(status)") }
        return status == errSecSuccess
    }

    /// Lo que contestó el llavero: no es lo mismo que no haya nada a que no se haya podido leer.
    enum Answer {
        case value(String)
        case missing
        case failed
    }

    static func read(account: String) -> Answer {
        var query = baseQuery(account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound { return .missing }
        guard status == errSecSuccess, let data = item as? Data, let text = String(data: data, encoding: .utf8) else {
            Diagnostics.logOnce("keychain.read." + account, "KEYCHAIN read \(account) failed: status \(status)")
            return .failed
        }
        return .value(text)
    }

    static func load(account: String) -> String? {
        if case .value(let text) = read(account: account) { return text }
        return nil
    }

    /// Devuelve false si sigue guardado. Que no existiera también cuenta como borrado.
    @discardableResult
    static func delete(account: String) -> Bool {
        let status = SecItemDelete(baseQuery(account) as CFDictionary)
        let gone = status == errSecSuccess || status == errSecItemNotFound
        if !gone { Diagnostics.log("KEYCHAIN delete \(account) failed: status \(status)") }
        return gone
    }
}

/// Llavero compartido entre T-Box y su extensión de Compartir.
/// No usa App Groups ni inventa un grupo: guarda la key en el grupo de llavero que iOS le asignó a la app
/// al firmarla. Con certificados de sideload suele ser el comodín literal "TEAMID.*", el mismo para la app
/// y la extensión, así que ambas lo comparten. Si no, la extensión no encuentra la key y abre T-Box.
enum SharedKeychain {
    private static let account = "torbox_api_key_shared"
    private static let service = "io.github.maniac75.tbox.shared"

    /// Grupo de llavero por defecto de este proceso, leído de un ítem de prueba.
    static var defaultGroup: String? {
        let probe: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "io.github.maniac75.tbox.probe",
            kSecAttrAccount as String: "probe",
            kSecReturnAttributes as String: true
        ]
        var result: CFTypeRef?
        var status = SecItemCopyMatching(probe as CFDictionary, &result)
        if status == errSecItemNotFound {
            var add = probe
            add.removeValue(forKey: kSecReturnAttributes as String)
            add[kSecValueData as String] = Data("1".utf8)
            add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
            SecItemAdd(add as CFDictionary, nil)
            status = SecItemCopyMatching(probe as CFDictionary, &result)
        }
        guard status == errSecSuccess, let attrs = result as? [String: Any],
              let group = attrs[kSecAttrAccessGroup as String] as? String else {
            Diagnostics.log("SHARE probe failed: status \(status)")
            return nil
        }
        Diagnostics.logOnce("share.group", "SHARE default keychain group: \(group)")
        return group
    }

    private static var baseQuery: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
    }

    /// Lo llama la app: guarda la key en su grupo por defecto.
    @discardableResult
    static func save(_ value: String) -> Bool {
        guard let group = defaultGroup else { return false }
        // Aquí sí se borra antes: si no se puede guardar, es mejor que la extensión no encuentre llave (y abra
        // T-Box) a que siga enviando a la cuenta anterior.
        delete()
        var query = baseQuery
        query[kSecAttrAccessGroup as String] = group
        let status = Keychain.write(value, query: query)
        if status != errSecSuccess { Diagnostics.log("SHARE save to \(group) failed: status \(status)") }
        else { Diagnostics.logOnce("share.saved", "SHARE key saved to \(group)") }
        return status == errSecSuccess
    }

    /// Lo llama la extensión: busca en todos los grupos a los que tiene acceso.
    static func load() -> String? {
        var q = baseQuery
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    @discardableResult
    static func delete() -> Bool {
        let status = SecItemDelete(baseQuery as CFDictionary)
        let gone = status == errSecSuccess || status == errSecItemNotFound
        if !gone { Diagnostics.log("SHARE delete failed: status \(status)") }
        return gone
    }
}
