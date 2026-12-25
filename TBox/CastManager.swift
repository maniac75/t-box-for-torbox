import Foundation
import Network

/// Un Chromecast o televisor con Google Cast encontrado en la red de la casa.
struct CastDevice: Identifiable, Hashable {
    let id: String
    let name: String
    let endpoint: NWEndpoint

    /// Un equipo escrito a mano por su dirección IP.
    static func manual(_ host: String) -> CastDevice? {
        let clean = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, clean.count <= 100, !clean.contains(" "), !clean.contains("/") else { return nil }
        return CastDevice(id: "ip:" + clean, name: clean, endpoint: .hostPort(host: NWEndpoint.Host(clean), port: 8009))
    }
}

/// Envía un video de TorBox a un Chromecast y lo controla. El equipo baja el video directo desde TorBox;
/// el iPhone solo le pasa el enlace y los controles, por la red local.
@MainActor
final class CastManager: ObservableObject {
    static let shared = CastManager()

    enum Phase: Equatable { case idle, connecting, loading, playing, failed(String) }

    @Published private(set) var devices: [CastDevice] = []
    /// true si el iPhone no deja buscar equipos (falta el permiso de red local).
    @Published private(set) var browseBlocked = false
    @Published private(set) var phase: Phase = .idle
    @Published private(set) var deviceName = ""
    @Published private(set) var title = ""
    /// El archivo es de un tipo (MKV y parecidos) cuyo audio muchos equipos no reproducen: la pantalla lo advierte.
    @Published private(set) var mayLackAudio = false
    /// PLAYING, PAUSED, BUFFERING o IDLE, como lo informa el equipo.
    @Published private(set) var playerState = ""
    @Published private(set) var position: Double = 0
    @Published private(set) var duration: Double = 0
    @Published private(set) var volume: Double = 0
    @Published private(set) var finished = false

    var isActive: Bool {
        switch phase {
        case .connecting, .loading: return !restoring
        case .playing: return true
        case .idle, .failed: return false
        }
    }

    private struct Load {
        let url: URL
        let title: String
        let types: [String]
        var index = 0
        let startAt: Double
    }

    private var browser: NWBrowser?
    private var connection: NWConnection?
    /// Cambia con cada conexión: lo que llegue de una conexión anterior se ignora.
    private var generation = 0
    private var buffer = Data()
    private var requestID = 0
    private var transportID: String?
    private var appSessionID: String?
    private var mediaSessionID: Int?
    private var pending: Load?
    private var device: CastDevice?
    /// La conexión es para retomar el control de algo que ya se estaba reproduciendo.
    private var joining = false
    /// Se perdió la conexión mientras el equipo reproducía (la app pasó a segundo plano): hay que reconectar.
    private var needsRejoin = false
    private var lastHeard = Date()
    private var heartbeat: Task<Void, Never>?
    private var ticker: Task<Void, Never>?
    /// Destino del último salto pedido y hasta cuándo se espera que el equipo llegue a él.
    private var pendingSeek: (target: Double, until: Date)?
    /// Número y hora del último pedido de carga, para no contar dos veces un mismo rechazo.
    private var loadRequestID = 0
    private var loadSentAt = Date.distantPast
    /// Desde cuándo el equipo está cargando justo al final del archivo (algunos se quedan ahí en vez de terminar).
    private var stuckAtEndSince: Date?
    /// Marca del video que mandó T-Box, para reconocerlo como propio al volver a abrir la app.
    private var mark = ""
    /// Se está viendo, sin mostrar nada, si el equipo sigue con el video que T-Box dejó reproduciendo.
    private var restoring = false

    private static let savedKey = "cast.session"
    private static let lastDeviceKey = "cast.lastDevice"

    // MARK: Buscar equipos

    func startBrowsing() {
        guard browser == nil else { return }
        let b = NWBrowser(for: .bonjourWithTXTRecord(type: "_googlecast._tcp", domain: nil), using: NWParameters())
        b.browseResultsChangedHandler = { [weak self] results, _ in
            let found = results.compactMap(Self.device(from:))
            MainActor.assumeIsolated { self?.show(found) }
        }
        b.stateUpdateHandler = { [weak self] state in
            MainActor.assumeIsolated {
                switch state {
                case .waiting, .failed: self?.browseBlocked = true
                case .ready: self?.browseBlocked = false
                default: break
                }
            }
        }
        browser = b
        b.start(queue: .main)
    }

