import XCTest

/// Las tiendas con las que se puede actualizar T-Box y el enlace que se le pasa a cada una.
final class SideloaderTests: XCTestCase {
    func testLinks() {
        let ipa = "https://github.com/maniac75/t-box-for-torbox/releases/download/v2.4.0/T-Box-2.4.0.ipa"
        let source = "https%3A%2F%2Fraw.githubusercontent.com%2Fmaniac75%2Ft-box-for-torbox%2Fmain%2Fdocs%2Fsource.json"
        XCTAssertEqual(Sideloader.ipaURL(version: "2.4.0").absoluteString, ipa)
        XCTAssertEqual(Sideloader.feather.link(version: "2.4.0").absoluteString, "feather://install/" + ipa)
        XCTAssertEqual(Sideloader.flarestore.link(version: "2.4.0").absoluteString, "flarestore://downloadApp=" + ipa)
        XCTAssertEqual(Sideloader.esign.link(version: "2.4.0").absoluteString, "esign://addsource?url=" + Sideloader.sourceURL)
        XCTAssertEqual(Sideloader.allCases.filter(\.usesSource), [.sidestore, .altstore, .esign])
        XCTAssertEqual(Sideloader.sidestore.link(version: "2.4.0").absoluteString, "sidestore://source?url=" + source)
        XCTAssertEqual(Sideloader.altstore.link(version: "2.4.0").absoluteString, "altstore-classic://source?url=" + source)
    }

    /// Las que están en el iPhone van primero; las demás se ven igual, pero atenuadas.
    func testInstalledGoFirst() {
        XCTAssertEqual(Sideloader.ordered(installed: []), [.feather, .sidestore, .altstore, .flarestore, .esign])
        XCTAssertEqual(Sideloader.ordered(installed: [.flarestore, .sidestore]), [.sidestore, .flarestore, .feather, .altstore, .esign])
    }

    /// iOS solo dice si una app está instalada cuando su dirección está declarada en Info.plist.
    func testEveryStoreIsDeclaredInInfoPlist() throws {
        let data = try Data(contentsOf: Self.root.appendingPathComponent("TBox/Info.plist"))
        let plist = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        let declared = Set(plist?["LSApplicationQueriesSchemes"] as? [String] ?? [])
        for store in Sideloader.allCases {
            let scheme = try XCTUnwrap(store.probe.scheme)
            XCTAssertTrue(declared.contains(scheme), scheme)
            XCTAssertEqual(store.link(version: "2.4.0").scheme, scheme)
        }
    }

    /// La página de instalación abre las mismas tiendas con los mismos enlaces, y los README tienen un botón para cada una.
    func testInstallPageAndReadmesOfferTheSameStores() throws {
        let page = try String(contentsOf: Self.root.appendingPathComponent("docs/install.html"), encoding: .utf8)
        for store in Sideloader.allCases {
            let start = try XCTUnwrap(store.link(version: "x").absoluteString.components(separatedBy: "http").first)
            XCTAssertTrue(page.contains("'\(start)'"), start)
            for file in ["README.md", "README.es.md"] {
                let text = try String(contentsOf: Self.root.appendingPathComponent(file), encoding: .utf8)
                XCTAssertTrue(text.contains("install.html?v=stable&app=\(store.rawValue)\""), "\(file) \(store.rawValue)")
                XCTAssertTrue(text.contains("docs/buttons/\(store.rawValue).svg"), "\(file) \(store.rawValue)")
            }
            XCTAssertTrue(FileManager.default.fileExists(atPath: Self.root.appendingPathComponent("docs/buttons/\(store.rawValue).svg").path))
        }
    }

    private static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
}

/// Cuándo se abre sola la ventana de actualización.
final class UpdatePromptTests: XCTestCase {
    func testOpensOncePerVersion() {
        XCTAssertTrue(UpdatePrompt.isDue(available: true, key: "2.4.0-120", shown: ""))
        XCTAssertFalse(UpdatePrompt.isDue(available: true, key: "2.4.0-120", shown: "2.4.0-120"))
        XCTAssertTrue(UpdatePrompt.isDue(available: true, key: "2.5.0-130", shown: "2.4.0-120"))
    }

    /// Una corrección con el mismo número de versión también cuenta como nueva.
    func testNewBuildOfTheSameVersion() {
        XCTAssertNotEqual(UpdatePrompt.key(version: "2.4.0", build: 120), UpdatePrompt.key(version: "2.4.0", build: 121))
        XCTAssertEqual(UpdatePrompt.key(version: "2.4.0", build: nil), "2.4.0-0")
    }

    func testNothingToShowWhenUpToDate() {
        XCTAssertFalse(UpdatePrompt.isDue(available: false, key: "2.4.0-120", shown: ""))
    }

    /// La ventana también se abre desde Cuenta sin actualización pendiente: ahí ofrece la versión instalada,
    /// nunca una anterior (quien prueba una versión todavía no publicada tiene una mayor que la estable).
    func testOffersTheInstalledVersionWhenUpToDate() {
        XCTAssertEqual(UpdatePrompt.version(available: true, latest: "2.4.0", current: "2.3.0"), "2.4.0")
        XCTAssertEqual(UpdatePrompt.version(available: false, latest: "2.4.0", current: "2.4.0"), "2.4.0")
        XCTAssertEqual(UpdatePrompt.version(available: false, latest: "2.3.0", current: "2.4.0"), "2.4.0")
        XCTAssertEqual(UpdatePrompt.version(available: false, latest: nil, current: "2.4.0"), "2.4.0")
    }
}
