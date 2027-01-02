import Foundation

/// Estado de un servicio según la página de estado de TorBox (status.torbox.app, hecha con Better Stack).
enum StatusLevel: String, Codable {
    case operational, degraded, downtime, maintenance
    case notMonitored = "not_monitored"
    case unknown

    init(raw: String?) { self = StatusLevel(rawValue: raw ?? "") ?? .unknown }

    /// Para ordenar: lo más grave primero.
    var severity: Int {
        switch self {
        case .downtime: return 4
        case .degraded: return 3
        case .maintenance: return 2
        case .operational: return 1
        case .notMonitored, .unknown: return 0
        }
    }

    var label: String {
        switch self {
        case .operational: return L("Funciona")
        case .degraded: return L("Con problemas")
        case .downtime: return L("Caído")
        case .maintenance: return L("En mantención")
        case .notMonitored: return L("Sin monitoreo")
        case .unknown: return L("Sin datos")
        }
    }
}

/// Lo que muestra la página de estado de TorBox: secciones con sus servicios, e incidentes y mantenciones.
/// No es una API oficial: es el archivo de datos de la página (`/index.json`). Si cambia de formato,
/// `parse` devuelve nil y la app dice que no pudo revisar el estado.
struct StatusPage: Equatable {
    struct Day: Equatable {
        let day: String
        let status: StatusLevel
    }

    struct Resource: Identifiable, Equatable {
        let id: String
        let name: String
        let sectionID: String
        let position: Int
        let status: StatusLevel
        let availability: Double?
        let history: [Day]

        /// Código del servidor si es un CDN ("LATM CDN" → "latm").
        var cdnCode: String? {
            guard name.hasSuffix(" CDN") else { return nil }
            return String(name.dropLast(4)).lowercased()
        }

        /// Nombre para mostrar, en el idioma de la app cuando se conoce.
        var displayName: String {
            if let code = cdnCode { return CDNServer.displayName(code) }
            return StatusPage.friendlyNames[name].map { L($0) } ?? name
        }
    }

    struct Section: Identifiable, Equatable {
        let id: String
        let name: String
        let position: Int
        var resources: [Resource]

        var displayName: String { StatusPage.friendlySections[name].map { L($0) } ?? name }
    }

    struct Update: Equatable {
        let message: String
        let published: Date?
    }

    struct Report: Identifiable, Equatable {
        let id: String
        let title: String
        let isMaintenance: Bool
        let startsAt: Date?
        let endsAt: Date?
        let resolved: Bool
        let affected: [String]
        let updates: [Update]
    }

    var sections: [Section]
    var reports: [Report]

    var resources: [Resource] { sections.flatMap(\.resources) }

    func section(of resource: Resource) -> Section? { sections.first { $0.id == resource.sectionID } }

    /// Nombres de TorBox → texto de la app (clave en español del catálogo de textos).
    static let friendlyNames: [String: String] = [
        "API": "API", "Database": "Base de datos", "Webhook API": "Webhooks", "Website": "Sitio web",
        "WebDAV Service": "WebDAV", "Transcoding Service": "Transcodificación", "T3 Service": "T3",
        "Web Downloads API": "Descargas web", "Usenet Service": "Usenet", "News Server": "Servidor de noticias",
        "Public torrents": "Torrents públicos", "Private torrents": "Torrents privados"
    ]
    static let friendlySections: [String: String] = [
        "Main Resources": "Principales", "CDN": "Servidores (CDN)",
        "Storage Integrations": "Integraciones de almacenamiento", "Web Downloads Service": "Descargas web",
        "Usenet Service": "Usenet", "Torrent Service": "Torrents"
    ]

    static let pageURL = URL(string: "https://status.torbox.app")!
    static let dataURL = URL(string: "https://status.torbox.app/index.json")!

    // MARK: Lectura

    static func parse(_ data: Data) -> StatusPage? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let included = root["included"] as? [[String: Any]] else { return nil }
        func attrs(_ o: [String: Any]) -> [String: Any] { o["attributes"] as? [String: Any] ?? [:] }
        func id(_ v: Any?) -> String? {
            if let s = v as? String { return s }
            if let n = v as? NSNumber { return n.stringValue }
            return nil
        }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let isoPlain = ISO8601DateFormatter()
        func date(_ v: Any?) -> Date? {
            guard let s = v as? String else { return nil }
            return iso.date(from: s) ?? isoPlain.date(from: s)
        }

