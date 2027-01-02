import SwiftUI

/// Las novedades de una versión, como salen en la ventana que aparece después de actualizar.
struct VersionNews {
    struct Item { let icon: String; let text: LocalizedStringKey }
    let version: String
    let title: LocalizedStringKey
    let items: [Item]
}

/// La ventana de novedades que sale una vez después de actualizar, con todo lo que la persona se saltó.
enum WelcomeRule {
    /// Una entrada por cada versión que se publica, la más nueva primero. La primera tiene que ser la de project.yml.
    static let history: [VersionNews] = [
        VersionNews(version: "2.3.3", title: "T-Box avisa cuando algo falla", items: [
            .init(icon: "exclamationmark.bubble", text: "Cuando algo no resulta, T-Box te lo dice y te explica por qué, en vez de mostrarlo como hecho."),
            .init(icon: "arrow.down.circle", text: "Descargas: un .zip que no se puede descomprimir o un archivo que llega incompleto ahora se avisan, y pausar o cancelar todo alcanza a todas."),
            .init(icon: "tv", text: "Chromecast: si se pierde la conexión con el televisor, T-Box lo avisa y puedes reintentar."),
            .init(icon: "tag", text: "La descarga automática espera a que cargue tu biblioteca antes de activarse, para no bajar de más.")
        ]),
        VersionNews(version: "2.3.2", title: "Arreglo en la descarga automática", items: [
            .init(icon: "person.2", text: "La descarga automática ya no baja de nuevo tus archivos al cambiar de cuenta y volver.")
        ]),
        VersionNews(version: "2.3.1", title: "Reinstala o cambia de tienda", items: [
            .init(icon: "arrow.down.app", text: "En Cuenta › Instalar o actualizar T-Box puedes elegir la tienda cuando quieras, aunque no haya una versión nueva."),
            .init(icon: "signature", text: "ESign también está en la lista.")
        ]),
        VersionNews(version: "2.3.0", title: "Actualizar es más fácil", items: [
            .init(icon: "arrow.down.app", text: "Cuando sale una versión nueva, T-Box te avisa y eliges con qué actualizarla: Feather, SideStore, AltStore o FlareStore."),
            .init(icon: "square.and.arrow.down", text: "Si firmas con otra app, baja la IPA desde la misma ventana.")
        ]),
        VersionNews(version: "2.2.1", title: "Tus servicios, en un solo lugar", items: [
            .init(icon: "link", text: "Google Drive, OneDrive, Gofile, 1fichier y Pixeldrain ahora se configuran en Cuenta › Servicios conectados."),
            .init(icon: "key", text: "Al agregar una API key, T-Box comprueba que el servicio la acepte.")
        ]),
        VersionNews(version: "2.2.0", title: "Google Drive, OneDrive y más", items: [
            .init(icon: "externaldrive.badge.icloud", text: "Envía archivos a tu Google Drive u OneDrive y elige en qué carpeta quedan."),
            .init(icon: "key", text: "Agrega tu API key de Gofile o 1fichier para que los archivos que envías queden en tu cuenta."),
            .init(icon: "play.rectangle", text: "Abre videos en Outplayer. El menú muestra solo los reproductores que tienes instalados."),
            .init(icon: "arrow.clockwise", text: "Si falla una descarga automática por etiqueta, T-Box la intenta de nuevo.")
        ]),
        VersionNews(version: "2.1.0", title: "Más control de tus torrents", items: [
            .init(icon: "stop.circle", text: "Deja de sembrar un torrent terminado o reanuda uno detenido desde su menú."),
            .init(icon: "eye.slash", text: "Oculta los nombres de la biblioteca para mostrar la pantalla o hacer una captura."),
            .init(icon: "bolt", text: "La biblioteca abre al instante con la última lista guardada, mientras responde TorBox.")
        ]),
        VersionNews(version: "2.0.0", title: "Chromecast, varias cuentas y más", items: [
            .init(icon: "play.circle", text: "Reproduce MKV y casi todos los formatos dentro de la app, y elige el audio y los subtítulos."),
            .init(icon: "tv", text: "Envía tus videos a un Chromecast o a un televisor con Google Cast y contrólalos desde el iPhone."),
            .init(icon: "person.2", text: "Usa varias cuentas de TorBox y cambia de una a otra en Cuenta › Cuentas."),
            .init(icon: "externaldrive", text: "Respalda tus ajustes y favoritos en un archivo (Cuenta › Respaldo de ajustes)."),
            .init(icon: "bell.badge", text: "El aviso de «Listo en TorBox» trae botones para bajar al iPhone o abrir la descarga. T-Box también te avisa antes de que venza tu plan."),
            .init(icon: "paperplane", text: "Envía archivos a Pixeldrain e inicia de una vez todo lo que está en la cola de TorBox.")
        ]),
        VersionNews(version: "1.0.0", title: "T-Box llega a la versión 1.0", items: [
            .init(icon: "list.bullet.rectangle", text: "Mira qué trae un magnet antes de agregarlo: sus archivos y cuánto pesa. Los enlaces web también avisan si quedan listos al instante."),
            .init(icon: "link", text: "Copia o comparte el magnet de lo que ya tienes, o pide a TorBox que suba un archivo a Gofile o 1fichier para compartirlo con un enlace."),
            .init(icon: "hand.tap", text: "Mantén presionado el ícono de T-Box para agregar más rápido.")
        ])
    ]

    /// La versión de las novedades más recientes. Al cambiar, la ventana aparece una vez.
    static var edition: String { history[0].version }

    /// Las novedades posteriores a la última versión que la persona vio, la más nueva primero.
    static func missed(since seen: String) -> [VersionNews] {
        let missed = history.filter { seen.compare($0.version, options: .numeric) == .orderedAscending }
        // Al volver de una versión más nueva no falta ninguna: se muestra la última.
        return missed.isEmpty ? [history[0]] : missed
    }

    /// Cómo se nombra una versión en la ventana: «2.2» para la 2.2.0 y «2.2.1» para la 2.2.1.
    static func name(_ version: String) -> String {
        let parts = version.split(separator: ".")
        return parts.count == 3 && parts[2] == "0" ? parts.prefix(2).joined(separator: ".") : version
    }
}
