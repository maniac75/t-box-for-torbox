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
}