    func stopBrowsing() {
        browser?.cancel()
        browser = nil
    }

    nonisolated private static func device(from result: NWBrowser.Result) -> CastDevice? {
        guard case .service(let service, _, _, _) = result.endpoint else { return nil }
        var name = service
        // El nombre que el usuario le puso al equipo viene en sus datos, bajo «fn».
        if case .bonjour(let txt) = result.metadata, let friendly = txt["fn"], !friendly.isEmpty { name = friendly }
        return CastDevice(id: service, name: name, endpoint: result.endpoint)
    }

    private func show(_ found: [CastDevice]) {
        var seen = Set<String>()
        let last = UserDefaults.standard.string(forKey: Self.lastDeviceKey)
        // El último equipo usado va primero; el resto, por nombre.
        devices = found.filter { seen.insert($0.id).inserted }
            .sorted {
                if ($0.id == last) != ($1.id == last) { return $0.id == last }
                return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
            }
    }

    // MARK: Reproducir

    /// Contenedores que suelen traer audio Dolby o DTS, que el reproductor estándar de Chromecast deja mudo en muchos equipos.
    nonisolated static func audioAtRisk(_ fileName: String) -> Bool {
        ["mkv", "avi", "ts", "m2ts", "wmv"].contains((fileName as NSString).pathExtension.lowercased())
    }

    /// Abre el reproductor del equipo y le pasa el enlace del archivo.
    func cast(url: URL, title: String, fileName: String, to device: CastDevice, startAt: Double = 0) {
        self.device = device
        deviceName = device.name
        self.title = title
        mayLackAudio = Self.audioAtRisk(fileName)
        pending = Load(url: url, title: title, types: CastWire.contentTypes(forFile: fileName), startAt: startAt)
        position = startAt
        duration = 0
        playerState = ""
        finished = false
        joining = false
        needsRejoin = false
        restoring = false
        mark = UUID().uuidString
        UserDefaults.standard.set(device.id, forKey: Self.lastDeviceKey)
        phase = .connecting
        open(device)
    }

    // MARK: Volver a un video que quedó reproduciéndose

    /// Lo mínimo para reencontrar el video tras cerrar la app. Nunca se guarda el enlace, que lleva la llave de la cuenta.
    struct Saved: Codable, Equatable {
        var deviceID: String
        var deviceName: String
        var title: String
        var mark: String
        var mayLackAudio: Bool
        var at: Date

        /// Vale por 12 horas: después, lo que esté en el televisor ya es otra cosa.
        func isFresh(now: Date = Date()) -> Bool { now.timeIntervalSince(at) < 12 * 3600 && now >= at.addingTimeInterval(-60) }
    }

    private func remember() {
        guard let device, !mark.isEmpty else { return }
        let saved = Saved(deviceID: device.id, deviceName: deviceName, title: title, mark: mark,
                          mayLackAudio: mayLackAudio, at: Date())
        if let data = try? JSONEncoder().encode(saved) { UserDefaults.standard.set(data, forKey: Self.savedKey) }
    }

    private func forget() {
        UserDefaults.standard.removeObject(forKey: Self.savedKey)
    }

    nonisolated static func endpoint(forDeviceID id: String) -> NWEndpoint {
        if id.hasPrefix("ip:") {
            return .hostPort(host: NWEndpoint.Host(String(id.dropFirst(3))), port: 8009)
        }
        return .service(name: id, type: "_googlecast._tcp", domain: "local.", interface: nil)
    }

    /// Al abrir la app: si T-Box dejó un video reproduciéndose hace poco, mira en silencio si el equipo sigue con él
    /// y recupera los controles. Si el equipo ya está en otra cosa, no toca nada.
    func restore() {
        guard phase == .idle, !needsRejoin,
              let data = UserDefaults.standard.data(forKey: Self.savedKey),
              let saved = try? JSONDecoder().decode(Saved.self, from: data) else { return }
        guard saved.isFresh() else { forget(); return }
        let found = CastDevice(id: saved.deviceID, name: saved.deviceName, endpoint: Self.endpoint(forDeviceID: saved.deviceID))
        device = found
        deviceName = saved.deviceName
        title = saved.title
        mark = saved.mark
        mayLackAudio = saved.mayLackAudio
        pending = nil
        position = 0
        duration = 0
        finished = false
        joining = true
        restoring = true
        phase = .connecting
        open(found)
    }

