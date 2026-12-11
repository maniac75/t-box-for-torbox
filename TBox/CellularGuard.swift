import UIKit

/// Antes de bajar algo grande con datos móviles, pregunta. Es opcional (Cuenta › Descargas) y no aplica
/// con «solo con wifi», donde las descargas esperan el wifi de todos modos.
enum CellularGuard {
    private static let key = "downloads.cellularAskOver"

    static var threshold: Int64 {
        get { CellularRule.nearestChoice(Int64(UserDefaults.standard.integer(forKey: key))) }
        set { UserDefaults.standard.set(Int(newValue), forKey: key) }
    }

    enum Answer { case allowed, declined, unattended }

    /// Una respuesta vale un rato para las descargas que vienen justo detrás (al elegir varios archivos
    /// no se pregunta por cada uno).
    @MainActor private static var lastAnswer: (allowed: Bool, at: Date)?
    @MainActor private static var chain: Task<Answer, Never>?

    /// Pregunta si hace falta. `unattended` = la app no está al frente y no hay a quién preguntar.
    static func check(name: String, size: Int64) async -> Answer {
        let threshold = self.threshold, wifiOnly = AppSettings.wifiOnly
        // Primero lo que no cuesta nada: solo se mira la red si el tamaño lo amerita.
        guard CellularRule.needsPrompt(size: size, threshold: threshold, wifiOnly: wifiOnly, onCellular: true) else { return .allowed }
        guard await SpeedProbe.onCellular() else { return .allowed }
        return await ask(name: name, size: size)
    }

    @MainActor
    private static func ask(name: String, size: Int64) async -> Answer {
        // De a una: si ya hay una pregunta en pantalla, esta espera su respuesta.
        let previous = chain
        let task = Task { @MainActor () -> Answer in
            _ = await previous?.value
            if let last = lastAnswer, Date().timeIntervalSince(last.at) < 60 {
                return last.allowed ? .allowed : .declined
            }
            guard UIApplication.shared.applicationState == .active, let host = topController() else { return .unattended }
            let allowed = await present(on: host, name: name, size: size)
            lastAnswer = (allowed, Date())
            return allowed ? .allowed : .declined
        }
        chain = task
        return await task.value
    }

    @MainActor
    private static func present(on host: UIViewController, name: String, size: Int64) async -> Bool {
        await withCheckedContinuation { continuation in
            let alert = UIAlertController(
                title: L("Estás con datos móviles"),
                message: String(format: L("«%@» pesa %@. ¿Bajarlo igual?"), name, Fmt.bytes(size)),
                preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: L("Cancelar"), style: .cancel) { _ in continuation.resume(returning: false) })
            alert.addAction(UIAlertAction(title: L("Bajar igual"), style: .default) { _ in continuation.resume(returning: true) })
            host.present(alert, animated: true)
        }
    }

    /// El controlador que está a la vista en la ventana normal de la app (no la de bloqueo).
    @MainActor
    private static func topController() -> UIViewController? {
        let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
        guard var top = windows.first(where: { $0.windowLevel == .normal && !$0.isHidden })?.rootViewController else { return nil }
        while let next = top.presentedViewController, !next.isBeingDismissed { top = next }
        return top
    }
}
