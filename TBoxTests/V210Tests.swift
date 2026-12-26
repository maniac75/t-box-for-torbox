import XCTest

/// 2.1.0: dejar de sembrar y reanudar, invertir la selección y la biblioteca guardada en el iPhone.
final class TorrentOperationTests: XCTestCase {
    private func torrent(_ fields: String, kind: ItemKind = .torrent) throws -> Torrent {
        var t = try JSONDecoder().decode(Torrent.self, from: Data(#"{"id": 1, "name": "x", \#(fields)}"#.utf8))
        t.kind = kind
        return t
    }

    func testNamesAreTheOnesTorBoxDocuments() {
        XCTAssertEqual(TorrentOperation.allCases.map(\.rawValue), ["reannounce", "resume", "stop_seeding"])
    }

    func testSeedingTorrentCanStopSeedingOnly() throws {
        let t = try torrent(#""download_state": "uploading", "download_finished": true, "download_present": true, "active": true"#)
        XCTAssertTrue(t.isSeeding)
        XCTAssertTrue(TorrentOperation.stopSeeding.applies(to: t))
        XCTAssertFalse(TorrentOperation.resume.applies(to: t))
        XCTAssertFalse(TorrentOperation.reannounce.applies(to: t))
    }

    func testCachedTorrentHasNothingToControl() throws {
        // Así llegan los torrents listos que ya no siembran: terminados e inactivos.
        let t = try torrent(#""download_state": "cached", "download_finished": true, "download_present": true, "active": false"#)
        for op in TorrentOperation.allCases { XCTAssertFalse(op.applies(to: t), op.rawValue) }
    }

    func testDownloadingTorrentCanOnlyReannounce() throws {
        let t = try torrent(#""download_state": "downloading", "progress": 0.4, "active": true"#)
        XCTAssertTrue(TorrentOperation.reannounce.applies(to: t))
        XCTAssertFalse(TorrentOperation.resume.applies(to: t))
        XCTAssertFalse(TorrentOperation.stopSeeding.applies(to: t))
    }

    func testPausedOrInactiveUnfinishedTorrentCanResume() throws {
        let paused = try torrent(#""download_state": "paused", "progress": 0.4, "active": true"#)
        XCTAssertTrue(TorrentOperation.resume.applies(to: paused))
        let stopped = try torrent(#""download_state": "stoppedDL", "progress": 0.4, "active": true"#)
        XCTAssertTrue(TorrentOperation.resume.applies(to: stopped))
        let inactive = try torrent(#""download_state": "stalled (no seeds)", "progress": 0.1, "active": false"#)
        XCTAssertTrue(TorrentOperation.resume.applies(to: inactive))
        XCTAssertTrue(TorrentOperation.reannounce.applies(to: inactive))
    }

    func testWebDownloadsAndExpiredItemsHaveNoTorrentOperations() throws {
        let web = try torrent(#""download_state": "paused", "active": false"#, kind: .web)
        let expired = try torrent(#""download_state": "expired", "download_finished": true, "download_present": false, "active": true"#)
        for op in TorrentOperation.allCases {
            XCTAssertFalse(op.applies(to: web), op.rawValue)
            XCTAssertFalse(op.applies(to: expired), op.rawValue)
        }
    }
}

final class SelectionRuleTests: XCTestCase {
    private func ref(_ id: Int, _ kind: ItemKind = .torrent) -> ItemRef { ItemRef(kind: kind, id: id) }

    func testInvert() {
        let visible = [ref(1), ref(2), ref(3), ref(3, .web)]
        XCTAssertEqual(SelectionRule.inverted([ref(1), ref(3)], in: visible), [ref(2), ref(3, .web)])
        XCTAssertEqual(SelectionRule.inverted([], in: visible), Set(visible))
        XCTAssertEqual(SelectionRule.inverted(Set(visible), in: visible), [])
    }

    func testInvertIgnoresWhatIsNoLongerVisible() {
        XCTAssertEqual(SelectionRule.inverted([ref(1), ref(99)], in: [ref(1), ref(2)]), [ref(2)])
    }
}

final class LibraryCacheTests: XCTestCase {
    private let torrentsJSON = """
    [{"id": 11, "hash": "abc", "name": "Uno", "size": 123456789012, "progress": 0.42, "download_speed": 1500,
      "upload_speed": 7, "eta": 90, "seeds": 3, "peers": 4, "download_state": "downloading", "active": true,
      "created_at": "2026-12-01T18:20:00Z", "tags": ["a", "b"], "expires_at": "2027-01-01T00:00:00Z"},
     {"id": 12, "name": "Dos", "size": 5, "progress": 1, "download_state": "cached", "download_finished": true,
      "download_present": true, "airlocked": true, "long_term_seeding": true, "error": "algo",
      "files": [{"id": 0, "name": "Dos/a.mkv", "short_name": "a.mkv", "size": 5, "mimetype": "video/x-matroska"},
                {"id": 1, "name": "Dos/b.srt", "size": 1}]}]
    """
    private let webJSON = """
    [{"id": 11, "name": "Web", "size": 9, "progress": 1, "download_state": "completed", "download_finished": true,
      "download_present": true, "original_url": "https://example.com/v"}]
    """

    private func list(_ json: String, _ kind: ItemKind) throws -> [Torrent] {
        var l = try JSONDecoder().decode([Torrent].self, from: Data(json.utf8))
        for i in l.indices { l[i].kind = kind }
        return l
    }

    private func snapshot(owner: String = "o1") throws -> LibrarySnapshot {
        LibrarySnapshot(owner: owner, savedAt: Date(timeIntervalSince1970: 1_800_000_000),
                        torrents: try list(torrentsJSON, .torrent), web: try list(webJSON, .web))
    }

    func testRoundTripKeepsEveryField() throws {
        let original = try snapshot()
        let data = try XCTUnwrap(LibraryCache.encode(original))
        let back = try XCTUnwrap(LibraryCache.decode(data, owner: "o1"))
        // Torrent es Hashable con todos sus campos: si alguno se perdiera al guardar, esto fallaría.
        XCTAssertEqual(back.torrents, original.torrents)
        XCTAssertEqual(back.web, original.web)
        XCTAssertEqual(back.savedAt, original.savedAt)
        XCTAssertEqual(back.web.first?.kind, .web)
        XCTAssertEqual(back.torrents[1].files.map(\.displayName), ["a.mkv", "b.srt"])
    }

    func testAnotherAccountOrFormatGetsNothing() throws {
        let data = try XCTUnwrap(LibraryCache.encode(try snapshot(owner: "o1")))
        XCTAssertNil(LibraryCache.decode(data, owner: "o2"))
        var old = try snapshot()
        old.version = LibrarySnapshot.currentVersion + 1
        XCTAssertNil(LibraryCache.decode(try XCTUnwrap(LibraryCache.encode(old)), owner: "o1"))
        XCTAssertNil(LibraryCache.decode(Data("no es json".utf8), owner: "o1"))
    }

    func testOwnerIsAFingerprintNotTheKey() {
        let key = "llave-de-prueba-1234"
        let owner = LibraryCache.owner(for: key)
        XCTAssertEqual(owner.count, 64)
        XCTAssertFalse(owner.contains(key))
        XCTAssertEqual(owner, LibraryCache.owner(for: key))
        XCTAssertNotEqual(owner, LibraryCache.owner(for: key + "x"))
    }

    func testFileNeverHoldsTheKey() throws {
        let key = "llave-de-prueba-1234"
        let data = try XCTUnwrap(LibraryCache.encode(try snapshot(owner: LibraryCache.owner(for: key))))
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains(key))
    }

    func testWriteReadAndClear() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("libcache-\(UUID().uuidString)")
        let url = dir.appendingPathComponent("library.json")
        defer { try? FileManager.default.removeItem(at: dir) }

        let empty = await LibraryCache.load(owner: "o1", from: url)
        XCTAssertNil(empty)

        LibraryCache.save(try snapshot(), to: url)
        let saved = await LibraryCache.load(owner: "o1", from: url)
        XCTAssertEqual(saved?.torrents.map(\.id), [11, 12])
        let other = await LibraryCache.load(owner: "o2", from: url)
        XCTAssertNil(other)

        // Guardar y borrar enseguida deja borrado: las órdenes van en fila.
        LibraryCache.save(try snapshot(), to: url)
        LibraryCache.clear(at: url)
        let cleared = await LibraryCache.load(owner: "o1", from: url)
        XCTAssertNil(cleared)
    }
}

/// TorBox termina de bajar y se demora unos segundos en guardar los archivos: eso todavía no es «Listo».
final class PreparingTests: XCTestCase {
    private func item(_ state: String, finished: Bool = true, present: Bool?, active: Bool = true) throws -> Torrent {
        let p = present.map { #""download_present": \#($0),"# } ?? ""
        return try JSONDecoder().decode(Torrent.self, from: Data(#"""
        {"id": 1, "name": "x", "hash": "aa", "progress": 1, "download_state": "\#(state)", \#(p)
         "download_finished": \#(finished), "active": \#(active)}
        """#.utf8))
    }

    func testFinishedButNotStoredYetIsPreparing() throws {
        for state in ["uploading", "uploading (no peers)", "completed"] {
            let t = try item(state, present: false)
            XCTAssertFalse(t.isReady, state)
            XCTAssertTrue(t.isPreparing, state)
            // Sigue en curso: así la app no deja de consultarlo hasta que aparezcan los archivos.
            XCTAssertTrue(t.isInProgress, state)
            for op in TorrentOperation.allCases { XCTAssertFalse(op.applies(to: t), "\(state) \(op.rawValue)") }
        }
    }

    /// Con los números que TorBox mandó de verdad: 14 días como tiempo restante y la última velocidad.
    func testPreparingHidesSpeedAndTimeLeft() throws {
        func t(finished: Bool) throws -> Torrent {
            try JSONDecoder().decode(Torrent.self, from: Data(#"""
            {"id": 1, "name": "x", "progress": 1, "download_state": "x", "eta": 1209593, "download_speed": 17600000,
             "download_finished": \#(finished), "download_present": false, "active": true}
            """#.utf8))
        }
        XCTAssertNil(try t(finished: true).timeLeft)
        XCTAssertEqual(try t(finished: true).shownSpeed, 0)
        XCTAssertEqual(try t(finished: false).timeLeft, 1_209_593)
        XCTAssertEqual(try t(finished: false).shownSpeed, 17_600_000)
    }

    func testStoredIsReady() throws {
        let t = try item("uploading (no peers)", present: true)
        XCTAssertTrue(t.isReady)
        XCTAssertFalse(t.isPreparing)
        XCTAssertTrue(TorrentOperation.stopSeeding.applies(to: t))
    }

    func testDownloadingIsNotPreparing() throws {
        XCTAssertFalse(try item("downloading", finished: false, present: false).isPreparing)
    }

    func testMissingFieldFallsBackToFinished() throws {
        XCTAssertTrue(try item("completed", present: nil).isReady)
        XCTAssertTrue(try item("expired", present: nil).isExpired)
    }

    /// Así llegan los que TorBox perdió: terminados, sin archivo e inactivos. No se están preparando.
    func testReportedMissingCountsAsExpired() throws {
        for state in ["expired", "reported missing"] {
            let t = try item(state, present: false, active: false)
            XCTAssertTrue(t.isExpired, state)
            XCTAssertFalse(t.isReady, state)
            XCTAssertFalse(t.isPreparing, state)
            XCTAssertFalse(t.isInProgress, state)
        }
    }

    func testReadyNoticeWaitsForTheFiles() throws {
        let suite = "tbox.tests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        var tracker = ReadyTracker(defaults: defaults, key: "k")
        _ = tracker.process([try item("downloading", finished: false, present: false)], kinds: [.torrent])
        XCTAssertTrue(tracker.process([try item("uploading", present: false)], kinds: [.torrent]).isEmpty)
        XCTAssertEqual(tracker.process([try item("uploading", present: true)], kinds: [.torrent]).count, 1)
    }
}

final class FinishFollowUpTests: XCTestCase {
    private func torrent(_ id: Int, ready: Bool, active: Bool = true) throws -> Torrent {
        try JSONDecoder().decode(Torrent.self, from: Data(#"""
        {"id": \#(id), "name": "x", "progress": 1, "download_state": "\#(ready ? "uploading" : "downloading")",
         "download_finished": \#(ready), "download_present": \#(ready), "active": \#(active)}
        """#.utf8))
    }

    func testAJustFinishedTorrentIsCheckedAFewMoreRounds() throws {
        var f = FinishFollowUp()
        XCTAssertTrue(f.next([try torrent(1, ready: false)]).isEmpty)
        for round in 1...FinishFollowUp.rounds {
            // Aunque a mitad de camino ya diga que no siembra, se completan las vueltas.
            XCTAssertEqual(f.next([try torrent(1, ready: true, active: round < 2)]).map(\.id), [1], "\(round)")
        }
        XCTAssertTrue(f.next([try torrent(1, ready: true)]).isEmpty)
        XCTAssertTrue(f.next([try torrent(1, ready: true)]).isEmpty)
    }

    func testWhatWasAlreadyReadyIsNotFollowed() throws {
        var f = FinishFollowUp()
        XCTAssertTrue(f.next([try torrent(1, ready: true)]).isEmpty)
        XCTAssertTrue(f.next([try torrent(1, ready: true)]).isEmpty)
    }

    func testADeletedTorrentIsForgotten() throws {
        var f = FinishFollowUp()
        _ = f.next([try torrent(1, ready: false)])
        XCTAssertEqual(f.next([try torrent(1, ready: true)]).count, 1)
        XCTAssertTrue(f.next([]).isEmpty)
        XCTAssertTrue(f.next([try torrent(1, ready: true)]).isEmpty)
    }
}
