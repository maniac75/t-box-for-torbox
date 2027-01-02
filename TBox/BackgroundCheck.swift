import Foundation
import BackgroundTasks
import UIKit

/// Revisión periódica en segundo plano: avisa cuando algo terminó en TorBox con la app cerrada
/// y parte las descargas de lo etiquetado para el iPhone.
/// iOS decide cuándo ejecutarla (a veces cada 15 minutos, a veces cada varias horas).
enum BackgroundCheck {
    static let identifier = "io.github.maniac75.tbox.refresh"

    static func register() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: nil) { task in
            guard let task = task as? BGAppRefreshTask else { return }
            schedule()
            let work = Task {
                await run()
                task.setTaskCompleted(success: true)
            }
            task.expirationHandler = {
                Diagnostics.log("BG check cut short by iOS")
                work.cancel()
            }
        }
    }

    /// Compara la página de estado con lo último avisado y notifica caídas nuevas o la vuelta a la normalidad.
    static func checkOutages() async {
        guard let page = await StatusPage.fetch() else { return }
        let notified = ServerPrefs.notifiedOutages, server = ServerPrefs.accountCDN
        let statuses = Dictionary(page.resources.map { ($0.name, $0.status.rawValue) },
                                  uniquingKeysWith: { $0 == StatusLevel.operational.rawValue ? $1 : $0 })
        // Una caída avisada sigue pendiente hasta que la página confirme que volvió.
        let check = ServerPrefs.checkNotified(notified, statuses: statuses, accountCDN: server)
        let now = Set(ServiceSummary.outages(page, accountCDN: server) + check.pending).sorted()
        let names = { (list: [String]) in
            ServiceSummary.list(list.map { name in
                page.resources.first { $0.name == name }?.displayName ?? name
            })
        }
        switch ServiceSummary.change(previous: notified, now: now) {
        case .down(let fresh):
            Notifier.post(L("TorBox reporta una caída"), detail: names(fresh), id: "status-down-\(fresh.joined())")
            Diagnostics.log("STATUS outage notified: \(fresh.joined(separator: ", "))")
            ServerPrefs.notifiedOutages = now
        case .back:
            if check.recovered {
                Notifier.post(L("TorBox volvió a funcionar"), detail: nil, id: "status-back")
                Diagnostics.log("STATUS back to normal notified")
            } else {
                Diagnostics.log("STATUS outage no longer followed: \(notified.joined(separator: ", "))")
            }
            ServerPrefs.notifiedOutages = []
        case .none:
            // Si algo avisado se arregló pero queda otra caída ya avisada, se actualiza sin notificar.
            if !now.isEmpty { ServerPrefs.notifiedOutages = now }
        }
    }

    static func schedule() {
        let request = BGAppRefreshTaskRequest(identifier: identifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
        do {
            try BGTaskScheduler.shared.submit(request)
        } catch {
            Diagnostics.logOnce("bg.schedule", "BG check could not be scheduled: \(error.localizedDescription)")
        }
    }

    private static let runsKey = "bg.runs", lastRunKey = "bg.lastRun"

    /// Resumen para el encabezado del diagnóstico: si iOS deja revisar en segundo plano y cuándo lo hizo.
    @MainActor
    static var summary: String {
        let status: String
        switch UIApplication.shared.backgroundRefreshStatus {
        case .available: status = "on"
        case .denied: status = "off (turned off in Settings)"
        case .restricted: status = "restricted"
        @unknown default: status = "unknown"
        }
        let store = UserDefaults.standard
        let runs = store.integer(forKey: runsKey)
        let last = (store.object(forKey: lastRunKey) as? Date).map { ISO8601DateFormatter().string(from: $0) } ?? "never"
        return "Background refresh: \(status) · auto-download: \(AppSettings.autoDownloadTagged ? "on" : "off") · outage alerts: \(AppSettings.outageAlerts ? "on" : "off") · checks run: \(runs), last: \(last)"
    }

    static func run() async {
        if Notifier.enabled && AppSettings.outageAlerts { await checkOutages() }
        guard Notifier.enabled || AppSettings.autoDownloadTagged,
              let key = Keychain.load(account: AppState.keyAccount), !key.isEmpty else { return }
        let store = UserDefaults.standard
        store.set(store.integer(forKey: runsKey) + 1, forKey: runsKey)
        store.set(Date(), forKey: lastRunKey)
        let api = TorBoxAPI(apiKey: key)
        // Primero lo etiquetado «iphone», con una consulta liviana: las descargas parten antes de que iOS
        // vuelva a dormir la app. La biblioteca completa se pide solo para los avisos de «Listo en TorBox»
        // o si la consulta liviana falló.
        var quickStarted: Int?
        if AppSettings.autoDownloadTagged {
            quickStarted = await AutoDownload.quickCheck(api: api)
            if let n = quickStarted, n > 0 { Diagnostics.log("BG check (quick): started \(n) download(s) to the iPhone") }
        }
        if let n = quickStarted, !Notifier.enabled {
            if n == 0 { Diagnostics.logOnce("bg.waiting", "BG check (quick): nothing new for the iPhone") }
            if n > 0 { try? await Task.sleep(nanoseconds: 8_000_000_000) }
            return
        }
        var items: [Torrent] = []
        var kinds: Set<ItemKind> = []
        for kind in ItemKind.allCases {
            if let list = try? await api.items(kind) {
                items += list
                kinds.insert(kind)
            }
        }
        guard !kinds.isEmpty else {
            Diagnostics.log("BG check: TorBox did not answer")
            return
        }
        if Notifier.enabled {
            var tracker = ReadyTracker()
            for item in tracker.process(items, kinds: kinds) {
                Notifier.post(L("Listo en TorBox"), detail: item.name, id: "ready-\(item.kind.rawValue)-\(item.id)",
                                ready: ItemRef(kind: item.kind, id: item.id))
            }
        }
        let list = items, complete = kinds
        let started = await MainActor.run { AutoDownload.run(list, complete: complete) } + (quickStarted ?? 0)
        if AppSettings.autoDownloadTagged {
            let waiting = list.filter { $0.isTaggedForPhone && $0.isInProgress }.count
            if started > 0 {
                Diagnostics.log("BG check: started \(started) download(s) to the iPhone")
            } else {
                // Sin novedades: se anota solo si cambió, para no llenar el registro.
                Diagnostics.logOnce("bg.waiting", "BG check: nothing new for the iPhone, \(waiting) tagged still in TorBox")
            }
        }
        // Una descarga recién pedida todavía tiene que conseguir su enlace y crear sus tareas:
        // se le dan unos segundos antes de que iOS vuelva a dormir la app.
        if started > 0 { try? await Task.sleep(nanoseconds: 8_000_000_000) }
    }
}
