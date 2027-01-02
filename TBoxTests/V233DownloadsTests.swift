import XCTest

final class V233MergeTests: XCTestCase {
    private var job: TurboJob!
    private var dest: URL!

    override func setUp() {
        let link = URL(string: "https://example.com/a")!
        job = TurboJob.make(original: link, url: link, name: "a.bin", toPhotos: false, total: 4_000_003, itemID: 1, foreground: false)
        dest = FileManager.default.temporaryDirectory.appendingPathComponent("tbox-233-\(UUID().uuidString).bin")
    }

    override func tearDown() {
        TurboStore.remove(job.jobID)
        try? FileManager.default.removeItem(at: dest)
    }

    private func part(_ i: Int) -> Data { Data(repeating: UInt8(65 + i), count: Int(job.size(i))) }

    func testNothingIsLeftWithTheFinalNameWhenAPartIsMissing() throws {
        for i in 0..<job.partCount where i != 2 { try part(i).write(to: TurboStore.partURL(job.jobID, i)) }
        XCTAssertThrowsError(try TurboStore.merge(job, into: dest))
        XCTAssertFalse(FileManager.default.fileExists(atPath: dest.path))
    }

    /// La app se cerró mientras unía: el primer tramo ya estaba copiado (y borrado) y el segundo iba por la mitad.
    func testAnInterruptedMergeContinues() throws {
        for i in 1..<job.partCount { try part(i).write(to: TurboStore.partURL(job.jobID, i)) }
        try (part(0) + part(1).prefix(1000)).write(to: TurboStore.dir(job.jobID).appendingPathComponent("merged"))
        try TurboStore.merge(job, into: dest)
        let expected = (0..<job.partCount).reduce(Data()) { $0 + part($1) }
        XCTAssertTrue(try Data(contentsOf: dest) == expected)
    }
}

final class V233DownloadRulesTests: XCTestCase {
    private func response(_ status: Int, _ headers: [String: String]) -> HTTPURLResponse {
        HTTPURLResponse(url: URL(string: "https://example.com/a")!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)!
    }

    func testAnnouncedSize() {
        XCTAssertEqual(DownloadRules.announcedSize(response(200, ["Content-Length": "500"])), 500)
        XCTAssertEqual(DownloadRules.announcedSize(response(206, ["Content-Length": "1", "Content-Range": "bytes 0-0/900"])), 900)
        // Al reanudar llega solo el resto: se compara con el total, no con lo que faltaba.
        XCTAssertEqual(DownloadRules.announcedSize(response(206, ["Content-Length": "300", "Content-Range": "bytes 600-899/900"])), 900)
        XCTAssertNil(DownloadRules.announcedSize(response(206, ["Content-Range": "bytes 0-0/*"])))
        XCTAssertNil(DownloadRules.announcedSize(response(200, [:])))
        XCTAssertNil(DownloadRules.announcedSize(response(200, ["Content-Length": "500", "Content-Encoding": "gzip"])))
        XCTAssertNil(DownloadRules.announcedSize(response(404, ["Content-Length": "500"])))
        XCTAssertNil(DownloadRules.announcedSize(nil))
    }

    func testOutOfSpaceIsNotTakenAsABlockedSession() {
        let gigabyte: Int64 = 1 << 30
        let plain = NSError(domain: NSURLErrorDomain, code: NSURLErrorCannotWriteToFile)
        XCTAssertFalse(DownloadRules.isOutOfSpace(plain, remaining: gigabyte, free: 50 * gigabyte))
        XCTAssertFalse(DownloadRules.isOutOfSpace(plain, remaining: gigabyte, free: nil))
        XCTAssertTrue(DownloadRules.isOutOfSpace(plain, remaining: gigabyte, free: gigabyte / 2))
        XCTAssertTrue(DownloadRules.isOutOfSpace(plain, remaining: 0, free: 1_000))
        let full = NSError(domain: NSURLErrorDomain, code: NSURLErrorCannotWriteToFile, userInfo: [
            NSUnderlyingErrorKey: NSError(domain: NSPOSIXErrorDomain, code: Int(ENOSPC))])
        XCTAssertTrue(DownloadRules.isOutOfSpace(full, remaining: 0, free: 50 * gigabyte))
    }

    func testBackgroundDownloadsAreTriedAgainAfterAnUpdate() {
        let suite = "v233-\(UUID().uuidString)", store = UserDefaults(suiteName: suite)!
        defer { store.removePersistentDomain(forName: suite) }
        XCTAssertFalse(DownloadRules.usesForeground(store, build: "115"))
        DownloadRules.setForeground(true, store, build: "115")
        XCTAssertTrue(DownloadRules.usesForeground(store, build: "115"))
        XCTAssertFalse(DownloadRules.usesForeground(store, build: "116"))
        XCTAssertFalse(store.bool(forKey: DownloadRules.foregroundKey))
        // Quien quedó así con una versión anterior, que no guardaba en cuál fue.
        store.set(true, forKey: DownloadRules.foregroundKey)
        store.removeObject(forKey: "downloads.useForegroundBuild")
        XCTAssertFalse(DownloadRules.usesForeground(store, build: "115"))
    }

