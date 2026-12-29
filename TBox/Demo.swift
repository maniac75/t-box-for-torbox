#if DEBUG
import Foundation

/// Modo demostración: una biblioteca ficticia con contenido libre, sin cuenta ni red, para sacar las capturas
/// del README en el simulador. Solo existe en la compilación de pruebas (no va en el .ipa que se publica).
///
/// Se activa con argumentos de arranque:
///   -demo 1                      activa el modo
///   -demo.screen <pantalla>      library (por omisión), select, detail, file-menu, pick, tags, report, cast, tag-list, assistant, downloads, account, usage, torbox-settings, transfers, services, usenet, rss, rss-edit, update
/// Los filtros de la biblioteca también se pueden fijar así: -library.filter Favoritos, -library.type Video.
enum Demo {
    static var isOn: Bool { UserDefaults.standard.bool(forKey: "demo") }
    /// Para probar la entrada a Google Drive u OneDrive sin una cuenta: -demo.signin <dirección de la página final>.
    static var signInPage: URL? { UserDefaults.standard.string(forKey: "demo.signin").flatMap(URL.init(string:)) }
    static var screen: String { UserDefaults.standard.string(forKey: "demo.screen") ?? "library" }
    /// Para probar el reproductor propio: -demo.screen mkv -demo.mkv <dirección o ruta de un video>.
    static var mkvURL: URL? {
        guard let s = UserDefaults.standard.string(forKey: "demo.mkv") else { return nil }
        return s.hasPrefix("/") ? URL(fileURLWithPath: s) : URL(string: s)
    }

    /// -demo.key accepted|rejected|unknown: lo que contesta el servicio al comprobar una API key. Sin esto, se le pregunta de verdad.
    static var keyAnswer: KeyState? { UserDefaults.standard.string(forKey: "demo.key").flatMap(KeyState.init) }

    /// Reproductores «instalados»: todos, o los de -demo.players infuse,vlc (none: ninguno; real: los del equipo).
    static var players: Set<ExternalPlayer>? {
        guard let s = UserDefaults.standard.string(forKey: "demo.players") else { return Set(ExternalPlayer.allCases) }
        if s == "real" { return nil }
        return Set(s.split(separator: ",").compactMap { ExternalPlayer(rawValue: String($0)) })
    }

    /// Tiendas «instaladas»: Feather, o las de -demo.stores feather,sidestore (none: ninguna).
    /// La ventana de actualización se ve con -demo.screen update -update.latest 9.0.0.
    static var stores: Set<Sideloader> {
        guard let s = UserDefaults.standard.string(forKey: "demo.stores") else { return [.feather] }
        return Set(s.split(separator: ",").compactMap { Sideloader(rawValue: String($0)) })
    }

    /// Pestaña inicial: 0 biblioteca, 1 en el iPhone, 2 cuenta, 3 asistente.
    static var tab: Int {
        switch screen {
        case "downloads": return 1
        case "account", "tag-list", "usage", "torbox-settings", "transfers", "services", "usenet", "rss", "rss-edit": return 2
        case "assistant": return 3
        default: return 0
        }
    }

    /// El elemento que se abre directo en las pantallas de detalle (nil en las demás).
    static var detailRef: ItemRef? {
        guard isOn, ["detail", "file-menu", "pick", "tags", "report", "cast"].contains(screen), let t = torrents.first else { return nil }
        return t.ref
    }

    static let torrents: [Torrent] = decode(torrentsJSON, kind: .torrent)
    static let web: [Torrent] = decode(webJSON, kind: .web)
    static let user: UserInfo? = try? JSONDecoder().decode(UserInfo.self, from: Data(userJSON.utf8))

    /// Los dos primeros torrents quedan como favoritos.
    static var favorites: Set<String> { Set(torrents.prefix(2).map(\.autoKey)) }

    private static func decode(_ json: String, kind: ItemKind) -> [Torrent] {
        guard var list = try? JSONDecoder().decode([Torrent].self, from: Data(json.utf8)) else { return [] }
        for i in list.indices { list[i].kind = kind }
        return list
    }

    // MARK: Etiquetas y asistente

    static let tags: [TagInfo] = [
        TagInfo(id: 1, name: "movies", count: 4, totalSize: 3_606_400_000),
        TagInfo(id: 2, name: "iphone", count: 1, totalSize: 1_090_000_000),
        TagInfo(id: 3, name: "music", count: 1, totalSize: 412_000_000),
        TagInfo(id: 4, name: "books", count: 1, totalSize: 1_900_000)
    ]

