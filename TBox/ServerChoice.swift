import Foundation

/// Lo que se recuerda de las pruebas de servidor, para el aviso de viaje.
enum ServerPrefs {
    private static let d = UserDefaults.standard

    /// El servidor "más cercano" según TorBox la última vez que se probó o se eligió servidor en casa.
    static var homeClosest: String? {
        get { d.string(forKey: "cdn.homeClosest") }
        set { d.set(newValue, forKey: "cdn.homeClosest") }
    }
    /// El servidor que la cuenta usaba en casa.
    static var homeChoice: String? {
        get { d.string(forKey: "cdn.homeChoice") }
        set { d.set(newValue, forKey: "cdn.homeChoice") }
    }
    /// Se cambió el servidor estando lejos de casa: al volver se sugiere el de casa.
    static var changedAway: Bool {
        get { d.bool(forKey: "cdn.changedAway") }
        set { d.set(newValue, forKey: "cdn.changedAway") }
    }
    /// El "más cercano" lejano para el que ya se tocó "Ahora no" (no se vuelve a sugerir mientras siga igual).
    static var dismissedNear: String? {
        get { d.string(forKey: "cdn.dismissedNear") }
        set { d.set(newValue, forKey: "cdn.dismissedNear") }
    }
    static var lastTest: Date? {
        get { d.object(forKey: "cdn.lastTest") as? Date }
        set { d.set(newValue, forKey: "cdn.lastTest") }
    }
    /// El servidor de la cuenta la última vez que se vio (para la línea de estado y los avisos en segundo plano).
    static var accountCDN: String? {
        get { d.string(forKey: "cdn.account") }
        set { d.set(newValue, forKey: "cdn.account") }
    }
    /// Caídas ya avisadas por notificación (nombres de la página de estado).
    static var notifiedOutages: [String] {
        get { d.stringArray(forKey: "status.notifiedOutages") ?? [] }
        set { d.set(newValue, forKey: "status.notifiedOutages") }
    }
    /// Resultado guardado de la última prueba completa.
    static var lastResult: SavedServerTest? {
        get { d.data(forKey: "cdn.lastResult").flatMap { try? JSONDecoder().decode(SavedServerTest.self, from: $0) } }
        set { d.set(newValue.flatMap { try? JSONEncoder().encode($0) }, forKey: "cdn.lastResult") }
    }
    /// Las últimas pruebas completas (la más nueva al final), para recomendar con más de una.
    static var history: [SavedServerTest] {
        get {
            if let data = d.data(forKey: "cdn.history"),
               let list = try? JSONDecoder().decode([SavedServerTest].self, from: data) { return list }
            return lastResult.map { [$0] } ?? []
        }
        set { d.set(try? JSONEncoder().encode(Array(newValue.suffix(ServerChoice.historyKeep))), forKey: "cdn.history") }
    }
    static var lastTravelCheck: Date? {
        get { d.object(forKey: "cdn.lastTravelCheck") as? Date }
        set { d.set(newValue, forKey: "cdn.lastTravelCheck") }
    }
}

extension ServerPrefs {
    /// Para el encabezado del diagnóstico: servidor de la cuenta y resumen de la última prueba.
    static var diagnosticsLine: String {
        var line = "TorBox server: \(accountCDN ?? "unknown")"
        if let t = lastResult {
            let used = ServerChoice.comparable(history)
            let basis = ServerChoice.combine(used.isEmpty ? [t] : used)
            let watch = ServerChoice.forWatching(basis), down = ServerChoice.forDownloading(basis)
            func describe(_ code: String?, multi: Bool) -> String {
                guard let code, let m = basis[code] else { return "-" }
                let speed = (multi ? m.multi : m.steady).map { "\(Int($0)) Mbps" } ?? "?"
                let ms = m.latency.map { "\(Int($0)) ms" } ?? "?"
                return "\(code) \(speed)/\(ms)"
            }
            line += " · last test \(ISO8601DateFormatter().string(from: t.date)) (\(t.cellular ? "cellular" : "wifi"), \(t.bytesUsed / 1_000_000) MB), worst of \(max(used.count, 1)) test(s): streaming \(describe(watch, multi: false)), download \(describe(down, multi: true))"
        } else if UserDefaults.standard.data(forKey: "cdn.lastResult") != nil {
            line += " · saved server test could not be read"
        } else {
            line += " · no server test yet"
        }
        return line
    }
}

extension ServerPrefs {
    /// Qué pasó con las caídas que ya se avisaron.
    struct OutageCheck: Equatable {
        /// Las que no se sabe que hayan vuelto: siguen caídas, en mantención o con un estado que no se reconoce.
        var pending: [String] = []
        /// true si la página confirma que al menos una volvió.
        var recovered = false
    }

    /// Compara lo ya avisado con la página de estado (`statuses`: nombre del servicio → su estado).
    /// Lo que ya no se vigila, o el servidor que la cuenta dejó de usar, se olvida sin avisar.
    static func checkNotified(_ notified: [String], statuses: [String: String], accountCDN: String?) -> OutageCheck {
        var out = OutageCheck()
        for name in notified {
            if name.hasSuffix(" CDN"), name.dropLast(4).lowercased() != accountCDN { continue }
            switch statuses[name] {
            case nil, "not_monitored": continue
            case "operational", "degraded": out.recovered = true
            default: out.pending.append(name)
            }
        }
        return out
    }
}