        var sections: [String: Section] = [:]
        var resources: [Resource] = []
        var updates: [String: Update] = [:]
        var rawReports: [(id: String, a: [String: Any], updateIDs: [String])] = []

        for o in included {
            guard let type = o["type"] as? String, let oid = id(o["id"]) else { continue }
            let a = attrs(o)
            switch type {
            case "status_page_section":
                sections[oid] = Section(id: oid, name: a["name"] as? String ?? "",
                                        position: a["position"] as? Int ?? 0, resources: [])
            case "status_page_resource":
                let history = (a["status_history"] as? [[String: Any]] ?? []).map {
                    Day(day: $0["day"] as? String ?? "", status: StatusLevel(raw: $0["status"] as? String))
                }
                resources.append(Resource(id: oid,
                                          name: a["public_name"] as? String ?? "",
                                          sectionID: id(a["status_page_section_id"]) ?? "",
                                          position: a["position"] as? Int ?? 0,
                                          status: StatusLevel(raw: a["status"] as? String),
                                          availability: (a["availability"] as? NSNumber)?.doubleValue,
                                          history: history))
            case "status_update":
                updates[oid] = Update(message: a["message"] as? String ?? "", published: date(a["published_at"]))
            case "status_report":
                let rel = (o["relationships"] as? [String: Any])?["status_updates"] as? [String: Any]
                let ids = (rel?["data"] as? [[String: Any]] ?? []).compactMap { id($0["id"]) }
                rawReports.append((oid, a, ids))
            default:
                break
            }
        }
        // Si no se reconoce el estado de ninguno, la página cambió sus nombres: es como no haberla leído.
        guard resources.contains(where: { $0.status != .unknown }) else { return nil }
        for r in resources.sorted(by: { $0.position < $1.position }) {
            sections[r.sectionID, default: Section(id: r.sectionID, name: "", position: .max, resources: [])]
                .resources.append(r)
        }
        let reports: [Report] = rawReports.map { item in
            let a = item.a
            let affected = (a["affected_resources"] as? [[String: Any]] ?? []).compactMap { id($0["status_page_resource_id"]) }
            let ups = item.updateIDs.compactMap { updates[$0] }
                .sorted { ($0.published ?? .distantPast) > ($1.published ?? .distantPast) }
            return Report(id: item.id,
                          title: a["title"] as? String ?? "",
                          isMaintenance: (a["report_type"] as? String) == "maintenance",
                          startsAt: date(a["starts_at"]), endsAt: date(a["ends_at"]),
                          resolved: (a["aggregate_state"] as? String) == "resolved",
                          affected: affected, updates: ups)
        }
        .sorted { ($0.startsAt ?? .distantPast) > ($1.startsAt ?? .distantPast) }
        return StatusPage(sections: sections.values.filter { !$0.resources.isEmpty }.sorted { $0.position < $1.position },
                          reports: reports)
    }

    /// Pide la página de estado. Sin cuenta ni API key.
    static func fetch() async -> StatusPage? {
        var req = URLRequest(url: dataURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        let page = parse(data)
        if let page { ServiceSummary.remember(page) }
        return page
    }
}

/// Resumen para la línea de Cuenta: solo lo que afecta a quien usa la app.
struct ServiceSummary: Equatable {
    enum Level: Equatable { case ok, degraded, down, maintenance, unknown }

    let level: Level
    let affected: [String]

    /// Secciones que no cuentan para el resumen: los servidores de otros lados y las integraciones de nube.
    private static let ignoredSections: Set<String> = ["CDN", "Storage Integrations"]
    /// Si alguno de estos cae, TorBox no sirve para nada.
    private static let core: Set<String> = ["API", "Database"]

