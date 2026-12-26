import Foundation

// Datos de la cuenta que solo usa la app (no las extensiones): fin de la siembra, estadísticas y ajustes de TorBox.

extension Torrent {
    /// Cuándo TorBox deja de sembrar este torrent. nil si no está sembrando, si siembra sin plazo o si no hay fecha.
    func seedingEnd(now: Date = Date()) -> Date? {
        guard kind == .torrent, active, downloadFinished, !longTermSeeding,
              let raw = expiresAt, let date = AccountDates.date(raw), date > now else { return nil }
        return date
    }

    /// Deja de sembrar dentro de las próximas 24 horas.
    func seedingEndsSoon(now: Date = Date()) -> Bool {
        guard let end = seedingEnd(now: now) else { return false }
        return end.timeIntervalSince(now) <= 86_400
    }
}

/// Qué avisos de fin de siembra corresponden: uno por torrent que deja de sembrar dentro de la próxima semana,
/// dos horas antes.
enum SeedingAlertRule {
    static let lead: TimeInterval = 2 * 3600

    static func plan(_ torrents: [Torrent], now: Date = Date()) -> [(id: Int, name: String, end: Date, fire: Date)] {
        torrents.compactMap { t in
            guard let end = t.seedingEnd(now: now), end.timeIntervalSince(now) <= 7 * 86_400 else { return nil }
            let fire = end.addingTimeInterval(-lead)
            guard fire > now else { return nil }
            return (t.id, t.name, end, fire)
        }
    }
}

/// `data` de /user/stats: totales de la cuenta y lo que TorBox bajó cada día de los últimos 30.
struct UserStats: Equatable {
    struct Day: Equatable, Identifiable {
        let date: Date
        let bytes: Int64
        var id: Date { date }
    }

    var totalDownloaded: Int64?
    var totalUploaded: Int64?
    var ratio: Double?
    var airlockUsed: Int64?
    var airlockLimit: Int64?
    var days: [Day] = []

    var periodTotal: Int64 { days.reduce(0) { $0 + $1.bytes } }
    var busiest: Day? { days.max { $0.bytes < $1.bytes }.flatMap { $0.bytes > 0 ? $0 : nil } }

    init() {}

    init(_ json: JSONValue) {
        func int64(_ v: JSONValue?) -> Int64? {
            if case .number(let d)? = v { return Int64(d) }
            if case .string(let s)? = v { return Int64(s) }
            return nil
        }
        let general = json["general"]
        totalDownloaded = int64(general?["total_downloaded"])
        totalUploaded = int64(general?["total_uploaded"])
        if case .number(let r)? = general?["ratio"] { ratio = r }
        airlockUsed = int64(general?["airlocked_downloads"])
        airlockLimit = int64(general?["airlock_storage_limit"])
        if case .array(let list)? = json["bandwidth"] {
            days = list.compactMap { entry in
                guard let raw = entry["date"]?.stringValue, let date = AccountDates.date(raw) else { return nil }
                return Day(date: date, bytes: max(int64(entry["bytes_downloaded"]) ?? 0, 0))
            }.sorted { $0.date < $1.date }
        }
    }
}

/// Los ajustes de la cuenta de TorBox que T-Box deja cambiar. Rigen para todo: la web, Stremio y cualquier app.
struct TorBoxSettings: Equatable {
    /// 1 = automático, 2 = siempre, 3 = nunca.
    var seedTorrents = 1
    var allowZipped = true
    var appendFilename = false
    var emailNotifications = false
    var discordNotifications = false
    var telegramNotifications = false
    /// Dónde deja TorBox lo que sube a la nube de la persona. Vacío es la carpeta principal.
    var googleDriveFolder = ""
    var oneDrivePath = ""

    init() {}

    init(_ settings: JSONValue?) {
        func bool(_ key: String, _ fallback: Bool) -> Bool {
            if case .bool(let b)? = settings?[key] { return b }
            return fallback
        }
        seedTorrents = settings?["seed_torrents"]?.intValue ?? 1
        if !(1...3).contains(seedTorrents) { seedTorrents = 1 }
        allowZipped = bool("allow_zipped", true)
        appendFilename = bool("append_filename_to_links", false)
        emailNotifications = bool("email_notifications", false)
        discordNotifications = bool("discord_notifications", false)
        telegramNotifications = bool("telegram_notifications", false)
        googleDriveFolder = settings?["google_drive_folder_id"]?.stringValue ?? ""
        oneDrivePath = settings?["onedrive_save_path"]?.stringValue ?? ""
    }
}

