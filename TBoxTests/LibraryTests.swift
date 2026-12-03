import XCTest

final class LibraryTests: XCTestCase {
    private func item(_ json: String) throws -> Torrent {
        try JSONDecoder().decode(Torrent.self, from: Data(json.utf8))
    }

    func testContentTypeFollowsTheFiles() throws {
        let movie = try item(#"{"id":1,"name":"M","download_finished":true,"files":[{"id":0,"name":"M/m.mkv","size":9},{"id":1,"name":"M/m.srt","size":1}]}"#)
        XCTAssertEqual(movie.contentType, .video)
        let album = try item(#"{"id":2,"name":"A","download_finished":true,"files":[{"id":0,"name":"A/01.flac","size":9},{"id":1,"name":"A/cover.jpg","size":1}]}"#)
        XCTAssertEqual(album.contentType, .audio)
        let photos = try item(#"{"id":3,"name":"P","download_finished":true,"files":[{"id":0,"name":"P/a.jpg","size":9},{"id":1,"name":"P/notes.pdf","size":1}]}"#)
        XCTAssertEqual(photos.contentType, .image)
        let book = try item(#"{"id":4,"name":"B","download_finished":true,"files":[{"id":0,"name":"b.epub","size":9}]}"#)
        XCTAssertEqual(book.contentType, .book)
        let iso = try item(#"{"id":5,"name":"I","download_finished":true,"files":[{"id":0,"name":"debian.iso","size":9}]}"#)
        XCTAssertEqual(iso.contentType, .other)
        let empty = try item(#"{"id":6,"name":"E"}"#)
        XCTAssertEqual(empty.contentType, .other)
    }

    func testSymbolByExtensionIsTheSameEverywhere() throws {
        XCTAssertEqual(MediaKind.symbol(forExtension: "MKV"), "film")
        XCTAssertEqual(MediaKind.symbol(forExtension: "flac"), "music.note")
        XCTAssertEqual(MediaKind.symbol(forExtension: "heic"), "photo")
        XCTAssertEqual(MediaKind.symbol(forExtension: "epub"), "book")
        XCTAssertEqual(MediaKind.symbol(forExtension: "zip"), "doc.zipper")
        XCTAssertEqual(MediaKind.symbol(forExtension: "srt"), "captions.bubble")
        XCTAssertEqual(MediaKind.symbol(forExtension: ""), "doc")
        // El archivo de un torrent usa la misma tabla.
        let t = try item(#"{"id":1,"name":"M","files":[{"id":0,"name":"M/libro.pdf","size":9}]}"#)
        XCTAssertEqual(t.files[0].symbol, "book")
    }

    func testOnlyReadyTaggedItemsNotDoneYetGoToThePhone() throws {
        var a = try item(#"{"id":1,"name":"listo","download_finished":true,"tags":["iPhone"]}"#)
        a.kind = .torrent
        var b = try item(#"{"id":2,"name":"bajando","progress":0.4,"tags":["iphone"]}"#)
        b.kind = .torrent
        var c = try item(#"{"id":3,"name":"sin etiqueta","download_finished":true,"tags":["movies"]}"#)
        c.kind = .torrent
        var d = try item(#"{"id":1,"name":"web listo","download_finished":true,"tags":["iphone"]}"#)
        d.kind = .web
        let all = [a, b, c, d]
        XCTAssertEqual(Torrent.pendingForPhone(all, done: []).map(\.autoKey), ["torrent-1", "web-1"])
        // Lo que ya se bajó solo una vez no se repite.
        XCTAssertEqual(Torrent.pendingForPhone(all, done: ["torrent-1"]).map(\.autoKey), ["web-1"])
        XCTAssertTrue(Torrent.pendingForPhone(all, done: ["torrent-1", "web-1"]).isEmpty)
    }

    func testNoticeDecoding() throws {
        let json = """
        [{"id":7,"created_at":"2026-01-01T00:00:00Z","title":"Listo","message":"Tu descarga terminó.","action":"url",
          "action_data":"https://torbox.app/dashboard","action_cta":"Ver"},
         {"id":"8","created_at":null,"title":"Aviso","message":"Sin enlace.","action":null,"action_data":null,"action_cta":null},
         {"id":9,"title":"Raro","message":"","action":"url","action_data":"javascript:alert(1)","action_cta":"x"}]
        """
        let list = try JSONDecoder().decode([TorBoxNotice].self, from: Data(json.utf8))
        XCTAssertEqual(list.map(\.id), [7, 8, 9])
        XCTAssertEqual(list[0].actionURL?.host, "torbox.app")
        XCTAssertEqual(list[0].actionTitle, "Ver")
        XCTAssertNil(list[1].actionURL)
        // Solo se aceptan enlaces http(s).
        XCTAssertNil(list[2].actionURL)
    }

    func testUpdateByBuildNumber() {
        XCTAssertEqual(UpdateChecker.build(inNotes: "### Fixed\n- algo\n\nBuild 56 · d45ac29"), 56)
        XCTAssertNil(UpdateChecker.build(inNotes: "sin número"))
        // Versión mayor: siempre es actualización.
        XCTAssertTrue(UpdateChecker.isUpdate(latest: "0.7.0", latestBuild: nil, current: "0.6.1", currentBuild: 56))
        // Misma versión, compilación más nueva: también.
        XCTAssertTrue(UpdateChecker.isUpdate(latest: "0.6.1", latestBuild: 56, current: "0.6.1", currentBuild: 54))
        XCTAssertFalse(UpdateChecker.isUpdate(latest: "0.6.1", latestBuild: 56, current: "0.6.1", currentBuild: 56))
        // Quien tiene una versión de prueba más nueva que la estable no recibe nada.
        XCTAssertFalse(UpdateChecker.isUpdate(latest: "0.6.1", latestBuild: 56, current: "0.7.0", currentBuild: 40))
        // Una compilación hecha a mano (número 1) no se compara por compilación.
        XCTAssertFalse(UpdateChecker.isUpdate(latest: "0.6.1", latestBuild: 56, current: "0.6.1", currentBuild: 1))
        XCTAssertFalse(UpdateChecker.isUpdate(latest: "0.6.1", latestBuild: nil, current: "0.6.1", currentBuild: 54))
    }
}
