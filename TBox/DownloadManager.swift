import Foundation
import SwiftUI
import Photos
import Combine
import ZIPFoundation

/// Espacio libre del iPhone y cuánto hace falta para una descarga.
enum Disk {
    static let margin: Int64 = 200 * 1024 * 1024

    /// Lo que iOS puede entregarle a la app (cuenta lo que libera solo, como cachés).
    static var free: Int64? {
        let home = URL(fileURLWithPath: NSHomeDirectory())
        let values = try? home.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return values?.volumeAvailableCapacityForImportantUsage
    }

    /// En varias partes, al unir hace falta además el espacio de un tramo.
    static func needed(for total: Int64, multipart: Bool) -> Int64 {
        total + (multipart ? TurboJob.segmentSize(for: total) : 0) + margin
    }

    static func message(needed: Int64, free: Int64) -> String {
        String(format: L("No hay espacio en el iPhone: hacen falta %@ y quedan %@."), Fmt.bytes(needed), Fmt.bytes(free))
    }
}

/// Lo que se guarda entre aperturas de la app: descargas terminadas o fallidas (para verlas y reintentarlas)
/// y de dónde viene cada descarga en curso.
enum DownloadStore {
    struct Record: Codable {
        var name: String
        /// "done", "photos" o "failed".
        var state: String
        var message: String?
        var toPhotos: Bool
        var source: DownloadSource?
        var url: URL?
    }

    struct Pending: Codable {
        var name: String
        var toPhotos: Bool
        var source: DownloadSource?
        var url: URL?
    }

    private static var dir: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let d = base.appendingPathComponent("downloads", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    private static var historyURL: URL { dir.appendingPathComponent("history.json") }
    private static var pendingURL: URL { dir.appendingPathComponent("pending.json") }

    static func loadHistory() -> [Record] { JSONIndex.read([Record].self, from: historyURL) ?? [] }

    static func loadPending() -> [String: Pending] { JSONIndex.read([String: Pending].self, from: pendingURL) ?? [:] }

    /// false si algo no se pudo guardar.
    static func save(history: [Record], pending: [String: Pending]) -> Bool {
        let savedHistory = JSONIndex.write(history, to: historyURL)
        return JSONIndex.write(pending, to: pendingURL) && savedHistory
    }
}

/// Descargas al iPhone con una sesión en segundo plano: siguen aunque cierres la app.
/// Los archivos quedan en Archivos › En mi iPhone › T-Box › Descargas.
final class DownloadManager: NSObject, ObservableObject, URLSessionDownloadDelegate {
    static let shared = DownloadManager()

    enum Status: Equatable {
        /// En espera de un cupo: se bajan pocas a la vez.
        case queued
        case running, paused, done, savedToPhotos, failed(String)
    }

    /// Descargas al iPhone que corren a la vez. Las demás esperan su turno.
    static let maxSimultaneous = 3
    /// TorBox abre cada enlace por 3 horas; pasado este margen se pide uno nuevo.
    static let linkLifetime: TimeInterval = 2.5 * 3600
    /// Pide a TorBox un enlace nuevo para una descarga. La app la define al iniciar; si iOS despierta la app
    /// en segundo plano antes de eso, se usa la key guardada.
    static var linkProvider: ((DownloadSource) async throws -> URL)? = { source in
        try await TorBoxAPI(apiKey: Keychain.load(account: AppState.keyAccount))
            .downloadLink(source.kind, id: source.itemID, fileID: source.fileID, zip: source.zip)
    }
    /// Se llama cuando una descarga venida de TorBox quedó completa en el iPhone (en Archivos o en Fotos).
    static var finishedHandler: ((DownloadSource) -> Void)?

    /// Avisa que la descarga `id` terminó bien, si se sabe de qué elemento de TorBox venía.
    private func announceFinished(_ id: Int) {
        DispatchQueue.main.async {
            guard let source = self.items.first(where: { $0.id == id })?.source else { return }
            AutoDownload.settle(source)
            if Self.finishedHandler == nil, AppSettings.deleteAfterDownload {
                Diagnostics.log("AUTOCLEAN skipped: a download finished before the app was ready")
            }
            Self.finishedHandler?(source)
        }
    }

    /// Una solicitud que respeta el ajuste "solo con wifi".
    static func request(_ url: URL) -> URLRequest {
        var r = URLRequest(url: url)
        r.allowsCellularAccess = !AppSettings.wifiOnly
        return r
    }

    /// Prefijo en taskDescription: sobrevive si la app se cierra durante la descarga.
    private static let photosPrefix = "photos::"

    private static func parse(_ description: String?) -> (name: String, toPhotos: Bool) {
        let d = description ?? "Descarga"
        if d.hasPrefix(photosPrefix) { return (String(d.dropFirst(photosPrefix.count)), true) }
        return (d, false)
    }

    struct Item: Identifiable {
        var id: Int
        let name: String
        var progress: Double
        var received: Int64
        var expected: Int64
        var status: Status
        var toPhotos: Bool = false
        var task: URLSessionDownloadTask?
        var url: URL?
        /// De qué archivo de TorBox viene (para pedir un enlace nuevo al reintentar).
        var source: DownloadSource?
        /// Cuándo se pidió el enlace.
        var startedAt = Date()
        /// Lo que iOS guardó de una descarga cortada, para seguir desde ahí.
        var resumeData: Data?
        /// Velocidad suavizada en bytes/s (0 mientras no hay medición).
        var speed: Double = 0
        var sampleBytes: Int64 = 0
        var sampleAt: Date?

        /// En curso, en pausa o en espera: todavía no termina.
        var isActive: Bool { status == .running || status == .paused || status == .queued }

        /// Se puede pausar o reanudar.
        var canPause: Bool { status == .running || status == .paused }

        /// Letra del estado, para saber cuándo hay algo nuevo que guardar.
        var statusKey: String {
            switch status {
            case .queued: return "q"
            case .running: return "r"
            case .paused: return "p"
            case .done: return "d"
            case .savedToPhotos: return "s"
            case .failed: return "f"
            }
        }

