import XCTest

final class PlanAlertRuleTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private func days(_ n: Double) -> Date { now.addingTimeInterval(n * 86_400) }

    private typealias Entry = PlanAlertRule.Entry

    func testSchedulesTheThreeAlerts() {
        let plan = PlanAlertRule.schedule(expiry: days(10), isFree: false, handled: nil, now: now)
        XCTAssertEqual(plan?.upcoming, [Entry(daysBefore: 7, date: days(3)), Entry(daysBefore: 1, date: days(9)),
                                        Entry(daysBefore: 0, date: days(10))])
        XCTAssertEqual(plan?.soonNow, false)
    }

    func testInsideTheWindowAlertsOnce() {
        let expiry = days(2)
        let first = PlanAlertRule.schedule(expiry: expiry, isFree: false, handled: nil, now: now)
        XCTAssertEqual(first?.soonNow, true)
        XCTAssertEqual(first?.upcoming, [Entry(daysBefore: 1, date: days(1)), Entry(daysBefore: 0, date: days(2))])
        XCTAssertEqual(PlanAlertRule.schedule(expiry: expiry, isFree: false, handled: PlanAlertRule.tag(expiry), now: now)?.soonNow, false)
    }

    func testLastDayKeepsOnlyTheExpiryAlert() {
        let plan = PlanAlertRule.schedule(expiry: days(0.5), isFree: false, handled: PlanAlertRule.tag(days(0.5)), now: now)
        XCTAssertEqual(plan?.upcoming, [Entry(daysBefore: 0, date: days(0.5))])
    }

    func testARenewedPlanAlertsAgain() {
        let old = days(2), renewed = days(2.5)
        XCTAssertEqual(PlanAlertRule.schedule(expiry: renewed, isFree: false, handled: PlanAlertRule.tag(old), now: now)?.soonNow, true)
    }

    func testNothingForFreeExpiredOrUnknown() {
        XCTAssertNil(PlanAlertRule.schedule(expiry: days(10), isFree: true, handled: nil, now: now))
        XCTAssertNil(PlanAlertRule.schedule(expiry: days(-1), isFree: false, handled: nil, now: now))
        XCTAssertNil(PlanAlertRule.schedule(expiry: nil, isFree: false, handled: nil, now: now))
    }
}

final class SlotRuleTests: XCTestCase {
    func testLimitsByPlan() {
        XCTAssertEqual(SlotRule.limit(plan: 0, extra: 0), 1)
        XCTAssertEqual(SlotRule.limit(plan: 1, extra: 0), 3)
        XCTAssertEqual(SlotRule.limit(plan: 3, extra: 0), 5)
        XCTAssertEqual(SlotRule.limit(plan: 2, extra: 0), 10)
    }

    func testBoughtSlotsAddUpToTen() {
        XCTAssertEqual(SlotRule.limit(plan: 3, extra: 2), 7)
        XCTAssertEqual(SlotRule.limit(plan: 3, extra: 20), 10)
        XCTAssertEqual(SlotRule.limit(plan: 1, extra: -4), 3)
    }

    func testUnknownPlanHasNoLimit() {
        XCTAssertNil(SlotRule.limit(plan: nil, extra: 0))
        XCTAssertNil(SlotRule.limit(plan: 9, extra: 0))
    }

