import Foundation
import UIKit

// MARK: - Medir el archivo antes de bajarlo

extension TurboStore {
    /// Pide el primer byte para saber el tamaño y si el servidor acepta tramos.
    /// Devuelve la URL final (tras redirecciones), el tamaño total y si acepta tramos.
    static func probe(_ url: URL) async -> (url: URL, total: Int64, acceptsParts: Bool)? {
        var req = DownloadManager.request(url)
        req.setValue("bytes=0-0", forHTTPHeaderField: "Range")
        req.timeoutInterval = 20
        do {
            // Solo interesan las cabeceras: un servidor que no acepta tramos manda el archivo entero.
            let (bytes, resp) = try await URLSession.shared.bytes(for: req)
            bytes.task.cancel()
            guard let http = resp as? HTTPURLResponse, let total = DownloadRules.announcedSize(http) else {
                Diagnostics.log("DOWNLOAD size check: no size (HTTP \((resp as? HTTPURLResponse)?.statusCode ?? 0))")
                return nil
            }
            return (http.url ?? url, total, http.statusCode == 206)
        } catch {
            Diagnostics.log("DOWNLOAD size check failed: \(error.localizedDescription)")
            return nil
        }
    }
}

// MARK: - Descarga en partes dentro del gestor

extension DownloadManager {
    private static var turboCounter = 2_000_000
    /// Códigos con los que TorBox rechaza un enlace vencido.
    private static let expiredCodes: Set<Int> = [401, 403, 404, 410]

    /// Ids propios para descargas en partes (no chocan con los de las sesiones).
    func nextTurboID() -> Int {
        DownloadManager.turboCounter += 1
        return DownloadManager.turboCounter
    }

    private func turboSession(_ job: TurboJob) -> URLSession { job.foreground ? foregroundSession : session }

    /// Crea la tarea de un tramo y devuelve su id.
    private func launchPart(_ job: TurboJob, _ i: Int) -> Int {
        var req = DownloadManager.request(job.url)
        req.setValue("bytes=\(job.starts[i])-\(job.ends[i])", forHTTPHeaderField: "Range")
        let task = turboSession(job).downloadTask(with: req)
        task.taskDescription = TurboStore.describe(job.jobID, i)
        task.resume()
        return task.taskIdentifier
    }

    /// Debe llamarse en el hilo principal.
    func startTurbo(_ job: TurboJob) {
        turboJobs[job.jobID] = job
        TurboStore.save(turboJobs)
        if let i = items.firstIndex(where: { $0.id == job.itemID }) {
            items[i].expected = job.total
            items[i].url = job.original
        }
        Diagnostics.log("DOWNLOAD multipart \(job.partCount) parts, \(job.lanes) at a time, \(Fmt.bytes(job.total))")
        pumpTurbo(job.jobID)
    }

    /// Lanza tramos pendientes hasta llenar los cupos. Hilo principal.
    /// Con la app a la vista van pocos a la vez, para que un corte pierda poco. Cuando la app deja de estar
    /// a la vista se entregan todos a iOS, que los sigue bajando sin la app.
    func pumpTurbo(_ jobID: String) {
        guard var job = turboJobs[jobID], job.paused != true, !job.refreshing else { return }
        let limit = (!job.foreground && appIsAway) ? job.partCount : job.lanes
        let next = job.nextParts(limit: limit)
        guard !next.isEmpty else { return }
        // El enlace de TorBox dura 3 horas: pasado el margen se pide otro antes de lanzar más tramos.
        if let at = job.linkedAt, Date().timeIntervalSince(at) > Self.linkLifetime,
           job.source != nil, Self.linkProvider != nil {
            refreshTurboLink(jobID)
            return
        }
        for i in next { job.flying[i] = launchPart(job, i) }
        turboJobs[jobID] = job
    }

    /// La app deja de estar a la vista: los tramos que faltan se entregan a iOS ahora, porque las tareas
    /// creadas con la app ya en segundo plano iOS las atrasa a su gusto.
    func appWillLeave() {
        appIsAway = true
        for id in Array(turboJobs.keys) { pumpTurbo(id) }
    }

