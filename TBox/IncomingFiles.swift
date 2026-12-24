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
