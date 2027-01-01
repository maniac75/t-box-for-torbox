import CryptoKit
import Foundation

// MARK: - Acciones sobre un torrent

/// Lo que TorBox deja hacer con un torrent desde `controltorrent`, aparte de borrarlo.
/// TorBox no tiene «pausar»: las operaciones documentadas son reannounce, resume, stop_seeding y delete.
enum TorrentOperation: String, CaseIterable {
    case reannounce
    case resume
    case stopSeeding = "stop_seeding"

    /// Si tiene sentido ofrecerla para este elemento.
    func applies(to t: Torrent) -> Bool {
        guard t.kind == .torrent, !t.isExpired else { return false }
        switch self {
        case .reannounce: return !t.isReady && !t.downloadFinished
        case .resume: return t.canResume
        case .stopSeeding: return t.isSeeding
        }
    }
}

extension Torrent {
    /// Terminó de bajar y TorBox lo sigue subiendo a otros.
    var isSeeding: Bool { kind == .torrent && isReady && downloadFinished && active }

    /// Quedó a medias y detenido: TorBox lo puede reanudar.
    var canResume: Bool {
        guard kind == .torrent, !downloadFinished, !isExpired else { return false }
        let s = downloadState.lowercased()
        return !active || s.contains("paused") || s.contains("stopped")
    }
}

// MARK: - Recién terminados

/// Al terminar un torrent, TorBox lo informa unos segundos como activo y con fecha de fin de siembra aunque no
/// lo vaya a sembrar. Para no quedarse con ese dato, un torrent recién terminado se sigue consultando un rato más.
struct FinishFollowUp {
    /// Vueltas de consulta (de 5 s) que se agregan después de que queda listo.
    static let rounds = 4

    private var inProgress: Set<Int> = []
    private var left: [Int: Int] = [:]

    /// Se llama una vez por vuelta. Devuelve los torrents ya listos que todavía conviene consultar.
    mutating func next(_ torrents: [Torrent]) -> [Torrent] {
        let ready = torrents.filter(\.isReady)
        let readyIDs = Set(ready.map(\.id))
        for id in inProgress.intersection(readyIDs) { left[id] = Self.rounds }
        inProgress = Set(torrents.filter(\.isInProgress).map(\.id))
        left = left.filter { $0.value > 0 && readyIDs.contains($0.key) }
        let due = ready.filter { left[$0.id] != nil }
        for t in due { left[t.id, default: 0] -= 1 }
        return due
    }
}

// MARK: - Descarga automática

/// Lo que recuerda la descarga automática por etiqueta: qué ya quedó resuelto y qué se está intentando.
/// Algo se da por bajado cuando la descarga termina (o cuando la persona la cancela), no cuando empieza:
/// así, si falla, se vuelve a intentar sola.
struct AutoDownloadLog: Equatable {
    struct Try: Codable, Equatable {
        /// Veces que partió sola.
        var count: Int
        var last: Date
        /// Se pidió completo como .zip; si no, es el único archivo del elemento.
        var zip: Bool
    }

    enum Action { case start, retry }

    /// Espera antes de cada reintento, contada desde la última vez que partió. Después de estos no insiste más.
    static let waits: [TimeInterval] = [5 * 60, 30 * 60, 2 * 3600]

    var done: Set<String> = []
    var tries: [String: Try] = [:]

    /// Qué hacer con un elemento que está listo y etiquetado. `busy` es lo que está bajando, en pausa o en espera;
    /// nil si todavía no se sabe (la app recién abre): ahí solo parte lo nuevo.
    func action(for key: String, busy: Set<String>?, now: Date) -> Action? {
        guard !done.contains(key) else { return nil }
        guard let t = tries[key] else { return .start }
        guard let busy, !busy.contains(key), t.count <= Self.waits.count else { return nil }
        return now.timeIntervalSince(t.last) >= Self.waits[max(t.count, 1) - 1] ? .retry : nil
    }

    mutating func started(_ key: String, zip: Bool, now: Date) {
        tries[key] = Try(count: (tries[key]?.count ?? 0) + 1, last: now, zip: zip)
    }

    /// Terminó, o la persona la canceló: no se vuelve a bajar sola. Solo cuenta si partió sola y es la misma
    /// descarga (bajar a mano un archivo suelto no da por bajado el elemento completo).
    mutating func settle(_ key: String, zip: Bool) {
        guard tries[key]?.zip == zip else { return }
        tries[key] = nil
        done.insert(key)
    }