        /// Segundos que faltan según la velocidad actual.
        var secondsLeft: Int? {
            guard speed > 0, expected > received else { return nil }
            return Int(Double(expected - received) / speed)
        }

        /// "419,8 MB de 725,7 MB · 1,2 MB/s · 4 min"
        var detailText: String {
            if status == .queued { return L("En espera de su turno") }
            guard expected > 0 else { return status == .paused ? L("En pausa") : L("Iniciando…") }
            var s = String(format: L("%@ de %@"), Fmt.bytes(received), Fmt.bytes(expected))
            if status == .paused { return s + " · " + L("En pausa") }
            if speed > 0 { s += " · " + Fmt.speed(Int64(speed)) }
            if let eta = Fmt.eta(secondsLeft) { s += " · " + eta }
            return s
        }
    }

    @Published var items: [Item] = []
    @Published var localFiles: [URL] = []
    /// Lo que ocupa la carpeta de descargas de T-Box.
    @Published var localBytes: Int64 = 0
    /// Espacio libre del iPhone.
    @Published var freeBytes: Int64?
    /// true si esta instalación descarga por la vía normal (plan B): la app debe quedar abierta.
    @Published private(set) var usesForegroundDownloads = DownloadRules.usesForeground(.standard, build: build)
    var backgroundCompletion: (() -> Void)?
    /// Descargas en varias partes en curso (solo se tocan desde el hilo principal).
    var turboJobs: [String: TurboJob] = TurboStore.load()
    /// true cuando la app no está a la vista (hilo principal). Ver `pumpTurbo`.
    var appIsAway = false

    private struct Waiting {
        /// nil: el enlace se pide a TorBox cuando a la descarga le toca su turno.
        let url: URL?
        let filename: String
        let toPhotos: Bool
        let source: DownloadSource?
        /// Lo que pesa según la biblioteca, si se sabe.
        let size: Int64?
    }
    /// Descargas en espera de cupo, por id de fila (hilo principal).
    private var waiting: [Int: Waiting] = [:]
    /// Descargas de fondo que estaban en curso al cerrarse la app y de las que iOS aún no avisa (hilo principal).
    private var orphans: [Int: DownloadStore.Pending] = [:]
    /// true cuando ya se sabe qué descargas siguieron o quedaron cortadas desde la última vez.
    private var isRestored = false
    private var historyCounter = 0
    private var saver: AnyCancellable?
    private var lastSignature = ""

    lazy var session: URLSession = {
        let c = URLSessionConfiguration.background(withIdentifier: "io.github.maniac75.tbox.downloads")
        c.sessionSendsLaunchEvents = true
        c.isDiscretionary = false
        c.allowsCellularAccess = true
        return URLSession(configuration: c, delegate: self, delegateQueue: nil)
    }()

    /// Plan B: sesión normal (no de fondo). Algunas instalaciones por sideload no dejan que el servicio
    /// de descargas de iOS cree archivos ("Cannot create file"); ahí se reintenta por esta vía.
    lazy var foregroundSession: URLSession = {
        let c = URLSessionConfiguration.default
        c.allowsCellularAccess = true
        c.timeoutIntervalForResource = 60 * 60 * 24
        c.waitsForConnectivity = true   // con "solo con wifi" espera la red en vez de fallar
        return URLSession(configuration: c, delegate: self, delegateQueue: nil)
    }()

    /// Los ids de la sesión normal se desplazan para no chocar con los de la sesión de fondo.
    private static let foregroundOffset = 1_000_000
    private func itemID(_ session: URLSession, _ task: URLSessionTask) -> Int {
        session === foregroundSession ? task.taskIdentifier + Self.foregroundOffset : task.taskIdentifier
    }

    private static let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? ""

    /// Si la sesión de fondo ya falló así una vez, las siguientes descargas van directo por la normal
    /// (hasta la próxima actualización: ver `DownloadRules.usesForeground`).
    static var useForeground: Bool {
        get { UserDefaults.standard.bool(forKey: DownloadRules.foregroundKey) }
        set {
            DownloadRules.setForeground(newValue, .standard, build: build)
            DispatchQueue.main.async { DownloadManager.shared.usesForegroundDownloads = newValue }
        }
    }

    private static let fallbackCodes: Set<Int> = [NSURLErrorCannotCreateFile, NSURLErrorCannotOpenFile,
                                                  NSURLErrorCannotWriteToFile, NSURLErrorCannotMoveFile]

