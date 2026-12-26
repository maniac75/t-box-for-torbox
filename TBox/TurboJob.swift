import Foundation

/// De dónde viene una descarga al iPhone. Con esto se le pide a TorBox un enlace nuevo al reintentar,
/// porque cada enlace vence a las 3 horas.
struct DownloadSource: Codable, Hashable {
    let kind: ItemKind
    let itemID: Int
    /// nil cuando se baja todo como .zip.
    let fileID: Int?
    let zip: Bool

    /// La clave del elemento en la descarga automática.
    var autoKey: String { Torrent.autoKey(ItemRef(kind: kind, id: itemID)) }
}

/// Reglas de la limpieza automática.
enum AutoClean {
    /// Una descarga trae el elemento completo si es el .zip con todo o si el elemento tiene un solo archivo.
    static func coversWholeItem(_ source: DownloadSource, fileCount: Int) -> Bool {
        source.zip || (fileCount == 1 && source.fileID != nil)
    }
}

/// Descarga en varias partes: el archivo se divide en tramos chicos (cabeceras Range) y se bajan
/// 4–6 a la vez, cada uno como tarea propia de la sesión de descargas. Así sigue en segundo plano y,
/// como cada conexión hacia TorBox tiene su propio límite, el total baja varias veces más rápido.
/// Los tramos son chicos para que, si la descarga se corta, solo se pierda lo que iba en vuelo:
/// los terminados quedan guardados. Al terminar todos se unen en el archivo final.
struct TurboJob: Codable {
    let jobID: String
    var itemID: Int
    let original: URL
    /// Enlace ya resuelto del que se piden los tramos. Cambia si vence y TorBox entrega uno nuevo.
    var url: URL
    let name: String
    let toPhotos: Bool
    let total: Int64
    let starts: [Int64]
    let ends: [Int64]          // inclusivo
    var done: [Bool]
    var retries: [Int]
    let foreground: Bool
    /// En pausa por el usuario (opcional para leer trabajos guardados por versiones anteriores).
    var paused: Bool? = nil
    /// Por qué se detuvo sola, si fue por un error (opcional: no existía antes de 2.2.0).
    var stopped: String? = nil
    /// De dónde viene, para pedir un enlace nuevo si hay que reintentar (opcional: no existía antes de 0.6.0).
    var source: DownloadSource? = nil
    /// Cuándo se obtuvo el enlace: TorBox lo abre por 3 horas (opcional: no existía antes de 0.6.1).
    var linkedAt: Date? = nil
    /// Bytes recibidos en vivo por tramo (no se guarda).
    var received: [Int64] = []
    /// Tramos con una tarea viva: tramo → id de la tarea (no se guarda).
    var flying: [Int: Int] = [:]
    /// Tramos que esperan unos segundos antes de reintentarse (no se guarda).
    var cooling: Set<Int> = []
    /// Se está pidiendo un enlace nuevo a TorBox (no se guarda).
    var refreshing = false

    enum CodingKeys: String, CodingKey {
        case jobID, itemID, original, url, name, toPhotos, total, starts, ends, done, retries, foreground, paused, stopped, source, linkedAt
    }

    var partCount: Int { starts.count }
    func size(_ i: Int) -> Int64 { ends[i] - starts[i] + 1 }

    /// Tramos que bajan a la vez mientras la app está a la vista.
    var lanes: Int { Self.lanes(for: total) }

    /// Los próximos tramos a lanzar: pendientes, sin tarea viva y que no estén esperando un reintento.
    func nextParts(limit: Int) -> [Int] {
        var room = limit - flying.count
        var next: [Int] = []
        var i = 0
        while room > 0 && i < partCount {
            if !done[i] && flying[i] == nil && !cooling.contains(i) {
                next.append(i)
                room -= 1
            }
            i += 1
        }
        return next
    }

    var receivedTotal: Int64 {
        (0..<partCount).reduce(Int64(0)) { sum, i in
            sum + (done[i] ? size(i) : min(i < received.count ? received[i] : 0, size(i)))
        }
    }

    static let minimumSize: Int64 = 32 * 1024 * 1024
    /// Tamaño normal de un tramo.
    static let segmentBase: Int64 = 16 * 1024 * 1024
    /// Tope de tramos por archivo: en archivos enormes los tramos crecen en vez de multiplicarse.
    static let maxSegments = 512

    static func lanes(for total: Int64) -> Int { total >= 256 * 1024 * 1024 ? 6 : 4 }

