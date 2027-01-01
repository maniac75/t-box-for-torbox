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

    /// Al cambiar de cuenta, la biblioteca nueva no trae lo de la anterior. Al volver, nada se baja otra vez.
    func testSwitchingAccountsDoesNotForgetWhatWasDownloaded() {
        var log = startedLog()
        log.settle(key, zip: true)
        log.started("torrent-2", zip: true, now: t0)
        let other: Set = ["torrent-50"]
        log.forget { !other.contains($0) }
        XCTAssertNil(log.action(for: key, busy: [], now: t0.addingTimeInterval(86_400)))
        XCTAssertEqual(log.tries["torrent-2"]?.count, 1)
    }

    /// La lista no crece sin fin: al pasar el tope se olvida lo más antiguo que ya no está en la biblioteca.
    func testOnlyTheOldestIsForgottenWhenThereIsTooMuch() {
        var log = AutoDownloadLog()
        log.done = ["torrent-9", "web-10", "torrent-100", "torrent-200"]
        log.forget(over: 2) { $0 != "torrent-9" }
        XCTAssertEqual(log.done, ["torrent-9", "torrent-200"])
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

// MARK: - Google Drive y OneDrive

final class CloudDriveTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private func pass(_ s: String, _ service: TransferService = .googledrive) -> CloudPass? {
        CloudPass(finalPage: URL(string: s)!, for: service, now: now)
    }

    func testReadsThePassFromTheFinalPage() {
        let p = pass("https://torbox.app/oauth/google/success?token=ya29.a%2Bb%2F%3D&expires_in=3599&refresh_token=1%2F%2Fx")
        XCTAssertEqual(p, CloudPass(token: "ya29.a+b/=", expires: now.addingTimeInterval(3599)))
        XCTAssertNotNil(pass("https://www.torbox.app/oauth/onedrive/success?token=EwB&expires_in=3600", .onedrive))
    }

    func testIgnoresAnyOtherPage() {
        XCTAssertNil(pass("https://accounts.google.com/v3/signin/identifier?token=x"))
        XCTAssertNil(pass("https://torbox.app.evil.com/oauth/google/success?token=x"))
        XCTAssertNil(pass("http://torbox.app/oauth/google/success?token=x"))
        XCTAssertNil(pass("https://torbox.app/oauth/google/error?detail=x&token=x"))
        XCTAssertNil(pass("https://torbox.app/oauth/google/success"))
        XCTAssertNil(pass("https://torbox.app/oauth/google/success?token=None"))
    }

    func testThePassOfOneServiceDoesNotServeTheOther() {
        XCTAssertNil(pass("https://torbox.app/oauth/google/success?token=x", .onedrive))
        XCTAssertNil(pass("https://torbox.app/oauth/google/success?token=x", .gofile))
    }

    func testExpiryFallsBackWhenTheServiceDoesNotSayIt() {
        let base = "https://torbox.app/oauth/google/success?token=x"
        XCTAssertEqual(pass(base + "&expires_in=None&expires_at=1800003000")?.expires, now.addingTimeInterval(3000))
        XCTAssertEqual(pass(base + "&expires_in=None&expires_at=None")?.expires, now.addingTimeInterval(CloudPass.usualLife))
    }

    func testAPassAboutToExpireIsNotUsed() {
        let p = CloudPass(token: "x", expires: now.addingTimeInterval(600))
        XCTAssertTrue(p.isValid(at: now))
        XCTAssertFalse(p.isValid(at: now.addingTimeInterval(540)))
        XCTAssertFalse(p.isValid(at: now.addingTimeInterval(700)))
    }

    func testEachServiceGetsOnlyItsOwnKey() {
        let g = TransferRules.body(kind: .torrent, id: 7, fileID: 2, service: .googledrive, key: "g")
        XCTAssertEqual(g["google_token"] as? String, "g")
        XCTAssertNil(g["onedrive_token"]); XCTAssertNil(g["pixeldrain_token"])
        let o = TransferRules.body(kind: .torrent, id: 7, fileID: nil, service: .onedrive, key: "o")
        XCTAssertEqual(o["onedrive_token"] as? String, "o")
        XCTAssertEqual(o["zip"] as? Bool, true)
    }

    func testGofileAnd1fichierTakeAnOptionalKey() {
        let g = TransferRules.body(kind: .torrent, id: 7, fileID: 2, service: .gofile, key: "g")
        XCTAssertEqual(g["gofile_token"] as? String, "g")
        XCTAssertEqual(g.count, 5)
        let f = TransferRules.body(kind: .torrent, id: 7, fileID: 2, service: .onefichier, key: "f")
        XCTAssertEqual(f["onefichier_token"] as? String, "f")
        XCTAssertEqual(f.count, 5)
        // Sin llave, el envío sale igual que siempre.
        XCTAssertEqual(TransferRules.body(kind: .torrent, id: 7, fileID: 2, service: .gofile).count, 4)
        XCTAssertEqual(TransferRules.body(kind: .torrent, id: 7, fileID: 2, service: .onefichier).count, 4)
    }

    func testWhereEachKeyIsKept() {
        // El de Pixeldrain no puede cambiar: ahí está la llave de quien ya la guardó.
        XCTAssertEqual(TransferService.pixeldrain.keyAccount, "pixeldrain_api_key")
        XCTAssertEqual(TransferService.gofile.keyAccount, "gofile_api_key")
        XCTAssertEqual(TransferService.onefichier.keyAccount, "onefichier_api_key")
        XCTAssertNil(TransferService.googledrive.keyAccount)
        XCTAssertNil(TransferService.onedrive.keyAccount)
        for service in TransferService.allCases {
            XCTAssertEqual(service.keyAccount == nil, service.keyPage == nil, service.title)
            XCTAssertEqual(service.keyAccount == nil, service.signInProvider != nil, service.title)
        }
    }

    func testWhereToSignIn() {
        XCTAssertEqual(TransferService.googledrive.signInURL?.absoluteString, "https://api.torbox.app/v1/api/integration/oauth/google")
        XCTAssertEqual(TransferService.onedrive.signInURL?.absoluteString, "https://api.torbox.app/v1/api/integration/oauth/onedrive")
        XCTAssertNil(TransferService.pixeldrain.signInURL)
        XCTAssertEqual(TransferService.googledrive.path, "integration/googledrive")
        XCTAssertEqual(TransferService.onedrive.path, "integration/onedrive")
    }

    func testNamesInTheListOfTransfers() {
        for raw in ["googledrive", "google_drive", "google", "GoogleDrive"] { XCTAssertEqual(TransferService.named(raw), "Google Drive") }
        XCTAssertEqual(TransferService.named("onedrive"), "OneDrive")
        XCTAssertEqual(TransferService.named("other"), "Other")
    }
}

