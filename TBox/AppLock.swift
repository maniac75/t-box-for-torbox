import SwiftUI
import LocalAuthentication

/// Bloqueo opcional de la app con Face ID, Touch ID o el código del iPhone.
/// La pantalla de bloqueo va en una ventana propia, por encima de todo (hojas y reproductor incluidos).
@MainActor
final class AppLock: ObservableObject {
    static let shared = AppLock()

    private static let key = "lock.enabled"

    static var enabled: Bool {
        get { UserDefaults.standard.bool(forKey: key) }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }

    /// true mientras falta desbloquear.
    @Published private(set) var locked = AppLock.enabled
    /// true cuando el último intento no resultó: se muestra el botón para reintentar.
    @Published private(set) var failed = false
    private var asking = false
    private var window: UIWindow?

    /// Cómo llama el iPhone a su desbloqueo: "Face ID", "Touch ID" o el código.
    static var methodName: String {
        let context = LAContext()
        _ = context.canEvaluatePolicy(.deviceOwnerAuthentication, error: nil)
        switch context.biometryType {
        case .faceID: return "Face ID"
        case .touchID: return "Touch ID"
        case .opticID: return "Optic ID"
        default: return L("el código del iPhone")
        }
    }

    /// El iPhone tiene código (con o sin Face ID): sin código no hay con qué bloquear.
    static var available: Bool {
        LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: nil)
    }

    /// Pide Face ID, Touch ID o el código.
    static func authenticate(reason: String) async -> Bool {
        let context = LAContext()
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) else { return false }
        return (try? await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)) ?? false
    }

    /// Activa o desactiva el bloqueo. Para cualquiera de las dos cosas hay que identificarse primero.
    /// Devuelve si el cambio se hizo.
    func setEnabled(_ on: Bool) async -> Bool {
        guard Self.available else { return false }
        let reason = on ? L("Activar el bloqueo de T-Box") : L("Desactivar el bloqueo de T-Box")
        guard await Self.authenticate(reason: reason) else { return false }
        Self.enabled = on
        locked = false
        failed = false
        refreshWindow(cover: false)
        return true
    }

    /// La app deja de estar al frente: si el bloqueo está activo, queda bloqueada y tapada
    /// (así tampoco se ve su contenido en el selector de apps).
    func appLeft() {
        guard Self.enabled else { return }
        locked = true
        failed = false
        refreshWindow(cover: true)
    }

    /// La app pasa un momento a segundo plano parcial (centro de control, aviso del sistema): se tapa.
    func appInactive() {
        guard Self.enabled else { return }
        refreshWindow(cover: true)
    }

    /// La app vuelve al frente: pide desbloquear si corresponde.
    func appActive() {
        guard Self.enabled else { refreshWindow(cover: false); return }
        if locked {
            refreshWindow(cover: true)
            Task { await unlock() }
        } else {
            refreshWindow(cover: false)
        }
    }

    func unlock() async {
        guard locked, !asking else { return }
        // Si el iPhone ya no tiene código no hay cómo pedirlo: se abre, igual que el resto del teléfono.
        guard Self.available else { locked = false; refreshWindow(cover: false); return }
        asking = true
        let ok = await Self.authenticate(reason: L("Desbloquear T-Box"))
        asking = false
        if ok {
            locked = false
            failed = false
            refreshWindow(cover: false)
        } else {
            failed = true
        }
    }

    private func refreshWindow(cover: Bool) {
        if cover || locked {
            guard window == nil,
                  let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return }
            let w = UIWindow(windowScene: scene)
            w.windowLevel = .alert + 1
            w.rootViewController = UIHostingController(rootView: LockView(lock: self))
            w.isHidden = false
            window = w
        } else {
            window?.isHidden = true
            window = nil
        }
    }
}

/// Lo que se ve mientras la app está bloqueada.
struct LockView: View {
    @ObservedObject var lock: AppLock

    var body: some View {
        ZStack {
            Color(.systemBackground).ignoresSafeArea()
            VStack(spacing: 18) {
                Image(systemName: "lock.fill").font(.system(size: 44)).foregroundStyle(Brand.accent)
                Text(verbatim: AppConfig.displayName).font(.title2.weight(.semibold))
                if lock.locked && lock.failed {
                    Button { Task { await lock.unlock() } } label: {
                        Text("Desbloquear").font(.headline).padding(.horizontal, 12)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Brand.accent)
                }
            }
        }
    }
}