/// La última prueba completa, para mostrarla al volver a la pantalla sin repetirla.
struct SavedServerTest: Codable, Equatable {
    let date: Date
    let cellular: Bool
    let bytesUsed: Int64
    let servers: [CDNServer]
    let results: [String: ServerMeasure]
}

/// Un servidor (CDN) de TorBox, tal como lo entrega GET /speedtest.
struct CDNServer: Codable, Identifiable, Hashable {
    let region: String
    let name: String?
    let url: URL
    let closest: Bool

    var id: String { region }

    enum CodingKeys: String, CodingKey { case region, name, url, closest }

    init(region: String, name: String? = nil, url: URL, closest: Bool = false) {
        self.region = region.lowercased()
        self.name = name
        self.url = url
        self.closest = closest
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(region, forKey: .region)
        try c.encodeIfPresent(name, forKey: .name)
        try c.encode(url, forKey: .url)
        try c.encode(closest, forKey: .closest)
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        region = try c.decode(String.self, forKey: .region).lowercased()
        name = try c.decodeIfPresent(String.self, forKey: .name)
        url = try c.decode(URL.self, forKey: .url)
        closest = (try? c.decodeIfPresent(Bool.self, forKey: .closest)) ?? false
    }

    /// Nombre como lo muestra TorBox en sus ajustes, p. ej. "Latin America (LATM)".
    var displayName: String { CDNServer.displayName(region) }

    static func displayName(_ code: String) -> String {
        let code = code.lowercased()
        if code == autoCode { return L("Automático (el más cercano)") }
        if let name = names[code] { return "\(name) (\(code.uppercased()))" }
        return code.uppercased()
    }

    /// Valor de `cdn_selection` para que TorBox elija según la IP de quien pide el enlace.
    static let autoCode = "auto"

    /// Nombres de la página de ajustes de TorBox (05-dic-2026). Los que falten se muestran con su código.
    static let names: [String: String] = [
        "erth": "Cloudflare", "hare": "BunnyCDN",
        "wnam": "US West", "enam": "US East", "cnam": "US Central", "snam": "US South", "ecan": "Canada East",
        "latm": "Latin America",
        "weur": "West Europe", "ceur": "Central Europe", "neur": "North Europe", "seur": "South Europe",
        "nord": "Norway", "slav": "Ukraine",
        "apac": "Asia Pacific", "japn": "Japan", "indi": "India", "soce": "South Oceania",
        "zafr": "South Africa"
    ]
}

/// Lo medido a un servidor. Las velocidades van en megabits por segundo; la latencia en milisegundos.
struct ServerMeasure: Codable, Equatable {
    var latency: Double?
    /// Prueba rápida, una conexión.
    var quick: Double?
    /// Prueba larga, una conexión, una o más veces.
    var single: [Double] = []
    /// Varias conexiones a la vez (como la descarga en partes de T-Box).
    var multi: Double?

    /// Velocidad con una conexión con la que se puede contar: la peor de las mediciones largas.
    var steady: Double? { single.min() ?? quick }

    /// Con cuánto varía la conexión única (0 = igual en cada medición).
    var spread: Double? {
        guard single.count >= 2, let lo = single.min(), let hi = single.max(), hi > 0 else { return nil }
        return (hi - lo) / hi
    }
}

/// Elige qué servidor recomendar. Lógica pura, sin red, para poder probarla.
enum ServerChoice {
    /// Velocidad estable mínima para ver un 4K pesado sin cortes, con margen (un remux ronda 50–80 Mbps y tiene peaks).
    static let watchFloor: Double = 150
    /// Para streaming, servidores a menos de este margen del más rápido (con una conexión) cuentan como empate.
    static let watchTie: Double = 0.15
    /// Cuántas pruebas se guardan, y cuántos días cuenta una prueba para recomendar.
    static let historyKeep = 5
    static let historyDays: Double = 30

    /// Las pruebas que se pueden juntar con la más nueva: del mismo lugar (mismo servidor más cercano), con el mismo
    /// tipo de conexión (wifi o datos) y de los últimos `historyDays` días. La más nueva va al final.
    /// No cuentan las hechas con internet cortado (casi ningún servidor respondió), que antes sí se guardaban.
    static func comparable(_ saved: [SavedServerTest], now: Date = Date()) -> [SavedServerTest] {
        let history = saved.filter { test in
            let answered = test.results.values.filter { max($0.quick ?? 0, $0.single.max() ?? 0) > 0 }.count
            return answered * 2 >= test.results.count
        }
        guard let last = history.last else { return [] }
        let place = last.servers.first(where: \.closest)?.region
        return history.filter { t in
            t.cellular == last.cellular
                && t.servers.first(where: \.closest)?.region == place
                && now.timeIntervalSince(t.date) <= historyDays * 86_400
        }
    }

