import SwiftUI
import SafariServices

/// Los permisos de Google Drive y OneDrive que siguen vigentes. Viven solo en el llavero.
@MainActor enum CloudAccess {
    private static func account(_ service: TransferService) -> String { "cloud_pass_" + service.rawValue }

    /// El permiso guardado, o nil si no hay o ya venció.
    static func pass(for service: TransferService) -> CloudPass? {
        guard let text = Keychain.load(account: account(service)),
              let pass = try? JSONDecoder().decode(CloudPass.self, from: Data(text.utf8)) else { return nil }
        if pass.isValid() { return pass }
        Keychain.delete(account: account(service))
        return nil
    }

    /// Devuelve false si el llavero no lo guardó.
    static func save(_ pass: CloudPass, for service: TransferService) -> Bool {
        guard let data = try? JSONEncoder().encode(pass) else { return false }
        return Keychain.save(String(decoding: data, as: UTF8.self), account: account(service))
    }

    /// Olvida el permiso y cierra las sesiones que quedaron abiertas en el Safari de la app. Devuelve false si algún permiso sigue guardado.
    @discardableResult
    static func disconnect(_ services: [TransferService] = TransferService.allCases) -> Bool {
        var gone = true
        for service in services where service.signInProvider != nil {
            if !Keychain.delete(account: account(service)) { gone = false }
        }
        SFSafariViewController.DataStore.default.clearWebsiteData()
        return gone
    }
}

/// Entrada a Google Drive u OneDrive en el Safari del sistema: Google lo acepta como navegador de verdad
/// y la app no puede leer lo que se escribe ahí. A cambio, iOS solo entrega la dirección de la página
/// cuando la persona toca Compartir; en la página final esa dirección trae el permiso.
struct CloudSignInView: View {
    let service: TransferService
    let onPass: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var step = Step.signIn

    private enum Step { case signIn, tooSoon, arrived, notSaved }

    /// Cómo se llama la cuenta en la página final de TorBox («Connected to Google»).
    private var pageName: String { service == .googledrive ? "Google" : service.title }

    private var start: URL? {
        #if DEBUG
        if Demo.isOn, let url = Demo.signInPage { return url }
        #endif
        return service.signInURL
    }

    var body: some View {
        VStack(spacing: 0) {
            Label {
                Text(hint)
                    .fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: "square.and.arrow.up").foregroundStyle(step == .tooSoon || step == .notSaved ? .orange : Brand.accent)
            }
            .font(step == .arrived ? .subheadline.weight(.semibold) : .footnote)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20).padding(.vertical, 14)
            if let start {
                SafariPage(url: start, onShare: received, onArrive: { withAnimation { step = .arrived } }, onClose: { dismiss() })
                    .ignoresSafeArea(edges: .bottom)
            }
        }
        .background(Color(.systemBackground))
    }

    private var hint: String {
        switch step {
        case .signIn:
            // Sin todas las casillas, Google no deja que TorBox suba y el envío falla.
            return String(format: service == .googledrive
                ? L("Entra en tu cuenta y marca todas las casillas. Cuando la página diga «Connected to %@», toca Compartir y T-Box sigue solo.")
                : L("Entra en tu cuenta. Cuando la página diga «Connected to %@», toca Compartir y T-Box sigue solo."), pageName)
        case .tooSoon: return String(format: L("Todavía falta. Termina de entrar y toca Compartir cuando la página diga «Connected to %@»."), pageName)
        case .notSaved: return L("El iPhone no pudo guardar el permiso. Toca Compartir otra vez para reintentar.")
        case .arrived: return L("Listo. Toca Compartir en la barra de Safari para terminar, no los botones de la página.")
        }
    }

    private func received(_ url: URL) {
        guard let pass = CloudPass(finalPage: url, for: service) else {
            withAnimation { step = .tooSoon }
            return
        }
        guard CloudAccess.save(pass, for: service) else {
            withAnimation { step = .notSaved }
            return
        }
        onPass()
        dismiss()
    }
}

private struct SafariPage: UIViewControllerRepresentable {
    let url: URL
    let onShare: (URL) -> Void
    let onArrive: () -> Void
    let onClose: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(page: self) }

    func makeUIViewController(context: Context) -> SFSafariViewController {
        let safari = SFSafariViewController(url: url)
        safari.dismissButtonStyle = .cancel
        safari.delegate = context.coordinator
        return safari
    }

    func updateUIViewController(_ safari: SFSafariViewController, context: Context) {}

    final class Coordinator: NSObject, SFSafariViewControllerDelegate {
        let page: SafariPage
        init(page: SafariPage) { self.page = page }

        /// iOS lo llama al tocar Compartir, con la dirección completa de la página que se ve.
        func safariViewController(_ controller: SFSafariViewController, activityItemsFor URL: URL, title: String?) -> [UIActivity] {
            DispatchQueue.main.async { self.page.onShare(URL) }
            return []
        }

        func safariViewControllerDidFinish(_ controller: SFSafariViewController) { page.onClose() }

        /// Avisa de la página final, pero iOS entrega aquí la dirección recortada, sin el permiso.
        func safariViewController(_ controller: SFSafariViewController, initialLoadDidRedirectTo URL: URL) {
            if URL.host?.hasSuffix("torbox.app") == true, URL.path.hasSuffix("/success") { page.onArrive() }
        }
    }
}
