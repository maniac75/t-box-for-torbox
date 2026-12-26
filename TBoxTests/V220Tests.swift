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
}
