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