// MARK: - Carpetas de Google Drive y OneDrive

final class CloudFolderTests: XCTestCase {
    private let id = "1AbCdEfGhIjKlMnOpQrStUvWxYz-_012345"

    func testGoogleTakesTheLinkOrTheID() {
        for text in [id, "  \(id)\n", "https://drive.google.com/drive/folders/\(id)", "https://drive.google.com/drive/u/0/folders/\(id)?usp=sharing",
                     "https://drive.google.com/drive/mobile/folders/\(id)/", "https://drive.google.com/open?id=\(id)&x=1"] {
            XCTAssertEqual(CloudFolder.googleID(from: text), id, text)
        }
        XCTAssertEqual(CloudFolder.googleID(from: "  "), "")
    }

    func testGoogleRejectsWhatIsNotAFolder() {
        for text in ["Movies", "/Movies", "https://drive.google.com/drive/my-drive", "https://drive.google.com/file/d/\(id)/view",
                     "https://example.com/drive/folders/\(id)", "my movies folder name"] {
            XCTAssertNil(CloudFolder.googleID(from: text), text)
        }
    }

    func testOneDrivePathGetsTheSlashesTorBoxAsksFor() {
        XCTAssertEqual(CloudFolder.oneDrivePath(from: "Movies"), "/Movies")
        XCTAssertEqual(CloudFolder.oneDrivePath(from: " /Movies/HD/ "), "/Movies/HD")
        XCTAssertEqual(CloudFolder.oneDrivePath(from: "My Movies"), "/My Movies")
        XCTAssertEqual(CloudFolder.oneDrivePath(from: "/"), "")
        XCTAssertEqual(CloudFolder.oneDrivePath(from: ""), "")
        XCTAssertNil(CloudFolder.oneDrivePath(from: "https://onedrive.live.com/?id=1"))
    }

    func testReadsTheFoldersOfTheAccount() throws {
        func read(_ json: String) throws -> TorBoxSettings { TorBoxSettings(try JSONDecoder().decode(JSONValue.self, from: Data(json.utf8))) }
        let s = try read(#"{"google_drive_folder_id":"abc","onedrive_save_path":"/Movies"}"#)
        XCTAssertEqual(s.googleDriveFolder, "abc")
        XCTAssertEqual(s.oneDrivePath, "/Movies")
        XCTAssertEqual(try read(#"{"google_drive_folder_id":null}"#).googleDriveFolder, "")
    }
}

// MARK: - Ventana de novedades

final class WhatsNewTests: XCTestCase {
    /// Cada versión que se publica trae su ventana de novedades. Si esto falla al subir la versión en project.yml,
    /// hay que escribir las novedades nuevas en `WelcomeView` y cambiar `WelcomeRule.edition`.
    func testEveryVersionHasItsOwnNews() throws {
        let project = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("project.yml")
        let text = try String(contentsOf: project, encoding: .utf8)
        let line = try XCTUnwrap(text.split(separator: "\n").first { $0.contains("MARKETING_VERSION:") })
        XCTAssertEqual(line.split(separator: "\"")[1], Substring(WelcomeRule.edition))
    }

    func testNameLeavesOutTheLastZero() {
        XCTAssertEqual(WelcomeRule.name("2.2.0"), "2.2")
        XCTAssertEqual(WelcomeRule.name("2.2.1"), "2.2.1")
        XCTAssertEqual(WelcomeRule.name("2.10.0"), "2.10")
        XCTAssertEqual(WelcomeRule.name("3.0.0"), "3.0")
    }
}
