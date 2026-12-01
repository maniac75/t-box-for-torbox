import XCTest

/// Las piezas delicadas de la descarga en varias partes, y lo nuevo de la biblioteca (etiquetas y búsqueda).
final class TurboTests: XCTestCase {
    private func job(total: Int64) -> TurboJob {
        TurboJob.make(original: URL(string: "https://example.com/a")!, url: URL(string: "https://example.com/b")!,
                      name: "archivo.bin", toPhotos: false, total: total, itemID: 1, foreground: false,
                      source: DownloadSource(kind: .torrent, itemID: 7, fileID: 3, zip: false))
    }

    func testPartsCoverTheWholeFile() {
        let totals: [Int64] = [33_554_432, 100_000_001, 268_435_456, 5_000_000_123]
        for total in totals {
            let j = job(total: total)
            XCTAssertEqual(j.partCount, total >= 268_435_456 ? 6 : 4)
            XCTAssertEqual(j.starts.first, 0)
            XCTAssertEqual(j.ends.last, total - 1)
            for i in 1..<j.partCount {
                XCTAssertEqual(j.starts[i], j.ends[i - 1] + 1)
            }
            var sum: Int64 = 0
            for i in 0..<j.partCount { sum += j.size(i) }
            XCTAssertEqual(sum, total)
        }
    }

    func testTaskDescriptionRoundTrip() {
        let parsed = TurboStore.parse(TurboStore.describe("ABC-123", 4))
        XCTAssertEqual(parsed?.jobID, "ABC-123")
        XCTAssertEqual(parsed?.index, 4)
        XCTAssertNil(TurboStore.parse("photos::video.mp4"))
        XCTAssertNil(TurboStore.parse(nil))
    }

    func testJobIsSavedWithItsSource() throws {
        let j = job(total: 40_000_000)
        let data = try JSONEncoder().encode(j)
        let back = try JSONDecoder().decode(TurboJob.self, from: data)
        XCTAssertEqual(back.source, j.source)
        XCTAssertEqual(back.starts, j.starts)
        XCTAssertEqual(back.ends, j.ends)

        // Un trabajo guardado por una versión anterior no trae "source".
        var old = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        old.removeValue(forKey: "source")
        let legacy = try JSONDecoder().decode(TurboJob.self, from: JSONSerialization.data(withJSONObject: old))
        XCTAssertNil(legacy.source)
        XCTAssertEqual(legacy.total, j.total)
    }

    func testMergeJoinsThePartsAndFreesThem() throws {
        let j = job(total: 40_000_000)
        defer { TurboStore.remove(j.jobID) }
        var expected = Data()
        for i in 0..<j.partCount {
            let chunk = Data(repeating: UInt8(65 + i), count: Int(j.size(i)))
            try chunk.write(to: TurboStore.partURL(j.jobID, i))
            expected.append(chunk)
        }
        let dest = FileManager.default.temporaryDirectory.appendingPathComponent("tbox-merge-\(UUID().uuidString).bin")
        defer { try? FileManager.default.removeItem(at: dest) }

        try TurboStore.merge(j, into: dest)

        let merged = try Data(contentsOf: dest)
        XCTAssertEqual(merged.count, expected.count)
        XCTAssertTrue(merged == expected)
        // Cada tramo se borra al copiarlo: unir no debe pedir el doble de espacio.
        let folder = TurboStore.root.appendingPathComponent(j.jobID, isDirectory: true)
        for i in 0..<j.partCount {
            XCTAssertFalse(FileManager.default.fileExists(atPath: folder.appendingPathComponent("\(i).part").path))
        }
    }

    func testMergeFailsWhenAPartIsShort() throws {
        let j = job(total: 40_000_000)
        defer { TurboStore.remove(j.jobID) }
        for i in 0..<j.partCount {
            // El último tramo queda con un byte menos.
            let count = Int(j.size(i)) - (i == j.partCount - 1 ? 1 : 0)
            try Data(repeating: 1, count: count).write(to: TurboStore.partURL(j.jobID, i))
        }
        let dest = FileManager.default.temporaryDirectory.appendingPathComponent("tbox-short-\(UUID().uuidString).bin")
        XCTAssertThrowsError(try TurboStore.merge(j, into: dest))
        XCTAssertFalse(FileManager.default.fileExists(atPath: dest.path))
    }

    func testOrphanFoldersAreRemoved() {
        let keep = "keep-\(UUID().uuidString)"
        let drop = "drop-\(UUID().uuidString)"
        _ = TurboStore.dir(keep)
        _ = TurboStore.dir(drop)
        TurboStore.removeOrphans(keeping: [keep])
        XCTAssertTrue(FileManager.default.fileExists(atPath: TurboStore.root.appendingPathComponent(keep).path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: TurboStore.root.appendingPathComponent(drop).path))
        TurboStore.remove(keep)
    }

    func testSearchFindsFilesAndTags() throws {
        let json = """
        {"id":5,"name":"Pack","size":10,"download_finished":true,"tags":["Series"," "],
         "files":[{"id":0,"name":"Pack/Capítulo 03.mkv","short_name":"Capítulo 03.mkv","size":5}]}
        """
        let t = try JSONDecoder().decode(Torrent.self, from: Data(json.utf8))
        XCTAssertEqual(t.tags, ["Series"])
        XCTAssertTrue(t.matches("capitulo 03"))
        XCTAssertTrue(t.matches("series"))
        XCTAssertTrue(t.matches("  pack "))
        XCTAssertTrue(t.matches(""))
        XCTAssertFalse(t.matches("otra cosa"))
        XCTAssertEqual(t.symbol, "film")
    }

    func testItemWithoutTagsOrFiles() throws {
        let t = try JSONDecoder().decode(Torrent.self, from: Data(#"{"id":1,"name":"X","tags":null}"#.utf8))
        XCTAssertEqual(t.tags, [])
        XCTAssertEqual(t.symbol, "arrow.down.doc")
    }
}
