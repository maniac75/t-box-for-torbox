import Foundation

/// Crear carpetas, renombrar y mover dentro de la carpeta de descargas de T-Box.
enum LocalFiles {
    enum Failure: LocalizedError {
        case badName, exists, intoItself

        var errorDescription: String? {
            switch self {
            case .badName: return L("Ese nombre no sirve. Usa letras o números, sin «/».")
            case .exists: return L("Ya hay algo con ese nombre en esa carpeta.")
            case .intoItself: return L("No se puede mover una carpeta dentro de sí misma.")
            }
        }
    }

    /// Nombre listo para usar: sin espacios en las puntas, sin «/» ni «:» y sin punto inicial. nil si queda vacío.
    static func clean(_ raw: String) -> String? {
        var name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        name = name.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        while name.hasPrefix(".") { name.removeFirst() }
        name = name.trimmingCharacters(in: .whitespaces)
        return name.isEmpty || name.count > 200 ? nil : name
    }

    @discardableResult
    static func createFolder(named raw: String, in parent: URL) throws -> URL {
        guard let name = clean(raw) else { throw Failure.badName }
        let dest = parent.appendingPathComponent(name, isDirectory: true)
        guard !FileManager.default.fileExists(atPath: dest.path) else { throw Failure.exists }
        try FileManager.default.createDirectory(at: dest, withIntermediateDirectories: false)
        return dest
    }

    @discardableResult
    static func rename(_ url: URL, to raw: String) throws -> URL {
        guard let name = clean(raw) else { throw Failure.badName }
        guard name != url.lastPathComponent else { return url }
        let dest = url.deletingLastPathComponent().appendingPathComponent(name, isDirectory: url.hasDirectoryPath)
        guard !FileManager.default.fileExists(atPath: dest.path) else { throw Failure.exists }
        try FileManager.default.moveItem(at: url, to: dest)
        return dest
    }

    @discardableResult
    static func move(_ url: URL, to folder: URL) throws -> URL {
        let from = url.standardizedFileURL.path, into = folder.standardizedFileURL.path
        guard into != from, !into.hasPrefix(from + "/") else { throw Failure.intoItself }
        let dest = folder.appendingPathComponent(url.lastPathComponent, isDirectory: url.hasDirectoryPath)
        guard dest.standardizedFileURL.path != from else { return url }   // ya está ahí
        guard !FileManager.default.fileExists(atPath: dest.path) else { throw Failure.exists }
        try FileManager.default.moveItem(at: url, to: dest)
        return dest
    }

    /// Todas las carpetas dentro de `root` (a cualquier profundidad), por ruta, sin `excluding` ni lo que tiene dentro.
    static func folders(in root: URL, excluding: URL? = nil) -> [URL] {
        let skip = excluding?.standardizedFileURL.path
        guard let walker = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.isDirectoryKey],
                                                          options: [.skipsHiddenFiles]) else { return [] }
        var out: [URL] = []
        for case let url as URL in walker {
            guard (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else { continue }
            if let skip, url.standardizedFileURL.path == skip { walker.skipDescendants(); continue }
            out.append(url)
        }
        return out.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
    }
}