    static var downloadsDir: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let dir = docs.appendingPathComponent("Descargas", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    override init() {
        super.init()
        _ = session   // reconecta con descargas que siguieron en segundo plano
        Self.clearPreviewCache()
        reloadLocalFiles()
        let history = DownloadStore.loadHistory()
        let saved = DownloadStore.loadPending()
        session.getAllTasks { [weak self] tasks in
            let restored: [Item] = tasks.compactMap { t in
                guard let dt = t as? URLSessionDownloadTask, t.state == .running || t.state == .suspended,
                      TurboStore.parse(dt.taskDescription) == nil else { return nil }
                let info = Self.parse(dt.taskDescription)
                let old = saved[String(dt.taskIdentifier)]
                return Item(id: dt.taskIdentifier, name: info.name, progress: 0,
                            received: dt.countOfBytesReceived, expected: dt.countOfBytesExpectedToReceive,
                            status: t.state == .suspended ? .paused : .running, toPhotos: info.toPhotos, task: dt,
                            url: old?.url ?? dt.originalRequest?.url, source: old?.source)
            }
            var live: [String: Int] = [:]
            for t in tasks where t.state == .running || t.state == .suspended {
                if let part = TurboStore.parse(t.taskDescription) { live["\(part.jobID)::\(part.index)"] = t.taskIdentifier }
            }
            let liveParts = live
            DispatchQueue.main.async {
                guard let self else { return }
                self.watchAppState()
                self.restore(running: restored, saved: saved, history: history)
                self.restoreTurbo(live: liveParts)
                self.isRestored = true
                self.startSaving()
            }
        }
    }

    // MARK: Lo guardado entre aperturas

    private func nextHistoryID() -> Int {
        historyCounter -= 1
        return historyCounter
    }

    /// Arma la lista al abrir: lo que sigue bajando, lo que se cortó al cerrar la app y lo terminado hace poco.
    private func restore(running: [Item], saved: [String: DownloadStore.Pending], history: [DownloadStore.Record]) {
        let liveIDs = Set(running.map(\.id))
        var list = running
        let savedNames = saved.values.map(\.name)
        let unrecorded = Dictionary(uniqueKeysWithValues: running.filter { saved[String($0.id)] == nil }.map { ($0.id, $0.name) })
        for (key, p) in saved {
            guard let id = Int(key), !liveIDs.contains(id) else { continue }
            if turboJobs.values.contains(where: { $0.itemID == id }) { continue }   // alcanzó a partir en varias partes
            if id >= Self.foregroundOffset,
               let live = DownloadRules.liveTask(named: p.name, savedNames: savedNames, unrecorded: unrecorded),
               let i = list.firstIndex(where: { $0.id == live }) {
                // Se guardó como «Iniciando…», pero alcanzó a partir en segundo plano: es la misma descarga.
                list[i].source = p.source
                list[i].url = p.url ?? list[i].url
            } else if id >= Self.foregroundOffset {
                // Descarga normal o en espera: no sobrevive al cierre de la app.
                list.append(Item(id: nextHistoryID(), name: p.name, progress: 0, received: 0, expected: 0,
                                 status: .failed(L("Se interrumpió al cerrar la app. Toca para reintentar.")),
                                 toPhotos: p.toPhotos, task: nil, url: p.url, source: p.source))
            } else if let i = items.firstIndex(where: { $0.id == id }) {
                // iOS avisó antes de llegar aquí: la fila todavía no sabía de dónde venía la descarga.
                items[i].source = items[i].source ?? p.source
                items[i].url = items[i].url ?? p.url
                if items[i].status == .done || items[i].status == .savedToPhotos { AutoDownload.settle(p.source) }
            } else {
                // De fondo: pudo terminar con la app cerrada; iOS avisa en un momento.
                orphans[id] = p
            }
        }
        for r in history {
            let status: Status
            switch r.state {
            case "done": status = .done
            case "photos": status = .savedToPhotos
            default: status = .failed(r.message ?? L("Error"))
            }
            let finished = r.state == "done" || r.state == "photos"
            list.append(Item(id: nextHistoryID(), name: r.name, progress: finished ? 1 : 0, received: 0, expected: 0,
                             status: status, toPhotos: r.toPhotos, task: nil, url: r.url, source: r.source))
        }
        // Si iOS ya avisó de algo antes de llegar aquí, esas filas se conservan.
        let existing = Set(items.map(\.id))
        items += list.filter { !existing.contains($0.id) }
    }

    private func startSaving() {
        guard saver == nil else { return }
        saver = $items
            .throttle(for: .seconds(2), scheduler: DispatchQueue.main, latest: true)
            .sink { [weak self] items in self?.persist(items) }
    }

    /// Guarda solo cuando cambió algo que importa (una fila nueva, una que terminó o falló), no en cada avance.
    private func persist(_ items: [Item]) {
        func isStarting(_ item: Item) -> Bool {
            item.id >= Self.foregroundOffset
                && DownloadRules.isStillStarting(hasTask: item.task != nil, hasJob: hasTurboJob(item.id), expected: item.expected)
        }
        let signature = items.map { "\($0.id)\($0.statusKey)\(isStarting($0) ? "i" : "")" }.joined(separator: ",")
        guard signature != lastSignature else { return }
        var history: [DownloadStore.Record] = []
        var pending: [String: DownloadStore.Pending] = [:]
        for item in items {
            switch item.status {
            case .done:
                history.append(.init(name: item.name, state: "done", message: nil, toPhotos: item.toPhotos,
                                     source: item.source, url: item.url))
            case .savedToPhotos:
                history.append(.init(name: item.name, state: "photos", message: nil, toPhotos: item.toPhotos,
                                     source: item.source, url: item.url))
            case .failed(let message):
                // Una descarga en partes detenida se guarda aparte (TurboStore), con sus tramos: no va al historial.
                if hasTurboJob(item.id) { continue }
                history.append(.init(name: item.name, state: "failed", message: message, toPhotos: item.toPhotos,
                                     source: item.source, url: item.url))
            case .queued, .running, .paused:
                // Las descargas en varias partes se guardan aparte (TurboStore): aquí van las simples, las en espera
                // y las que todavía dicen «Iniciando…», para que no desaparezcan si la app se cierra.
                if item.task != nil || item.status == .queued || isStarting(item) {
                    pending[String(item.id)] = .init(name: item.name, toPhotos: item.toPhotos,
                                                     source: item.source, url: item.url)
                }
            }
        }
        // Si no se pudo guardar, se intenta de nuevo con el próximo cambio.
        if DownloadStore.save(history: Array(history.prefix(40)), pending: pending) { lastSignature = signature }
    }

    /// Si iOS avisa de una tarea que no está en la lista (terminó o falló con la app cerrada), se agrega su fila.
    private func ensureItem(_ id: Int, name: String, toPhotos: Bool) {
        DispatchQueue.main.async {
            guard !self.items.contains(where: { $0.id == id }) else { return }
            let old = self.orphans.removeValue(forKey: id)
            self.items.insert(Item(id: id, name: name, progress: 0, received: 0, expected: 0, status: .running,
                                   toPhotos: toPhotos, task: nil, url: old?.url, source: old?.source), at: 0)
        }
    }

    /// Borra lo que quedó de vistas previas anteriores.
    static func clearPreviewCache() {
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("preview", isDirectory: true)
        try? FileManager.default.removeItem(at: dir)
    }

    // MARK: Empezar

    private func onMain(_ work: @escaping () -> Void) {
        if Thread.isMainThread { work() } else { DispatchQueue.main.async(execute: work) }
    }

    /// Elementos de TorBox con una descarga en curso, en pausa, en espera o de la que iOS aún no avisa.
    /// nil mientras no se sabe qué siguió bajando desde la última vez. Hilo principal.
    var busyKeys: Set<String>? {
        guard isRestored else { return nil }
        return Set(items.filter(\.isActive).compactMap { $0.source?.autoKey } + orphans.values.compactMap { $0.source?.autoKey })
    }

    /// La fila fallida de un elemento, si se puede reintentar.
    func failedItem(_ key: String, zip: Bool) -> Item? {
        items.first { $0.source?.autoKey == key && $0.source?.zip == zip && canRetry($0) }
    }

    private var runningCount: Int { items.filter { $0.status == .running }.count }

    /// Pide una descarga de la que todavía no hay enlace: se pide a TorBox recién cuando le toca su turno.
    /// Así, al encolar varias, una demora de TorBox con un enlace no frena a las demás.
    /// `size` es lo que pesa según la biblioteca: sirve para preguntar con datos móviles si el servidor no lo dice.
    func start(source: DownloadSource, filename: String, saveToPhotos: Bool = false, size: Int64? = nil) {
        enqueue(url: nil, filename: filename, saveToPhotos: saveToPhotos, source: source, size: size)
    }

    /// Baja un elemento completo de la biblioteca: si trae un solo archivo, ese archivo; si trae varios, un .zip.
    func startWhole(_ t: Torrent) {
        if t.files.count == 1, let f = t.files.first {
            start(source: DownloadSource(kind: t.kind, itemID: t.id, fileID: f.id, zip: false), filename: f.displayName, size: f.size)
        } else {
            start(source: DownloadSource(kind: t.kind, itemID: t.id, fileID: nil, zip: true), filename: t.name + ".zip", size: t.size)
        }
    }

    /// Pide una descarga. Si ya hay varias corriendo, queda en espera y parte sola cuando se libera un cupo.
    func start(url: URL, filename: String, saveToPhotos: Bool = false, source: DownloadSource? = nil, size: Int64? = nil) {
        enqueue(url: url, filename: filename, saveToPhotos: saveToPhotos, source: source, size: size)
    }

    private func enqueue(url: URL?, filename: String, saveToPhotos: Bool, source: DownloadSource?, size: Int64?) {
        onMain {
            if self.runningCount >= Self.maxSimultaneous {
                let id = self.nextTurboID()
                self.waiting[id] = Waiting(url: url, filename: filename, toPhotos: saveToPhotos, source: source, size: size)
                self.items.insert(Item(id: id, name: filename, progress: 0, received: 0, expected: 0,
                                       status: .queued, toPhotos: saveToPhotos, task: nil, url: url, source: source), at: 0)
            } else {
                self.begin(url: url, filename: filename, saveToPhotos: saveToPhotos, source: source, size: size)
            }
        }
    }

    /// Parte una descarga ahora (hilo principal). La fila aparece al tiro; después de medir el archivo
    /// se revisa el espacio y se decide si va en varias partes.
    /// Sin enlace (`url` nil) lo pide primero a TorBox con `source`.
    private func begin(url given: URL?, filename: String, saveToPhotos: Bool, source: DownloadSource?, size: Int64?) {
        let placeholder = nextTurboID()
        items.insert(Item(id: placeholder, name: filename, progress: 0, received: 0, expected: 0,
                          status: .running, toPhotos: saveToPhotos, task: nil, url: given, source: source), at: 0)
        Task {
            let asked = Date()
            var link = given
            var linkError = L("No se pudo pedir el enlace a TorBox.")
            if link == nil, let source, let provider = Self.linkProvider {
                do { link = try await provider(source) } catch { linkError = error.localizedDescription }
            }
            guard let url = link else {
                let message = linkError
                await MainActor.run { self.update(placeholder) { $0.status = .failed(message) } }
                return
            }
            let linked = Date()
            let probe = await TurboStore.probe(url)
            // Si TorBox tarda en dar el enlace o en responder por el archivo, queda anotado: es lo que se ve
            // como una descarga "pegada" antes de empezar.
            let linkTime = linked.timeIntervalSince(asked), probeTime = Date().timeIntervalSince(linked)
            if linkTime > 3 || probeTime > 3 {
                Diagnostics.log(String(format: "DOWNLOAD slow start: link %.1f s, size check %.1f s", linkTime, probeTime))
            }
            // Con datos móviles y un archivo grande, primero se pregunta (si está activado en Ajustes).
            // Si el servidor no dijo cuánto pesa, vale lo que dice la biblioteca.
            let known = probe?.total ?? size.flatMap { $0 > 0 ? $0 : nil }
            if known == nil { Diagnostics.log("DOWNLOAD unknown size: the mobile data question was skipped") }
            if let total = known {
                switch await CellularGuard.check(name: filename, size: total) {
                case .allowed:
                    break
                case .declined:
                    await MainActor.run {
                        AutoDownload.settle(source)
                        self.items.removeAll { $0.id == placeholder }
                        self.pump()
                    }
                    return
                case .unattended:
                    let message = String(format: L("Pesa %@ y estás con datos móviles. Tócala para bajarla igual."), Fmt.bytes(total))
                    await MainActor.run {
                        self.update(placeholder) { $0.url = url; $0.status = .failed(message) }
                        self.pump()
                    }
                    return
                }
            }
            await MainActor.run {
                guard let row = self.items.firstIndex(where: { $0.id == placeholder }) else { return }   // cancelada
                self.items[row].url = url
                if given == nil { self.items[row].startedAt = linked }
                // La pausaron mientras decía «Iniciando…»: queda creada, pero en pausa.
                let paused = self.items[row].status == .paused
                if let probe {
                    let total = probe.total
                    let multipart = AppSettings.multipartDownloads && probe.acceptsParts && total >= TurboJob.minimumSize
                    let needed = Disk.needed(for: total, multipart: multipart)
                    if let free = Disk.free, free < needed {
                        Diagnostics.log("DOWNLOAD no space: need \(Fmt.bytes(needed)), free \(Fmt.bytes(free))")
                        let message = Disk.message(needed: needed, free: free)
                        self.update(placeholder) { $0.status = .failed(message) }
                        return
                    }
                    if multipart {
                        var job = TurboJob.make(original: url, url: probe.url, name: filename, toPhotos: saveToPhotos,
                                                total: total, itemID: placeholder, foreground: Self.useForeground,
                                                source: source)
                        if paused { job.paused = true }
                        self.startTurbo(job)
                        return
                    }
                }
                self.items.removeAll { $0.id == placeholder }
                self.startSingle(url: url, filename: filename, saveToPhotos: saveToPhotos, source: source, paused: paused)
            }
        }
    }

    /// Una sola conexión (archivos chicos, o servidores que no aceptan tramos). Hilo principal.
    func startSingle(url: URL, filename: String, saveToPhotos: Bool, source: DownloadSource? = nil, paused: Bool = false) {
        let s = Self.useForeground ? foregroundSession : session
        let task = s.downloadTask(with: Self.request(url))
        task.taskDescription = (saveToPhotos ? Self.photosPrefix : "") + filename
        items.insert(Item(id: itemID(s, task), name: filename, progress: 0, received: 0, expected: 0,
                          status: paused ? .paused : .running, toPhotos: saveToPhotos, task: task, url: url, source: source), at: 0)
        task.resume()
        // iOS no cuenta una tarea que nunca partió: sin esto, una en pausa se perdería al cerrar la app.
        if paused { task.suspend() }
    }

    /// Si hay cupo, parte las descargas en espera, de la más antigua a la más nueva. Hilo principal.
    func pump() {
        while runningCount < Self.maxSimultaneous, let next = items.last(where: { $0.status == .queued }) {
            items.removeAll { $0.id == next.id }
            guard let w = waiting.removeValue(forKey: next.id) else { continue }
            // Esperó tanto que el enlace pudo vencer: se pide uno nuevo al partir.
            let stale = w.source != nil && Self.linkProvider != nil
                && Date().timeIntervalSince(next.startedAt) > Self.linkLifetime
            begin(url: stale ? nil : w.url, filename: w.filename, saveToPhotos: w.toPhotos, source: w.source, size: w.size)
        }
    }

    /// Reintenta una descarga fallida: sigue desde donde quedó si se puede; si no, pide un enlace nuevo a TorBox.
    func retry(_ item: Item) {
        guard canRetry(item) else { return }
        Diagnostics.log("DOWNLOAD retry \(item.name)")
        // Descarga en partes que se detuvo: sigue con los tramos que faltan; los terminados ya están.
        if let job = turboJobs.values.first(where: { $0.itemID == item.id }) {
            update(item.id) { $0.status = .running }
            setTurboPaused(job.jobID, false)
            return
        }
        if let data = item.resumeData, Date().timeIntervalSince(item.startedAt) < Self.linkLifetime {
            let s = Self.useForeground ? foregroundSession : session
            let task = s.downloadTask(withResumeData: data)
            task.taskDescription = (item.toPhotos ? Self.photosPrefix : "") + item.name
            var fresh = item
            fresh.id = itemID(s, task)
            fresh.task = task
            fresh.status = .running
            fresh.resumeData = nil
            fresh.speed = 0
            fresh.sampleAt = nil
            items.removeAll { $0.id == item.id }
            items.insert(fresh, at: 0)
            task.resume()
            return
        }
        items.removeAll { $0.id == item.id }
        let size = item.expected > 0 ? item.expected : nil
        if let source = item.source, Self.linkProvider != nil {
            // El enlace anterior pudo vencer: se pide otro.
            start(source: source, filename: item.name, saveToPhotos: item.toPhotos, size: size)
            return
        }
        if let url = item.url ?? item.task?.originalRequest?.url {
            start(url: url, filename: item.name, saveToPhotos: item.toPhotos, source: item.source, size: size)
        }
    }

    func canRetry(_ item: Item) -> Bool {
        guard case .failed = item.status else { return false }
        return item.resumeData != nil || item.source != nil || (item.url ?? item.task?.originalRequest?.url) != nil
    }

    // MARK: Pausa

    /// Pausa sin perder lo bajado: la tarea queda suspendida (no usa red ni vence mientras tanto).
    /// En una descarga en varias partes se suspenden todos sus tramos.
    func pause(_ item: Item) {
        guard item.status == .running else { return }
        if let job = turboJobs.values.first(where: { $0.itemID == item.id }) {
            setTurboPaused(job.jobID, true)
        } else {
            item.task?.suspend()
        }
        update(item.id) { $0.status = .paused; $0.speed = 0; $0.sampleAt = nil }
    }

    func resume(_ item: Item) {
        guard item.status == .paused else { return }
        if waiting[item.id] != nil {
            // Estaba en espera al pausar todas: vuelve a la fila y parte cuando haya cupo.
            update(item.id) { $0.status = .queued }
            DispatchQueue.main.async { self.pump() }
            return
        }
        if let job = turboJobs.values.first(where: { $0.itemID == item.id }) {
            setTurboPaused(job.jobID, false)
        } else {
            item.task?.resume()
        }
        update(item.id) { $0.status = .running }
    }

    var canPauseAll: Bool { items.contains { $0.status == .running } }
    func pauseAll() {
        // Primero las en espera: cada pausa libera un cupo y, si no, partirían ellas.
        for i in items.indices where items[i].status == .queued { items[i].status = .paused }
        items.filter { $0.status == .running }.forEach(pause)
    }
    func resumeAll() {
        // Primero las que ya habían partido; después las en espera, de la más antigua a la más nueva.
        let paused = items.filter { $0.status == .paused }
        paused.filter { waiting[$0.id] == nil }.forEach(resume)
        paused.filter { waiting[$0.id] != nil }.reversed().forEach(resume)
    }

    func cancel(_ item: Item) {
        AutoDownload.settle(item.source)   // quien la quita no quiere que vuelva sola
        item.task?.cancel()
        waiting[item.id] = nil
        if let job = turboJobs.values.first(where: { $0.itemID == item.id }) { dropTurbo(job.jobID) }
        items.removeAll { $0.id == item.id }
        pump()
    }

    /// Cancela todo lo que está bajando, incluidas tareas que quedaron colgadas en la sesión de fondo.
    func cancelAll() {
        session.getAllTasks { tasks in tasks.forEach { $0.cancel() } }
        foregroundSession.getAllTasks { tasks in tasks.forEach { $0.cancel() } }
        DispatchQueue.main.async {
            // Las que se detuvieron por un error siguen en la lista: conservan lo bajado para reintentar.
            let stopped = Set(self.items.filter { !$0.isActive }.map(\.id))
            for job in self.turboJobs.values where !stopped.contains(job.itemID) {
                self.turboJobs[job.jobID] = nil
                TurboStore.remove(job.jobID)
            }
            TurboStore.save(self.turboJobs)
            self.waiting.removeAll()
            self.items.filter(\.isActive).forEach { AutoDownload.settle($0.source) }
            self.items.removeAll { $0.isActive }
        }
    }

    func clearFinished() {
        // Una descarga en partes detenida guarda sus tramos: al limpiarla de la lista se borran también.
        let gone = Set(items.filter { !$0.isActive }.map(\.id))
        let stopped = turboJobs.values.filter { gone.contains($0.itemID) }.map(\.jobID)
        for id in stopped { dropTurbo(id) }
        items.filter { !$0.isActive }.forEach { AutoDownload.settle($0.source) }
        items.removeAll { !$0.isActive }
    }

    func reloadLocalFiles() {
        let fm = FileManager.default
        let urls = (try? fm.contentsOfDirectory(at: Self.downloadsDir,
                                                 includingPropertiesForKeys: [.contentModificationDateKey],
                                                 options: [.skipsHiddenFiles])) ?? []
        let sorted = urls.sorted {
            let a = (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            let b = (try? $1.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            return a > b
        }
        DispatchQueue.main.async { self.localFiles = sorted }
        refreshStorage()
    }

    /// Vuelve a medir lo que ocupa la carpeta de descargas y el espacio libre.
    func refreshStorage() {
        DispatchQueue.global(qos: .utility).async {
            let used = Self.folderSize(Self.downloadsDir)
            let free = Disk.free
            DispatchQueue.main.async {
                self.localBytes = used
                self.freeBytes = free
            }
        }
    }

    /// Borra un archivo o carpeta de las descargas. Hilo principal. La fila sale de la lista en este
    /// mismo instante: si la lista se enterara un momento después, iOS podría encontrarla descuadrada
    /// en medio de una animación y cerrar la app.
    func deleteLocal(_ url: URL) {
        localFiles.removeAll { $0 == url }
        do {
            try FileManager.default.removeItem(at: url)
        } catch {
            // Si ya no estaba, da lo mismo. Si no se pudo borrar, vuelve a la lista y se dice por qué.
            if FileManager.default.fileExists(atPath: url.path) {
                Diagnostics.log("LOCAL delete failed: \(error.localizedDescription)")
                Notifier.announce(L("No se pudo borrar el archivo"), detail: error.localizedDescription, isError: true)
            }
            reloadLocalFiles()
            return
        }
        refreshStorage()
    }

    /// Tamaño de una carpeta con todo lo que tiene dentro.
    static func folderSize(_ dir: URL) -> Int64 {
        var total: Int64 = 0
        let keys: [URLResourceKey] = [.fileSizeKey, .isRegularFileKey]
        if let walker = FileManager.default.enumerator(at: dir, includingPropertiesForKeys: keys) {
            for case let url as URL in walker {
                let values = try? url.resourceValues(forKeys: Set(keys))
                if values?.isRegularFile == true { total += Int64(values?.fileSize ?? 0) }
            }
        }
        return total
    }

    func update(_ id: Int, _ change: @escaping (inout Item) -> Void) {
        DispatchQueue.main.async {
            guard let i = self.items.firstIndex(where: { $0.id == id }) else { return }
            let wasRunning = self.items[i].status == .running
            change(&self.items[i])
            // Al terminar, fallar o pausarse una descarga queda un cupo para la siguiente en espera.
            if wasRunning && self.items[i].status != .running { self.pump() }
        }
    }

    static func uniqueDestination(for name: String) -> URL {
        let clean = name.replacingOccurrences(of: "/", with: "_")
        var dest = downloadsDir.appendingPathComponent(clean)
        let base = (clean as NSString).deletingPathExtension
        let ext = (clean as NSString).pathExtension
        var n = 1
        while FileManager.default.fileExists(atPath: dest.path) {
            let candidate = ext.isEmpty ? "\(base) (\(n))" : "\(base) (\(n)).\(ext)"
            dest = downloadsDir.appendingPathComponent(candidate)
            n += 1
        }
        return dest
    }

    // MARK: Fotos

    enum PhotosError: LocalizedError {
        case denied, unsupported
        var errorDescription: String? {
            switch self {
            case .denied: return L("Sin permiso para agregar a Fotos (Ajustes › T-Box › Fotos).")
            case .unsupported: return L("Formato no compatible con Fotos.")
            }
        }
    }

    /// Guarda una foto o video en la app Fotos (pide solo permiso de "agregar").
    static func saveToPhotos(_ url: URL, completion: @escaping (Result<Void, Error>) -> Void) {
        let ext = url.pathExtension
        guard MediaKind.canSaveToPhotos(ext) else { completion(.failure(PhotosError.unsupported)); return }
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
            guard status == .authorized || status == .limited else {
                completion(.failure(PhotosError.denied)); return
            }
            PHPhotoLibrary.shared().performChanges({
                if MediaKind.isPhoto(ext) {
                    PHAssetChangeRequest.creationRequestForAssetFromImage(atFileURL: url)
                } else {
                    PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: url)
                }
            }) { ok, error in
                if ok { completion(.success(())) }
                else { completion(.failure(error ?? PhotosError.unsupported)) }
            }
        }
    }

    // MARK: URLSessionDownloadDelegate

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        if let part = TurboStore.parse(downloadTask.taskDescription) {
            turboProgress(part.jobID, part.index, totalBytesWritten)
            return
        }
        let id = itemID(session, downloadTask)
        // Primer aviso de una descarga simple: si el archivo no cabe, se corta ahora y no al final.
        if totalBytesWritten == bytesWritten, totalBytesExpectedToWrite > 0,
           let free = Disk.free, free < totalBytesExpectedToWrite - totalBytesWritten {
            let message = Disk.message(needed: totalBytesExpectedToWrite, free: free)
            Diagnostics.log("DOWNLOAD no space: \(message)")
            downloadTask.cancel()
            update(id) { $0.status = .failed(message); $0.task = nil }
            return
        }
        update(id) { item in
            Self.applyProgress(&item, received: totalBytesWritten, expected: totalBytesExpectedToWrite)
        }
    }

