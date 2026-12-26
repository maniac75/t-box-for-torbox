import Foundation

// Funciones del plan Pro de TorBox: streaming convertido, Usenet y RSS.
// Están hechas según la documentación de TorBox; el autor no tiene plan Pro, así que las prueba la comunidad.

private func number(_ v: JSONValue?) -> Double? {
    switch v {
    case .number(let d)?: return d
    case .string(let s)?: return Double(s)
    default: return nil
    }
}

private func flag(_ v: JSONValue?) -> Bool {
    if case .bool(let b)? = v { return b }
    return false
}

private func text(_ v: JSONValue?) -> String? {
    guard let s = v?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else { return nil }
    return s
}

// MARK: - Streaming

/// Una pista de audio o de subtítulos de un video. `id` es su posición en la lista, que es lo que TorBox pide.
struct StreamTrack: Equatable, Identifiable {
    let id: Int
    let label: String
    let codec: String?
    let isDefault: Bool
}

/// Lo que TorBox responde al preparar un video para verlo convertido (HLS).
struct StreamInfo: Equatable {
    var hlsURL: URL?
    var audios: [StreamTrack] = []
    var subtitles: [StreamTrack] = []
    var height: Int?
    var introStart: Double?
    var introEnd: Double?

    /// Calidades que TorBox ofrece, por su número: 0 = 144p … 7 = 2160p.
    static let resolutions = [144, 240, 360, 480, 720, 1080, 1440, 2160]

    init() {}

    init(_ json: JSONValue?) {
        hlsURL = text(json?["hls_url"]).flatMap(URL.init(string:))
        let meta = json?["metadata"]
        height = number(meta?["video"]?["height"]).map(Int.init)
        audios = Self.tracks(meta?["audios"])
        subtitles = Self.tracks(meta?["subtitles"])
        if let start = number(json?["intro_information"]?["start_time"]),
           let end = number(json?["intro_information"]?["end_time"]), end > start, end > 0 {
            introStart = start
            introEnd = end
        }
    }

    private static func tracks(_ value: JSONValue?) -> [StreamTrack] {
        guard case .array(let list)? = value else { return [] }
        return list.enumerated().map { index, t in
            var parts: [String] = []
            if let lang = text(t["language_full"]) ?? text(t["language"]) { parts.append(lang) }
            if let title = text(t["title"]), !parts.contains(where: { $0.caseInsensitiveCompare(title) == .orderedSame }) {
                parts.append(title)
            }
            var tech: [String] = []
            if let codec = text(t["codec"]) { tech.append(codec.uppercased()) }
            if let layout = text(t["channel_layout"]) { tech.append(layout) }
            if !tech.isEmpty { parts.append(tech.joined(separator: " ")) }
            let label = parts.isEmpty ? String(format: L("Pista %d"), index + 1) : parts.joined(separator: " · ")
            return StreamTrack(id: index, label: label, codec: text(t["codec"])?.lowercased(), isDefault: flag(t["default"]))
        }
    }

    /// Calidades más bajas que la original (TorBox no agranda el video). Sin altura conocida, van todas.
    var lowerQualities: [(index: Int, height: Int)] {
        Self.resolutions.enumerated().compactMap { index, h in
            if let height, h >= height { return nil }
            return (index, h)
        }.reversed()
    }

    /// La pista de audio que TorBox marca como principal (o la primera).
    var defaultAudio: Int { audios.first(where: \.isDefault)?.id ?? 0 }

    /// Audio que prácticamente todo Chromecast reproduce. Lo demás (DTS, TrueHD…) suele quedar mudo.
    static func castPlaysAudio(_ codec: String?) -> Bool {
        guard let codec else { return true }
        return ["aac", "mp3", "opus", "vorbis", "flac"].contains { codec.contains($0) }
    }
}

// MARK: - RSS

/// Una fuente RSS de la cuenta.
struct RSSFeed: Equatable, Identifiable {
    var id: Int
    var name: String
    var url: String
    var doRegex: String
    var dontRegex: String
    var scanInterval: Int
    var dontOlderThan: Int
    /// torrent, usenet o webdl.
    var type: String
    var torrentSeeding: Int
    var status: String?
    var statusMessage: String?
    var lastChecked: String?

    var isPaused: Bool { (status ?? "").lowercased().contains("pause") }

