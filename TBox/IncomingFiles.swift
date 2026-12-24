import Foundation

/// Archivos .torrent que llegan desde fuera (selector de Archivos, "Abrir en T-Box").
/// Se copian de inmediato a una carpeta propia: así la app no depende del permiso temporal
/// que entrega el sistema, que en algunos iPhone no llega o caduca antes de leer el archivo.
enum IncomingFiles {
    static var folder: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("Incoming", isDirectory: true)
    }

    /// Nombre seguro para guardar la copia (sin separadores de ruta).
    static func safeName(_ name: String) -> String {
        let clean = name.replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: ":", with: "_")
        return clean.isEmpty || clean == "." || clean == ".." ? "file.torrent" : clean
    }

    /// Copia `url` a la carpeta propia y devuelve la copia. Lanza el error del sistema si no se puede leer.
    static func adopt(_ url: URL, into base: URL? = nil) throws -> URL {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }

        let dir = (base ?? folder).appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let target = dir.appendingPathComponent(safeName(url.lastPathComponent))

        var coordinationError: NSError?
        var copyError: Error?
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordinationError) { readable in
            do { try FileManager.default.copyItem(at: readable, to: target) } catch { copyError = error }
        }
        if let error = coordinationError ?? copyError {
            try? FileManager.default.removeItem(at: dir)
            throw error
        }
        return target
    }

    /// Guarda en la carpeta propia un .torrent que llegó como datos y devuelve dónde quedó.
    static func store(_ data: Data, name: String, into base: URL? = nil) throws -> URL {
        let dir = (base ?? folder).appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let target = dir.appendingPathComponent(torrentName(name))
        try data.write(to: target)
        return target
    }

    /// El nombre con el que se guarda y se envía: seguro y terminado en .torrent.
    static func torrentName(_ name: String) -> String {
        let clean = safeName(name)
        return clean.lowercased().hasSuffix(".torrent") ? clean : clean + ".torrent"
    }

    /// Los .torrent que la extensión de Compartir manda dentro de `tbox://add?name=…&torrent=…`
    /// (pares repetidos; el contenido va en base64 para URL). Lo que no parece un .torrent se descarta.
    static func payloads(in url: URL) -> [(name: String, data: Data)] {
        guard let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems else { return [] }
        var out: [(name: String, data: Data)] = []
        var pendingName: String?
        for item in items {
            if item.name == "name" {
                pendingName = item.value
            } else if item.name == "torrent", let data = decode(item.value ?? ""), data.first == UInt8(ascii: "d") {
                out.append((torrentName(pendingName ?? ""), data))
                pendingName = nil
            }
        }
        return out
    }

    /// El enlace `tbox://add?…` que lleva esos archivos a la app.
    static func shareURL(for files: [(name: String, data: Data)]) -> URL? {
        var comps = URLComponents()
        comps.scheme = "tbox"
        comps.host = "add"
        comps.queryItems = files.flatMap {
            [URLQueryItem(name: "name", value: $0.name), URLQueryItem(name: "torrent", value: encode($0.data))]
        }
        return comps.url
    }

    static func encode(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }

    static func decode(_ text: String) -> Data? {
        var s = text.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while s.count % 4 != 0 { s += "=" }
        return Data(base64Encoded: s)
    }

    /// Borra las copias de más de un día (las que nunca se enviaron).
    static func purge(olderThan age: TimeInterval = 86_400, in base: URL? = nil, now: Date = Date()) {
        let dir = base ?? folder
        let items = (try? FileManager.default.contentsOfDirectory(
            at: dir, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        for item in items {
            let date = (try? item.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
            if let date, now.timeIntervalSince(date) > age { try? FileManager.default.removeItem(at: item) }
        }
    }
}
