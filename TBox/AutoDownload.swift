import Foundation

/// Baja sola al iPhone lo que el usuario etiquetó "iphone" en TorBox.
/// Se revisa cada vez que la app refresca la biblioteca y también en la revisión en segundo plano
/// (iOS decide cuándo ocurre esa, de minutos a horas).
enum AutoDownload {
    private static let doneKey = "auto.done"

    /// Parte las descargas que falten. `complete` son los tipos cuya lista llegó entera en este refresco:
    /// con ellos se olvidan los elementos que ya no existen en la cuenta.
    /// Devuelve cuántas descargas empezó.
    @MainActor
    @discardableResult
    static func run(_ items: [Torrent], complete: Set<ItemKind> = []) -> Int {
        guard AppSettings.autoDownloadTagged else { return 0 }
        let store = UserDefaults.standard
        var done = Set(store.stringArray(forKey: doneKey) ?? [])
        if !complete.isEmpty {
            let alive = Set(items.map(\.autoKey))
            done = done.filter { key in
                // Solo se olvidan los de un tipo cuya lista llegó completa.
                guard let kind = ItemKind.allCases.first(where: { key.hasPrefix($0.rawValue + "-") }),
                      complete.contains(kind) else { return true }
                return alive.contains(key)
            }
        }
        let pending = Torrent.pendingForPhone(items, done: done)
        for t in pending {
            Diagnostics.log("AUTO download \(t.autoKey) to the iPhone")
            DownloadManager.shared.startWhole(t)
            done.insert(t.autoKey)
        }
        store.set(Array(done), forKey: doneKey)
        return pending.count
    }

    /// Lo que ya está listo con la etiqueta y todavía no se bajó.
    @MainActor
    static func waiting(_ items: [Torrent]) -> [Torrent] {
        Torrent.pendingForPhone(items, done: Set(UserDefaults.standard.stringArray(forKey: doneKey) ?? []))
    }

    /// Da por atendido lo que ya tiene la etiqueta, para bajar solo lo que se etiquete desde ahora.
    @MainActor
    static func skipExisting(_ items: [Torrent]) {
        let store = UserDefaults.standard
        var done = Set(store.stringArray(forKey: doneKey) ?? [])
        for t in items where t.isTaggedForPhone { done.insert(t.autoKey) }
        store.set(Array(done), forKey: doneKey)
    }

    /// Cuántos elementos se piden en detalle como máximo en una revisión liviana.
    static let quickLimit = 20

    /// Revisión liviana para el segundo plano, donde iOS da pocos segundos: pide a TorBox solo lo etiquetado
    /// «iphone» (downloads/mylist, una consulta) y el detalle de lo que aún no se bajó, en vez de toda la biblioteca.
    /// Devuelve cuántas descargas empezó, o nil si TorBox no respondió a la consulta (se usa la lista completa).
    static func quickCheck(api: TorBoxAPI) async -> Int? {
        guard AppSettings.autoDownloadTagged else { return 0 }
        let refs: [ItemRef]
        do { refs = try await api.taggedRefs(Torrent.phoneTag) } catch {
            Diagnostics.log("AUTO quick check failed: \(error.localizedDescription)")
            return nil
        }
        let done = Set(UserDefaults.standard.stringArray(forKey: doneKey) ?? [])
        var items: [Torrent] = []
        for ref in refs.filter({ !done.contains(Torrent.autoKey($0)) }).prefix(quickLimit) {
            if let t = try? await api.item(ref.kind, id: ref.id) { items.append(t) }
        }
        let list = items
        return await MainActor.run { run(list) }
    }
}