    static var assistantUsage: AssistantUsage { AssistantUsage(used: 0.12, resetsAt: Date().addingTimeInterval(9 * 3600)) }

    /// Una conversación de muestra, en el idioma del iPhone (solo español o inglés).
    static var assistantMessages: [AssistantMessage] {
        let es = Locale.preferredLanguages.first?.hasPrefix("es") ?? false
        if es {
            return [
                AssistantMessage(role: .user, text: "¿Qué descargas tengo en curso?"),
                AssistantMessage(role: .assistant, text: "Tienes **una descarga en curso**: *Tears of Steel (2012)*, al 42 % a 9,4 MB/s con 37 seeds. Debería terminar en menos de un minuto.\n\nLas otras 7 están listas en TorBox."),
                AssistantMessage(role: .user, text: "Ponle la etiqueta iphone a Big Buck Bunny"),
                AssistantMessage(role: .assistant, text: "Listo: *Big Buck Bunny* ahora tiene las etiquetas **movies** e **iphone**.")
            ]
        }
        return [
            AssistantMessage(role: .user, text: "What's downloading right now?"),
            AssistantMessage(role: .assistant, text: "You have **one active download**: *Tears of Steel (2012)*, 42% done at 9.4 MB/s with 37 seeds. It should finish in under a minute.\n\nThe other 7 are ready on TorBox."),
            AssistantMessage(role: .user, text: "Tag Big Buck Bunny with iphone"),
            AssistantMessage(role: .assistant, text: "Done: *Big Buck Bunny* is now tagged **movies** and **iphone**.")
        ]
    }

    /// Treinta días de uso inventados, con días fuertes y días en cero.
    static var stats: UserStats {
        var s = UserStats()
        let gb: [Double] = [7, 0, 1, 52, 0, 0, 42, 5, 0.5, 2.5, 12, 2, 0, 1.3, 0, 4.4, 0, 34, 30, 0, 3, 0, 0, 1, 12, 42, 2.6, 39, 105, 0.4]
        let today = Calendar.current.startOfDay(for: Date())
        s.days = gb.enumerated().map { i, value in
            UserStats.Day(date: today.addingTimeInterval(Double(i - gb.count + 1) * 86_400), bytes: Int64(value * 1_000_000_000))
        }
        s.ratio = 0.41
        s.airlockUsed = 29_300_000_000
        s.airlockLimit = 536_870_912_000
        return s
    }

    static var rssFeeds: [RSSFeed] {
        var a = RSSFeed(id: 1, name: "Linux ISOs", url: "https://example.org/rss")
        a.doRegex = "amd64|arm64"
        a.status = "active"
        a.statusMessage = "Checked 12 minutes ago"
        var b = RSSFeed(id: 2, name: "Public domain films", url: "https://example.org/films.xml")
        b.status = "paused"
        return [a, b]
    }

    // MARK: Pagos y envíos

    static let subscriptions: [Subscription] = (try? JSONDecoder().decode([Subscription].self, from: Data("""
    [{"created_at":"2026-06-30T12:00:00Z","status":"active","gateway":"stripe","plan_name":"Yearly Standard Plan"}]
    """.utf8))) ?? []

    static let payments: [Payment] = Billing.sorted((try? JSONDecoder().decode([Payment].self, from: Data("""
    [{"at":"2026-06-30T12:00:00Z","type":"stripe","amount":48,"transaction_id":"demo-2"},
     {"at":"2026-06-23T12:00:00Z","type":"torbox","amount":0,"transaction_id":"demo-1"}]
    """.utf8))) ?? [])

    static let transfers: [TransferJob] = (try? JSONDecoder().decode([TransferJob].self, from: Data("""
    [{"id":2,"status":"uploading","progress":0.42,"integration":"gofile","file_name":"Tears of Steel (2012).mkv"},
     {"id":1,"status":"completed","progress":1,"integration":"1fichier","file_name":"Big Buck Bunny.mp4",
      "download_url":"https://1fichier.com/?demo"}]
    """.utf8))) ?? []

    // MARK: Lo guardado en el iPhone

