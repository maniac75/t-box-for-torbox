import XCTest

final class V100Tests: XCTestCase {
    private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        try JSONDecoder().decode(type, from: Data(json.utf8))
    }

    // MARK: Qué trae un magnet

    func testMagnetInfoDecodes() throws {
        let info = try decode(MagnetInfo.self, """
        {"name":"Big Buck Bunny","hash":"abc","size":300,"trackers":[],"seeds":4,"peers":1,
         "files":[{"name":"Big Buck Bunny/video.mp4","size":250},{"name":"Big Buck Bunny/poster.jpg","size":50}]}
        """)
        XCTAssertEqual(info.name, "Big Buck Bunny")
        XCTAssertEqual(info.size, 300)
        XCTAssertEqual(info.files.count, 2)
        XCTAssertEqual(info.files[0].shortName, "video.mp4")
        XCTAssertEqual(info.files[0].ext, "mp4")
        XCTAssertEqual(info.seeds, 4)
    }

    func testMagnetInfoSumsFilesWhenSizeIsMissing() throws {
        let info = try decode(MagnetInfo.self, #"{"files":[{"name":"a.mkv","size":"10"},{"name":"b.srt","size":5}]}"#)
        XCTAssertEqual(info.size, 15)
        XCTAssertNil(info.name)
    }

    func testMagnetInfoWithoutFiles() throws {
        let info = try decode(MagnetInfo.self, #"{"name":"x","size":7}"#)
        XCTAssertTrue(info.files.isEmpty)
        XCTAssertEqual(info.size, 7)
    }

    // MARK: Magnet para compartir

    func testMagnetLinkBuilds() {
        let hash = "629A2B55B95CBC7A1FEC4A2937B38020A20D496F"
        XCTAssertEqual(MagnetLink.build(hash: hash, name: "Mi video (2026).mp4"),
                       "magnet:?xt=urn:btih:629a2b55b95cbc7a1fec4a2937b38020a20d496f&dn=Mi%20video%20%282026%29.mp4")
    }

    func testMagnetLinkSkipsNameEqualToHash() {
        let hash = "629a2b55b95cbc7a1fec4a2937b38020a20d496f"
        XCTAssertEqual(MagnetLink.build(hash: hash, name: hash), "magnet:?xt=urn:btih:" + hash)
        XCTAssertEqual(MagnetLink.build(hash: hash, name: nil), "magnet:?xt=urn:btih:" + hash)
    }

    func testMagnetLinkRejectsWhatIsNotATorrentHash() {
        XCTAssertNil(MagnetLink.build(hash: "9a4bd0e362ef21c9d95bd9d615fb3607", name: "web"))   // MD5 de un enlace web
        XCTAssertNil(MagnetLink.build(hash: "zz", name: nil))
        XCTAssertNil(MagnetLink.build(hash: "", name: nil))
    }

    func testBuiltMagnetIsReadBackByTheParser() {
        let hash = "629a2b55b95cbc7a1fec4a2937b38020a20d496f"
        let magnet = MagnetLink.build(hash: hash, name: "Hola & chao")!
        XCTAssertEqual(MagnetHash.extract(magnet), hash)
        XCTAssertEqual(LinkParser.parse(magnet).links.first?.kind, .magnet)
    }

    // MARK: Caché de enlaces web

    func testWebHashIsTheMD5OfTheLink() {
        // Valor que entrega TorBox para este enlace de ejemplo de su documentación.
        XCTAssertEqual(WebHash.make("https://website.site/download/123456?filename=hello.png"),
                       "484b93eac20cddf3cdd379754a4cc9df")
        XCTAssertEqual(WebHash.make("https://website.site/download/123456"), "d69e0b720f24907f348fd9ef1b8f624b")
    }

    // MARK: Pagos

    func testSubscriptionDecodes() throws {
        let subs = try decode([Subscription].self, """
        [{"created_at":"2026-06-30T23:13:48Z","subscription_code":"x","plan_code":"247","status":"active",
          "gateway":"patreon","plan_name":"Yearly Standard Plan"}]
        """)
        XCTAssertEqual(subs.first?.planName, "Yearly Standard Plan")
        XCTAssertEqual(subs.first?.isActive, true)
        XCTAssertEqual(Billing.gatewayName(subs[0].gateway), "Patreon")
    }

    func testPaymentsDecodeAndSortNewestFirst() throws {
        let list = try decode([Payment].self, """
        [{"at":"2026-06-30T23:05:56Z","type":"torbox","amount":0,"transaction_id":"a"},
         {"at":"2026-08-05T17:35:43Z","type":"patreon","amount":48,"transaction_id":"c"},
         {"at":"2026-06-30T23:13:48Z","type":"patreon","amount":"28.5","transaction_id":"b"}]
        """)
        let sorted = Billing.sorted(list)
        XCTAssertEqual(sorted.map(\.transactionID), ["c", "b", "a"])
        XCTAssertEqual(sorted[1].amount, 28.5)
        XCTAssertEqual(Billing.gatewayName("torbox"), "TorBox")
        XCTAssertEqual(Billing.gatewayName(""), "—")
    }

    // MARK: Envíos a otros servicios

    func testTransferBody() {
        let torrent = TransferRules.body(kind: .torrent, id: 7, fileID: 2)
        XCTAssertEqual(torrent["type"] as? String, "torrent")
        XCTAssertEqual(torrent["id"] as? Int, 7)
        XCTAssertEqual(torrent["file_id"] as? Int, 2)
        XCTAssertEqual(torrent["zip"] as? Bool, false)
        XCTAssertEqual(TransferRules.body(kind: .web, id: 1, fileID: 0)["type"] as? String, "webdownload")
    }

    func testTransferBodyForAWholeItemIsAZip() {
        let whole = TransferRules.body(kind: .torrent, id: 7, fileID: nil)
        XCTAssertEqual(whole["zip"] as? Bool, true)
        XCTAssertNil(whole["file_id"])
        XCTAssertEqual(whole["id"] as? Int, 7)
    }

    /// Con la forma de un envío fallido real: sin nombre de archivo y con el hash de la descarga.
    func testFailedTransferBecauseTorBoxNoLongerHasTheFile() throws {
        let jobs = try decode([TransferJob].self, """
        [{"id":1,"hash":"EB52BBE3AB0F3D9780A4FD74AA0C91D2","type":"webdownload","integration":"gofile","file_id":0,
          "progress":0,"detail":"Failed to get file for upload. Please try again.","download_url":null,
          "status":"failed","file_name":null},
         {"id":2,"status":"failed","detail":"Invalid token"}]
        """)
        XCTAssertTrue(jobs[0].fileIsGone)
        XCTAssertNil(jobs[0].shortName)
        XCTAssertEqual(jobs[0].hash, "eb52bbe3ab0f3d9780a4fd74aa0c91d2")
        XCTAssertFalse(jobs[1].fileIsGone)
    }

    /// Con la forma real de una descarga web vencida y de una lista.
    func testExpiredItemIsNotReady() throws {
        let items = try decode([Torrent].self, """
        [{"id":1,"hash":"aa","name":"Vencida","size":10,"progress":1,"download_state":"expired","active":false,
          "cached":false,"download_present":false,"download_finished":true,"original_url":"https://example.com/a.pdf"},
         {"id":2,"hash":"bb","name":"Lista","size":10,"progress":1,"download_state":"completed","active":false,
          "cached":true,"download_present":true,"download_finished":true},
         {"id":3,"hash":"cc","name":"Bajando","size":10,"progress":0.4,"download_state":"downloading","active":true,
          "download_present":false,"download_finished":false}]
        """)
        XCTAssertTrue(items[0].isExpired)
        XCTAssertFalse(items[0].isReady)
        XCTAssertFalse(items[0].isInProgress)
        XCTAssertNil(items[0].failureText)
        XCTAssertEqual(items[0].originalURL, "https://example.com/a.pdf")
        XCTAssertTrue(items[1].isReady)
        XCTAssertFalse(items[1].isExpired)
        XCTAssertTrue(items[2].isInProgress)
    }

    func testTransferServices() {
        XCTAssertEqual(TransferService.gofile.path, "integration/gofile")
        XCTAssertEqual(TransferService.onefichier.path, "integration/1fichier")
        XCTAssertTrue(TransferService.gofile.accepts(size: 50_000_000_000))
        XCTAssertTrue(TransferService.onefichier.accepts(size: 2_147_483_647))
        XCTAssertFalse(TransferService.onefichier.accepts(size: 2_147_483_648))
        XCTAssertEqual(TransferService.named("1fichier"), "1fichier")
        XCTAssertEqual(TransferService.named("GOFILE"), "Gofile")
        XCTAssertEqual(TransferService.named(nil), "—")
    }

    /// Con la forma exacta de lo que devolvió TorBox en una subida real a Gofile (24-dic-2026).
    func testTransferJobAsTorBoxSendsIt() throws {
        let jobs = try decode([TransferJob].self, """
        [{"id":425004,"created_at":"2026-12-24T12:17:47.541382+00:00","updated_at":"2026-12-24T12:17:55.907612+00:00",
          "hash":"abc","type":"torrent","integration":"gofile","file_id":0,"zip":false,"progress":1,
          "detail":"Upload complete.","download_url":"https://gofile.io/d/AbCd1234","status":"completed",
          "task_id":"x","file_name":"Some Album/Some Song.m4a"}]
        """)
        XCTAssertEqual(jobs[0].id, 425004)
        XCTAssertTrue(jobs[0].isDone)
        XCTAssertEqual(jobs[0].shortName, "Some Song.m4a")
        XCTAssertEqual(jobs[0].link?.absoluteString, "https://gofile.io/d/AbCd1234")
        XCTAssertEqual(TransferService.named(jobs[0].integration), "Gofile")
    }

    func testTransferJobStates() throws {
        let jobs = try decode([TransferJob].self, """
        [{"id":1,"status":"uploading","progress":0.4,"integration":"gofile","file_name":"a.mp4","download_url":null},
         {"id":2,"status":"completed","progress":1,"integration":"1fichier","file_name":"b.zip","download_url":"https://1fichier.com/?abc"},
         {"id":3,"status":"FAILED","progress":7,"detail":"No file","download_url":"https://xxxx"},
         {"id":4,"status":"completed","progress":1,"download_url":"notalink"}]
        """)
        XCTAssertTrue(jobs[0].isActive)
        XCTAssertNil(jobs[0].link)
        XCTAssertEqual(jobs[1].link?.host, "1fichier.com")
        XCTAssertTrue(jobs[2].isFailed)
        XCTAssertEqual(jobs[2].progress, 1)          // fuera de rango: se acota
        XCTAssertNil(jobs[2].link)                    // un envío fallido no ofrece enlace
        XCTAssertNil(jobs[3].link)                    // ni uno que no es una dirección web
    }
}

final class IncomingFilesTests: XCTestCase {
    private var base: URL!

    override func setUpWithError() throws {
        base = FileManager.default.temporaryDirectory.appendingPathComponent("tbox-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
    }

    override func tearDown() { try? FileManager.default.removeItem(at: base) }

    func testAdoptCopiesTheFileAndKeepsItsName() throws {
        let source = base.appendingPathComponent("some@name with spaces.torrent")
        try Data("d4:infod4:name1:aee".utf8).write(to: source)
        let copy = try IncomingFiles.adopt(source, into: base.appendingPathComponent("in"))
        XCTAssertEqual(copy.lastPathComponent, "some@name with spaces.torrent")
        XCTAssertNotEqual(copy.path, source.path)
        XCTAssertEqual(try Data(contentsOf: copy), try Data(contentsOf: source))
    }

    func testAdoptThrowsWhenTheFileCannotBeRead() {
        let missing = base.appendingPathComponent("missing.torrent")
        XCTAssertThrowsError(try IncomingFiles.adopt(missing, into: base.appendingPathComponent("in")))
    }

    func testPurgeRemovesOnlyOldCopies() throws {
        let dir = base.appendingPathComponent("in")
        let copy = try IncomingFiles.adopt({
            let s = base.appendingPathComponent("a.torrent"); try Data("d".utf8).write(to: s); return s
        }(), into: dir)
        IncomingFiles.purge(in: dir)
        XCTAssertTrue(FileManager.default.fileExists(atPath: copy.path))
        IncomingFiles.purge(in: dir, now: Date().addingTimeInterval(2 * 86_400))
        XCTAssertFalse(FileManager.default.fileExists(atPath: copy.path))
    }

    func testSafeName() {
        XCTAssertEqual(IncomingFiles.safeName("a/b:c.torrent"), "a_b_c.torrent")
        XCTAssertEqual(IncomingFiles.safeName(""), "file.torrent")
    }

    func testSharedFilesTravelInsideTheLink() throws {
        let one = Data("d4:infod4:name1:aee".utf8)
        let two = Data([UInt8(ascii: "d"), 0xFF, 0xFE, 0x3E, 0x3F, UInt8(ascii: "e")])
        let url = try XCTUnwrap(IncomingFiles.shareURL(for: [("a b+c.torrent", one), ("sin-extension", two)]))
        let back = IncomingFiles.payloads(in: url)
        XCTAssertEqual(back.map(\.name), ["a b+c.torrent", "sin-extension.torrent"])
        XCTAssertEqual(back.map(\.data), [one, two])
    }

    func testPayloadsIgnoreWhatIsNotATorrent() throws {
        let url = try XCTUnwrap(IncomingFiles.shareURL(for: [("x.torrent", Data("hola".utf8))]))
        XCTAssertTrue(IncomingFiles.payloads(in: url).isEmpty)
        XCTAssertTrue(IncomingFiles.payloads(in: URL(string: "tbox://add?text=magnet:?xt=urn:btih:abc")!).isEmpty)
    }

    func testStoreWritesTheData() throws {
        let data = Data("d4:infod4:name1:aee".utf8)
        let saved = try IncomingFiles.store(data, name: "uno/dos", into: base)
        XCTAssertEqual(saved.lastPathComponent, "uno_dos.torrent")
        XCTAssertEqual(try Data(contentsOf: saved), data)
    }
}