    /// En cuántos tramos se divide un archivo: al menos uno por cupo y a lo más `maxSegments`.
    static func segmentCount(for total: Int64) -> Int {
        let wanted = Int((total + segmentBase - 1) / segmentBase)
        let count = min(maxSegments, max(lanes(for: total), wanted))
        return max(1, min(count, Int(min(total, Int64(maxSegments)))))
    }

    /// Lo que mide el tramo más grande de un archivo.
    static func segmentSize(for total: Int64) -> Int64 {
        let count = Int64(segmentCount(for: total))
        return total / count + total % count
    }

    static func make(original: URL, url: URL, name: String, toPhotos: Bool, total: Int64,
                     itemID: Int, foreground: Bool, source: DownloadSource? = nil) -> TurboJob {
        let parts = segmentCount(for: total)
        let chunk = total / Int64(parts)
        var starts: [Int64] = [], ends: [Int64] = []
        for i in 0..<parts {
            let s = Int64(i) * chunk
            starts.append(s)
            ends.append(i == parts - 1 ? total - 1 : s + chunk - 1)
        }
        return TurboJob(jobID: UUID().uuidString, itemID: itemID, original: original, url: url, name: name,
                        toPhotos: toPhotos, total: total, starts: starts, ends: ends,
                        done: Array(repeating: false, count: parts), retries: Array(repeating: 0, count: parts),
                        foreground: foreground, source: source, linkedAt: Date(),
                        received: Array(repeating: 0, count: parts))
    }
}

enum TurboStore {
    static let prefix = "turbo::"

    static var root: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("turbo", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static func dir(_ jobID: String) -> URL {
        let d = root.appendingPathComponent(jobID, isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    static func partURL(_ jobID: String, _ index: Int) -> URL {
        dir(jobID).appendingPathComponent("\(index).part")
    }

    private static var indexURL: URL { root.appendingPathComponent("jobs.json") }

    static func load() -> [String: TurboJob] {
        guard let data = try? Data(contentsOf: indexURL),
              var jobs = try? JSONDecoder().decode([String: TurboJob].self, from: data) else { return [:] }
        for (k, job) in jobs { jobs[k]?.received = Array(repeating: 0, count: job.partCount) }
        return jobs
    }

    static func save(_ jobs: [String: TurboJob]) {
        if let data = try? JSONEncoder().encode(jobs) { try? data.write(to: indexURL, options: .atomic) }
    }

    static func remove(_ jobID: String) {
        try? FileManager.default.removeItem(at: root.appendingPathComponent(jobID, isDirectory: true))
    }

    /// Borra carpetas de tramos que no pertenecen a ningún trabajo vigente (quedan si la app se cierra mientras une).
    static func removeOrphans(keeping jobIDs: Set<String>) {
        let dirs = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey])) ?? []
        for d in dirs where d.hasDirectoryPath && !jobIDs.contains(d.lastPathComponent) {
            try? FileManager.default.removeItem(at: d)
        }
    }

    static func describe(_ jobID: String, _ index: Int) -> String { "\(prefix)\(jobID)::\(index)" }

    /// "turbo::<job>::<tramo>" → (job, tramo)
    static func parse(_ description: String?) -> (jobID: String, index: Int)? {
        guard let d = description, d.hasPrefix(prefix) else { return nil }
        let parts = d.dropFirst(prefix.count).components(separatedBy: "::")
        guard parts.count == 2, let i = Int(parts[1]) else { return nil }
        return (parts[0], i)
    }

    /// Une los tramos en el archivo final, de a 8 MB para no llenar la memoria.
    static func merge(_ job: TurboJob, into dest: URL) throws {
        FileManager.default.createFile(atPath: dest.path, contents: nil)
        let out = try FileHandle(forWritingTo: dest)
        defer { try? out.close() }
        for i in 0..<job.partCount {
            let part = partURL(job.jobID, i)
            do {
                let input = try FileHandle(forReadingFrom: part)
                defer { try? input.close() }
                while true {
                    let chunk = try autoreleasepool { try input.read(upToCount: 8 * 1024 * 1024) }
                    guard let chunk, !chunk.isEmpty else { break }
                    try out.write(contentsOf: chunk)
                }
            }
            // Cada tramo se borra apenas se copió: así unir no necesita el doble de espacio.
            try? FileManager.default.removeItem(at: part)
        }
        let size = (try? FileManager.default.attributesOfItem(atPath: dest.path)[.size] as? Int64) ?? -1
        guard size == job.total else {
            try? FileManager.default.removeItem(at: dest)
            throw NSError(domain: "T-Box", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: L("El archivo unido quedó incompleto. Reintenta la descarga.")])
        }
    }
}