    /// Archivos vacíos pero con tamaño (dispersos): se ven como descargas reales sin ocupar espacio.
    static func writeLocalFiles() {
        let dir = DownloadManager.downloadsDir
        let files: [(String, UInt64)] = [
            ("Big Buck Bunny.mp4", 276_400_000),
            ("Sintel (2010).mkv", 1_070_000_000),
            ("Alice's Adventures in Wonderland.epub", 1_900_000),
            ("Open Goldberg Variations.zip", 412_000_000)
        ]
        for (name, size) in files {
            let url = dir.appendingPathComponent(name)
            guard !FileManager.default.fileExists(atPath: url.path) else { continue }
            FileManager.default.createFile(atPath: url.path, contents: nil)
            if let handle = try? FileHandle(forWritingTo: url) {
                try? handle.truncate(atOffset: size)
                try? handle.close()
            }
        }
        try? FileManager.default.createDirectory(at: dir.appendingPathComponent("NASA Image Gallery", isDirectory: true),
                                                 withIntermediateDirectories: true)
    }

    /// Descargas al iPhone de muestra: una en curso, una en espera y una terminada.
    static var downloads: [DownloadManager.Item] {
        var running = DownloadManager.Item(id: -9001, name: "Tears of Steel (2012).mkv", progress: 0.62,
                                           received: 446_000_000, expected: 720_000_000, status: .running,
                                           toPhotos: false, task: nil, url: nil, source: nil)
        running.speed = 13_400_000
        let waiting = DownloadManager.Item(id: -9002, name: "Cosmos Laundromat (2015).mp4", progress: 0,
                                           received: 0, expected: 0, status: .queued,
                                           toPhotos: false, task: nil, url: nil, source: nil)
        let done = DownloadManager.Item(id: -9003, name: "Sintel (2010).mkv", progress: 1,
                                        received: 1_070_000_000, expected: 1_070_000_000, status: .done,
                                        toPhotos: false, task: nil, url: nil, source: nil)
        return [running, waiting, done]
    }

    // MARK: Datos (con los mismos campos que entrega la API de TorBox)

    private static let userJSON = """
    {"email": "you@example.com", "plan": 3, "premium_expires_at": "2027-06-30T00:00:00Z"}
    """