    func togglePlay() {
        guard let transportID, let mediaSessionID else { return }
        let type = playerState == "PLAYING" || playerState == "BUFFERING" ? "PAUSE" : "PLAY"
        if finished, type == "PLAY", pending == nil { return }
        send(to: transportID, CastWire.Channel.media, ["type": type, "mediaSessionId": mediaSessionID, "requestId": nextID()])
    }

    func seek(to seconds: Double) {
        guard let transportID, let mediaSessionID else { return }
        let target = max(0, duration > 0 ? min(seconds, duration - 1) : seconds)
        position = target
        pendingSeek = (target, Date().addingTimeInterval(12))
        send(to: transportID, CastWire.Channel.media,
             ["type": "SEEK", "mediaSessionId": mediaSessionID, "currentTime": target,
              "resumeState": "PLAYBACK_START", "requestId": nextID()])
    }

    func setVolume(_ level: Double) {
        let clean = min(max(level, 0), 1)
        volume = clean
        send(to: CastWire.receiver, CastWire.Channel.receiver,
             ["type": "SET_VOLUME", "volume": ["level": clean], "requestId": nextID()])
    }

    /// Detiene la reproducción, cierra el reproductor del equipo y suelta la conexión.
    func stop() {
        if let transportID, let mediaSessionID {
            send(to: transportID, CastWire.Channel.media, ["type": "STOP", "mediaSessionId": mediaSessionID, "requestId": nextID()])
        }
        stopReceiverApp()
        forget()
        reset(to: .idle)
    }

    /// Olvida un error ya mostrado.
    func dismissFailure() {
        if case .failed = phase { phase = .idle }
    }

    /// Al volver a la app: retoma el control si la conexión se cortó mientras el equipo reproducía.
    func resume() {
        guard needsRejoin, let device else { return }
        needsRejoin = false
        joining = true
        open(device)
    }

    // MARK: Conexión

    private func open(_ device: CastDevice) {
        closeConnection()
        generation += 1
        let gen = generation
        buffer = Data()
        transportID = nil
        appSessionID = nil
        mediaSessionID = nil
        lastHeard = Date()

        let tls = NWProtocolTLS.Options()
        // Cada equipo trae un certificado propio que ninguna autoridad firma; así funciona Google Cast.
        // La conexión va solo por la red local, al equipo que el usuario eligió.
        sec_protocol_options_set_verify_block(tls.securityProtocolOptions, { _, _, done in done(true) }, .main)
        let tcp = NWProtocolTCP.Options()
        tcp.connectionTimeout = 8
        let c = NWConnection(to: device.endpoint, using: NWParameters(tls: tls, tcp: tcp))
        connection = c
        c.stateUpdateHandler = { [weak self] state in
            MainActor.assumeIsolated { self?.connectionChanged(state, gen) }
        }
        c.start(queue: .main)
    }

    private func connectionChanged(_ state: NWConnection.State, _ gen: Int) {
        guard gen == generation, let connection else { return }
        switch state {
        case .ready:
            send(to: CastWire.receiver, CastWire.Channel.connection, ["type": "CONNECT"])
            if joining {
                send(to: CastWire.receiver, CastWire.Channel.receiver, ["type": "GET_STATUS", "requestId": nextID()])
            } else {
                send(to: CastWire.receiver, CastWire.Channel.receiver,
                     ["type": "LAUNCH", "appId": CastWire.mediaReceiverApp, "requestId": nextID()])
            }
            startTimers()
            receive(connection, gen)
        case .failed, .waiting:
            connectionLost()
        default:
            break
        }
    }