    /// Evita que la lista crezca sin fin: al pasar de `limit` olvida lo más antiguo que ya no está en la biblioteca.
    /// Antes de eso no se olvida nada: al cambiar de cuenta la biblioteca es otra, y al volver se bajaría todo de nuevo.
    mutating func forget(over limit: Int = 2000, where gone: (String) -> Bool) {
        func oldest(_ keys: [String]) -> ArraySlice<String> {
            // TorBox numera lo que se agrega en orden: el número más bajo es lo más antiguo.
            func number(_ key: String) -> Int { key.split(separator: "-").last.flatMap { Int($0) } ?? 0 }
            return keys.filter(gone).sorted { number($0) < number($1) }.prefix(max(keys.count - limit, 0))
        }
        if done.count > limit { done.subtract(oldest(Array(done))) }
        if tries.count > limit { oldest(Array(tries.keys)).forEach { tries[$0] = nil } }
    }

    private static let doneKey = "auto.done", triesKey = "auto.tries"

    static func load(from store: UserDefaults) -> AutoDownloadLog {
        let tries = store.data(forKey: triesKey).flatMap { try? JSONDecoder().decode([String: Try].self, from: $0) }
        return AutoDownloadLog(done: Set(store.stringArray(forKey: doneKey) ?? []), tries: tries ?? [:])
    }

    func save(to store: UserDefaults) {
        store.set(Array(done), forKey: Self.doneKey)
        store.set(try? JSONEncoder().encode(tries), forKey: Self.triesKey)
    }
}

// MARK: - Selección múltiple

enum SelectionRule {
    /// Lo que no estaba marcado queda marcado, y al revés. Solo cuenta lo que está a la vista.
    static func inverted(_ selection: Set<ItemRef>, in visible: [ItemRef]) -> Set<ItemRef> {
        Set(visible).subtracting(selection)
    }
}

// MARK: - Biblioteca guardada en el iPhone

extension TorrentFile: Encodable {
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(name, forKey: .name)
        try c.encodeIfPresent(shortName, forKey: .short_name)
        try c.encode(size, forKey: .size)
        try c.encodeIfPresent(mimetype, forKey: .mimetype)
    }
}

/// Se guarda con los mismos nombres que usa TorBox, así se lee con el `init(from:)` de siempre.
extension Torrent: Encodable {
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encodeIfPresent(hash, forKey: .hash)
        try c.encode(name, forKey: .name)
        try c.encode(size, forKey: .size)
        try c.encode(progress, forKey: .progress)
        try c.encode(downloadSpeed, forKey: .download_speed)
        try c.encode(uploadSpeed, forKey: .upload_speed)
        try c.encodeIfPresent(eta, forKey: .eta)
        try c.encodeIfPresent(seeds, forKey: .seeds)
        try c.encodeIfPresent(peers, forKey: .peers)
        try c.encode(downloadState, forKey: .download_state)
        try c.encode(downloadFinished, forKey: .download_finished)
        try c.encode(downloadPresent, forKey: .download_present)
        try c.encode(active, forKey: .active)
        try c.encodeIfPresent(createdAt, forKey: .created_at)
        try c.encodeIfPresent(errorText, forKey: .error)
        try c.encodeIfPresent(originalURL, forKey: .original_url)
        try c.encode(files, forKey: .files)
        try c.encode(airlocked, forKey: .airlocked)
        try c.encode(tags, forKey: .tags)
        try c.encodeIfPresent(expiresAt, forKey: .expires_at)
        try c.encode(longTermSeeding, forKey: .long_term_seeding)
    }
}

/// La última biblioteca que se alcanzó a bajar de TorBox, para mostrarla al abrir la app.
struct LibrarySnapshot: Codable {
    static let currentVersion = 1

    var version = LibrarySnapshot.currentVersion
    /// Huella de la cuenta dueña de la copia. Nunca la llave.
    let owner: String
    let savedAt: Date
    var torrents: [Torrent]
    var web: [Torrent]
}

/// Guarda la biblioteca en la carpeta de cachés del iPhone: no entra en los respaldos, iOS la puede borrar
/// si falta espacio y la app la borra al cerrar sesión o cambiar de cuenta.
enum LibraryCache {
    /// Dice de quién es la copia sin guardar la llave.
    static func owner(for apiKey: String) -> String {
        SHA256.hash(data: Data(("tbox-library:" + apiKey).utf8)).map { String(format: "%02x", $0) }.joined()
    }