    func testUserReadsBoughtSlots() throws {
        let json = #"{"email":"a@b.c","plan":3,"additional_concurrent_slots":2}"#
        let user = try JSONDecoder().decode(UserInfo.self, from: Data(json.utf8))
        XCTAssertEqual(user.slotLimit, 7)
        let plain = try JSONDecoder().decode(UserInfo.self, from: Data(#"{"plan":1}"#.utf8))
        XCTAssertEqual(plain.slotLimit, 3)
    }
}

final class PixeldrainTests: XCTestCase {
    func testKeyGoesOnlyWhenGiven() {
        let with = TransferRules.body(kind: .torrent, id: 7, fileID: 2, service: .pixeldrain, key: "abc")
        XCTAssertEqual(with["pixeldrain_token"] as? String, "abc")
        XCTAssertEqual(with["file_id"] as? Int, 2)
        XCTAssertNil(TransferRules.body(kind: .torrent, id: 7, fileID: 2, service: .pixeldrain)["pixeldrain_token"])
        XCTAssertNil(TransferRules.body(kind: .web, id: 7, fileID: nil, service: .pixeldrain, key: "")["pixeldrain_token"])
    }

    func testOnlyPixeldrainNeedsAKey() {
        XCTAssertTrue(TransferService.pixeldrain.needsKey)
        XCTAssertFalse(TransferService.gofile.needsKey)
        XCTAssertFalse(TransferService.onefichier.needsKey)
        XCTAssertEqual(TransferService.pixeldrain.path, "integration/pixeldrain")
        XCTAssertEqual(TransferService.named("pixeldrain"), "Pixeldrain")
    }
}

final class BackupTests: XCTestCase {
    private var suite = ""
    private var store: UserDefaults!

    override func setUp() {
        suite = "backup-tests-\(UUID().uuidString)"
        store = UserDefaults(suiteName: suite)
    }

    override func tearDown() {
        store.removePersistentDomain(forName: suite)
    }

    func testRoundTrip() throws {
        store.set(true, forKey: "downloads.wifiOnly")
        store.set(false, forKey: "library.cleanTitles")
        store.set("vlc", forKey: "player.preferred")
        store.set(2_000_000_000, forKey: "downloads.cellularAskOver")
        store.set(["torrent-1", "web-2"], forKey: "favorites")
        store.set(["a": 12.5], forKey: "playback.positions")
        let data = Backup.export(from: store, version: "1.1.0")

        let other = UserDefaults(suiteName: suite + "-b")!
        defer { other.removePersistentDomain(forName: suite + "-b") }
        XCTAssertEqual(try Backup.restore(data, into: other), 6)
        XCTAssertTrue(other.bool(forKey: "downloads.wifiOnly"))
        XCTAssertEqual(other.object(forKey: "library.cleanTitles") as? Bool, false)
        XCTAssertEqual(other.string(forKey: "player.preferred"), "vlc")
        XCTAssertEqual(other.integer(forKey: "downloads.cellularAskOver"), 2_000_000_000)
        XCTAssertEqual(other.stringArray(forKey: "favorites"), ["torrent-1", "web-2"])
        XCTAssertEqual(other.dictionary(forKey: "playback.positions") as? [String: Double], ["a": 12.5])
    }

    func testSecretsAndCountersStayOut() throws {
        store.set("mi-tema", forKey: "ntfy.topic")
        store.set(true, forKey: "lock.enabled")
        store.set(12, forKey: "support.completed")
        store.set(true, forKey: "downloads.unzip")
        let text = String(decoding: Backup.export(from: store, version: "1.1.0"), as: UTF8.self)
        XCTAssertFalse(text.contains("mi-tema"))
        XCTAssertFalse(text.contains("lock.enabled"))
        XCTAssertFalse(text.contains("support.completed"))
        XCTAssertTrue(text.contains("downloads.unzip"))
    }

    func testRestoreIgnoresWhatIsNotOnTheList() throws {
        let file = #"{"app":"T-Box","format":1,"settings":{"lock.enabled":true,"ntfy.topic":"x","welcome.seen":"9","downloads.unzip":true}}"#
        XCTAssertEqual(try Backup.restore(Data(file.utf8), into: store), 1)
        XCTAssertNil(store.object(forKey: "lock.enabled"))
        XCTAssertNil(store.object(forKey: "ntfy.topic"))
        XCTAssertNil(store.object(forKey: "welcome.seen"))
        XCTAssertTrue(store.bool(forKey: "downloads.unzip"))
    }

    func testWrongTypesAreDropped() throws {
        let file = #"{"app":"T-Box","format":1,"settings":{"downloads.wifiOnly":1,"downloads.deleteAfter":"yes","player.preferred":5,"favorites":"torrent-1","downloads.cellularAskOver":true}}"#
        XCTAssertEqual(try Backup.restore(Data(file.utf8), into: store), 0)
        XCTAssertNil(store.object(forKey: "downloads.wifiOnly"))
        XCTAssertNil(store.object(forKey: "downloads.deleteAfter"))
    }

    func testFavoritesAndPositionsAreAdded() throws {
        store.set(["torrent-1"], forKey: "favorites")
        store.set(["a": 5.0], forKey: "playback.positions")
        let file = #"{"app":"T-Box","format":1,"settings":{"favorites":["web-2","torrent-1"],"playback.positions":{"a":99,"b":7}}}"#
        try Backup.restore(Data(file.utf8), into: store)
        XCTAssertEqual(store.stringArray(forKey: "favorites"), ["torrent-1", "web-2"])
        XCTAssertEqual(store.dictionary(forKey: "playback.positions") as? [String: Double], ["a": 5, "b": 7])
    }

    func testOtherFilesAreRefused() {
        XCTAssertThrowsError(try Backup.read(Data("hola".utf8))) { XCTAssertEqual($0 as? Backup.Failure, .notABackup) }
        XCTAssertThrowsError(try Backup.read(Data(#"{"app":"Otra","format":1,"settings":{}}"#.utf8))) {
            XCTAssertEqual($0 as? Backup.Failure, .notABackup)
        }
        XCTAssertThrowsError(try Backup.read(Data(#"{"app":"T-Box","format":2,"settings":{}}"#.utf8))) {
            XCTAssertEqual($0 as? Backup.Failure, .newerFormat)
        }
    }

    func testSummaryCountsSettingsAndFavorites() throws {
        let file = #"{"app":"T-Box","format":1,"version":"1.1.0","created":"2026-12-25T12:00:00Z","settings":{"favorites":["a","b"],"downloads.unzip":true,"player.preferred":"vlc"}}"#
        let s = try Backup.summary(Data(file.utf8))
        XCTAssertEqual(s.settings, 2)
        XCTAssertEqual(s.favorites, 2)
        XCTAssertEqual(s.version, "1.1.0")
        XCTAssertNotNil(s.created)
    }

    func testFileName() {
        let date = ISO8601DateFormatter().date(from: "2026-12-25T15:00:00Z")!
        XCTAssertTrue(Backup.fileName(now: date).hasPrefix("T-Box-backup-2026-12-2"))
        XCTAssertTrue(Backup.fileName(now: date).hasSuffix(".json"))
    }
}
