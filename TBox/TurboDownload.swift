import Foundation
import UIKit

// MARK: - Medir el archivo antes de bajarlo

extension TurboStore {
    /// Pide el primer byte para saber el tamaño y si el servidor acepta tramos.
    /// Devuelve la URL final (tras redirecciones) y el tamaño total.
    static func probe(_ url: URL) async -> (URL, Int64)? {
        var req = DownloadManager.request(url)
        req.setValue("bytes=0-0", forHTTPHeaderField: "Range")
        req.timeoutInterval = 20
        guard let (_, resp) = try? await URLSession.shared.data(for: req),
              let http = resp as? HTTPURLResponse, http.statusCode == 206,
              let range = http.value(forHTTPHeaderField: "Content-Range"),
              let totalText = range.split(separator: "/").last,
              let total = Int64(totalText), total > 0 else { return nil }
        return (http.url ?? url, total)
    }
}

// MARK: - Descarga en partes dentro del gestor

extension DownloadManager {
    private static var turboCounter = 2_000_000

    /// Ids propios para descargas en partes (no chocan con los de las sesiones).
    func nextTurboID() -> Int {
        DownloadManager.turboCounter += 1
        return DownloadManager.turboCounter
    }

    private func turboSession(_ job: TurboJob) -> URLSession { job.foreground ? foregroundSession : session }

    private func launchPart(_ job: TurboJob, _ i: Int) {
        var req = DownloadManager.request(job.url)
        req.setValue("bytes=\(job.starts[i])-\(job.ends[i])", forHTTPHeaderField: "Range")
        let task = turboSession(job).downloadTask(with: req)
        task.taskDescription = TurboStore.describe(job.jobID, i)
        task.resume()
    }

    /// Debe llamarse en el hilo principal.
    func startTurbo(_ job: TurboJob) {
        turboJobs[job.jobID] = job
        TurboStore.save(turboJobs)
        if let i = items.firstIndex(where: { $0.id == job.itemID }) {
            items[i].expected = job.total
            items[i].url = job.original
        }
        Diagnostics.log("DOWNLOAD multipart x\(job.partCount) \(Fmt.bytes(job.total))")
        for i in 0..<job.partCount { launchPart(job, i) }
    }

    func turboProgress(_ jobID: String, _ index: Int, _ written: Int64) {
        DispatchQueue.main.async {
            guard var job = self.turboJobs[jobID], index < job.partCount else { return }
            job.received[index] = written
            self.turboJobs[jobID] = job
            let total = job.receivedTotal
            if let i = self.items.firstIndex(where: { $0.id == job.itemID }) {
                Self.applyProgress(&self.items[i], received: total, expected: job.total)
            }
        }
    }

    /// Se llama en el hilo de la sesión: el archivo temporal se mueve aquí mismo.
    func turboPartFinished(_ jobID: String, _ index: Int, location: URL, response: URLResponse?) {
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 206 else {
            // El servidor mandó el archivo entero (o un error): se sigue con una sola conexión.
            Diagnostics.log("DOWNLOAD multipart part HTTP \(status); falling back to single")
            DispatchQueue.main.async { self.fallBackToSingle(jobID) }
            return
        }
        let dest = TurboStore.partURL(jobID, index)
        try? FileManager.default.removeItem(at: dest)
        do {
            try FileManager.default.moveItem(at: location, to: dest)
        } catch {
            Diagnostics.log("DOWNLOAD multipart move failed: \(Self.describe(error))")
            DispatchQueue.main.async { self.fallBackToSingle(jobID) }
            return
        }
        DispatchQueue.main.async {
            guard var job = self.turboJobs[jobID], index < job.partCount else { return }
            job.done[index] = true
            job.received[index] = job.size(index)
            self.turboJobs[jobID] = job
            TurboStore.save(self.turboJobs)
            self.turboProgress(jobID, index, job.size(index))
            if job.done.allSatisfy({ $0 }) { self.mergeTurbo(job) }
        }
    }