    static func encode(_ snapshot: LibrarySnapshot) -> Data? {
        try? JSONEncoder().encode(snapshot)
    }

    /// nil si no se puede leer, si es de otra versión del formato o si es de otra cuenta.
    static func decode(_ data: Data, owner: String) -> LibrarySnapshot? {
        guard var s = try? JSONDecoder().decode(LibrarySnapshot.self, from: data),
              s.version == LibrarySnapshot.currentVersion, s.owner == owner else { return nil }
        for i in s.torrents.indices { s.torrents[i].kind = .torrent }
        for i in s.web.indices { s.web[i].kind = .web }
        return s
    }

    static let defaultURL: URL = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Library", isDirectory: true)
        .appendingPathComponent("library.json")

    /// Una sola fila: lo que se pide primero se hace primero (guardar y después borrar deja borrado).
    private static let queue = DispatchQueue(label: "tbox.library-cache", qos: .utility)

    static func save(_ snapshot: LibrarySnapshot, to url: URL = defaultURL) {
        queue.async { write(snapshot, to: url) }
    }

    static func clear(at url: URL = defaultURL) {
        queue.async { try? FileManager.default.removeItem(at: url) }
    }

    static func load(owner: String, from url: URL = defaultURL) async -> LibrarySnapshot? {
        await withCheckedContinuation { continuation in
            queue.async { continuation.resume(returning: read(owner: owner, from: url)) }
        }
    }

    static func write(_ snapshot: LibrarySnapshot, to url: URL) {
        guard let data = encode(snapshot) else { return }
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            // Se puede escribir con el iPhone bloqueado (revisión en segundo plano), pero no antes del primer desbloqueo.
            try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        } catch {
            Diagnostics.log("LIBRARY cache not saved: \(error.localizedDescription)")
        }
    }

    static func read(owner: String, from url: URL) -> LibrarySnapshot? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return decode(data, owner: owner)
    }
}

/// Apps de video a las que se les puede mandar un archivo. El `rawValue` es lo que se guarda como reproductor preferido.
enum ExternalPlayer: String, CaseIterable {
    case infuse, vlc, vidhub, outplayer

    var name: String {
        switch self {
        case .infuse: return "Infuse"
        case .vlc: return "VLC"
        case .vidhub: return "VidHub"
        case .outplayer: return "Outplayer"
        }
    }

    private var prefix: String {
        switch self {
        case .infuse: return "infuse://x-callback-url/play?url="
        case .vlc: return "vlc-x-callback://x-callback-url/stream?url="
        case .vidhub: return "open-vidhub://x-callback-url/play?url="
        case .outplayer: return "outplayer://x-callback-url/play?url="
        }
    }

    /// Para preguntarle a iOS si la app está instalada. Su esquema va declarado en Info.plist.
    var probe: URL? { URL(string: prefix) }

    /// Los que salen en el menú: instalados y sin apagar en los ajustes. `hidden` guarda los apagados, separados por comas.
    static func visible(installed: Set<ExternalPlayer>, hidden: String) -> [ExternalPlayer] {
        allCases.filter { installed.contains($0) && !$0.isHidden(in: hidden) }
    }

    /// El preferido que vale ahora. Si está apagado o ya no está instalado, el de T-Box, sin borrar lo elegido.
    static func effectivePreferred(_ saved: String, visible: [ExternalPlayer]) -> String {
        visible.contains { $0.rawValue == saved } ? saved : "builtin"
    }

    func isHidden(in hidden: String) -> Bool {
        hidden.split(separator: ",").contains { $0 == rawValue }
    }

    func setHidden(_ off: Bool, in hidden: String) -> String {
        var names = hidden.split(separator: ",").map(String.init).filter { $0 != rawValue }
        if off { names.append(rawValue) }
        return names.joined(separator: ",")
    }

    /// La dirección que abre `url` en la app. VidHub además recibe el nombre del archivo.
    func link(to url: URL, filename: String) -> URL? {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        guard let encoded = url.absoluteString.addingPercentEncoding(withAllowedCharacters: allowed) else { return nil }
        var link = prefix + encoded
        if self == .vidhub {
            guard let encodedName = filename.addingPercentEncoding(withAllowedCharacters: allowed) else { return nil }
            link += "&filename=" + encodedName
        }
        return URL(string: link)
    }
}