    func testAFinishedFileIsNotTakenAsStillStarting() {
        XCTAssertTrue(DownloadRules.isStillStarting(hasTask: false, hasJob: false, expected: 0))
        XCTAssertFalse(DownloadRules.isStillStarting(hasTask: false, hasJob: false, expected: 4_000_003))   // ya unida
        XCTAssertFalse(DownloadRules.isStillStarting(hasTask: false, hasJob: true, expected: 4_000_003))
        XCTAssertFalse(DownloadRules.isStillStarting(hasTask: true, hasJob: false, expected: 0))
    }

    func testASavedRowIsMatchedToALiveTaskOnlyWithoutDoubt() {
        let match = DownloadRules.liveTask
        XCTAssertEqual(match("a.zip", ["a.zip", "b.zip"], [7: "a.zip", 8: "c.zip"]), 7)
        XCTAssertNil(match("a.zip", ["a.zip", "a.zip"], [7: "a.zip"]))            // dos filas, una tarea
        XCTAssertNil(match("a.zip", ["a.zip"], [7: "a.zip", 8: "a.zip"]))         // una fila, dos tareas
        XCTAssertNil(match("a.zip", ["a.zip", "a.zip"], [7: "a.zip", 8: "a.zip"]))
        XCTAssertNil(match("a.zip", ["a.zip"], [8: "c.zip"]))
    }

    func testQuickCheckDoesNotSayNothingNewWhenSomethingWasNotRead() {
        XCTAssertNil(DownloadRules.quickResult(started: 0, unread: 1))
        XCTAssertEqual(DownloadRules.quickResult(started: 0, unread: 0), 0)
        XCTAssertEqual(DownloadRules.quickResult(started: 2, unread: 1), 2)
    }

    func testLiveActivityIsReadyOnlyForWhatItShowed() {
        // Hay una antigua terminada (9), pero la que mostraba (1) falló, está en pausa o se canceló.
        XCTAssertEqual(DownloadRules.liveEnd(shown: [1], done: [9], pending: [1]), .stopped)
        XCTAssertEqual(DownloadRules.liveEnd(shown: [1], done: [9], pending: []), .stopped)
        XCTAssertEqual(DownloadRules.liveEnd(shown: [1, 2], done: [1], pending: [2]), .stopped)
        XCTAssertEqual(DownloadRules.liveEnd(shown: [1, 2], done: [1, 2, 9], pending: [7]), .ready)
        XCTAssertEqual(DownloadRules.liveEnd(shown: [1, 2], done: [1], pending: []), .ready)
    }
}

final class V233JobIndexTests: XCTestCase {
    private var index: URL { TurboStore.root.appendingPathComponent("jobs.json") }
    private var aside: URL { TurboStore.root.appendingPathComponent("jobs-unread.json") }

    private func clean() {
        try? FileManager.default.removeItem(at: index)
        try? FileManager.default.removeItem(at: aside)
        _ = TurboStore.load()
    }
    override func setUp() { clean() }
    override func tearDown() { clean() }

    private func job() -> TurboJob {
        let link = URL(string: "https://example.com/a")!
        return TurboJob.make(original: link, url: link, name: "a.bin", toPhotos: false, total: 64 << 20, itemID: 1, foreground: false)
    }

    func testAMissingIndexIsJustEmpty() {
        XCTAssertTrue(TurboStore.load().isEmpty)
        XCTAssertFalse(TurboStore.indexUnreadable)
    }

    func testAnUnreadableIndexIsNotTakenAsEmptyNorOverwritten() throws {
        let broken = Data("{roto".utf8)
        try broken.write(to: index)
        XCTAssertTrue(TurboStore.load().isEmpty)
        XCTAssertTrue(TurboStore.indexUnreadable)
        TurboStore.save([:])
        XCTAssertEqual(try Data(contentsOf: index), broken)
        // Al guardar algo nuevo, el anterior se aparta.
        let j = job()
        TurboStore.save([j.jobID: j])
        XCTAssertEqual(try Data(contentsOf: aside), broken)
        XCTAssertEqual(Array(TurboStore.load().keys), [j.jobID])
        XCTAssertFalse(TurboStore.indexUnreadable)
    }

    func testWhatWasSetAsideComesBackIfItCanBeRead() throws {
        let old = job(), new = job()
        try JSONEncoder().encode([old.jobID: old]).write(to: aside)
        TurboStore.save([new.jobID: new])
        XCTAssertEqual(Set(TurboStore.load().keys), [old.jobID, new.jobID])
    }

    func testAFailedWriteIsReported() {
        let nowhere = FileManager.default.temporaryDirectory.appendingPathComponent("no-existe-\(UUID().uuidString)/a.json")
        XCTAssertFalse(JSONIndex.write(["a": 1], to: nowhere))
        XCTAssertNil(JSONIndex.read([String: Int].self, from: nowhere))
    }
}