    func turboPartFailed(_ jobID: String, _ index: Int, error: Error) {
        let ns = error as NSError
        if ns.code == NSURLErrorCancelled { return }
        Diagnostics.log("DOWNLOAD multipart part \(index) error: \(Self.describe(error))")
        DispatchQueue.main.async {
            guard var job = self.turboJobs[jobID], index < job.partCount, !job.done[index] else { return }
            // iOS no pudo crear el archivo en la sesión de fondo: se sigue por la vía normal, en una sola conexión.
            if ns.domain == NSURLErrorDomain, [NSURLErrorCannotCreateFile, NSURLErrorCannotOpenFile,
                                                NSURLErrorCannotWriteToFile, NSURLErrorCannotMoveFile].contains(ns.code) {
                Self.useForeground = true
                self.fallBackToSingle(jobID)
                return
            }
            if job.retries[index] < 3 {
                job.retries[index] += 1
                job.received[index] = 0
                self.turboJobs[jobID] = job
                TurboStore.save(self.turboJobs)
                let delay = Double(job.retries[index]) * 2
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                    // En pausa, el tramo se lanza al reanudar.
                    if let j = self.turboJobs[jobID], j.paused != true { self.launchPart(j, index) }
                }
            } else {
                self.dropTurbo(jobID)
                self.update(job.itemID) { $0.status = .failed(error.localizedDescription) }
            }
        }
    }

    /// Cancela los tramos y repite la descarga como una sola, conservando la fila.
    private func fallBackToSingle(_ jobID: String) {
        guard let job = turboJobs[jobID] else { return }
        dropTurbo(jobID)
        items.removeAll { $0.id == job.itemID }
        startSingle(url: job.original, filename: job.name, saveToPhotos: job.toPhotos, source: job.source)
    }

    /// Suspende o reanuda todos los tramos de un trabajo. Al reanudar, relanza los que no tienen tarea viva.
    func setTurboPaused(_ jobID: String, _ paused: Bool) {
        guard var job = turboJobs[jobID] else { return }
        job.paused = paused
        turboJobs[jobID] = job
        TurboStore.save(turboJobs)
        turboSession(job).getAllTasks { tasks in
            let mine = tasks.filter { TurboStore.parse($0.taskDescription)?.jobID == jobID }
            if paused {
                mine.forEach { $0.suspend() }
                return
            }
            var live = Set<Int>()
            for t in mine where t.state == .running || t.state == .suspended {
                if let i = TurboStore.parse(t.taskDescription)?.index { live.insert(i) }
                t.resume()
            }
            DispatchQueue.main.async {
                guard let j = self.turboJobs[jobID] else { return }
                for i in 0..<j.partCount where !j.done[i] && !live.contains(i) { self.launchPart(j, i) }
            }
        }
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

    private func mergeTurbo(_ job: TurboJob) {
        turboJobs[job.jobID] = nil
        TurboStore.save(turboJobs)
        // Unir 1 GB toma un par de segundos: se pide tiempo por si la app está en segundo plano.
        var bg = UIBackgroundTaskIdentifier.invalid
        bg = UIApplication.shared.beginBackgroundTask(withName: "merge") {
            UIApplication.shared.endBackgroundTask(bg)
            bg = .invalid
        }
        DispatchQueue.global(qos: .userInitiated).async {
            defer {
                TurboStore.remove(job.jobID)
                DispatchQueue.main.async { if bg != .invalid { UIApplication.shared.endBackgroundTask(bg) } }
            }
            let dest = Self.uniqueDestination(for: job.name)
            do {
                try TurboStore.merge(job, into: dest)
            } catch {
                Diagnostics.log("DOWNLOAD multipart merge failed: \(Self.describe(error))")
                self.update(job.itemID) { $0.status = .failed(error.localizedDescription) }
                return
            }
            self.finalize(dest, name: job.name, toPhotos: job.toPhotos, id: job.itemID)
        }
    }

    /// Al abrir la app: vuelve a mostrar los trabajos guardados y relanza los tramos que quedaron sin tarea.
    func restoreTurbo(live: Set<String>) {
        TurboStore.removeOrphans(keeping: Set(turboJobs.keys))
        for (id, var job) in turboJobs {
            let row = nextTurboID()
            job.itemID = row
            turboJobs[id] = job
            var item = Item(id: row, name: job.name, progress: 0, received: 0, expected: job.total,
                            status: job.paused == true ? .paused : .running, toPhotos: job.toPhotos,
                            task: nil, url: job.original, source: job.source)
            Self.applyProgress(&item, received: job.receivedTotal, expected: job.total)
            items.insert(item, at: 0)
            if job.done.allSatisfy({ $0 }) {
                mergeTurbo(job)
                continue
            }
            for i in 0..<job.partCount where job.paused != true && !job.done[i] && !live.contains("\(id)::\(i)") {
                launchPart(job, i)
            }
        }
        TurboStore.save(turboJobs)
    }
}
