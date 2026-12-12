import XCTest

/// Reglas nuevas de la 0.10: caché antes de agregar, limpieza automática, datos móviles, carpetas y uso de la cuenta.
final class V010Tests: XCTestCase {
    func testMagnetHashHex() {
        let magnet = "magnet:?xt=urn:btih:4B45A52ED52C6B2C1995A135A1BA7970DF7B602B&dn=Algo&tr=udp%3A%2F%2Fx"
        XCTAssertEqual(MagnetHash.extract(magnet), "4b45a52ed52c6b2c1995a135a1ba7970df7b602b")
        // El hash también puede venir al final, sin más parámetros.
        XCTAssertEqual(MagnetHash.extract("magnet:?dn=x&xt=urn:btih:4b45a52ed52c6b2c1995a135a1ba7970df7b602b"),
                       "4b45a52ed52c6b2c1995a135a1ba7970df7b602b")
    }

    func testMagnetHashBase32() {
        // 20 bytes 0x00…0x13 en base32.
        XCTAssertEqual(MagnetHash.extract("magnet:?xt=urn:btih:AAAQEAYEAUDAOCAJBIFQYDIOB4IBCEQT&dn=x"),
                       "000102030405060708090a0b0c0d0e0f10111213")
        XCTAssertEqual(MagnetHash.base32ToHex("MZXW6==="), nil)   // con relleno no es un hash
    }

    func testMagnetWithoutHash() {
        XCTAssertNil(MagnetHash.extract("magnet:?dn=solo-nombre"))
        XCTAssertNil(MagnetHash.extract("magnet:?xt=urn:btih:corto"))
        XCTAssertNil(MagnetHash.extract("magnet:?xt=urn:btih:zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz"))
    }

    func testAutoCleanOnlyWholeItems() {
        let zip = DownloadSource(kind: .torrent, itemID: 1, fileID: nil, zip: true)
        let oneFile = DownloadSource(kind: .torrent, itemID: 1, fileID: 7, zip: false)
        XCTAssertTrue(AutoClean.coversWholeItem(zip, fileCount: 12))
        XCTAssertTrue(AutoClean.coversWholeItem(oneFile, fileCount: 1))
        // Un archivo de varios: el resto sigue en TorBox, no se borra.
        XCTAssertFalse(AutoClean.coversWholeItem(oneFile, fileCount: 12))
        // Elemento sin lista de archivos: no se sabe si está completo.
        XCTAssertFalse(AutoClean.coversWholeItem(oneFile, fileCount: 0))
    }

    func testCellularChoicesAreRoundSizes() {
        XCTAssertEqual(CellularRule.choices, [0, 100_000_000, 500_000_000, 1_000_000_000, 2_000_000_000])
        // Valores binarios guardados por los primeros builds: pasan a la opción equivalente.
        XCTAssertEqual(CellularRule.nearestChoice(100 << 20), 100_000_000)
        XCTAssertEqual(CellularRule.nearestChoice(500 << 20), 500_000_000)
        XCTAssertEqual(CellularRule.nearestChoice(1 << 30), 1_000_000_000)
        XCTAssertEqual(CellularRule.nearestChoice(2 << 30), 2_000_000_000)
        XCTAssertEqual(CellularRule.nearestChoice(0), 0)
    }

    func testSupportCardOncePerBigVersion() {
        let now = Date(timeIntervalSince1970: 2_000_000_000)
        func ask(_ completed: Int, tapped: Bool = false, asked: String = "", last: Date? = nil) -> Bool {
            SupportRule.shouldAsk(completed: completed, tapped: tapped, askedEdition: asked, edition: "0.10",
                                  lastAsked: last, now: now)
        }
        XCTAssertFalse(ask(9))                       // todavía no llega a diez descargas
        XCTAssertTrue(ask(10))                       // primera vez
        XCTAssertFalse(ask(50, asked: "0.10"))       // ya se mostró en esta versión grande
        XCTAssertTrue(ask(50, asked: "0.9"))         // versión grande nueva
        XCTAssertFalse(ask(50, asked: "0.9", last: now.addingTimeInterval(-30 * 86_400)))   // hace un mes: muy pronto
        XCTAssertTrue(ask(50, asked: "0.9", last: now.addingTimeInterval(-91 * 86_400)))
        XCTAssertFalse(ask(50, tapped: true, asked: "0.9"))   // ya abrió una opción de apoyo
    }

