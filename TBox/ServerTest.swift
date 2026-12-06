import Foundation
import Network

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
    static var lastTravelCheck: Date? {
        get { d.object(forKey: "cdn.lastTravelCheck") as? Date }
        set { d.set(newValue, forKey: "cdn.lastTravelCheck") }
    }
}

/// Mide la velocidad hacia un servidor sin guardar nada: cuenta bytes y los descarta.
private final class ByteCounter: NSObject, URLSessionDataDelegate {
    private let lock = NSLock()
    private var bytes: Int64 = 0
    private var finished = false
    private var rejected = false

    var received: Int64 { lock.lock(); defer { lock.unlock() }; return bytes }
    var isFinished: Bool { lock.lock(); defer { lock.unlock() }; return finished }
    /// El servidor respondió con un error (no se cuenta lo que mande).
    var wasRejected: Bool { lock.lock(); defer { lock.unlock() }; return rejected }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if (200..<300).contains(status) {
            completionHandler(.allow)
        } else {
            lock.lock(); rejected = true; finished = true; lock.unlock()
            completionHandler(.cancel)
        }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        lock.lock(); bytes += Int64(data.count); lock.unlock()
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        lock.lock(); finished = true; lock.unlock()
    }
}

enum SpeedProbe {
    private static func session(delegate: URLSessionDelegate? = nil) -> URLSession {
        let c = URLSessionConfiguration.ephemeral
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        c.urlCache = nil
        c.timeoutIntervalForRequest = 10
        c.waitsForConnectivity = false
        return URLSession(configuration: c, delegate: delegate, delegateQueue: nil)
    }

    /// Latencia en ms: tiempo hasta la respuesta de un pedido de 1 byte, con la conexión ya abierta.
    /// Se descarta el primer pedido (abre la conexión) y se toma la mediana de los siguientes.
    static func latency(_ url: URL, samples: Int = 3) async -> Double? {
        let s = session()
        defer { s.invalidateAndCancel() }
        var times: [Double] = []
        for i in 0...samples {
            if Task.isCancelled { return nil }
            var req = URLRequest(url: url)
            req.setValue("bytes=0-0", forHTTPHeaderField: "Range")
            let start = Date()
            guard let pair = try? await s.bytes(for: req) else { return nil }
            let ms = Date().timeIntervalSince(start) * 1000
            pair.0.task.cancel()
            guard let http = pair.1 as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { return nil }
            if i > 0 { times.append(ms) }
        }
        times.sort()
        return times.isEmpty ? nil : times[times.count / 2]
    }

    /// Velocidad en Mbps con `connections` conexiones separadas (cada una con su propia sesión, para que
    /// no se junten en una sola conexión HTTP/2). Mide durante `seconds` o hasta bajar `cap` bytes en total,
    /// sin contar el primer medio segundo después del primer byte (el arranque).
    static func throughput(_ url: URL, connections: Int, seconds: Double, cap: Int64) async -> Double? {
        let counters = (0..<connections).map { _ in ByteCounter() }
        let sessions = counters.map { session(delegate: $0) }
        defer { sessions.forEach { $0.invalidateAndCancel() } }
        for s in sessions { s.dataTask(with: url).resume() }

        let start = Date()
        var warm: (at: Date, bytes: Int64)?
        var firstByte: Date?
        let total = { counters.reduce(Int64(0)) { $0 + $1.received } }
        while true {
            try? await Task.sleep(nanoseconds: 100_000_000)
            if Task.isCancelled { return nil }
            let now = Date(), bytes = total()
            if firstByte == nil, bytes > 0 { firstByte = now }
            if let fb = firstByte, warm == nil, now.timeIntervalSince(fb) >= 0.5 { warm = (now, bytes) }
            if counters.allSatisfy(\.wasRejected) { return nil }
            let allDone = counters.allSatisfy(\.isFinished)
            if bytes >= cap || allDone || now.timeIntervalSince(start) >= seconds + 0.5 {
                let base: (at: Date, bytes: Int64) = warm ?? (at: firstByte ?? start, bytes: 0)
                var elapsed = now.timeIntervalSince(base.at)
                var counted = bytes - base.bytes
                // Si se llegó al tope antes de terminar el arranque, se mide desde el primer byte.
                if elapsed < 0.3, let fb = firstByte {
                    elapsed = now.timeIntervalSince(fb)
                    counted = bytes
                }
                guard elapsed > 0.05, counted > 0 else { return bytes > 0 ? nil : 0 }
                return Double(counted) * 8 / 1_000_000 / elapsed
            }
        }
    }

