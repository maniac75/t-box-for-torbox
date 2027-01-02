import XCTest

/// «TorBox volvió a funcionar» solo se avisa si la página de estado lo confirma.
final class OutageRecoveryTests: XCTestCase {
    private func check(_ notified: [String], _ page: [String: StatusLevel], cdn: String? = "latm") -> ServerPrefs.OutageCheck {
        ServerPrefs.checkNotified(notified, statuses: page.mapValues(\.rawValue), accountCDN: cdn)
    }

    func testRecoveredOnlyWhenThePageSaysSo() {
        for status in [StatusLevel.operational, .degraded] {
            let c = check(["API"], ["API": status])
            XCTAssertEqual(c.pending, [], status.rawValue)
            XCTAssertTrue(c.recovered, status.rawValue)
        }
        // Un estado que no se reconoce, o una mantención, no es haber vuelto.
        for status in [StatusLevel.unknown, .maintenance, .downtime] {
            let c = check(["API"], ["API": status, "Database": .operational])
            XCTAssertEqual(c.pending, ["API"], status.rawValue)
            XCTAssertFalse(c.recovered, status.rawValue)
        }
    }

    func testGoneServicesAreForgottenWithoutANotice() {
        for page in [["Database": StatusLevel.operational], ["API": .notMonitored]] {
            let c = check(["API"], page)
            XCTAssertEqual(c.pending, [])
            XCTAssertFalse(c.recovered)
        }
    }

    func testChangingTheAccountServerIsNotARecovery() {
        for status in [StatusLevel.downtime, .operational] {
            let c = check(["LATM CDN"], ["LATM CDN": status], cdn: "wnam")
            XCTAssertEqual(c.pending, [])
            XCTAssertFalse(c.recovered)
        }
        XCTAssertTrue(check(["LATM CDN"], ["LATM CDN": .operational]).recovered)
    }
}

/// Pruebas de servidor guardadas.
final class SavedServerTestsTests: XCTestCase {
    private func saved(hoursAgo: Double, quick: [String: Double]) -> SavedServerTest {
        let servers = quick.keys.sorted().map { CDNServer(region: $0, url: URL(string: "https://example.com/\($0)")!, closest: $0 == "latm") }
        return SavedServerTest(date: Date().addingTimeInterval(-hoursAgo * 3600), cellular: false, bytesUsed: 0, servers: servers,
                               results: quick.mapValues { ServerMeasure(latency: 50, quick: $0) })
    }

    /// Las versiones anteriores guardaban como válida una prueba hecha con internet cortado.
    func testATestWithoutInternetDoesNotCount() {
        let good = saved(hoursAgo: 5, quick: ["latm": 500, "erth": 100, "wnam": 80])
        let cut = saved(hoursAgo: 1, quick: ["latm": 0, "erth": 0, "wnam": 90])
        XCTAssertEqual(ServerChoice.comparable([good, cut]), [good])
        XCTAssertEqual(ServerChoice.comparable([cut, good]), [good])
        // Que no responda uno solo sí dice algo de ese servidor.
        let one = saved(hoursAgo: 1, quick: ["latm": 500, "erth": 0, "wnam": 90])
        XCTAssertEqual(ServerChoice.comparable([good, one]).count, 2)
    }

    func testAnUnreadableTestIsNotReportedAsNoTest() {
        let store = UserDefaults.standard, key = "cdn.lastResult"
        let before = store.data(forKey: key)
        defer { store.set(before, forKey: key) }
        store.removeObject(forKey: key)
        XCTAssertTrue(ServerPrefs.diagnosticsLine.contains("no server test yet"))
        store.set(Data("x".utf8), forKey: key)
        XCTAssertFalse(ServerPrefs.diagnosticsLine.contains("no server test yet"))
    }
}