/// Lo que la persona escribe como carpeta, en la forma que espera TorBox.
/// Vacío es la carpeta principal; nil, que no sirve.
enum CloudFolder {
    /// Google Drive usa el código de la carpeta. Se puede pegar el enlace completo.
    static func googleID(from text: String) -> String? {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if clean.isEmpty { return "" }
        var id = clean
        if clean.contains("/") {
            guard let link = URLComponents(string: clean), link.host == "drive.google.com" else { return nil }
            let parts = link.path.split(separator: "/").map(String.init)
            if let i = parts.firstIndex(of: "folders"), i + 1 < parts.count {
                id = parts[i + 1]
            } else if let value = link.queryItems?.first(where: { $0.name == "id" })?.value {
                id = value
            } else {
                return nil
            }
        }
        return id.range(of: "^[A-Za-z0-9_-]{15,}$", options: .regularExpression) == nil ? nil : id
    }

    /// OneDrive usa la ruta, con barra al principio y sin barra al final.
    static func oneDrivePath(from text: String) -> String? {
        if text.contains("://") { return nil }
        let parts = text.split(separator: "/").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        return parts.isEmpty ? "" : "/" + parts.joined(separator: "/")
    }
}

extension TorBoxAPI {
    /// GET /user/stats con el detalle por día de los últimos 30 días.
    func userStats() async throws -> UserStats {
        let data = try await sendRequest("user/stats", query: [
            URLQueryItem(name: "general", value: "true"),
            URLQueryItem(name: "bandwidth", value: "true"),
            URLQueryItem(name: "bandwidth_grouping", value: "day")
        ])
        guard let json = try decodeEnvelope(JSONValue.self, from: data) else { return UserStats() }
        return UserStats(json)
    }

    /// Los ajustes de la cuenta que T-Box muestra.
    func torBoxSettings() async throws -> TorBoxSettings {
        let data = try await sendRequest("user/me", query: [URLQueryItem(name: "settings", value: "true")])
        let json = try decodeEnvelope(JSONValue.self, from: data)
        return TorBoxSettings(json?["settings"])
    }

    /// El archivo .torrent de un torrent de la cuenta. TorBox no lo entrega para los que vinieron de su caché;
    /// en ese caso se arma a partir del magnet con el convertidor del propio TorBox.
    func torrentFile(id: Int, magnet: String?) async throws -> Data {
        if let data = try? await sendRequest("torrents/exportdata", query: [
            URLQueryItem(name: "torrent_id", value: String(id)),
            URLQueryItem(name: "type", value: "file")
        ]), TorrentFileCheck.looksLikeTorrent(data) {
            return data
        }
        guard let magnet else { throw APIError.decoding("torrent file") }
        let body = try JSONSerialization.data(withJSONObject: ["magnet": magnet])
        let data = try await sendJSON("torrents/magnettofile", method: "POST", body: body)
        guard TorrentFileCheck.looksLikeTorrent(data) else { throw APIError.decoding("torrent file") }
        return data
    }
}

enum TorrentFileCheck {
    /// Un .torrent es un diccionario bencode: parte con "d" y termina con "e". Una respuesta de error en JSON parte con "{".
    static func looksLikeTorrent(_ data: Data) -> Bool {
        data.count > 20 && data.first == UInt8(ascii: "d") && data.last == UInt8(ascii: "e")
    }

    /// Nombre de archivo seguro para guardar el .torrent.
    static func fileName(for name: String) -> String {
        let bad = CharacterSet(charactersIn: "/\\:?%*|\"<>\n\r")
        let clean = name.components(separatedBy: bad).joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let base = clean.isEmpty ? "torrent" : String(clean.prefix(120))
        return base.lowercased().hasSuffix(".torrent") ? base : base + ".torrent"
    }
}
