import XCTest

/// Los enlaces que abren un video en otra app: la dirección de TorBox va entera como un solo dato.
final class ExternalPlayerTests: XCTestCase {
    private let url = URL(string: "https://example.com/dl/a%20b.mkv?token=x&file=1+2")!
    private let encoded = "https%3A%2F%2Fexample.com%2Fdl%2Fa%2520b.mkv%3Ftoken%3Dx%26file%3D1%2B2"

    func testOutplayer() {
        XCTAssertEqual(ExternalPlayer.outplayer.link(to: url, filename: "a b.mkv")?.absoluteString,
                       "outplayer://x-callback-url/play?url=" + encoded)
    }

    func testTheOthersStayTheSame() {
        XCTAssertEqual(ExternalPlayer.infuse.link(to: url, filename: "a b.mkv")?.absoluteString,
                       "infuse://x-callback-url/play?url=" + encoded)
        XCTAssertEqual(ExternalPlayer.vlc.link(to: url, filename: "a b.mkv")?.absoluteString,
                       "vlc-x-callback://x-callback-url/stream?url=" + encoded)
        XCTAssertEqual(ExternalPlayer.vidhub.link(to: url, filename: "a b.mkv")?.absoluteString,
                       "open-vidhub://x-callback-url/play?url=" + encoded + "&filename=a%20b.mkv")
    }

    /// Lo que quedó guardado en «Reproductor preferido» debe seguir valiendo.
    func testSavedNames() {
        XCTAssertEqual(ExternalPlayer.allCases.map(\.rawValue), ["infuse", "vlc", "vidhub", "outplayer"])
        XCTAssertEqual(ExternalPlayer.allCases.map(\.name), ["Infuse", "VLC", "VidHub", "Outplayer"])
    }

    // MARK: Cuáles se muestran

    func testOnlyInstalledPlayersAreShown() {
        XCTAssertEqual(ExternalPlayer.visible(installed: [.outplayer, .infuse], hidden: ""), [.infuse, .outplayer])
        XCTAssertEqual(ExternalPlayer.visible(installed: [], hidden: ""), [])
    }

    func testHiddenPlayersAreNotShown() {
        XCTAssertEqual(ExternalPlayer.visible(installed: [.infuse, .vlc, .vidhub], hidden: "vlc,vidhub"), [.infuse])
        // Un nombre desconocido (de otra versión) no estorba.
        XCTAssertEqual(ExternalPlayer.visible(installed: [.vlc], hidden: "otro,,infuse"), [.vlc])
    }

    func testSwitches() {
        var hidden = ExternalPlayer.vlc.setHidden(true, in: "")
        XCTAssertEqual(hidden, "vlc")
        hidden = ExternalPlayer.infuse.setHidden(true, in: hidden)
        XCTAssertTrue(ExternalPlayer.infuse.isHidden(in: hidden))
        XCTAssertTrue(ExternalPlayer.vlc.isHidden(in: hidden))
        hidden = ExternalPlayer.vlc.setHidden(false, in: hidden)
        XCTAssertEqual(hidden, "infuse")
        XCTAssertEqual(ExternalPlayer.infuse.setHidden(false, in: hidden), "")
    }

    /// Lo guardado no se toca: si el preferido no está a la vista vale el de T-Box, y vuelve solo al reinstalarlo.
    func testPreferredFallsBackToTBox() {
        XCTAssertEqual(ExternalPlayer.effectivePreferred("vlc", visible: [.infuse, .vlc]), "vlc")
        XCTAssertEqual(ExternalPlayer.effectivePreferred("vlc", visible: [.infuse]), "builtin")
        XCTAssertEqual(ExternalPlayer.effectivePreferred("builtin", visible: [.infuse]), "builtin")
    }

    /// iOS solo dice si una app está instalada cuando su dirección está declarada en Info.plist.
    func testEveryPlayerIsDeclaredInInfoPlist() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let data = try Data(contentsOf: root.appendingPathComponent("TBox/Info.plist"))
        let plist = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        let declared = Set(plist?["LSApplicationQueriesSchemes"] as? [String] ?? [])
        XCTAssertTrue(declared.contains("feather"))
        for player in ExternalPlayer.allCases {
            let scheme = try XCTUnwrap(player.probe?.scheme)
            XCTAssertTrue(declared.contains(scheme), scheme)
            XCTAssertEqual(player.link(to: url, filename: "x")?.scheme, scheme)
        }
    }

    func testHiddenPlayersGoInTheBackup() throws {
        let name = "tbox-v220-" + UUID().uuidString
        let store = UserDefaults(suiteName: name)!, other = UserDefaults(suiteName: name + "-b")!
        defer { store.removePersistentDomain(forName: name); other.removePersistentDomain(forName: name + "-b") }
        store.set("vlc,vidhub", forKey: "player.hidden")
        XCTAssertEqual(try Backup.restore(Backup.export(from: store, version: "2.2.0"), into: other), 1)
        XCTAssertEqual(other.string(forKey: "player.hidden"), "vlc,vidhub")
    }
}

