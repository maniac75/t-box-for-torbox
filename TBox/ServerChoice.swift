import Foundation

/// Un servidor (CDN) de TorBox, tal como lo entrega GET /speedtest.
struct CDNServer: Decodable, Identifiable, Hashable {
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
struct ServerMeasure: Equatable {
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
    /// Diferencia de latencia que no se nota al partir o adelantar un video.
    static let latencySlack: Double = 30

    /// Para ver (Stremio, Infuse, VLC, el reproductor de T-Box): entre los que superan `watchFloor` con una conexión,
    /// el de menor latencia; si otro está a menos de `latencySlack` ms, gana el más estable. Si ninguno llega al piso,
    /// el de mejor velocidad estable.
    static func forWatching(_ results: [String: ServerMeasure]) -> String? {
        let measured = results.filter { $0.value.steady != nil }
        guard !measured.isEmpty else { return nil }
        let fast = measured.filter { ($0.value.steady ?? 0) >= watchFloor }
        guard !fast.isEmpty else {
            return measured.max { ($0.value.steady ?? 0) < ($1.value.steady ?? 0) }?.key
        }
        let bestLatency = fast.compactMap { $0.value.latency }.min() ?? .infinity
        let near = fast.filter { ($0.value.latency ?? .infinity) <= bestLatency + latencySlack }
        let pool = near.isEmpty ? fast : near
        return pool.max { a, b in
            let sa = a.value.steady ?? 0, sb = b.value.steady ?? 0
            if sa != sb { return sa < sb }
            return a.key > b.key
        }?.key
    }

    /// Para descargar: el que más rinde con varias conexiones. Si dos quedan a menos de un 10 %, el de menor latencia.
    static func forDownloading(_ results: [String: ServerMeasure]) -> String? {
        let measured = results.filter { $0.value.multi != nil }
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
