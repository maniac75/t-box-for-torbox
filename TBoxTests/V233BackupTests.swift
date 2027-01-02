import XCTest

final class V233BackupTests: XCTestCase {
    private var suite = ""
    private var store: UserDefaults!

    override func setUp() {
        suite = "v233-\(UUID().uuidString)"
        store = UserDefaults(suiteName: suite)
    }

    override func tearDown() { store.removePersistentDomain(forName: suite) }

    private func backup(_ settings: [String: Any]) throws -> Data {
        try JSONSerialization.data(withJSONObject: ["app": "T-Box", "format": 1, "settings": settings])
    }

    func testRestoringDoesNotGoOverTheLimitOfPositions() throws {
        let mine = Dictionary(uniqueKeysWithValues: (0..<150).map { ("mio-\($0)", Double($0)) })
        let old = Dictionary(uniqueKeysWithValues: (0..<150).map { ("viejo-\($0)", Double($0)) })
        store.set(mine, forKey: "playback.positions")
        try Backup.restore(backup(["playback.positions": old]), into: store)
        let all = store.dictionary(forKey: "playback.positions") as? [String: Double] ?? [:]
        XCTAssertEqual(all.count, 200)
        XCTAssertTrue(mine.allSatisfy { all[$0.key] == $0.value })
    }

    private let bothKinds = ItemKind.allCases.map(\.rawValue)

    func testRestoredAutoDownloadSkipsWhatWasAlreadyTagged() throws {
        try Backup.restore(backup(["downloads.autoTagged": true]), into: store)
        XCTAssertEqual(store.stringArray(forKey: Backup.skipTaggedKey), bothKinds)
    }

    func testRestoringTheSameAutoDownloadChangesNothing() throws {
        store.set(true, forKey: "downloads.autoTagged")
        try Backup.restore(backup(["downloads.autoTagged": true, "downloads.autoTag": "iPhone"]), into: store)
        XCTAssertNil(store.object(forKey: Backup.skipTaggedKey))
        // Con otra etiqueta sí: lo que ya la tenía tampoco se baja de golpe.
        try Backup.restore(backup(["downloads.autoTag": "cine"]), into: store)
        XCTAssertEqual(store.stringArray(forKey: Backup.skipTaggedKey), bothKinds)
    }

    func testRestoringWithoutAutoDownloadLeavesNothingPending() throws {
        try Backup.restore(backup(["downloads.autoTagged": false, "downloads.unzip": true]), into: store)
        XCTAssertNil(store.object(forKey: Backup.skipTaggedKey))
    }

    func testThePermissionIsAskedOnlyIfAnAlertIsOn() {
        XCTAssertTrue(Backup.turnsOnAlerts(["notifications.enabled": true]))
        XCTAssertTrue(Backup.turnsOnAlerts(["seeding.alert": true]))
        XCTAssertFalse(Backup.turnsOnAlerts(["notifications.enabled": false, "seeding.alert": true]))
        XCTAssertFalse(Backup.turnsOnAlerts(["downloads.unzip": true]))
    }
}