    private func receive(_ c: NWConnection, _ gen: Int) {
        c.receive(minimumIncompleteLength: 1, maximumLength: CastWire.maxFrame) { [weak self] data, _, complete, error in
            MainActor.assumeIsolated {
                guard let self, gen == self.generation else { return }
                if let data, !data.isEmpty {
                    self.buffer.append(data)
                    self.drain()
                }
                guard gen == self.generation else { return }
                if complete || error != nil {
                    self.connectionLost()
                } else {
                    self.receive(c, gen)
                }
            }
        }
    }

    private func drain() {
        let gen = generation
        do {
            while gen == generation, let body = try CastWire.takeFrame(from: &buffer) {
                if let message = CastWire.decode(body) { handle(message) }
            }
        } catch {
            connectionLost()
        }
    }

    private func send(to destination: String, _ namespace: String, _ json: [String: Any]) {
        connection?.send(content: CastWire.frame(to: destination, namespace, json), completion: .contentProcessed { _ in })
    }

    private func nextID() -> Int {
        requestID += 1
        return requestID
    }

    private func closeConnection() {
        heartbeat?.cancel()
        ticker?.cancel()
        heartbeat = nil
        ticker = nil
        generation += 1
        connection?.cancel()
        connection = nil
    }

    private func stopReceiverApp() {
        guard let appSessionID else { return }
        send(to: CastWire.receiver, CastWire.Channel.receiver, ["type": "STOP", "sessionId": appSessionID, "requestId": nextID()])
    }

    private func reset(to newPhase: Phase) {
        // Lo último enviado alcanza a salir antes de cortar.
        let closing = connection
        heartbeat?.cancel()
        ticker?.cancel()
        heartbeat = nil
        ticker = nil
        generation += 1
        connection = nil
        if let closing {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { closing.cancel() }
        }
        transportID = nil
        appSessionID = nil
        mediaSessionID = nil
        pending = nil
        joining = false
        needsRejoin = false
        restoring = false
        stuckAtEndSince = nil
        playerState = ""
        phase = newPhase
    }

    private func connectionLost() {
        switch phase {
        case .playing where !joining:
            // El equipo sigue reproduciendo por su cuenta; al volver a la app se retoma el control.
            closeConnection()
            needsRejoin = true
        case .connecting where joining, .playing:
            reset(to: .idle)
        case .connecting where restoring, .loading where restoring:
            reset(to: .idle)
        case .connecting, .loading:
            reset(to: .failed(L("No se pudo conectar con el equipo. Revisa que esté encendido y en la misma red wifi.")))
        case .idle, .failed:
            closeConnection()
        }
    }

    // MARK: Lo que dice el equipo

    private func handle(_ message: CastWire.Message) {
        lastHeard = Date()
        switch CastWire.event(message) {
        case .ping:
            send(to: CastWire.receiver, CastWire.Channel.heartbeat, ["type": "PONG"])
        case .pong, .other:
            break
        case .closed:
            if message.source == transportID { sessionEnded() }
        case .launchFailed:
            reset(to: .failed(L("El equipo no pudo abrir su reproductor.")))
        case .loadFailed(let id):
            // Solo cuenta el rechazo del pedido en curso: el de uno anterior ya se atendió.
            if id == nil || id == loadRequestID { tryNextType() }
        case .noMedia:
            if joining { sessionEnded() }
        case .receiver(let status):
            if let level = status.volume { volume = level }
            if let id = status.transportID {
                appSessionID = status.sessionID
                guard id != transportID else { return }
                transportID = id
                send(to: id, CastWire.Channel.connection, ["type": "CONNECT"])
                if pending != nil, !joining {
                    sendLoad()
                } else {
                    send(to: id, CastWire.Channel.media, ["type": "GET_STATUS", "requestId": nextID()])
                }
            } else if transportID != nil || joining {
                // Alguien cerró el reproductor desde el televisor o desde otro teléfono.
                sessionEnded()
            }
        case .media(let status):
            apply(status)
        }
    }

