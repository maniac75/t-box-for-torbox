import Foundation

/// De dónde viene una descarga al iPhone. Con esto se le pide a TorBox un enlace nuevo al reintentar,
/// porque cada enlace vence a las 3 horas.
struct DownloadSource: Codable, Hashable {
    let kind: ItemKind
    let itemID: Int
    /// nil cuando se baja todo como .zip.
    let fileID: Int?
    let zip: Bool
}

/// Descarga en varias partes: el archivo se pide en 4–6 tramos a la vez (cabeceras Range),
/// cada tramo como tarea propia de la sesión de descargas. Así sigue en segundo plano y,
/// como cada conexión hacia TorBox tiene su propio límite, el total baja varias veces más rápido.
/// Al terminar todos los tramos se unen en el archivo final.
struct TurboJob: Codable {
    let jobID: String
    var itemID: Int
    let original: URL
    let url: URL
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
    /// De dónde viene, para pedir un enlace nuevo si hay que reintentar (opcional: no existía antes de 0.6.0).
    var source: DownloadSource? = nil
    /// Bytes recibidos en vivo por tramo (no se guarda).
    var received: [Int64] = []

    enum CodingKeys: String, CodingKey {
        case jobID, itemID, original, url, name, toPhotos, total, starts, ends, done, retries, foreground, paused, source
    }

    var partCount: Int { starts.count }
    func size(_ i: Int) -> Int64 { ends[i] - starts[i] + 1 }

    var receivedTotal: Int64 {
        (0..<partCount).reduce(Int64(0)) { sum, i in
            sum + (done[i] ? size(i) : min(i < received.count ? received[i] : 0, size(i)))
        }
    }

    static let minimumSize: Int64 = 32 * 1024 * 1024

    static func make(original: URL, url: URL, name: String, toPhotos: Bool, total: Int64,
                     itemID: Int, foreground: Bool, source: DownloadSource? = nil) -> TurboJob {
        let parts = total >= 256 * 1024 * 1024 ? 6 : 4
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
                        foreground: foreground, source: source, received: Array(repeating: 0, count: parts))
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
