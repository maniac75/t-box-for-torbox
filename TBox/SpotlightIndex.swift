import Combine
import CoreSpotlight
import UniformTypeIdentifiers

/// Lo que respondió el iPhone la última vez que se le entregó la lista, para mostrarlo en Cuenta.
final class SpotlightStatus: ObservableObject {
    enum State: Equatable { case idle, working, indexed(Int), failed(String) }
    static let shared = SpotlightStatus()
    @Published private(set) var state: State = .idle

    func set(_ new: State) {
        if Thread.isMainThread { state = new } else { DispatchQueue.main.async { self.state = new } }
    }
}

/// Pone las descargas de la biblioteca en la búsqueda del iPhone (Spotlight). Apagado de fábrica:
/// los nombres quedan a la vista en la búsqueda del teléfono, así que lo decide cada persona.
enum SpotlightIndex {
    static let enabledKey = "spotlight.enabled"
    private static let domain = "library"
    private static var lastSignature: Int?

    static var isEnabled: Bool { UserDefaults.standard.bool(forKey: enabledKey) }

    /// El identificador con que se guarda cada descarga: "torrent-123" o "web-45".
    static func identifier(_ ref: ItemRef) -> String { "\(ref.kind.rawValue)-\(ref.id)" }

    static func ref(fromIdentifier id: String) -> ItemRef? {
        let parts = id.split(separator: "-", maxSplits: 1)
        guard parts.count == 2, let kind = ItemKind(rawValue: String(parts[0])), let n = Int(parts[1]) else { return nil }
        return ItemRef(kind: kind, id: n)
    }

    /// La descarga que se tocó en la búsqueda del iPhone.
    static func ref(from activity: NSUserActivity) -> ItemRef? {
        guard activity.activityType == CSSearchableItemActionType,
              let id = activity.userInfo?[CSSearchableItemActivityIdentifier] as? String else { return nil }
        return ref(fromIdentifier: id)
    }

    /// Lo que cambia cuando hay que volver a escribir el índice: qué descargas hay y cómo se llaman.
    static func signature(_ items: [Torrent], cleanTitles: Bool) -> Int {
        var hasher = Hasher()
        hasher.combine(cleanTitles)
        for t in items {
            hasher.combine(t.kind)
            hasher.combine(t.id)
            hasher.combine(t.name)
        }
        return hasher.finalize()
    }

    /// Reescribe el índice si la biblioteca cambió. No hace nada si la función está apagada.
    static func update(_ items: [Torrent]) {
        guard isEnabled else { return }
        guard CSSearchableIndex.isIndexingAvailable() else {
            SpotlightStatus.shared.set(.failed("indexing not available on this device"))
            Diagnostics.logOnce("spotlight", "SPOTLIGHT indexing not available on this device")
            return
        }
        let clean = UserDefaults.standard.object(forKey: "library.cleanTitles") as? Bool ?? true
        let sig = signature(items, cleanTitles: clean)
        guard sig != lastSignature else { return }
        lastSignature = sig
        let searchable = items.prefix(5000).map { t -> CSSearchableItem in
            let attrs = CSSearchableItemAttributeSet(contentType: .content)
            let title = clean ? CleanTitle.cached(t.name) : t.name
            attrs.title = title
            attrs.displayName = title
            attrs.contentDescription = Fmt.bytes(t.size) + " · " + t.kind.title
            attrs.keywords = [t.name] + t.tags
            let item = CSSearchableItem(uniqueIdentifier: identifier(t.ref), domainIdentifier: domain, attributeSet: attrs)
            item.expirationDate = .distantFuture
            return item
        }
        let wanted = Set(searchable.map(\.uniqueIdentifier))
        SpotlightStatus.shared.set(.working)
        let index = CSSearchableIndex.default()
        // Se escribe encima (mismo identificador = reemplazo) y después se quita lo que ya no está en la biblioteca.
        index.indexSearchableItems(searchable) { error in
            if let error {
                let ns = error as NSError
                DispatchQueue.main.async { lastSignature = nil }   // la próxima vez se intenta de nuevo
                SpotlightStatus.shared.set(.failed("\(ns.domain) \(ns.code)"))
                Diagnostics.logOnce("spotlight", "SPOTLIGHT index failed: \(ns.domain) \(ns.code) \(ns.localizedDescription)")
                return
            }
            verify(index, wanted: wanted)
        }
    }

    /// Le pregunta al iPhone qué quedó guardado: cuenta lo que hay y borra lo que ya no está en la biblioteca.
    private static func verify(_ index: CSSearchableIndex, wanted: Set<String>) {
        let context = CSSearchQueryContext()
        context.fetchAttributes = []
        let query = CSSearchQuery(queryString: "domainIdentifier == \"\(domain)\"", queryContext: context)
        var found: [String] = []
        query.foundItemsHandler = { items in found += items.map(\.uniqueIdentifier) }
        query.completionHandler = { error in
            if let error {
                let ns = error as NSError
                // La lista se entregó sin error; lo que falló es solo la comprobación.
                SpotlightStatus.shared.set(.indexed(wanted.count))
                Diagnostics.logOnce("spotlight", "SPOTLIGHT indexed \(wanted.count), check failed: \(ns.domain) \(ns.code)")
                return
            }
            let stale = found.filter { !wanted.contains($0) }
            if !stale.isEmpty { index.deleteSearchableItems(withIdentifiers: stale, completionHandler: nil) }
            let kept = found.count - stale.count
            SpotlightStatus.shared.set(.indexed(kept))
            Diagnostics.logOnce("spotlight", "SPOTLIGHT sent \(wanted.count), the iPhone has \(kept), removed \(stale.count)")
        }
        query.start()
    }

    /// Saca todo de la búsqueda del iPhone (al apagar la función o cerrar sesión).
    static func clear() {
        lastSignature = nil
        SpotlightStatus.shared.set(.idle)
        CSSearchableIndex.default().deleteSearchableItems(withDomainIdentifiers: [domain], completionHandler: nil)
    }
}