    /// Avance y velocidad suavizada (muestras de al menos 1 s).
    static func applyProgress(_ item: inout Item, received: Int64, expected: Int64) {
        let now = Date()
        if let at = item.sampleAt {
            let dt = now.timeIntervalSince(at)
            if dt >= 1, received >= item.sampleBytes {
                let v = Double(received - item.sampleBytes) / dt
                // Tras una pausa larga (app dormida) se toma la medición tal cual.
                item.speed = item.speed > 0 && dt < 10 ? item.speed * 0.7 + v * 0.3 : v
                item.sampleBytes = received
                item.sampleAt = now
            }
        } else {
            item.sampleBytes = received
            item.sampleAt = now
        }
        item.received = received
        item.expected = expected
        item.progress = expected > 0 ? Double(received) / Double(expected) : 0
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        // El archivo temporal se borra al salir de este método: hay que moverlo aquí mismo.
        if let part = TurboStore.parse(downloadTask.taskDescription) {
            turboPartFinished(part.jobID, part.index, taskID: downloadTask.taskIdentifier,
                              location: location, response: downloadTask.response)
            return
        }
        let status = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 200
        let info = Self.parse(downloadTask.taskDescription ?? downloadTask.response?.suggestedFilename)
        let id = itemID(session, downloadTask)
        ensureItem(id, name: info.name, toPhotos: info.toPhotos)
        guard (200..<300).contains(status) else {
            Diagnostics.log("DOWNLOAD HTTP \(status) \(downloadTask.taskDescription ?? "")")
            let expired = [401, 403, 404, 410].contains(status)
            update(id) {
                $0.status = .failed(expired && $0.source != nil
                                    ? L("El enlace venció. Toca para pedir uno nuevo.") : "HTTP \(status)")
                $0.task = nil
            }
            return
        }
        let size = (try? FileManager.default.attributesOfItem(atPath: location.path)[.size] as? Int64) ?? nil
        if let size, let expected = DownloadRules.announcedSize(downloadTask.response), size < expected {
            Diagnostics.log("DOWNLOAD incomplete: \(size) of \(expected) bytes")
            update(id) { $0.status = .failed(L("La descarga llegó incompleta. Toca para reintentar.")); $0.task = nil }
            return
        }
        let dest = Self.uniqueDestination(for: info.name)
        do {
            try FileManager.default.moveItem(at: location, to: dest)
        } catch {
            Diagnostics.log("DOWNLOAD move failed \(info.name): \(Self.describe(error))")
            update(id) { $0.status = .failed(error.localizedDescription) }
            return
        }
        finalize(dest, name: info.name, toPhotos: info.toPhotos, id: id)
    }