    /// true si el iPhone está con datos móviles (o una red marcada como cara, p. ej. compartir internet).
    static func onCellular() async -> Bool {
        await withCheckedContinuation { cont in
            let monitor = NWPathMonitor()
            let lock = NSLock()
            var answered = false
            monitor.pathUpdateHandler = { path in
                lock.lock(); defer { lock.unlock() }
                guard !answered else { return }
                answered = true
                monitor.cancel()
                cont.resume(returning: path.isExpensive || path.usesInterfaceType(.cellular))
            }
            monitor.start(queue: DispatchQueue(label: "io.github.maniac75.tbox.path"))
        }
    }
}

/// Prueba todos los servidores de TorBox desde el iPhone y recomienda uno para ver y otro para descargar.
@MainActor
final class ServerTester: ObservableObject {
    enum Phase: Equatable { case idle, quick, deep, done, failed(String) }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var progress: Double = 0
    @Published private(set) var status = ""
    @Published private(set) var servers: [CDNServer] = []
    @Published private(set) var results: [String: ServerMeasure] = [:]
    @Published private(set) var cellular = false
    @Published var current: String?

    var running: Bool { phase == .quick || phase == .deep }
    var forWatching: String? { ServerChoice.forWatching(results) }
    var forDownloading: String? { ServerChoice.forDownloading(results) }
    var closest: String? { servers.first(where: \.closest)?.region }

    private var job: Task<Void, Never>?

    /// Lo que se mide según la red: corto con datos móviles.
    private struct Plan {
        let quickSeconds: Double, quickCap: Int64
        let deepCount: Int
        let singleSeconds: Double, singleCap: Int64
        let repeatSeconds: Double?, repeatCap: Int64
        let multiConnections: Int, multiSeconds: Double, multiCap: Int64
        let longFile: Bool

        static let wifi = Plan(quickSeconds: 2, quickCap: 15_000_000, deepCount: 3,
                               singleSeconds: 5, singleCap: 150_000_000,
                               repeatSeconds: 3, repeatCap: 100_000_000,
                               multiConnections: 4, multiSeconds: 4, multiCap: 200_000_000, longFile: true)
        static let cellular = Plan(quickSeconds: 1.5, quickCap: 5_000_000, deepCount: 2,
                                   singleSeconds: 3, singleCap: 30_000_000,
                                   repeatSeconds: nil, repeatCap: 0,
                                   multiConnections: 3, multiSeconds: 3, multiCap: 30_000_000, longFile: false)
    }

    func loadCurrent(_ api: TorBoxAPI) async {
        if let value = try? await api.cdnSelection() { current = value }
    }

    func checkNetwork() async { cellular = await SpeedProbe.onCellular() }

    func start(_ api: TorBoxAPI) {
        guard !running else { return }
        job = Task { await run(api) }
    }

    func stop() {
        job?.cancel()
        job = nil
        if running { phase = results.isEmpty ? .idle : .done }
        status = ""
    }