    init(id: Int = 0, name: String = "", url: String = "") {
        self.id = id
        self.name = name
        self.url = url
        doRegex = ""
        dontRegex = ""
        scanInterval = 60
        dontOlderThan = 0
        type = "torrent"
        torrentSeeding = 1
    }

    init?(_ json: JSONValue) {
        guard let id = json["id"]?.intValue else { return nil }
        self.init(id: id, name: text(json["name"]) ?? text(json["source_name"]) ?? L("Sin nombre"),
                  url: text(json["url"]) ?? text(json["source"]) ?? "")
        doRegex = text(json["do_regex"]) ?? ""
        dontRegex = text(json["dont_regex"]) ?? ""
        scanInterval = max(json["scan_interval"]?.intValue ?? 60, 10)
        dontOlderThan = max(json["dont_older_than"]?.intValue ?? 0, 0)
        type = text(json["type"])?.lowercased() ?? "torrent"
        let seeding = json["torrent_seeding"]?.intValue ?? 1
        torrentSeeding = (1...3).contains(seeding) ? seeding : 1
        status = text(json["status"]) ?? text(json["state"])
        statusMessage = text(json["status_message"])
        lastChecked = text(json["last_checked"])
    }

    /// Lo que se manda a TorBox al crear o modificar la fuente.
    func payload(creating: Bool) -> [String: Any] {
        var body: [String: Any] = [
            "name": name.trimmingCharacters(in: .whitespacesAndNewlines),
            "do_regex": doRegex, "dont_regex": dontRegex,
            "scan_interval": max(scanInterval, 10),
            "rss_type": type, "torrent_seeding": torrentSeeding
        ]
        if dontOlderThan > 0 { body["dont_older_than"] = dontOlderThan }
        if creating { body["url"] = url.trimmingCharacters(in: .whitespacesAndNewlines) } else { body["rss_feed_id"] = id }
        return body
    }
}

/// Un elemento que TorBox encontró en una fuente RSS.
struct RSSItem: Equatable, Identifiable {
    let id: Int
    let name: String
    let downloaded: Bool
    let ignored: Bool
    let status: String?

    init?(_ json: JSONValue) {
        guard let id = json["id"]?.intValue else { return nil }
        self.id = id
        name = text(json["name"]) ?? L("Sin nombre")
        downloaded = flag(json["downloaded"])
        ignored = flag(json["ignored"])
        status = text(json["status_message"]) ?? text(json["status"])
    }
}

/// Prueba de los filtros de una fuente contra un nombre, antes de guardarlos.
enum RSSFilter {
    enum Verdict: Equatable { case accepted, notWanted, excluded, badPattern }

    /// `wanted`: solo pasa lo que calce (vacío = todo). `unwanted`: lo que calce queda fuera.
    static func verdict(name: String, wanted: String, unwanted: String) -> Verdict {
        let range = NSRange(name.startIndex..., in: name)
        func matches(_ pattern: String) -> Bool? {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
            return regex.firstMatch(in: name, range: range) != nil
        }
        let want = wanted.trimmingCharacters(in: .whitespacesAndNewlines)
        let avoid = unwanted.trimmingCharacters(in: .whitespacesAndNewlines)
        if !avoid.isEmpty {
            guard let hit = matches(avoid) else { return .badPattern }
            if hit { return .excluded }
        }
        if !want.isEmpty {
            guard let hit = matches(want) else { return .badPattern }
            if !hit { return .notWanted }
        }
        return .accepted
    }

    static func isValid(_ pattern: String) -> Bool {
        let p = pattern.trimmingCharacters(in: .whitespacesAndNewlines)
        return p.isEmpty || (try? NSRegularExpression(pattern: p)) != nil
    }
}

// MARK: - Consultas

extension TorBoxAPI {
    /// Prepara un video para verlo convertido. La primera vez se llama sin elecciones para conocer las pistas;
    /// la segunda, con el audio, los subtítulos y la calidad elegidos.
    func createStream(kind: ItemKind, id: Int, fileID: Int, audio: Int = 0, subtitle: Int? = nil,
                      resolution: Int? = nil) async throws -> StreamInfo {
        var query = [
            URLQueryItem(name: "id", value: String(id)),
            URLQueryItem(name: "file_id", value: String(fileID)),
            URLQueryItem(name: "type", value: kind == .torrent ? "torrent" : "webdownload"),
            URLQueryItem(name: "chosen_audio_index", value: String(audio))
        ]
        if let subtitle { query.append(URLQueryItem(name: "chosen_subtitle_index", value: String(subtitle))) }
        if let resolution { query.append(URLQueryItem(name: "chosen_resolution_index", value: String(resolution))) }
        let data = try await sendRequest("stream/createstream", query: query, timeout: 60)
        return StreamInfo(try decodeEnvelope(JSONValue.self, from: data))
    }

