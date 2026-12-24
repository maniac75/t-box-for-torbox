import UIKit

/// Accesos rápidos al mantener presionado el ícono de T-Box en la pantalla de inicio.
enum QuickActions {
    static let add = "io.github.maniac75.tbox.add"
    static let downloads = "io.github.maniac75.tbox.downloads"
    static let assistant = "io.github.maniac75.tbox.assistant"
    static let didTrigger = Notification.Name("tbox.quickAction")

    /// El acceso que se tocó y todavía no se atiende.
    static var pending: String?

    /// Los accesos que corresponden ahora (el asistente solo si su pestaña está visible).
    static func items(showAssistant: Bool) -> [UIApplicationShortcutItem] {
        var list = [
            UIApplicationShortcutItem(type: add, localizedTitle: L("Agregar"), localizedSubtitle: nil,
                                      icon: UIApplicationShortcutIcon(systemImageName: "plus")),
            UIApplicationShortcutItem(type: downloads, localizedTitle: L("En el iPhone"), localizedSubtitle: nil,
                                      icon: UIApplicationShortcutIcon(systemImageName: "arrow.down.circle"))
        ]
        if showAssistant {
            list.append(UIApplicationShortcutItem(type: assistant, localizedTitle: L("Asistente"), localizedSubtitle: nil,
                                                  icon: UIApplicationShortcutIcon(systemImageName: "sparkles")))
        }
        return list
    }

    /// Deja puestos los accesos: iOS los guarda y los muestra aunque la app esté cerrada.
    static func install() {
        let show = UserDefaults.standard.object(forKey: "assistant.show") as? Bool ?? true
        UIApplication.shared.shortcutItems = items(showAssistant: show)
    }

    static func trigger(_ type: String) {
        pending = type
        NotificationCenter.default.post(name: didTrigger, object: nil)
    }
}

/// Recibe el acceso rápido: al abrir la app desde él, o con la app ya abierta.
final class SceneDelegate: NSObject, UIWindowSceneDelegate {
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        if let item = connectionOptions.shortcutItem { QuickActions.pending = item.type }
    }

    func windowScene(_ windowScene: UIWindowScene, performActionFor shortcutItem: UIApplicationShortcutItem,
                     completionHandler: @escaping (Bool) -> Void) {
        QuickActions.trigger(shortcutItem.type)
        completionHandler(true)
    }
}