    private func run(_ api: TorBoxAPI) async {
        phase = .quick
        progress = 0
        results = [:]
        status = L("Buscando los servidores de TorBox…")
        cellular = await SpeedProbe.onCellular()
        let plan = cellular ? Plan.cellular : Plan.wifi
        do {
            servers = try await api.speedtestServers(long: false)
        } catch {
            if !TorBoxAPI.isCancellation(error) { phase = .failed(error.localizedDescription) }
            return
        }
        guard !servers.isEmpty else { phase = .failed(L("TorBox no entregó la lista de servidores.")); return }
        if current == nil { await loadCurrent(api) }
        var longURLs: [String: URL] = [:]
        if plan.longFile, let long = try? await api.speedtestServers(long: true) {
            for server in long where longURLs[server.region] == nil { longURLs[server.region] = server.url }
        }

        // 1. Prueba rápida de todos: latencia y unos segundos con una conexión.
        let total = Double(servers.count)
        for (i, server) in servers.enumerated() {
            if Task.isCancelled { return }
            status = String(format: L("Probando %@ (%d de %d)…"), server.displayName, i + 1, servers.count)
            var m = ServerMeasure()
            m.latency = await SpeedProbe.latency(server.url)
            if Task.isCancelled { return }
            m.quick = await SpeedProbe.throughput(server.url, connections: 1, seconds: plan.quickSeconds, cap: plan.quickCap)
            results[server.region] = m
            progress = 0.5 * Double(i + 1) / total
        }

        // 2. Prueba larga de los mejores, más el actual y el más cercano.
        phase = .deep
        let include = [current, closest].compactMap { $0 }.filter { $0 != CDNServer.autoCode }
        let short = ServerChoice.shortlist(results, count: plan.deepCount, include: include)
        for (i, code) in short.enumerated() {
            guard let server = servers.first(where: { $0.region == code }) else { continue }
            let url = longURLs[code] ?? server.url
            status = String(format: L("Midiendo a fondo %@ (%d de %d)…"), server.displayName, i + 1, short.count)
            var m = results[code] ?? ServerMeasure()
            if let v = await SpeedProbe.throughput(url, connections: 1, seconds: plan.singleSeconds, cap: plan.singleCap) {
                m.single.append(v)
            }
            if Task.isCancelled { return }
            if let secs = plan.repeatSeconds,
               let v = await SpeedProbe.throughput(url, connections: 1, seconds: secs, cap: plan.repeatCap) {
                m.single.append(v)
            }
            if Task.isCancelled { return }
            m.multi = await SpeedProbe.throughput(url, connections: plan.multiConnections,
                                                  seconds: plan.multiSeconds, cap: plan.multiCap)
            results[code] = m
            progress = 0.5 + 0.5 * Double(i + 1) / Double(max(short.count, 1))
        }
        if Task.isCancelled { return }

        phase = .done
        status = ""
        ServerPrefs.lastTest = Date()
        rememberHome()
        Diagnostics.log("CDN test (\(cellular ? "cellular" : "wifi")): \(servers.count) servers, current \(current ?? "?"), closest \(closest ?? "?"), watch \(forWatching ?? "-"), download \(forDownloading ?? "-")")
    }

    /// La primera vez, y cada vez que se prueba sin estar de viaje, esta pasa a ser "la casa".
    private func rememberHome() {
        guard let closest else { return }
        let away = ServerPrefs.homeClosest.map { $0 != closest } ?? false
        if ServerPrefs.homeClosest == nil || (!away && !ServerPrefs.changedAway) {
            ServerPrefs.homeClosest = closest
            ServerPrefs.homeChoice = current
        }
    }

    /// Cambia el servidor de la cuenta.
    func apply(_ code: String, api: TorBoxAPI) async throws {
        try await api.setCDN(code)
        let previous = current
        current = code
        Diagnostics.log("CDN set to \(code) (was \(previous ?? "?"))")
        let away = closest.flatMap { now in ServerPrefs.homeClosest.map { $0 != now } } ?? false
        if away {
            ServerPrefs.changedAway = true
        } else {
            if let closest { ServerPrefs.homeClosest = closest }
            ServerPrefs.homeChoice = code
            ServerPrefs.changedAway = false
        }
    }

    /// Revisa si conviene sugerir una prueba (de viaje) o volver al servidor de casa. Pide la lista de servidores
    /// (sin API key, sin bajar archivos) y el servidor actual. Como mucho una vez cada 6 horas.
    static func travelHint(_ api: TorBoxAPI, force: Bool = false) async -> TravelHint {
        guard ServerPrefs.homeClosest != nil else { return .none }
        if !force, let last = ServerPrefs.lastTravelCheck, Date().timeIntervalSince(last) < 6 * 3600 { return .none }
        ServerPrefs.lastTravelCheck = Date()
        guard let list = try? await api.speedtestServers(long: false),
              let near = list.first(where: \.closest)?.region else { return .none }
        let current = try? await api.cdnSelection()
        let hint = TravelHint.evaluate(homeClosest: ServerPrefs.homeClosest, homeChoice: ServerPrefs.homeChoice,
                                       nowClosest: near, current: current, changedAway: ServerPrefs.changedAway)
        if case .away(let n) = hint, n == ServerPrefs.dismissedNear { return .none }
        return hint
    }
}