    // Usenet

    func usenetList() async throws -> [Torrent] {
        let data = try await sendRequest("usenet/mylist", query: [
            URLQueryItem(name: "bypass_cache", value: "true"),
            URLQueryItem(name: "limit", value: "1000")
        ])
        return try decodeEnvelope([Torrent].self, from: data) ?? []
    }

    /// Agrega una descarga de Usenet desde un enlace a un .nzb o desde el archivo. Devuelve el mensaje de TorBox.
    func addUsenet(link: String?, file: (data: Data, name: String)?, name: String?, password: String?,
                   onlyIfCached: Bool) async throws -> String? {
        var form = MultipartForm()
        if let file {
            form.addFile("file", filename: file.name, mimeType: "application/x-nzb", data: file.data)
        } else if let link {
            form.addField("link", link)
        }
        if let name, !name.isEmpty { form.addField("name", name) }
        if let password, !password.isEmpty { form.addField("password", password) }
        if onlyIfCached { form.addField("add_only_if_cached", "true") }
        let data = try await sendForm("usenet/asynccreateusenetdownload", form: form)
        let env = try JSONDecoder().decode(APIEnvelope<JSONValue>.self, from: data)
        if env.success == false { throw APIError.api(env.detail ?? env.error ?? L("No se pudo agregar.")) }
        return env.detail
    }

    /// Eliminar es lo único que TorBox permite hacer con una descarga de Usenet: no hay pausa.
    func deleteUsenet(id: Int) async throws {
        let body = try JSONSerialization.data(withJSONObject: ["usenet_id": id, "operation": "delete"])
        _ = try decodeEnvelope(JSONValue.self, from: await sendJSON("usenet/controlusenetdownload", method: "POST", body: body))
    }

    func usenetLink(id: Int, fileID: Int?, zip: Bool = false) async throws -> URL {
        guard let key = apiKey else { throw APIError.noKey }
        var query = [URLQueryItem(name: "token", value: key), URLQueryItem(name: "usenet_id", value: String(id))]
        if zip { query.append(URLQueryItem(name: "zip_link", value: "true")) }
        else if let fileID { query.append(URLQueryItem(name: "file_id", value: String(fileID))) }
        let data = try await sendRequest("usenet/requestdl", query: query, auth: false)
        guard let s = try decodeEnvelope(String.self, from: data), let url = URL(string: s) else { throw APIError.invalidLink }
        return url
    }

    // RSS

    func rssFeeds() async throws -> [RSSFeed] {
        let data = try await sendRequest("rss/getfeeds")
        guard case .array(let list)? = try decodeEnvelope(JSONValue.self, from: data) else { return [] }
        return list.compactMap(RSSFeed.init)
    }

    func rssItems(feedID: Int) async throws -> [RSSItem] {
        let data = try await sendRequest("rss/getfeeditems", query: [URLQueryItem(name: "rss_feed_id", value: String(feedID))])
        guard case .array(let list)? = try decodeEnvelope(JSONValue.self, from: data) else { return [] }
        return list.compactMap(RSSItem.init)
    }

    func saveRSS(_ feed: RSSFeed, creating: Bool) async throws {
        let body = try JSONSerialization.data(withJSONObject: feed.payload(creating: creating))
        _ = try decodeEnvelope(JSONValue.self, from: await sendJSON(creating ? "rss/addrss" : "rss/modifyrss", method: "POST", body: body))
    }

    /// operation: update, pause, resume o delete.
    func controlRSS(id: Int, operation: String) async throws {
        let body = try JSONSerialization.data(withJSONObject: ["rss_feed_id": id, "operation": operation])
        _ = try decodeEnvelope(JSONValue.self, from: await sendJSON("rss/controlrss", method: "POST", body: body))
    }
}