    /// Después de tener el archivo completo: a Fotos, o descomprimir y llevar a la carpeta elegida.
    func finalize(_ dest: URL, name: String, toPhotos: Bool, id: Int) {
        let info = (name: name, toPhotos: toPhotos)
        // Para saber si las descargas terminan con la app cerrada (sin nombres: el registro se comparte en reportes).
        let size = (try? dest.resourceValues(forKeys: [.fileSizeKey]).fileSize).map { Int64($0) } ?? 0
        DispatchQueue.main.async { [weak self] in
            if self?.appIsAway == true {
                Diagnostics.log("DOWNLOAD finished with the app in the background (\(Fmt.bytes(size)))")
            }
        }
        update(id) { $0.progress = 1; $0.received = $0.expected }
        if info.toPhotos {
            Self.saveToPhotos(dest) { [weak self] result in
                switch result {
                case .success:
                    try? FileManager.default.removeItem(at: dest)   // ya quedó en Fotos; no duplicar espacio
                    self?.update(id) { $0.status = .savedToPhotos }
                    self?.announceFinished(id)
                    Notifier.announce(L("Guardado en Fotos"), detail: info.name, id: "dl-\(id)")
                case .failure(let err):
                    self?.update(id) { $0.status = .failed(L("Quedó en Archivos, pero no en Fotos: ") + err.localizedDescription) }
                }
                self?.reloadLocalFiles()
            }
            return
        }
        // Descomprimir (si está activado), fuera del hilo de la sesión.
        DispatchQueue.global(qos: .utility).async { [weak self] in
            guard let self else { return }
            if AppSettings.unzipAfterDownload, dest.pathExtension.lowercased() == "zip" {
                do {
                    _ = try Self.unzip(dest)
                    try? FileManager.default.removeItem(at: dest)
                } catch {
                    self.unzipFailed(id, name: info.name, error: error)
                    return
                }
            }
            self.update(id) { $0.status = .done }
            self.announceFinished(id)
            UserDefaults.standard.set(UserDefaults.standard.integer(forKey: "support.completed") + 1, forKey: "support.completed")
            self.reloadLocalFiles()
            Notifier.announce(L("Descarga terminada"), detail: info.name, id: "dl-\(id)")
        }
    }

