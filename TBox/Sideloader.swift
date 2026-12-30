import Foundation

/// Las tiendas con las que se instala T-Box y se le puede pasar una versión nueva.
/// Feather y FlareStore reciben la .ipa; SideStore, AltStore y ESign no tienen un enlace que sirva para eso: se les abre la fuente de T-Box.
enum Sideloader: String, CaseIterable {
    case feather, sidestore, altstore, flarestore, esign

    var name: String {
        switch self {
        case .feather: return "Feather"
        case .sidestore: return "SideStore"
        case .altstore: return "AltStore"
        case .flarestore: return "FlareStore"
        case .esign: return "ESign"
        }
    }

    /// Las que abren la fuente de T-Box en vez de recibir la .ipa.
    var usesSource: Bool { self == .sidestore || self == .altstore || self == .esign }

    /// Dirección con que se pregunta a iOS si la app está instalada (declarada en Info.plist).
    /// «altstore-classic» deja fuera a AltStore PAL, que solo instala apps aprobadas por Apple.
    var probe: URL {
        switch self {
        case .feather: return URL(string: "feather://")!
        case .sidestore: return URL(string: "sidestore://")!
        case .altstore: return URL(string: "altstore-classic://")!
        case .flarestore: return URL(string: "flarestore://")!
        case .esign: return URL(string: "esign://")!
        }
    }

    static let sourceURL = "https://raw.githubusercontent.com/maniac75/t-box-for-torbox/main/docs/source.json"

    static func ipaURL(version: String) -> URL {
        URL(string: "https://github.com/maniac75/t-box-for-torbox/releases/download/v\(version)/T-Box-\(version).ipa")!
    }

    /// El enlace que abre la tienda con la versión nueva.
    func link(version: String) -> URL {
        let start = probe.absoluteString
        switch self {
        case .feather: return URL(string: start + "install/" + Self.ipaURL(version: version).absoluteString)!
        case .flarestore: return URL(string: start + "downloadApp=" + Self.ipaURL(version: version).absoluteString)!
        // Con «install?url=» ESign se abre, pero no baja nada (probado en un iPhone).
        case .esign: return URL(string: start + "addsource?url=" + Self.sourceURL)!
        case .sidestore, .altstore:
            let source = Self.sourceURL.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(.init(charactersIn: "-._~")))!
            return URL(string: start + "source?url=" + source)!
        }
    }

    /// Todas, con las instaladas primero.
    static func ordered(installed: Set<Sideloader>) -> [Sideloader] {
        allCases.filter(installed.contains) + allCases.filter { !installed.contains($0) }
    }
}

/// La ventana de actualización se abre sola una vez por cada versión (o compilación) nueva.
enum UpdatePrompt {
    static let shownKey = "update.prompted"

    static func key(version: String, build: Int?) -> String { "\(version)-\(build ?? 0)" }

    static func isDue(available: Bool, key: String, shown: String) -> Bool { available && key != shown }

    /// La versión que ofrece la ventana: la nueva, o la instalada si se abrió desde Cuenta sin nada pendiente.
    static func version(available: Bool, latest: String?, current: String) -> String {
        available ? latest ?? current : current
    }
}
