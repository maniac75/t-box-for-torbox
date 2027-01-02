import XCTest

final class KeyCheckTests: XCTestCase {
    /// Cada servicio recibe la llave donde la espera, y ninguna va en la dirección.
    func testAsksEachServiceAboutItsOwnKey() throws {
        let gofile = try XCTUnwrap(TransferService.gofile.keyCheck("abc"))
        XCTAssertEqual(gofile.url?.absoluteString, "https://api.gofile.io/accounts/getid")
        XCTAssertEqual(gofile.httpMethod, "GET")
        XCTAssertEqual(gofile.value(forHTTPHeaderField: "Authorization"), "Bearer abc")

        let onefichier = try XCTUnwrap(TransferService.onefichier.keyCheck("abc"))
        XCTAssertEqual(onefichier.url?.absoluteString, "https://api.1fichier.com/v1/user/info.cgi")
        XCTAssertEqual(onefichier.httpMethod, "POST")
        XCTAssertEqual(onefichier.httpBody, Data("{}".utf8))
        XCTAssertEqual(onefichier.value(forHTTPHeaderField: "Content-Type"), "application/json")
        XCTAssertEqual(onefichier.value(forHTTPHeaderField: "Authorization"), "Bearer abc")

        let pixeldrain = try XCTUnwrap(TransferService.pixeldrain.keyCheck("abc"))
        XCTAssertEqual(pixeldrain.url?.absoluteString, "https://pixeldrain.com/api/user")
        XCTAssertEqual(pixeldrain.httpMethod, "GET")
        XCTAssertEqual(pixeldrain.value(forHTTPHeaderField: "Authorization"), "Basic OmFiYw==")
    }

    func testServicesWithSignInHaveNoKeyToCheck() {
        XCTAssertNil(TransferService.googledrive.keyCheck("abc"))
        XCTAssertNil(TransferService.onedrive.keyCheck("abc"))
    }

    /// Solo un 401 dice que la llave está mala. Un límite, un permiso que falta o un servicio caído no lo prueban.
    func testOnlyAClearRefusalRejectsTheKey() {
        XCTAssertEqual(KeyState(status: 200), .accepted)
        XCTAssertEqual(KeyState(status: 401), .rejected)
        for status in [0, 302, 403, 404, 429, 500, 503] { XCTAssertEqual(KeyState(status: status), .unknown, "\(status)") }
    }
}

// MARK: - Novedades de las versiones que se saltó

final class MissedNewsTests: XCTestCase {
    private func versions(since seen: String) -> [String] { WelcomeRule.missed(since: seen).map(\.version) }

    func testShowsEveryVersionSkippedNewestFirst() {
        XCTAssertEqual(versions(since: "1.0.0"), ["2.3.3", "2.3.2", "2.3.1", "2.3.0", "2.2.1", "2.2.0", "2.1.0", "2.0.0"])
        XCTAssertEqual(versions(since: "0.9.0"), ["2.3.3", "2.3.2", "2.3.1", "2.3.0", "2.2.1", "2.2.0", "2.1.0", "2.0.0", "1.0.0"])
    }

    func testComingFromThePreviousVersionShowsOnlyTheLastOne() {
        XCTAssertEqual(versions(since: "2.3.0"), ["2.3.3", "2.3.2", "2.3.1"])
    }

    /// La 2.1.0 salió sin ventana y dejó anotada la 2.0.0: sus novedades tampoco se vieron.
    func testVersionWithoutAWindowIsStillShown() {
        XCTAssertEqual(versions(since: "2.0.0"), ["2.3.3", "2.3.2", "2.3.1", "2.3.0", "2.2.1", "2.2.0", "2.1.0"])
    }

    /// Las versiones se comparan por número: la 0.10 es posterior a la 0.9 y anterior a la 1.0.
    func testComparesByNumber() {
        XCTAssertEqual(versions(since: "0.10.1").last, "1.0.0")
        XCTAssertEqual(versions(since: "2.1.10"), ["2.3.3", "2.3.2", "2.3.1", "2.3.0", "2.2.1", "2.2.0"])
    }

    /// Si volvió de una versión más nueva, igual ve algo: una ventana vacía no sirve.
    func testNeverEmpty() {
        XCTAssertEqual(versions(since: "9.0.0"), ["2.3.2"])
    }

    func testHistoryIsOrderedAndHasNews() {
        let all = WelcomeRule.history.map(\.version)
        XCTAssertEqual(all, all.sorted { $0.compare($1, options: .numeric) == .orderedDescending })
        XCTAssertTrue(WelcomeRule.history.allSatisfy { !$0.items.isEmpty })
    }
}