    /// Junta varias pruebas en una medición por servidor quedándose con lo peor de cada una: la velocidad estable más
    /// baja, lo más bajo con varias conexiones y la latencia más alta. Así un buen momento no basta para recomendar.
    static func combine(_ tests: [SavedServerTest]) -> [String: ServerMeasure] {
        var out: [String: ServerMeasure] = [:]
        for test in tests {
            for (code, m) in test.results {
                var c = out[code] ?? ServerMeasure()
                if let s = m.steady { c.single.append(s) }
                if let q = m.quick { c.quick = min(c.quick ?? q, q) }
                if let multi = m.multi { c.multi = min(c.multi ?? multi, multi) }
                if let l = m.latency { c.latency = max(c.latency ?? l, l) }
                out[code] = c
            }
        }
        return out
    }

    /// Para streaming (Stremio, Infuse, VLC, el reproductor de T-Box): el que más rinde con una conexión. Si otros quedan
    /// a menos de `watchTie` de ese, el de menor latencia entre ellos. La latencia sola engaña: en redes como Cloudflare o
    /// Bunny se mide hasta el nodo más cercano de esa red, no hasta el que entrega el archivo (prueba real del 06-dic:
    /// ERTH 153 Mbps y 11 ms contra LATM 553 Mbps y 56 ms).
    static func forWatching(_ results: [String: ServerMeasure]) -> String? {
        let measured = results.filter { ($0.value.steady ?? 0) >= 1 }
        guard let top = measured.values.compactMap(\.steady).max() else { return nil }
        let near = measured.filter { ($0.value.steady ?? 0) >= top * (1 - watchTie) }
        return near.min { a, b in
            let la = a.value.latency ?? .infinity, lb = b.value.latency ?? .infinity
            if la != lb { return la < lb }
            let sa = a.value.steady ?? 0, sb = b.value.steady ?? 0
            if sa != sb { return sa > sb }
            return a.key < b.key
        }?.key
    }

    /// Para descargar: el que más rinde con varias conexiones. Si dos quedan a menos de un 10 %, el de menor latencia.
    static func forDownloading(_ results: [String: ServerMeasure]) -> String? {
        let measured = results.filter { ($0.value.multi ?? 0) >= 1 }
        guard let top = measured.values.compactMap { $0.multi }.max(), top > 0 else { return nil }
        let near = measured.filter { ($0.value.multi ?? 0) >= top * 0.9 }
        return near.min { a, b in
            let la = a.value.latency ?? .infinity, lb = b.value.latency ?? .infinity
            if la != lb { return la < lb }
            return a.key < b.key
        }?.key
    }

    /// true si los mejores servidores dan casi lo mismo con varias conexiones: el límite es la conexión del iPhone,
    /// no TorBox, y la prueba no alcanza a distinguirlos por velocidad.
    static func connectionIsTheLimit(_ results: [String: ServerMeasure]) -> Bool {
        let speeds = results.values.compactMap { $0.multi }.sorted(by: >).prefix(3)
        guard speeds.count >= 2, let hi = speeds.first, let lo = speeds.last, hi > 0 else { return false }
        return lo >= hi * 0.9
    }

    /// Los servidores que vale la pena medir a fondo: los mejores de la prueba rápida, más el actual y el más cercano.
    static func shortlist(_ results: [String: ServerMeasure], count: Int, include: [String]) -> [String] {
        let ranked = results.filter { $0.value.quick != nil }
            .sorted { a, b in
                let qa = a.value.quick ?? 0, qb = b.value.quick ?? 0
                if qa != qb { return qa > qb }
                return (a.value.latency ?? .infinity) < (b.value.latency ?? .infinity)
            }
            .map { $0.key }
        var list = Array(ranked.prefix(count))
        for code in include where results[code] != nil && !list.contains(code) { list.append(code) }
        return list
    }
}

/// Aviso de viaje: TorBox ubica a quien consulta según su IP y marca un servidor como "el más cercano".
/// Si ese cambia respecto de la última prueba hecha en casa, conviene volver a probar.
enum TravelHint: Equatable {
    case none
    /// Estás lejos de donde hiciste la prueba (TorBox te ubica cerca de `near`).
    case away(near: String)
    /// Volviste y la cuenta quedó con otro servidor: sugerir el que usabas en casa.
    case back(home: String)

    /// - Parameters:
    ///   - homeClosest: el servidor más cercano cuando se hizo la última prueba en casa.
    ///   - homeChoice: el servidor que la cuenta usaba en casa.
    ///   - nowClosest: el más cercano según TorBox ahora.
    ///   - current: el servidor que la cuenta tiene ahora.
    ///   - changedAway: si se cambió el servidor estando lejos (solo entonces se sugiere volver al de casa).
    static func evaluate(homeClosest: String?, homeChoice: String?, nowClosest: String?,
                         current: String?, changedAway: Bool) -> TravelHint {
        guard let homeClosest, let nowClosest else { return .none }
        if nowClosest != homeClosest { return .away(near: nowClosest) }
        if changedAway, let homeChoice, let current, current != homeChoice { return .back(home: homeChoice) }
        return .none
    }
}
