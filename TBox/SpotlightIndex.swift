import CoreSpotlight

/// El build 89 de prueba podía dejar los nombres de las descargas en la búsqueda del iPhone. La función
/// se quitó (iOS 27 no muestra ese contenido en apps instaladas fuera del App Store), así que aquí se borra
/// lo que haya quedado, una sola vez.
enum SpotlightCleanup {
    private static let oldKey = "spotlight.enabled"

    static func run() {
        let store = UserDefaults.standard
        guard store.object(forKey: oldKey) != nil else { return }
        store.removeObject(forKey: oldKey)
        store.removeObject(forKey: "diag.once.spotlight")
        CSSearchableIndex.default().deleteAllSearchableItems(completionHandler: nil)
    }
}
