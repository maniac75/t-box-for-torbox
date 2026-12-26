import XCTest

/// Los enlaces que abren un video en otra app: la dirección de TorBox va entera como un solo dato.
final class ExternalPlayerTests: XCTestCase {
    private let url = URL(string: "https://example.com/dl/a%20b.mkv?token=x&file=1+2")!
    private let encoded = "https%3A%2F%2Fexample.com%2Fdl%2Fa%2520b.mkv%3Ftoken%3Dx%26file%3D1%2B2"

    func testOutplayer() {
        XCTAssertEqual(ExternalPlayer.outplayer.link(to: url, filename: "a b.mkv")?.absoluteString,
                       "outplayer://x-callback-url/play?url=" + encoded)
    }

    func testTheOthersStayTheSame() {
        XCTAssertEqual(ExternalPlayer.infuse.link(to: url, filename: "a b.mkv")?.absoluteString,
                       "infuse://x-callback-url/play?url=" + encoded)
        XCTAssertEqual(ExternalPlayer.vlc.link(to: url, filename: "a b.mkv")?.absoluteString,
                       "vlc-x-callback://x-callback-url/stream?url=" + encoded)
        XCTAssertEqual(ExternalPlayer.vidhub.link(to: url, filename: "a b.mkv")?.absoluteString,
                       "open-vidhub://x-callback-url/play?url=" + encoded + "&filename=a%20b.mkv")
    }

    /// Lo que quedó guardado en «Reproductor preferido» debe seguir valiendo.
    func testSavedNames() {
        XCTAssertEqual(ExternalPlayer.allCases.map(\.rawValue), ["infuse", "vlc", "vidhub", "outplayer"])
        XCTAssertEqual(ExternalPlayer.allCases.map(\.name), ["Infuse", "VLC", "VidHub", "Outplayer"])
    }

    // MARK: Cuáles se muestran

    func testOnlyInstalledPlayersAreShown() {
        XCTAssertEqual(ExternalPlayer.visible(installed: [.outplayer, .infuse], hidden: ""), [.infuse, .outplayer])
        XCTAssertEqual(ExternalPlayer.visible(installed: [], hidden: ""), [])
    }

    func testHiddenPlayersAreNotShown() {
        XCTAssertEqual(ExternalPlayer.visible(installed: [.infuse, .vlc, .vidhub], hidden: "vlc,vidhub"), [.infuse])
        // Un nombre desconocido (de otra versión) no estorba.
        XCTAssertEqual(ExternalPlayer.visible(installed: [.vlc], hidden: "otro,,infuse"), [.vlc])
    }

    func testSwitches() {
        var hidden = ExternalPlayer.vlc.setHidden(true, in: "")
        XCTAssertEqual(hidden, "vlc")
        hidden = ExternalPlayer.infuse.setHidden(true, in: hidden)
        XCTAssertTrue(ExternalPlayer.infuse.isHidden(in: hidden))
        XCTAssertTrue(ExternalPlayer.vlc.isHidden(in: hidden))
        hidden = ExternalPlayer.vlc.setHidden(false, in: hidden)
        XCTAssertEqual(hidden, "infuse")
        XCTAssertEqual(ExternalPlayer.infuse.setHidden(false, in: hidden), "")
    }

    /// Lo guardado no se toca: si el preferido no está a la vista vale el de T-Box, y vuelve solo al reinstalarlo.
    func testPreferredFallsBackToTBox() {
        XCTAssertEqual(ExternalPlayer.effectivePreferred("vlc", visible: [.infuse, .vlc]), "vlc")
        XCTAssertEqual(ExternalPlayer.effectivePreferred("vlc", visible: [.infuse]), "builtin")
        XCTAssertEqual(ExternalPlayer.effectivePreferred("builtin", visible: [.infuse]), "builtin")
    }

    /// iOS solo dice si una app está instalada cuando su dirección está declarada en Info.plist.
    func testEveryPlayerIsDeclaredInInfoPlist() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let data = try Data(contentsOf: root.appendingPathComponent("TBox/Info.plist"))
        let plist = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        let declared = Set(plist?["LSApplicationQueriesSchemes"] as? [String] ?? [])
        XCTAssertTrue(declared.contains("feather"))
        for player in ExternalPlayer.allCases {
            let scheme = try XCTUnwrap(player.probe?.scheme)
            XCTAssertTrue(declared.contains(scheme), scheme)
            XCTAssertEqual(player.link(to: url, filename: "x")?.scheme, scheme)
        }
    }

    func testHiddenPlayersGoInTheBackup() throws {
        let name = "tbox-v220-" + UUID().uuidString
        let store = UserDefaults(suiteName: name)!, other = UserDefaults(suiteName: name + "-b")!
        defer { store.removePersistentDomain(forName: name); other.removePersistentDomain(forName: name + "-b") }
        store.set("vlc,vidhub", forKey: "player.hidden")
        XCTAssertEqual(try Backup.restore(Backup.export(from: store, version: "2.2.0"), into: other), 1)
        XCTAssertEqual(other.string(forKey: "player.hidden"), "vlc,vidhub")
    }
}