    /// - Parameter accountCDN: el servidor de la cuenta ("latm"); con "auto" o nil no se mira ningún servidor.
    static func make(_ page: StatusPage?, accountCDN: String?) -> ServiceSummary {
        guard let page else { return ServiceSummary(level: .unknown, affected: []) }
        let counted = Self.relevant(page, accountCDN: accountCDN)
        let relevant = counted
        .filter { $0.status != .notMonitored && $0.status != .unknown }
        .sorted { $0.status.severity > $1.status.severity }

        let down = relevant.filter { $0.status == .downtime }
        if down.contains(where: { core.contains($0.name) }) {
            return ServiceSummary(level: .down, affected: down.map(\.displayName))
        }
        let problems = relevant.filter { $0.status == .downtime || $0.status == .degraded }
        if !problems.isEmpty { return ServiceSummary(level: .degraded, affected: problems.map(\.displayName)) }
        let maintenance = relevant.filter { $0.status == .maintenance }
        if !maintenance.isEmpty { return ServiceSummary(level: .maintenance, affected: maintenance.map(\.displayName)) }
        // Sin saber cómo está lo esencial no se puede decir que todo funciona.
        if relevant.isEmpty || counted.contains(where: { core.contains($0.name) && $0.status == .unknown }) {
            return ServiceSummary(level: .unknown, affected: [])
        }
        return ServiceSummary(level: .ok, affected: [])
    }

    /// Lo que cuenta para quien usa la app: todo menos los servidores de otras regiones y las integraciones de nube.
    static func relevant(_ page: StatusPage, accountCDN: String?) -> [StatusPage.Resource] {
        page.resources.filter { r in
            guard let section = page.section(of: r) else { return true }
            if section.name == "CDN" { return r.cdnCode != nil && r.cdnCode == accountCDN }
            return !ignoredSections.contains(section.name)
        }
    }

    /// Incidentes y mantenciones abiertos que tocan algo de lo que cuenta.
    static func openReports(_ page: StatusPage, accountCDN: String?) -> [StatusPage.Report] {
        let ids = Set(relevant(page, accountCDN: accountCDN).map(\.id))
        return page.reports.filter { !$0.resolved && !Set($0.affected).isDisjoint(with: ids) }
    }

    var text: String {
        let names = ServiceSummary.list(affected)
        switch level {
        case .ok: return L("TorBox funciona normal")
        case .degraded: return String(format: L("TorBox con problemas: %@"), names)
        case .down: return String(format: L("TorBox caído: %@"), names)
        case .maintenance: return String(format: L("Mantención en curso: %@"), names)
        case .unknown: return L("No se pudo revisar el estado")
        }
    }

    /// "A", "A y B", "A, B y 2 más".
    static func list(_ names: [String]) -> String {
        switch names.count {
        case 0: return ""
        case 1: return names[0]
        case 2: return String(format: L("%@ y %@"), names[0], names[1])
        default: return String(format: L("%@, %@ y %d más"), names[0], names[1], names.count - 2)
        }
    }

    /// Caídas que justifican una notificación: solo "caído" (no "con problemas" ni mantención), y solo en la API,
    /// la base de datos, los torrents, las descargas web o el servidor de la cuenta.
    static func outages(_ page: StatusPage, accountCDN: String?) -> [String] {
        page.resources.filter { r in
            guard r.status == .downtime else { return false }
            let section = page.section(of: r)?.name ?? ""
            switch section {
            case "Main Resources": return core.contains(r.name)
            case "Torrent Service", "Web Downloads Service": return true
            case "CDN": return r.cdnCode != nil && r.cdnCode == accountCDN
            default: return false
            }
        }
        .map(\.name)
        .sorted()
    }

    enum Change: Equatable {
        case none
        case down([String])
        case back
    }

    /// Qué avisar, comparando con lo último avisado: solo caídas nuevas, y "volvió" solo si antes se avisó.
    static func change(previous: [String], now: [String]) -> Change {
        let fresh = now.filter { !previous.contains($0) }
        if !fresh.isEmpty { return .down(fresh) }
        if now.isEmpty && !previous.isEmpty { return .back }
        return .none
    }

    // MARK: Último estado visto (para el diagnóstico)

    private static let lastKey = "status.last", lastDateKey = "status.lastDate"

    static func remember(_ page: StatusPage) {
        let s = make(page, accountCDN: ServerPrefs.accountCDN)
        let d = UserDefaults.standard
        d.set("\(s.level) \(s.affected.joined(separator: ", "))", forKey: lastKey)
        d.set(Date(), forKey: lastDateKey)
    }

    static var lastSeen: String {
        let d = UserDefaults.standard
        guard let text = d.string(forKey: lastKey), let when = d.object(forKey: lastDateKey) as? Date else { return "never checked" }
        return "\(text.trimmingCharacters(in: .whitespaces)) (\(ISO8601DateFormatter().string(from: when)))"
    }
}
