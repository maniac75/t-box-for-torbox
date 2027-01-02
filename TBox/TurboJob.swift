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
    /// Se están uniendo los tramos (no se guarda).
    var merging = false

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
    /// Un índice que no se pudo leer se aparta aquí en vez de pisarlo: al abrir de nuevo se intenta otra vez.
    private static var asideURL: URL { root.appendingPathComponent("jobs-unread.json") }
    /// true si al abrir había trabajos guardados que no se pudieron leer: sus tramos no se borran.
    private(set) static var indexUnreadable = false

    static func load() -> [String: TurboJob] {
        var jobs: [String: TurboJob] = [:]
        if let old = JSONIndex.read([String: TurboJob].self, from: asideURL) { jobs = old }
        try? FileManager.default.removeItem(at: asideURL)
        if let current = JSONIndex.read([String: TurboJob].self, from: indexURL) {
            jobs.merge(current) { $1 }
        } else {
            indexUnreadable = FileManager.default.fileExists(atPath: indexURL.path)
        }
        for (k, job) in jobs { jobs[k]?.received = Array(repeating: 0, count: job.partCount) }
        return jobs
    }

    static func save(_ jobs: [String: TurboJob]) {
        if indexUnreadable {
            guard !jobs.isEmpty else { return }
            try? FileManager.default.moveItem(at: indexURL, to: asideURL)
            indexUnreadable = false
        }
        JSONIndex.write(jobs, to: indexURL)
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

    /// Falta un tramo o el resultado no mide lo que debe: no queda nada que seguir uniendo.
    static let incompleteCode = 1
    static func isIncomplete(_ error: Error) -> Bool {
        let ns = error as NSError
        return ns.domain == "T-Box" && ns.code == incompleteCode
    }
    private static var incomplete: NSError {
        NSError(domain: "T-Box", code: incompleteCode,
                userInfo: [NSLocalizedDescriptionKey: L("El archivo unido quedó incompleto. Reintenta la descarga.")])
    }

    /// Une los tramos, de a 8 MB para no llenar la memoria. Se arma en la carpeta del trabajo y recién al estar
    /// completo pasa a `dest`, que se decide en ese momento. Si se corta a mitad, al llamarla otra vez sigue desde ahí.
    @discardableResult
    static func merge(_ job: TurboJob, into dest: @autoclosure () -> URL) throws -> URL {
        let fm = FileManager.default
        let staged = dir(job.jobID).appendingPathComponent("merged")
        if !fm.fileExists(atPath: staged.path) { fm.createFile(atPath: staged.path, contents: nil) }
        let out = try FileHandle(forWritingTo: staged)
        defer { try? out.close() }
        for i in 0..<job.partCount {
            let part = partURL(job.jobID, i)
            let written = Int64(try out.seekToEnd())
            guard fm.fileExists(atPath: part.path) else {
                // Ya se copió y se borró en un intento anterior; si no, el archivo no se puede completar.
                guard written > job.ends[i] else { throw incomplete }
                continue
            }
            guard written >= job.starts[i] else { throw incomplete }
            try out.truncate(atOffset: UInt64(job.starts[i]))   // un tramo a medio copiar se copia de nuevo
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
            try out.synchronize()
            try? fm.removeItem(at: part)
        }
        guard Int64(try out.seekToEnd()) == job.total else { throw incomplete }
        let final = dest()
        try fm.moveItem(at: staged, to: final)
        return final
    }
}

/// Los índices que guardan las descargas: lo que no se puede leer o escribir queda anotado.
enum JSONIndex {
    /// nil si el archivo no existe o no se pudo leer (esto último se anota).
    static func read<T: Decodable>(_ type: T.Type, from url: URL) -> T? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        do {
            return try JSONDecoder().decode(type, from: Data(contentsOf: url))
        } catch {
            Diagnostics.log("DOWNLOAD could not read \(url.lastPathComponent): \(error.localizedDescription)")
            return nil
        }
    }

    @discardableResult
    static func write<T: Encodable>(_ value: T, to url: URL) -> Bool {
        do {
            try JSONEncoder().encode(value).write(to: url, options: .atomic)
            return true
        } catch {
            Diagnostics.log("DOWNLOAD could not save \(url.lastPathComponent): \(error.localizedDescription)")
            return false
        }
    }
}

