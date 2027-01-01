import Foundation

/// Baja sola al iPhone lo que el usuario etiquetó "iphone" en TorBox.
/// Se revisa cada vez que la app refresca la biblioteca y también en la revisión en segundo plano
/// (iOS decide cuándo ocurre esa, de minutos a horas).
enum AutoDownload {
    /// Parte las descargas que falten y reintenta las que fallaron (ver `AutoDownloadLog`). `complete` son los tipos cuya lista llegó entera en este refresco:
    /// solo con ellos se puede olvidar lo antiguo que ya no está, si la lista pasa de su tope.
    /// Devuelve cuántas descargas empezó o reintentó.
    @MainActor
    @discardableResult
    static func run(_ items: [Torrent], complete: Set<ItemKind> = []) -> Int {
        guard AppSettings.autoDownloadTagged else { return 0 }
        let store = UserDefaults.standard
        var log = AutoDownloadLog.load(from: store)
        if !complete.isEmpty {
            let alive = Set(items.map(\.autoKey))
            log.forget { key in
                // Solo se olvidan los de un tipo cuya lista llegó completa.
                guard let kind = ItemKind.allCases.first(where: { key.hasPrefix($0.rawValue + "-") }),
                      complete.contains(kind) else { return false }
                return !alive.contains(key)
            }
        }
        let manager = DownloadManager.shared, busy = manager.busyKeys, now = Date()
        var count = 0
        for t in Torrent.pendingForPhone(items, done: log.done) {
            guard let action = log.action(for: t.autoKey, busy: busy, now: now) else { continue }
            let zip = t.files.count != 1
            log.started(t.autoKey, zip: zip, now: now)
            count += 1
            // La fila que falló sigue desde donde quedó; si ya no está, se pide de nuevo.
            if action == .retry, let failed = manager.failedItem(t.autoKey, zip: zip) {
                Diagnostics.log("AUTO retry \(t.autoKey)")
                manager.retry(failed)
            } else {
                Diagnostics.log("AUTO download \(t.autoKey) to the iPhone")
                manager.startWhole(t)
            }
        }
        log.save(to: store)
        return count
    }

    /// Una descarga terminó o la persona la canceló: si había partido sola, no se vuelve a bajar. Hilo principal.
    static func settle(_ source: DownloadSource?) {
        guard let source else { return }
        var log = AutoDownloadLog.load(from: .standard)
        let before = log
        log.settle(source.autoKey, zip: source.zip)
        if log != before { log.save(to: .standard) }
    }

    /// Lo que ya está listo con la etiqueta y todavía no se ha pedido.
    @MainActor
    static func waiting(_ items: [Torrent]) -> [Torrent] {
        let log = AutoDownloadLog.load(from: .standard)
        return Torrent.pendingForPhone(items, done: log.done.union(log.tries.keys))
    }

    /// Da por atendido lo que ya tiene la etiqueta, para bajar solo lo que se etiquete desde ahora.
    @MainActor
    static func skipExisting(_ items: [Torrent]) {
        let store = UserDefaults.standard
        var log = AutoDownloadLog.load(from: store)
        for t in items where t.isTaggedForPhone && log.tries[t.autoKey] == nil { log.done.insert(t.autoKey) }
        log.save(to: store)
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
        let log = AutoDownloadLog.load(from: .standard)
        let busy = await MainActor.run { DownloadManager.shared.busyKeys }
        var items: [Torrent] = []
        for ref in refs.filter({ log.action(for: Torrent.autoKey($0), busy: busy, now: Date()) != nil }).prefix(quickLimit) {
            if let t = try? await api.item(ref.kind, id: ref.id) { items.append(t) }
        }
        let list = items
        return await MainActor.run { run(list) }
    }
}