    func testCellularPrompt() {
        let limit: Int64 = 500 << 20
        XCTAssertTrue(CellularRule.needsPrompt(size: 1 << 30, threshold: limit, wifiOnly: false, onCellular: true))
        XCTAssertFalse(CellularRule.needsPrompt(size: 1 << 30, threshold: limit, wifiOnly: false, onCellular: false))
        XCTAssertFalse(CellularRule.needsPrompt(size: 1 << 30, threshold: 0, wifiOnly: false, onCellular: true))
        XCTAssertFalse(CellularRule.needsPrompt(size: 1 << 30, threshold: limit, wifiOnly: true, onCellular: true))
        XCTAssertFalse(CellularRule.needsPrompt(size: limit, threshold: limit, wifiOnly: false, onCellular: true))
    }

    func testFolderNames() {
        XCTAssertEqual(LocalFiles.clean("  Series  "), "Series")
        XCTAssertEqual(LocalFiles.clean("a/b:c"), "a-b-c")
        XCTAssertEqual(LocalFiles.clean("..oculto"), "oculto")
        XCTAssertNil(LocalFiles.clean("   "))
        XCTAssertNil(LocalFiles.clean("."))
    }

    func testFoldersCreateRenameMove() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("tbox-test-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        let series = try LocalFiles.createFolder(named: "Series", in: root)
        XCTAssertThrowsError(try LocalFiles.createFolder(named: "Series", in: root))
        let file = root.appendingPathComponent("uno.mp4")
        try Data("x".utf8).write(to: file)

        let moved = try LocalFiles.move(file, to: series)
        XCTAssertTrue(fm.fileExists(atPath: moved.path))
        XCTAssertFalse(fm.fileExists(atPath: file.path))

        let renamed = try LocalFiles.rename(moved, to: "dos.mp4")
        XCTAssertEqual(renamed.lastPathComponent, "dos.mp4")

        // Una carpeta no entra en sí misma ni en una de las suyas.
        let inner = try LocalFiles.createFolder(named: "Temporada 1", in: series)
        XCTAssertThrowsError(try LocalFiles.move(series, to: inner))
        XCTAssertThrowsError(try LocalFiles.move(series, to: series))

        // Al mover «Series», ni ella ni lo que tiene dentro se ofrecen como destino.
        let other = try LocalFiles.createFolder(named: "Cine", in: root)
        XCTAssertEqual(LocalFiles.folders(in: root, excluding: series).map(\.lastPathComponent), [other.lastPathComponent])
        XCTAssertEqual(LocalFiles.folders(in: root).count, 3)
    }

    func testUserTotals() throws {
        let json = """
        {"email": "you@example.com", "plan": 3, "premium_expires_at": "2028-12-28T17:35:43Z",
         "created_at": "2026-06-30T20:20:37Z", "total_bytes_downloaded": 33437441764,
         "total_bytes_uploaded": 10633314304, "torrents_downloaded": 183,
         "web_downloads_downloaded": 18, "usenet_downloads_downloaded": 0}
        """
        let user = try JSONDecoder().decode(UserInfo.self, from: Data(json.utf8))
        XCTAssertEqual(user.totalBytesDownloaded, 33_437_441_764)
        XCTAssertEqual(user.torrentsDownloaded, 183)
        XCTAssertEqual(user.webDownloadsDownloaded, 18)
        XCTAssertNotNil(AccountDates.date(user.createdAt ?? ""))
        // Una cuenta que no trae los totales sigue leyéndose.
        let bare = try JSONDecoder().decode(UserInfo.self, from: Data(#"{"email": "a@b.c", "plan": 0}"#.utf8))
        XCTAssertNil(bare.totalBytesDownloaded)
    }

    func testDaysLeft() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        XCTAssertEqual(AccountDates.daysLeft(until: now.addingTimeInterval(86_400 * 3 + 60), from: now), 3)
        XCTAssertNil(AccountDates.daysLeft(until: now.addingTimeInterval(-5), from: now))
    }

    func testWelcomeNoticeOnly() {
        // Ya vio las novedades de la 0.10: con la 0.10.1 ve solo el aviso corto.
        XCTAssertTrue(WelcomeRule.isNoticeOnly(seen: "0.10.0", edition: "0.10.1"))
        // Viene de una versión grande anterior: ve las novedades completas.
        XCTAssertFalse(WelcomeRule.isNoticeOnly(seen: "0.9.0", edition: "0.10.1"))
        XCTAssertFalse(WelcomeRule.isNoticeOnly(seen: "0.1.0", edition: "0.10.1"))
        // Instalación nueva o ya al día: no aplica.
        XCTAssertFalse(WelcomeRule.isNoticeOnly(seen: "", edition: "0.10.1"))
        XCTAssertFalse(WelcomeRule.isNoticeOnly(seen: "0.10.1", edition: "0.10.1"))
    }
}