    private func apply(_ status: CastWire.MediaStatus) {
        if let id = status.sessionID { mediaSessionID = id }
        if let total = status.duration, total > 0 { duration = total }
        guard let state = status.state else { return }
        if state == "IDLE", restoring {
            // El video que T-Box había dejado ya no está en el equipo.
            forget()
            reset(to: .idle)
            return
        }
        if state == "IDLE" {
            switch status.idleReason {
            case "ERROR":
                // El mismo rechazo suele llegar dos veces (como respuesta y como estado). Recién enviado un pedido,
                // un estado de error es eco del pedido anterior: el rechazo del nuevo llega con su número.
                if Date().timeIntervalSince(loadSentAt) > 2 { tryNextType() }
            case "FINISHED" where phase == .playing:
                playerState = state
                finished = true
                forget()
                if duration > 0 { position = duration }
            default:
                if phase == .playing { playerState = state }
            }
            return
        }
        if let now = status.position {
            // Tras mover la barra, el equipo sigue informando la posición antigua mientras carga el punto nuevo:
            // se conserva el destino hasta que el equipo llegue a él, o hasta 12 s.
            if let wait = pendingSeek, Date() < wait.until, abs(now - wait.target) > 5 {
                position = wait.target
            } else {
                pendingSeek = nil
                position = now
            }
        }
        if restoring {
            // Solo se retoma si el equipo sigue con el video que mandó T-Box; lo de otra persona no se toca.
            guard status.mark == mark else {
                forget()
                reset(to: .idle)
                return
            }
            restoring = false
        }
        playerState = state
        finished = false
        joining = false
        if phase != .playing { remember() }
        phase = .playing
    }

    private func sendLoad() {
        guard let transportID, let load = pending else { return }
        phase = .loading
        loadRequestID = nextID()
        loadSentAt = Date()
        send(to: transportID, CastWire.Channel.media,
             CastWire.loadRequest(url: load.url, title: load.title, contentType: load.types[load.index],
                                  startAt: load.startAt, requestID: loadRequestID, mark: mark))
    }

    /// El equipo rechazó el archivo: se prueba anunciándolo con otro formato, y si no queda ninguno se avisa.
    private func tryNextType() {
        guard phase == .loading, var load = pending else { return }
        if load.index + 1 < load.types.count {
            load.index += 1
            pending = load
            sendLoad()
        } else {
            stopReceiverApp()
            reset(to: .failed(L("Este equipo no pudo reproducir el archivo. Puede que no acepte su formato.")))
        }
    }

    private func sessionEnded() {
        forget()
        reset(to: .idle)
    }

    private func startTimers() {
        heartbeat?.cancel()
        ticker?.cancel()
        heartbeat = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                guard let self, !Task.isCancelled else { return }
                if Date().timeIntervalSince(self.lastHeard) > 20 {
                    self.connectionLost()
                    return
                }
                self.send(to: CastWire.receiver, CastWire.Channel.heartbeat, ["type": "PING"])
                if self.phase == .playing, let transportID = self.transportID {
                    self.send(to: transportID, CastWire.Channel.media, ["type": "GET_STATUS", "requestId": self.nextID()])
                }
                // El equipo aceptó el pedido pero nunca empezó: no se deja la pantalla esperando para siempre.
                if self.phase == .loading, !self.restoring, Date().timeIntervalSince(self.loadSentAt) > 60 {
                    self.stopReceiverApp()
                    self.reset(to: .failed(L("El equipo no empezó a reproducir el archivo. Prueba de nuevo o con otro equipo.")))
                    return
                }
            }
        }
        // Entre un informe del equipo y el siguiente, el reloj avanza solo.
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard let self, !Task.isCancelled else { return }
                if self.phase == .playing, self.playerState == "PLAYING" {
                    self.position = self.duration > 0 ? min(self.position + 1, self.duration) : self.position + 1
                }
                // Algunos equipos se quedan cargando en los últimos segundos en vez de avisar que terminó.
                let atEnd = self.phase == .playing && self.playerState == "BUFFERING" && !self.finished
                    && self.duration > 0 && self.duration - self.position <= 3
                if !atEnd {
                    self.stuckAtEndSince = nil
                } else if let since = self.stuckAtEndSince {
                    if Date().timeIntervalSince(since) >= 8 {
                        self.finished = true
                        self.playerState = "IDLE"
                        self.position = self.duration
                        self.stuckAtEndSince = nil
                        self.forget()
                    }
                } else {
                    self.stuckAtEndSince = Date()
                }
            }
        }
    }
}