/// Reglas de las descargas al iPhone que no dependen de la red.
enum DownloadRules {
    /// El tamaño completo que anuncia el servidor; nil si no lo dice (o si viene comprimido y no se puede comparar).
    static func announcedSize(_ response: URLResponse?) -> Int64? {
        guard let http = response as? HTTPURLResponse else { return nil }
        if http.statusCode == 206 {
            return http.value(forHTTPHeaderField: "Content-Range")?.split(separator: "/").last
                .flatMap { Int64($0) }.flatMap { $0 > 0 ? $0 : nil }
        }
        let encoding = http.value(forHTTPHeaderField: "Content-Encoding") ?? "identity"
        guard http.statusCode == 200, encoding.lowercased() == "identity", http.expectedContentLength > 0 else { return nil }
        return http.expectedContentLength
    }

    /// true si un error al escribir se explica por falta de espacio y no porque iOS no deje crear el archivo.
    static func isOutOfSpace(_ error: Error, remaining: Int64, free: Int64?) -> Bool {
        var next: NSError? = error as NSError
        while let e = next {
            if e.domain == NSPOSIXErrorDomain && e.code == Int(ENOSPC) { return true }
            if e.domain == NSCocoaErrorDomain && e.code == NSFileWriteOutOfSpaceError { return true }
            next = e.userInfo[NSUnderlyingErrorKey] as? NSError
        }
        guard let free else { return false }
        return free < max(remaining, 20 * 1024 * 1024)
    }

    static let foregroundKey = "downloads.useForeground"
    private static let foregroundBuildKey = "downloads.useForegroundBuild"

    /// Si esta instalación baja por la vía normal. Vale para la versión en que falló la de segundo plano:
    /// al actualizar la app se prueba de nuevo, porque un solo error no dice que siempre vaya a fallar.
    static func usesForeground(_ store: UserDefaults, build: String) -> Bool {
        guard store.bool(forKey: foregroundKey) else { return false }
        if store.string(forKey: foregroundBuildKey) == build { return true }
        store.removeObject(forKey: foregroundKey)
        return false
    }

    static func setForeground(_ on: Bool, _ store: UserDefaults, build: String) {
        store.set(on, forKey: foregroundKey)
        store.set(build, forKey: foregroundBuildKey)
    }

    /// Una fila sin tarea ni tramos todavía no parte solo si no se sabe cuánto pesa. Con el tamaño ya puesto es una
    /// que se unió y se está descomprimiendo o pasando a Fotos: el archivo está completo, no se interrumpió.
    static func isStillStarting(hasTask: Bool, hasJob: Bool, expected: Int64) -> Bool {
        !hasTask && !hasJob && expected == 0
    }

    /// La tarea viva que corresponde a una fila guardada como «Iniciando…», si no hay duda: una sola fila guardada
    /// y una sola tarea sin registro con ese nombre. Con nombres repetidos no se adivina: un origen cambiado
    /// podría borrar de TorBox otro elemento.
    static func liveTask(named name: String, savedNames: [String], unrecorded: [Int: String]) -> Int? {
        let tasks = unrecorded.filter { $0.value == name }
        guard tasks.count == 1, savedNames.filter({ $0 == name }).count == 1 else { return nil }
        return tasks.first?.key
    }

    /// Lo que informa la revisión liviana: nil si no partió nada y hubo elementos que no se pudieron leer,
    /// porque ahí no se sabe si había algo nuevo.
    static func quickResult(started: Int, unread: Int) -> Int? {
        started == 0 && unread > 0 ? nil : started
    }

    enum LiveEnd { case ready, stopped }

    /// Cómo se cierra la actividad en vivo: «listas» solo si terminó alguna de las que mostraba
    /// y ninguna de ellas quedó detenida o en pausa. `done` y `pending` son ids de filas.
    static func liveEnd(shown: Set<Int>, done: Set<Int>, pending: Set<Int>) -> LiveEnd {
        !shown.isDisjoint(with: done) && shown.isDisjoint(with: pending) ? .ready : .stopped
    }
}