    /// Sigue si la app está a la vista, para decidir cuántos tramos se entregan a iOS de una vez.
    /// Hilo principal, una sola vez al iniciar.
    func watchAppState() {
        appIsAway = UIApplication.shared.applicationState == .background
        let center = NotificationCenter.default
        _ = center.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            self?.appWillLeave()
        }
        _ = center.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            self?.appIsAway = false
        }
    }

    func turboProgress(_ jobID: String, _ index: Int, _ written: Int64) {
        DispatchQueue.main.async {
            guard var job = self.turboJobs[jobID], index < job.partCount, !job.done[index] else { return }
            job.received[index] = written
            self.turboJobs[jobID] = job
            let total = job.receivedTotal
            if let i = self.items.firstIndex(where: { $0.id == job.itemID }) {
                Self.applyProgress(&self.items[i], received: total, expected: job.total)
            }
        }
    }

    /// Se llama en el hilo de la sesión: el archivo temporal se mueve aquí mismo.
    func turboPartFinished(_ jobID: String, _ index: Int, taskID: Int, location: URL, response: URLResponse?) {
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 206 else {
            Diagnostics.log("DOWNLOAD multipart part \(index) HTTP \(status)")
            DispatchQueue.main.async { self.turboPartRejected(jobID, index, taskID: taskID, status: status) }
            return
        }
        // Primero a un nombre provisorio: solo reemplaza al tramo si resulta estar completo.
        let staged = TurboStore.dir(jobID).appendingPathComponent("\(index).part.\(taskID)")
        try? FileManager.default.removeItem(at: staged)
        do {
            try FileManager.default.moveItem(at: location, to: staged)
        } catch {
            Diagnostics.log("DOWNLOAD multipart move failed: \(Self.describe(error))")
            DispatchQueue.main.async { self.fallBackToSingle(jobID) }
            return
        }
        let size = (try? FileManager.default.attributesOfItem(atPath: staged.path)[.size] as? Int64) ?? -1
        DispatchQueue.main.async {
            guard var job = self.turboJobs[jobID], index < job.partCount else {
                try? FileManager.default.removeItem(at: staged)   // trabajo cancelado
                return
            }
            if job.done[index] {
                // El tramo llegó dos veces: el segundo sobra, pero su cupo se libera.
                try? FileManager.default.removeItem(at: staged)
                if job.flying[index] == taskID {
                    job.flying[index] = nil
                    self.turboJobs[jobID] = job
                    self.pumpTurbo(jobID)
                }
                return
            }
            guard size == job.size(index) else {
                try? FileManager.default.removeItem(at: staged)
                Diagnostics.log("DOWNLOAD multipart part \(index) is \(size) bytes, expected \(job.size(index))")
                self.retryPart(jobID, index, message: L("El archivo unido quedó incompleto. Reintenta la descarga."))
                return
            }
            let dest = TurboStore.partURL(jobID, index)
            try? FileManager.default.removeItem(at: dest)
            do {
                try FileManager.default.moveItem(at: staged, to: dest)
            } catch {
                Diagnostics.log("DOWNLOAD multipart move failed: \(Self.describe(error))")
                self.fallBackToSingle(jobID)
                return
            }
            job.done[index] = true
            job.received[index] = job.size(index)
            job.flying[index] = nil
            job.cooling.remove(index)
            self.turboJobs[jobID] = job
            TurboStore.save(self.turboJobs)
            if let i = self.items.firstIndex(where: { $0.id == job.itemID }) {
                Self.applyProgress(&self.items[i], received: job.receivedTotal, expected: job.total)
            }
            if job.done.allSatisfy({ $0 }) { self.mergeTurbo(jobID) } else { self.pumpTurbo(jobID) }
        }
    }

    /// El servidor respondió algo distinto de un tramo. Hilo principal.
    private func turboPartRejected(_ jobID: String, _ index: Int, taskID: Int, status: Int) {
        guard let job = turboJobs[jobID], index < job.partCount, !job.done[index],
              job.flying[index] == taskID else { return }
        if status == 200 {
            // Mandó el archivo entero: no acepta tramos. Se sigue con una sola conexión.
            Diagnostics.log("DOWNLOAD multipart not supported by the server; falling back to single")
            fallBackToSingle(jobID)
            return
        }
        if Self.expiredCodes.contains(status), job.source != nil, Self.linkProvider != nil {
            // El enlace venció a mitad de camino. Si se acaba de renovar, este tramo venía con el anterior:
            // basta lanzarlo de nuevo.
            let justRenewed = job.linkedAt.map { Date().timeIntervalSince($0) < 120 } ?? false
            if !justRenewed {
                var j = job
                j.flying[index] = nil
                j.received[index] = 0
                turboJobs[jobID] = j
                refreshTurboLink(jobID)
                return
            }
        }
        retryPart(jobID, index, message: "HTTP \(status)")
    }

    /// Un tramo falló por la red. Se llama en el hilo de la sesión.
    func turboPartFailed(_ jobID: String, _ index: Int, taskID: Int, error: Error) {
        let ns = error as NSError
        Diagnostics.log("DOWNLOAD multipart part \(index) error: \(Self.describe(error))")
        DispatchQueue.main.async {
            guard let job = self.turboJobs[jobID], index < job.partCount, !job.done[index],
                  job.flying[index] == taskID else { return }
            // iOS no pudo crear el archivo en la sesión de fondo: se sigue por la vía normal, en una sola conexión.
            if ns.domain == NSURLErrorDomain, [NSURLErrorCannotCreateFile, NSURLErrorCannotOpenFile,
                                                NSURLErrorCannotWriteToFile, NSURLErrorCannotMoveFile].contains(ns.code) {
                // Por falta de espacio fallaría igual: se detiene con lo bajado y no se cambia de vía.
                let remaining = job.total - job.receivedTotal, free = Disk.free
                if DownloadRules.isOutOfSpace(error, remaining: remaining, free: free) {
                    self.failTurbo(jobID, message: Disk.message(needed: remaining + Disk.margin, free: free ?? 0))
                    return
                }
                Self.useForeground = true
                self.fallBackToSingle(jobID)
                return
            }
            self.retryPart(jobID, index, message: error.localizedDescription)
        }
    }

    /// iOS canceló un tramo por su cuenta (no la app ni el usuario): vuelve a la fila de pendientes.
    /// Se llama en el hilo de la sesión.
    func turboPartCancelled(_ jobID: String, _ index: Int, taskID: Int) {
        DispatchQueue.main.async {
            guard var job = self.turboJobs[jobID], index < job.partCount, !job.done[index],
                  job.flying[index] == taskID else { return }
            Diagnostics.log("DOWNLOAD multipart part \(index) cancelled by iOS")
            job.flying[index] = nil
            job.received[index] = 0
            self.turboJobs[jobID] = job
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self.pumpTurbo(jobID) }
        }
    }

    /// Reintenta un tramo tras una espera corta. Al tercer fallo la descarga se detiene, sin perder lo bajado.
    /// Hilo principal.
    private func retryPart(_ jobID: String, _ index: Int, message: String) {
        guard var job = turboJobs[jobID], index < job.partCount, !job.done[index] else { return }
        job.flying[index] = nil
        job.received[index] = 0
        guard job.retries[index] < 3 else {
            turboJobs[jobID] = job
            failTurbo(jobID, message: message)
            return
        }
        job.retries[index] += 1
        job.cooling.insert(index)
        turboJobs[jobID] = job
        TurboStore.save(turboJobs)
        let delay = Double(job.retries[index]) * 2
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            guard var j = self.turboJobs[jobID] else { return }
            j.cooling.remove(index)
            self.turboJobs[jobID] = j
            self.pumpTurbo(jobID)
        }
    }

    /// Detiene una descarga en partes que no pudo seguir. Los tramos terminados se conservan:
    /// al reintentar solo se piden los que faltan. Hilo principal.
    private func failTurbo(_ jobID: String, message: String) {
        guard var job = turboJobs[jobID] else { return }
        Diagnostics.log("DOWNLOAD multipart stopped: \(message)")
        job.paused = true
        job.stopped = message
        job.refreshing = false
        job.merging = false
        job.flying = [:]
        job.cooling = []
        job.retries = Array(repeating: 0, count: job.partCount)
        job.received = Array(repeating: 0, count: job.partCount)
        turboJobs[jobID] = job
        TurboStore.save(turboJobs)
        turboSession(job).getAllTasks { tasks in
            tasks.filter { TurboStore.parse($0.taskDescription)?.jobID == jobID }.forEach { $0.cancel() }
        }
        update(job.itemID) {
            $0.status = .failed(message)
            $0.speed = 0
            $0.sampleAt = nil
        }
    }

    /// Pide a TorBox un enlace nuevo para el mismo archivo y sigue con los tramos que faltan. Hilo principal.
    private func refreshTurboLink(_ jobID: String) {
        guard var job = turboJobs[jobID], !job.refreshing else { return }
        guard let source = job.source, let provider = Self.linkProvider else {
            failTurbo(jobID, message: L("El enlace venció. Toca para pedir uno nuevo."))
            return
        }
        job.refreshing = true
        turboJobs[jobID] = job
        Diagnostics.log("DOWNLOAD multipart asking TorBox for a fresh link")
        let total = job.total
        Task {
            var fresh: (url: URL, total: Int64, acceptsParts: Bool)?
            var problem = L("El servidor de descarga no respondió. Toca para reintentar.")
            do {
                let link = try await provider(source)
                fresh = await TurboStore.probe(link)
            } catch {
                problem = error.localizedDescription
            }
            if let fresh, fresh.total != total {
                problem = L("El archivo cambió en TorBox. Quita esta descarga y bájalo de nuevo.")
            }
            let found = fresh, message = problem
            await MainActor.run {
                guard var j = self.turboJobs[jobID] else { return }
                j.refreshing = false
                guard let found, found.acceptsParts, found.total == total else {
                    self.turboJobs[jobID] = j
                    self.failTurbo(jobID, message: message)
                    return
                }
                j.url = found.url
                j.linkedAt = Date()
                self.turboJobs[jobID] = j
                TurboStore.save(self.turboJobs)
                self.pumpTurbo(jobID)
            }
        }
    }

    /// Cancela los tramos y repite la descarga como una sola, conservando la fila.
    private func fallBackToSingle(_ jobID: String) {
        guard let job = turboJobs[jobID] else { return }
        dropTurbo(jobID)
        items.removeAll { $0.id == job.itemID }
        startSingle(url: job.original, filename: job.name, saveToPhotos: job.toPhotos, source: job.source,
                    paused: job.paused == true && job.stopped == nil)
    }

    /// Suspende o reanuda todos los tramos de un trabajo. Al reanudar sigue con los que faltan.
    func setTurboPaused(_ jobID: String, _ paused: Bool) {
        guard var job = turboJobs[jobID] else { return }
        job.paused = paused
        job.stopped = nil
        turboJobs[jobID] = job
        TurboStore.save(turboJobs)
        turboSession(job).getAllTasks { tasks in
            let mine = tasks.filter { TurboStore.parse($0.taskDescription)?.jobID == jobID }
            if paused {
                mine.forEach { $0.suspend() }
                return
            }
            var live: [Int: Int] = [:]
            for t in mine where t.state == .running || t.state == .suspended {
                if let i = TurboStore.parse(t.taskDescription)?.index { live[i] = t.taskIdentifier }
                t.resume()
            }
            DispatchQueue.main.async {
                guard var j = self.turboJobs[jobID] else { return }
                j.flying = live
                self.turboJobs[jobID] = j
                // Si ya estaban todos los tramos, lo que faltó fue unirlos.
                if j.done.allSatisfy({ $0 }) { self.mergeTurbo(jobID) } else { self.pumpTurbo(jobID) }
            }
        }
    }

    /// true si esta fila es una descarga en partes que se detuvo con lo bajado guardado.
    func hasTurboJob(_ itemID: Int) -> Bool {
        turboJobs.values.contains { $0.itemID == itemID }
    }

    /// Cancela las tareas de un trabajo y borra sus tramos.
    func dropTurbo(_ jobID: String) {
        turboJobs[jobID] = nil
        TurboStore.save(turboJobs)
        for s in [session, foregroundSession] {
            s.getAllTasks { tasks in
                tasks.filter { TurboStore.parse($0.taskDescription)?.jobID == jobID }.forEach { $0.cancel() }
            }
        }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 1) { TurboStore.remove(jobID) }
    }

    /// Une los tramos. El trabajo se olvida recién cuando el archivo quedó completo: si la app se cierra antes,
    /// al abrirla sigue uniendo. Hilo principal.
    private func mergeTurbo(_ jobID: String) {
        guard var job = turboJobs[jobID], !job.merging else { return }
        job.merging = true
        turboJobs[jobID] = job
        let name = job.name, work = job
        // Unir 1 GB toma un par de segundos: se pide tiempo por si la app está en segundo plano.
        var bg = UIBackgroundTaskIdentifier.invalid
        bg = UIApplication.shared.beginBackgroundTask(withName: "merge") {
            UIApplication.shared.endBackgroundTask(bg)
            bg = .invalid
        }
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try TurboStore.merge(work, into: Self.uniqueDestination(for: name)) }
            DispatchQueue.main.async {
                self.mergeEnded(jobID, result)
                if bg != .invalid { UIApplication.shared.endBackgroundTask(bg) }
            }
        }
    }

    private func mergeEnded(_ jobID: String, _ result: Result<URL, Error>) {
        guard let job = turboJobs[jobID] else {
            // La cancelaron mientras se unía.
            if case .success(let dest) = result { try? FileManager.default.removeItem(at: dest) }
            TurboStore.remove(jobID)
            return
        }
        if case .failure(let error) = result {
            Diagnostics.log("DOWNLOAD multipart merge failed: \(Self.describe(error))")
            // Sin espacio o sin poder escribir, los tramos siguen ahí: al reintentar solo se vuelve a unir.
            guard TurboStore.isIncomplete(error) else {
                failTurbo(jobID, message: error.localizedDescription)
                return
            }
        }
        turboJobs[jobID] = nil
        TurboStore.save(turboJobs)
        TurboStore.remove(jobID)
        switch result {
        case .success(let dest): finalize(dest, name: job.name, toPhotos: job.toPhotos, id: job.itemID)
        case .failure(let error): update(job.itemID) { $0.status = .failed(error.localizedDescription) }
        }
    }

    /// Al abrir la app: vuelve a mostrar los trabajos guardados y sigue con los tramos que faltan.
    /// `live` son las tareas que siguieron vivas en la sesión de fondo: "trabajo::tramo" → id de la tarea.
    func restoreTurbo(live: [String: Int]) {
        // Si el índice no se pudo leer, no se sabe de quién es cada tramo: no se borra ninguno.
        if !TurboStore.indexUnreadable { TurboStore.removeOrphans(keeping: Set(turboJobs.keys)) }
        for (id, var job) in turboJobs {
            let row = nextTurboID()
            job.itemID = row
            for i in 0..<job.partCount where !job.done[i] {
                if let taskID = live["\(id)::\(i)"] { job.flying[i] = taskID }
            }
            turboJobs[id] = job
            var item = Item(id: row, name: job.name, progress: 0, received: 0, expected: job.total,
                            status: job.stopped.map { .failed($0) } ?? (job.paused == true ? .paused : .running), toPhotos: job.toPhotos,
                            task: nil, url: job.original, source: job.source)
            Self.applyProgress(&item, received: job.receivedTotal, expected: job.total)
            items.insert(item, at: 0)
            if job.done.allSatisfy({ $0 }), job.stopped == nil {
                mergeTurbo(id)
                continue
            }
            pumpTurbo(id)
        }
        TurboStore.save(turboJobs)
    }
}