    private static let torrentsJSON = """
    [
      {"id": 9101, "hash": "08ada5a7a6183aae1e09d831df6748d566095a10", "name": "Sintel (2010)", "size": 1090000000,
       "progress": 1, "download_state": "cached", "download_finished": true, "download_present": true,
       "created_at": "2026-12-01T18:20:00Z", "tags": ["movies", "iphone"],
       "files": [
         {"id": 0, "name": "Sintel (2010)/Sintel (2010).mkv", "short_name": "Sintel (2010).mkv", "size": 1070000000, "mimetype": "video/x-matroska"},
         {"id": 1, "name": "Sintel (2010)/Sintel (2010).en.srt", "short_name": "Sintel (2010).en.srt", "size": 42000, "mimetype": "application/x-subrip"},
         {"id": 2, "name": "Sintel (2010)/Sintel (2010).es.srt", "short_name": "Sintel (2010).es.srt", "size": 44000, "mimetype": "application/x-subrip"},
         {"id": 3, "name": "Sintel (2010)/poster.jpg", "short_name": "poster.jpg", "size": 512000, "mimetype": "image/jpeg"}
       ]},
      {"id": 9102, "hash": "dd8255ecdc7ca55fb0bbf81323d87062db1f6d1c", "name": "Big Buck Bunny", "size": 276400000,
       "progress": 1, "download_state": "uploading", "download_finished": true, "download_present": true, "active": true,
       "created_at": "2026-11-30T21:05:00Z", "tags": ["movies"],
       "files": [
         {"id": 0, "name": "Big Buck Bunny/Big Buck Bunny.mp4", "short_name": "Big Buck Bunny.mp4", "size": 276134947, "mimetype": "video/mp4"},
         {"id": 1, "name": "Big Buck Bunny/poster.jpg", "short_name": "poster.jpg", "size": 310380, "mimetype": "image/jpeg"}
       ]},
      {"id": 9103, "hash": "209c8226b299b308beaf2b9cd3fb49212dbd13ec", "name": "Tears of Steel (2012)", "size": 720000000,
       "progress": 0.42, "download_speed": 9400000, "eta": 44, "seeds": 37, "peers": 12,
       "download_state": "downloading", "download_finished": false, "download_present": false, "active": true,
       "created_at": "2026-12-02T09:12:00Z", "tags": [],
       "files": [
         {"id": 0, "name": "Tears of Steel (2012)/Tears of Steel (2012).mkv", "short_name": "Tears of Steel (2012).mkv", "size": 720000000, "mimetype": "video/x-matroska"}
       ]},
      {"id": 9104, "hash": "c9e15763f722f23e98a29decdfae341b98d53056", "name": "Open Goldberg Variations", "size": 412000000,
       "progress": 1, "download_state": "cached", "download_finished": true, "download_present": true,
       "created_at": "2026-11-27T10:40:00Z", "tags": ["music"],
       "files": [
         {"id": 0, "name": "Open Goldberg Variations/01 Aria.flac", "short_name": "01 Aria.flac", "size": 21800000, "mimetype": "audio/flac"},
         {"id": 1, "name": "Open Goldberg Variations/02 Variatio 1.flac", "short_name": "02 Variatio 1.flac", "size": 9100000, "mimetype": "audio/flac"},
         {"id": 2, "name": "Open Goldberg Variations/03 Variatio 2.flac", "short_name": "03 Variatio 2.flac", "size": 8700000, "mimetype": "audio/flac"},
         {"id": 3, "name": "Open Goldberg Variations/04 Variatio 3.flac", "short_name": "04 Variatio 3.flac", "size": 10300000, "mimetype": "audio/flac"}
       ]},
      {"id": 9105, "hash": "a88fda5954e89178c372716a6a78b8180ed4dad3", "name": "NASA Image Gallery", "size": 96000000,
       "progress": 1, "download_state": "cached", "download_finished": true, "download_present": true,
       "created_at": "2026-11-25T16:00:00Z", "tags": [],
       "files": [
         {"id": 0, "name": "NASA Image Gallery/earthrise.jpg", "short_name": "earthrise.jpg", "size": 6200000, "mimetype": "image/jpeg"},
         {"id": 1, "name": "NASA Image Gallery/pillars-of-creation.jpg", "short_name": "pillars-of-creation.jpg", "size": 9800000, "mimetype": "image/jpeg"},
         {"id": 2, "name": "NASA Image Gallery/blue-marble.jpg", "short_name": "blue-marble.jpg", "size": 7400000, "mimetype": "image/jpeg"}
       ]},
      {"id": 9106, "hash": "5b0a6b5b6b0b3a1f6f1d0e6c8f0f4f1c2d3e4f5a", "name": "Alice's Adventures in Wonderland", "size": 1900000,
       "progress": 1, "download_state": "cached", "download_finished": true, "download_present": true,
       "created_at": "2026-11-22T12:30:00Z", "tags": ["books"],
       "files": [
         {"id": 0, "name": "Alice's Adventures in Wonderland.epub", "short_name": "Alice's Adventures in Wonderland.epub", "size": 1900000, "mimetype": "application/epub+zip"}
       ]},
      {"id": 9107, "hash": "6a9759bffd5c0af65319979fb7832189f4f3c35d", "name": "debian-13.2.0-amd64-netinst.iso", "size": 792700000,
       "progress": 1, "download_state": "cached", "download_finished": true, "download_present": true,
       "created_at": "2026-11-20T08:15:00Z", "tags": [],
       "files": [
         {"id": 0, "name": "debian-13.2.0-amd64-netinst.iso", "short_name": "debian-13.2.0-amd64-netinst.iso", "size": 792700000, "mimetype": "application/x-iso9660-image"}
       ]}
    ]
    """

    private static let webJSON = """
    [
      {"id": 9201, "name": "Night of the Living Dead (1968)", "size": 1520000000,
       "progress": 1, "download_state": "cached", "download_finished": true, "download_present": true,
       "created_at": "2026-11-29T19:45:00Z", "tags": ["movies"],
       "files": [
         {"id": 0, "name": "Night of the Living Dead (1968).mp4", "short_name": "Night of the Living Dead (1968).mp4", "size": 1520000000, "mimetype": "video/mp4"}
       ]}
    ]
    """
}

extension DownloadManager {
    /// Deja a la vista las descargas y los archivos de muestra. Hilo principal.
    func loadDemo() {
        Demo.writeLocalFiles()
        items = Demo.downloads
        reloadLocalFiles()
    }
}
#endif
