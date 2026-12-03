import AppIntents
import Foundation

/// Abre T-Box y le pide mostrar la hoja Agregar con lo que haya en el portapapeles.
/// La usan el botón del Centro de Control y la app Atajos. Corre dentro de la app, que es la que
/// puede leer el portapapeles; por eso este archivo se compila en la app y en la extensión de widgets.
struct AddFromClipboardIntent: AppIntent {
    static var title: LocalizedStringResource = "Agregar lo copiado a TorBox"
    static var description: IntentDescription? = IntentDescription("Abre T-Box en la hoja Agregar con el enlace o magnet que tengas copiado.")
    static var openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult {
        ClipboardRequest.mark()
        return .result()
    }
}

/// La señal de "abre Agregar con lo copiado". Queda guardada unos segundos, por si la app recién está abriendo
/// y todavía no hay nadie escuchando.
enum ClipboardRequest {
    private static let key = "add.clipboard.requested"
    static let name = Notification.Name("io.github.maniac75.tbox.addFromClipboard")

    static func mark() {
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: key)
        NotificationCenter.default.post(name: name, object: nil)
    }

    /// true, una sola vez, si se pidió hace poco.
    static func take() -> Bool {
        let at = UserDefaults.standard.double(forKey: key)
        guard at > 0 else { return false }
        UserDefaults.standard.removeObject(forKey: key)
        return Date().timeIntervalSince1970 - at < 30
    }
}