/// Descarga automática: algo queda como bajado solo cuando terminó de bajar, no al empezar.
final class AutoDownloadLogTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    private let key = "torrent-1"

    private func startedLog(zip: Bool = true) -> AutoDownloadLog {
        var log = AutoDownloadLog()
        log.started(key, zip: zip, now: t0)
        return log
    }

    func testSomethingNewStartsRightAway() {
        XCTAssertEqual(AutoDownloadLog().action(for: key, busy: [], now: t0), .start)
        XCTAssertEqual(AutoDownloadLog().action(for: key, busy: nil, now: t0), .start)
    }

    func testStartingDoesNotCountAsDownloaded() {
        XCTAssertFalse(startedLog().done.contains(key))
    }

    func testFailedDownloadIsRetriedAfterAWait() {
        let log = startedLog()
        XCTAssertNil(log.action(for: key, busy: [], now: t0.addingTimeInterval(60)))
        XCTAssertEqual(log.action(for: key, busy: [], now: t0.addingTimeInterval(5 * 60)), .retry)
    }

    /// Una descarga larga que sigue bajando, en pausa o en espera no se pide dos veces.
    func testNothingIsRetriedWhileItIsStillDownloading() {
        XCTAssertNil(startedLog().action(for: key, busy: [key], now: t0.addingTimeInterval(86_400)))
    }

    /// Al abrir la app todavía no se sabe qué siguió bajando iOS por su cuenta: se espera a saberlo.
    func testNothingIsRetriedUntilTheListIsRestored() {
        XCTAssertNil(startedLog().action(for: key, busy: nil, now: t0.addingTimeInterval(86_400)))
    }

    func testWaitsGrowAndItGivesUpAfterThreeRetries() {
        var log = startedLog(), now = t0
        for wait in AutoDownloadLog.waits {
            XCTAssertNil(log.action(for: key, busy: [], now: now.addingTimeInterval(wait - 1)))
            now = now.addingTimeInterval(wait)
            XCTAssertEqual(log.action(for: key, busy: [], now: now), .retry)
            log.started(key, zip: true, now: now)
        }
        XCTAssertNil(log.action(for: key, busy: [], now: now.addingTimeInterval(30 * 86_400)))
        XCTAssertFalse(log.done.contains(key))
    }

    func testFinishedOrCancelledIsNotDownloadedAgain() {
        var log = startedLog()
        log.settle(key, zip: true)
        XCTAssertTrue(log.done.contains(key))
        XCTAssertNil(log.tries[key])
        XCTAssertNil(log.action(for: key, busy: [], now: t0.addingTimeInterval(86_400)))
    }

    /// Bajar a mano un solo archivo no da por bajado el elemento completo que se pidió como .zip.
    func testOneFileByHandDoesNotCountAsTheWholeItem() {
        var log = startedLog(zip: true)
        log.settle(key, zip: false)
        XCTAssertFalse(log.done.contains(key))
    }

    /// Lo que nunca partió solo no se anota al bajarlo a mano.
    func testManualDownloadsAreNotRecorded() {
        var log = AutoDownloadLog()
        log.settle(key, zip: true)
        XCTAssertEqual(log, AutoDownloadLog())
    }

    func testForgetsWhatIsNoLongerInTheAccount() {
        var log = startedLog()
        log.started("web-2", zip: false, now: t0)
        log.settle("web-2", zip: false)
        log.forget { $0 == key || $0 == "web-2" }
        XCTAssertEqual(log, AutoDownloadLog())
    }

    func testLogSurvivesReopeningAndKeepsWhatOlderVersionsSaved() {
        let name = "tbox-auto-" + UUID().uuidString
        let store = UserDefaults(suiteName: name)!
        defer { store.removePersistentDomain(forName: name) }
        store.set(["torrent-9"], forKey: "auto.done")
        var log = AutoDownloadLog.load(from: store)
        XCTAssertEqual(log.done, ["torrent-9"])
        log.started(key, zip: true, now: t0)
        log.save(to: store)
        XCTAssertEqual(AutoDownloadLog.load(from: store), log)
    }

    /// Una descarga en partes que se detuvo por un error recuerda el motivo al reabrir la app;
    /// las guardadas por versiones anteriores se siguen leyendo.
    func testStoppedMultipartJobRemembersWhy() throws {
        let link = URL(string: "https://example.com/a.zip")!
        var job = TurboJob.make(original: link, url: link, name: "a.zip", toPhotos: false, total: 64 << 20, itemID: 1, foreground: false)
        let old = try JSONDecoder().decode(TurboJob.self, from: JSONEncoder().encode(job))
        XCTAssertNil(old.stopped)
        job.stopped = "HTTP 500"
        XCTAssertEqual(try JSONDecoder().decode(TurboJob.self, from: JSONEncoder().encode(job)).stopped, "HTTP 500")
    }
}