    // MARK: Descompresión

    /// El .zip llegó, pero no se pudo descomprimir: se dice, y no se borra de TorBox. La descarga automática
    /// la da por atendida, para no bajar una y otra vez el mismo archivo.
    private func unzipFailed(_ id: Int, name: String, error: Error) {
        let message = L("El .zip quedó en Archivos, pero no se pudo descomprimir: ") + error.localizedDescription
        DispatchQueue.main.async { AutoDownload.settle(self.items.first { $0.id == id }?.source) }
        update(id) { $0.status = .failed(message) }
        reloadLocalFiles()
        Notifier.announce(L("No se pudo descomprimir"), detail: name, id: "dl-\(id)", isError: true)
    }

    /// Descomprime un .zip en una carpeta con su mismo nombre, junto al archivo.
    static func unzip(_ zip: URL) throws -> URL {
        var folder = zip.deletingPathExtension()
        var n = 1
        while FileManager.default.fileExists(atPath: folder.path) {
            folder = zip.deletingLastPathComponent().appendingPathComponent(zip.deletingPathExtension().lastPathComponent + " (\(n))")
            n += 1
        }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        do {
            try FileManager.default.unzipItem(at: zip, to: folder)
        } catch {
            try? FileManager.default.removeItem(at: folder)
            Diagnostics.log("UNZIP failed: \(error.localizedDescription)")
            throw error
        }
        return folder
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error else { return }
        let ns = error as NSError
        if ns.code == NSURLErrorCancelled {
            let bySystem = ns.userInfo[NSURLErrorBackgroundTaskCancelledReasonKey] != nil
            if let part = TurboStore.parse(task.taskDescription) {
                // Un tramo que canceló iOS vuelve a la fila de pendientes de su descarga.
                if bySystem { turboPartCancelled(part.jobID, part.index, taskID: task.taskIdentifier) }
                return
            }
            // Cancelada por iOS o al cerrar la app desde el selector (no por el usuario):
            // se deja a la vista, lista para reintentar.
            if bySystem {
                let id = itemID(session, task)
                let info = Self.parse(task.taskDescription)
                let resume = ns.userInfo[NSURLSessionDownloadTaskResumeData] as? Data
                Diagnostics.log("DOWNLOAD interrupted \(info.name), resume data: \(resume != nil)")
                ensureItem(id, name: info.name, toPhotos: info.toPhotos)
                update(id) {
                    $0.status = .failed(L("Se interrumpió al cerrar la app. Toca para reintentar."))
                    $0.resumeData = resume
                    $0.task = nil
                }
            }
            return
        }
        if let part = TurboStore.parse(task.taskDescription) {
            turboPartFailed(part.jobID, part.index, taskID: task.taskIdentifier, error: error)
            return
        }
        let old = itemID(session, task)
        Diagnostics.log("DOWNLOAD error \(task.taskDescription ?? "") [\(session === foregroundSession ? "normal" : "background")]: \(Self.describe(error))")
        let isFileError = ns.domain == NSURLErrorDomain && Self.fallbackCodes.contains(ns.code)
        let remaining = max(task.countOfBytesExpectedToReceive - task.countOfBytesReceived, 0)
        let free = Disk.free
        let isFull = isFileError && DownloadRules.isOutOfSpace(error, remaining: remaining, free: free)
        // Plan B: si iOS no pudo crear el archivo en la sesión de fondo, se repite como descarga normal.
        // Sin espacio fallaría igual: ahí se avisa y no se cambia de vía.
        if session !== foregroundSession, isFileError, !isFull,
           let url = task.originalRequest?.url {
            Self.useForeground = true
            Diagnostics.log("DOWNLOAD retrying as normal download")
            let retry = foregroundSession.downloadTask(with: Self.request(url))
            retry.taskDescription = task.taskDescription
            let newID = itemID(foregroundSession, retry)
            DispatchQueue.main.async {
                var paused = false
                if let i = self.items.firstIndex(where: { $0.id == old }) {
                    paused = self.items[i].status == .paused
                    self.items[i].id = newID
                    self.items[i].task = retry
                    if !paused { self.items[i].status = .running }
                    self.items[i].progress = 0
                }
                retry.resume()
                if paused { retry.suspend() }
            }
            return
        }
        let info = Self.parse(task.taskDescription)
        let resume = ns.userInfo[NSURLSessionDownloadTaskResumeData] as? Data
        let message = isFull ? Disk.message(needed: remaining + Disk.margin, free: free ?? 0) : error.localizedDescription
        ensureItem(old, name: info.name, toPhotos: info.toPhotos)
        update(old) {
            $0.status = .failed(message)
            $0.resumeData = resume
            $0.task = nil
        }
    }

    /// Todo el detalle de un error, para el diagnóstico: dominio, código, ruta y error interno.
    static func describe(_ error: Error) -> String {
        let ns = error as NSError
        var parts = ["\(ns.localizedDescription) (\(ns.domain) \(ns.code))"]
        if let p = ns.userInfo[NSFilePathErrorKey] { parts.append("path=\(p)") }
        // Solo el dominio del enlace: la URL completa puede llevar tokens.
        if let u = ns.userInfo[NSURLErrorFailingURLErrorKey] as? URL, let host = u.host { parts.append("host=\(host)") }
        var inner = ns.userInfo[NSUnderlyingErrorKey] as? NSError
        var depth = 0
        while let e = inner, depth < 3 {
            parts.append("underlying: \(e.localizedDescription) (\(e.domain) \(e.code))")
            if let p = e.userInfo[NSFilePathErrorKey] { parts.append("path=\(p)") }
            inner = e.userInfo[NSUnderlyingErrorKey] as? NSError
            depth += 1
        }
        return parts.joined(separator: " | ")
    }

    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        DispatchQueue.main.async {
            self.backgroundCompletion?()
            self.backgroundCompletion = nil
        }
    }
}
