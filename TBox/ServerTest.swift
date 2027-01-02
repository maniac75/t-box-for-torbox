import Foundation
import Network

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
    struct Probe {
        /// Megabits por segundo (nil si el servidor no respondió).
        let mbps: Double?
        /// Bytes bajados en total, para informar cuántos datos usó la prueba.
        let bytes: Int64
    }

    static func throughput(_ url: URL, connections: Int, seconds: Double, cap: Int64) async -> Probe {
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
            if Task.isCancelled { return Probe(mbps: nil, bytes: total()) }
            let now = Date(), bytes = total()
            if firstByte == nil, bytes > 0 { firstByte = now }
            if let fb = firstByte, warm == nil, now.timeIntervalSince(fb) >= 0.5 { warm = (now, bytes) }
            if counters.allSatisfy(\.wasRejected) { return Probe(mbps: nil, bytes: bytes) }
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
                guard elapsed > 0.05, counted > 0 else { return Probe(mbps: bytes > 0 ? nil : 0, bytes: bytes) }
                return Probe(mbps: Double(counted) * 8 / 1_000_000 / elapsed, bytes: bytes)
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
                // Solo cuenta como datos móviles si no va por wifi ni cable. `isExpensive` no sirve: iOS lo marca
                // también en wifi (prueba del 06-dic: con wifi la app dijo "datos móviles").
                let onWiFi = path.usesInterfaceType(.wifi) || path.usesInterfaceType(.wiredEthernet)
                cont.resume(returning: !onWiFi && path.usesInterfaceType(.cellular))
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
    /// Cuándo se hizo la prueba que se está mostrando y cuántos datos usó.
    @Published private(set) var testedAt: Date?
    @Published private(set) var bytesUsed: Int64 = 0
    /// Revisión rápida del servidor de la cuenta ("Revisar solo LATM").
    @Published private(set) var currentCheck: ServerMeasure?
    /// Datos que usó esa revisión y si fue con datos móviles.
    @Published private(set) var currentCheckBytes: Int64 = 0
    @Published private(set) var currentCheckCellular = false
    @Published private(set) var checkingCurrent = false
    /// A qué servidor corresponde esa revisión (el de la cuenta u otro de la lista).
    @Published private(set) var checkedCode: String?
    /// Estado de cada servidor según la página de estado de TorBox (código → estado).
    @Published var cdnStatus: [String: StatusLevel] = [:]

    /// Con qué se recomienda: lo peor de las últimas pruebas del mismo lugar, y cuántas son.
    @Published private(set) var basis: [String: ServerMeasure] = [:]
    @Published private(set) var basisCount = 0
    /// Aviso cuando una prueba se cortó porque la app pasó a segundo plano.
    @Published private(set) var interruptedNotice: String?

    init() { loadSaved() }

    /// Muestra la última prueba completa guardada (o nada, si no hay).
    private func loadSaved() {
        if let saved = ServerPrefs.lastResult {
            servers = saved.servers
            results = saved.results
            cellular = saved.cellular
            testedAt = saved.date
            bytesUsed = saved.bytesUsed
            phase = .done
        } else {
            results = [:]
            testedAt = nil
            bytesUsed = 0
            phase = .idle
        }
        updateBasis()
    }

    private func updateBasis() {
        let used = ServerChoice.comparable(ServerPrefs.history)
        if used.isEmpty {
            basis = results
            basisCount = results.isEmpty ? 0 : 1
        } else {
            basis = ServerChoice.combine(used)
            basisCount = used.count
        }
    }

    /// La app pasó a segundo plano durante una prueba. iOS congela las descargas y el tiempo congelado se mediría
    /// como velocidad cero, así que se detiene, no se guarda nada y vuelve a mostrarse la última prueba completa.
    func interrupt() {
        guard running || checkingCurrent else { return }
        let full = running
        job?.cancel()
        job = nil
        status = ""
        if full {
            loadSaved()
            interruptedNotice = L("La prueba se detuvo porque saliste de la app. Vuelve a probar sin salir hasta que termine.")
        } else {
            currentCheck = nil
            checkingCurrent = false
            interruptedNotice = L("La revisión se detuvo porque saliste de la app. Vuelve a revisar sin salir hasta que termine.")
        }
        Diagnostics.log("CDN test stopped: app went to the background")
    }

    /// Los caídos o en mantención no se recomiendan, aunque la prueba diga que andan rápido.
    private var eligible: [String: ServerMeasure] {
        basis.filter { cdnStatus[$0.key] != .downtime && cdnStatus[$0.key] != .maintenance }
    }

    var running: Bool { phase == .quick || phase == .deep }
    var forWatching: String? { ServerChoice.forWatching(eligible) }
    var forDownloading: String? { ServerChoice.forDownloading(eligible) }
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

    /// true si no se pudo leer el servidor de la cuenta (y no se conoce de antes).
    @Published private(set) var currentFailed = false

    func loadCurrent(_ api: TorBoxAPI) async {
        currentFailed = false
        do {
            let value = try await api.cdnSelection()
            current = value
            ServerPrefs.accountCDN = value
        } catch {
            currentFailed = current == nil && !TorBoxAPI.isCancellation(error)
        }
    }

    /// Toma de la página de estado el estado de cada servidor (la página la carga `ServiceStatusModel`).
    func useStatus(_ page: StatusPage?) {
        guard let page else { return }
        var map: [String: StatusLevel] = [:]
        for r in page.resources { if let code = r.cdnCode { map[code] = r.status } }
        cdnStatus = map
    }

    /// Un servidor midió cero: ¿fue él o se cortó internet? Se pregunta a otros que sí habían respondido.
    private func networkIsDown(besides code: String? = nil) async -> Bool {
        let others = servers.filter { $0.region != code && (results[$0.region]?.quick ?? 0) >= 1 }.prefix(2)
        guard !others.isEmpty else { return false }
        for server in others where await SpeedProbe.latency(server.url, samples: 1) != nil { return false }
        return !Task.isCancelled
    }

    /// La prueba no sirve: no se guarda y vuelve a mostrarse la última completa.
    private func discard(_ why: String) {
        status = ""
        loadSaved()
        interruptedNotice = L("Se cortó la conexión durante la prueba, así que no se guardó. Revisa tu internet y vuelve a probar.")
        Diagnostics.log("CDN test discarded: \(why)")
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
        interruptedNotice = nil
        phase = .quick
        progress = 0
        results = [:]
        bytesUsed = 0
        currentCheck = nil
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
            let quick = await SpeedProbe.throughput(server.url, connections: 1, seconds: plan.quickSeconds, cap: plan.quickCap)
            m.quick = quick.mbps
            bytesUsed += quick.bytes
            results[server.region] = m
            progress = 0.5 * Double(i + 1) / total
            if (quick.mbps ?? 0) < 1, await networkIsDown(besides: server.region) { discard("no network"); return }
        }
        if Task.isCancelled { return }
        // Si la mayoría no respondió, lo raro es la conexión, no los servidores.
        let responded = results.values.filter { ($0.quick ?? 0) > 0 }.count
        if responded * 2 < results.count { discard("only \(responded) of \(results.count) servers answered"); return }

        // 2. Prueba larga de los mejores, más el actual y el más cercano.
        phase = .deep
        let include = [current, closest].compactMap { $0 }.filter { $0 != CDNServer.autoCode }
        let short = ServerChoice.shortlist(results, count: plan.deepCount, include: include)
        for (i, code) in short.enumerated() {
            guard let server = servers.first(where: { $0.region == code }) else { continue }
            let url = longURLs[code] ?? server.url
            status = String(format: L("Midiendo a fondo %@ (%d de %d)…"), server.displayName, i + 1, short.count)
            var m = results[code] ?? ServerMeasure()
            let first = await SpeedProbe.throughput(url, connections: 1, seconds: plan.singleSeconds, cap: plan.singleCap)
            bytesUsed += first.bytes
            if let v = first.mbps { m.single.append(v) }
            if Task.isCancelled { return }
            if let secs = plan.repeatSeconds {
                let again = await SpeedProbe.throughput(url, connections: 1, seconds: secs, cap: plan.repeatCap)
                bytesUsed += again.bytes
                if let v = again.mbps { m.single.append(v) }
            }
            if Task.isCancelled { return }
            let multi = await SpeedProbe.throughput(url, connections: plan.multiConnections,
                                                    seconds: plan.multiSeconds, cap: plan.multiCap)
            bytesUsed += multi.bytes
            m.multi = multi.mbps
            if Task.isCancelled { return }
            if min(m.single.min() ?? 0, multi.mbps ?? 0) < 1, await networkIsDown(besides: code) { discard("no network"); return }
            results[code] = m
            progress = 0.5 + 0.5 * Double(i + 1) / Double(max(short.count, 1))
        }
        // Un corte al final deja una medición baja sin llegar a cero.
        if await networkIsDown() { discard("no network at the end"); return }
        if Task.isCancelled { return }

        phase = .done
        status = ""
        let now = Date()
        testedAt = now
        ServerPrefs.lastTest = now
        let saved = SavedServerTest(date: now, cellular: cellular, bytesUsed: bytesUsed, servers: servers, results: results)
        // Primero el historial: si aún no existe, parte con la prueba guardada anterior, que se perdería al
        // reemplazar lastResult antes.
        ServerPrefs.history = ServerPrefs.history.filter { $0.date != saved.date } + [saved]
        ServerPrefs.lastResult = saved
        updateBasis()
        rememberHome()
        Diagnostics.log("CDN test (\(cellular ? "cellular" : "wifi")): \(servers.count) servers, current \(current ?? "?"), closest \(closest ?? "?"), streaming \(forWatching ?? "-"), download \(forDownloading ?? "-"), used \(Fmt.bytes(bytesUsed))")
    }

    /// Revisión rápida solo del servidor de la cuenta: latencia, una conexión y varias. Unos 15 segundos.
    /// Revisión rápida de un solo servidor: el de la cuenta, o el que se eligió en la lista. No entra al historial.
    func checkCurrent(_ api: TorBoxAPI, code chosen: String? = nil) {
        guard !running, !checkingCurrent, let code = chosen ?? current, code != CDNServer.autoCode else { return }
        checkingCurrent = true
        checkedCode = code
        currentCheck = nil
        interruptedNotice = nil
        job = Task {
            defer { checkingCurrent = false }
            let onCell = await SpeedProbe.onCellular()
            var list = servers
            if list.isEmpty {
                do {
                    list = try await api.speedtestServers(long: false)
                    servers = list
                } catch {
                    if !TorBoxAPI.isCancellation(error), !Task.isCancelled {
                        interruptedNotice = L("No se pudo revisar") + ": " + error.localizedDescription
                    }
                    return
                }
            }
            guard let server = list.first(where: { $0.region == code }) else {
                interruptedNotice = list.isEmpty ? L("TorBox no entregó la lista de servidores.")
                    : String(format: L("%@ no aparece en la lista de servidores de TorBox."), CDNServer.displayName(code))
                return
            }
            var url = server.url
            if !onCell, let long = try? await api.speedtestServers(long: true),
               let match = long.first(where: { $0.region == code }) { url = match.url }
            var m = ServerMeasure()
            m.latency = await SpeedProbe.latency(server.url)
            if Task.isCancelled { return }
            let single = await SpeedProbe.throughput(url, connections: 1, seconds: onCell ? 3 : 5,
                                                     cap: onCell ? 30_000_000 : 100_000_000)
            if let v = single.mbps { m.single.append(v) }
            if Task.isCancelled { return }
            let multi = await SpeedProbe.throughput(url, connections: onCell ? 3 : 4, seconds: onCell ? 3 : 4,
                                                    cap: onCell ? 30_000_000 : 150_000_000)
            m.multi = multi.mbps
            if Task.isCancelled { return }
            currentCheck = m
            currentCheckBytes = single.bytes + multi.bytes
            currentCheckCellular = onCell
            Diagnostics.log("CDN check \(code): \(m.steady.map { Int($0) } ?? 0) Mbps single, \(m.multi.map { Int($0) } ?? 0) multi, \(m.latency.map { Int($0) } ?? 0) ms, used \(Fmt.bytes(single.bytes + multi.bytes))")
        }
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
        currentCheck = nil
        // Lo que quedó guardado en TorBox, no lo que se mandó.
        if let saved = try? await api.cdnSelection() { current = saved }
        ServerPrefs.accountCDN = current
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

    /// Vuelve al servidor de casa después de un viaje y lo deja anotado. Lanza el error si TorBox no lo cambió.
    static func goHome(_ home: String, api: TorBoxAPI) async throws {
        do {
            try await api.setCDN(home)
        } catch {
            Diagnostics.log("CDN back home failed: \(error.localizedDescription)")
            throw error
        }
        ServerPrefs.accountCDN = home
        ServerPrefs.changedAway = false
        Diagnostics.log("CDN set to \(home) (back home)")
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
        if let current { ServerPrefs.accountCDN = current }
        let hint = TravelHint.evaluate(homeClosest: ServerPrefs.homeClosest, homeChoice: ServerPrefs.homeChoice,
                                       nowClosest: near, current: current, changedAway: ServerPrefs.changedAway)
        if case .away(let n) = hint, n == ServerPrefs.dismissedNear { return .none }
        return hint
    }
}
