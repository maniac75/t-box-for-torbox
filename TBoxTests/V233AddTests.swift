import XCTest

/// Lo que llega con la hoja Agregar abierta se suma a lo que ya hay, y al enviar solo sale lo que entró bien.
final class AddDraftTests: XCTestCase {
    private let torrentHash = String(repeating: "a", count: 40)

    func testWhatArrivesIsAddedToWhatIsThere() {
        XCTAssertEqual(AddDraft.adding("https://b.example/2", to: "https://a.example/1"),
                       "https://a.example/1\nhttps://b.example/2")
        // Con el cuadro vacío queda tal como llegó.
        XCTAssertEqual(AddDraft.adding("Mira esto https://a.example/1", to: " \n"), "Mira esto https://a.example/1")
        XCTAssertEqual(AddDraft.adding("  \n", to: "https://a.example/1"), "https://a.example/1")
    }

    func testWhatIsAlreadyThereIsNotRepeated() {
        XCTAssertEqual(AddDraft.adding("https://a.example/1", to: "https://a.example/1"), "https://a.example/1")
        // El mismo torrent con otro nombre u otros trackers sigue siendo el mismo.
        let magnet = "magnet:?xt=urn:btih:\(torrentHash)&dn=uno"
        XCTAssertEqual(AddDraft.adding("magnet:?xt=urn:btih:\(torrentHash.uppercased())&dn=dos", to: magnet), magnet)
        // De varias líneas, entra solo lo nuevo, y una sola vez.
        XCTAssertEqual(AddDraft.adding("https://a.example/1\nhttps://b.example/2\nhttps://b.example/2", to: "https://a.example/1"),
                       "https://a.example/1\nhttps://b.example/2")
    }

    func testOnlyWhatWasSentLeavesTheBox() {
        let sent: Set<String> = ["https://a.example/1"]
        // Falló la segunda y la tercera se pegó durante el envío: las dos siguen ahí.
        XCTAssertEqual(AddDraft.removing(sent, from: "https://a.example/1\nhttps://b.example/2\nhttps://c.example/3"),
                       "https://b.example/2\nhttps://c.example/3")
        XCTAssertEqual(AddDraft.removing(sent, from: "https://a.example/1\n"), "")
        // Lo no reconocido se queda, para corregirlo.
        XCTAssertEqual(AddDraft.removing(sent, from: "hola https://a.example/1"), "hola")
        // Los enlaces que se corrigen al enviarlos se reconocen por el valor corregido.
        let list = "https://www.youtube.com/watch?v=abc&list=xyz"
        let value = LinkParser.parse(list).links[0].value
        XCTAssertNotEqual(value, list)
        XCTAssertEqual(AddDraft.removing([value], from: list), "")
    }

    func testFilesWithTheSameNameButDifferentContentAreKept() throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: base) }
        let first = try IncomingFiles.store(Data("d1".utf8), name: "a.torrent", into: base)
        let again = try IncomingFiles.store(Data("d1".utf8), name: "a.torrent", into: base)
        let other = try IncomingFiles.store(Data("d2".utf8), name: "a.torrent", into: base)
        XCTAssertEqual(AddDraft.adding([again, other], to: [first]), [first, other])
    }
}

final class AddAnswersTests: XCTestCase {
    func testAsksForEveryWebLinkInBatches() async throws {
        let hashes = (0..<250).map { String(format: "%032x", $0) }
        let api = FakeTorBox.api { request in
            XCTAssertTrue(request.url?.path.hasSuffix("webdl/checkcached") == true)
            let asked = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems?
                .filter { $0.name == "hash" }.compactMap(\.value) ?? []
            XCTAssertLessThanOrEqual(asked.count, 100)
            return (200, #"{"success":true,"data":["# + asked.map { "{\"hash\":\"\($0)\"}" }.joined(separator: ",") + "]}")
        }
        let cached = try await api.cachedWebHashes(hashes)
        XCTAssertEqual(cached, Set(hashes))
    }

    /// Solo si TorBox contestó se puede decir que no encontró el torrent.
    func testNoConnectionIsNotTheSameAsNotFound() {
        XCTAssertTrue(MagnetInfo.wasNotFound(APIError.api("not found")))
        XCTAssertTrue(MagnetInfo.wasNotFound(APIError.http(404, nil)))
        XCTAssertTrue(MagnetInfo.wasNotFound(APIError.decoding("torrentinfo")))
        XCTAssertFalse(MagnetInfo.wasNotFound(URLError(.notConnectedToInternet)))
        XCTAssertFalse(MagnetInfo.wasNotFound(APIError.http(401, nil)))
        XCTAssertFalse(MagnetInfo.wasNotFound(APIError.http(503, nil)))
    }
}
