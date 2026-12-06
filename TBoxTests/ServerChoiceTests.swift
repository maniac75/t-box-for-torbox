import XCTest

final class ServerChoiceTests: XCTestCase {
    private func m(latency: Double? = nil, quick: Double? = nil, single: [Double] = [], multi: Double? = nil) -> ServerMeasure {
        ServerMeasure(latency: latency, quick: quick, single: single, multi: multi)
    }

    /// El caso real (05-dic): WNAM gana con varias conexiones, LATM con una y con menos latencia.
    func testWatchAndDownloadCanDiffer() {
        let results = [
            "latm": m(latency: 59, single: [459, 470], multi: 500),
            "wnam": m(latency: 209, single: [294, 300], multi: 597),
            "snam": m(latency: 566, single: [189], multi: 162)
        ]
        XCTAssertEqual(ServerChoice.forWatching(results), "latm")
        XCTAssertEqual(ServerChoice.forDownloading(results), "wnam")
        // A menos de 10 % de diferencia con varias conexiones gana el de menor latencia.
        var tie = results
        tie["latm"] = m(latency: 59, single: [459, 470], multi: 541)
        XCTAssertEqual(ServerChoice.forDownloading(tie), "latm")
    }

    func testWatchingPrefersSpeedOverLatency() {
        let results = [
            "near": m(latency: 40, single: [200, 210]),
            "far": m(latency: 200, single: [600, 620])
        ]
        XCTAssertEqual(ServerChoice.forWatching(results), "far")
    }

    /// La prueba real del 06-dic: la latencia de Cloudflare (ERTH) engaña; LATM rinde más del triple.
    func testRealTestOfDecember6() {
        let results = [
            "latm": m(latency: 56, single: [553], multi: 586),
            "hare": m(latency: 61, single: [492], multi: 602),
            "erth": m(latency: 11, single: [153], multi: 797),
            "wnam": m(latency: 171, single: [167]),
            "japn": m(latency: 323, single: [0])
        ]
        XCTAssertEqual(ServerChoice.forWatching(results), "latm")
        XCTAssertEqual(ServerChoice.forDownloading(results), "erth")
    }

    func testWatchingNearTieGoesToLowerLatency() {
        let results = [
            "a": m(latency: 80, single: [500]),
            "b": m(latency: 20, single: [450])   // menos de un 15 % más lento
        ]
        XCTAssertEqual(ServerChoice.forWatching(results), "b")
    }

    func testWatchingPicksTheSteadierWhenLatencyIsSimilar() {
        let results = [
            "a": m(latency: 50, single: [400, 180]),   // inestable: cuenta 180
            "b": m(latency: 70, single: [300, 290])
        ]
        XCTAssertEqual(ServerChoice.forWatching(results), "b")
    }

    func testWatchingFallsBackToTheFastestWhenNoneIsFastEnough() {
        let results = [
            "a": m(latency: 30, quick: 60),
            "b": m(latency: 90, quick: 110)
        ]
        XCTAssertEqual(ServerChoice.forWatching(results), "b")
        XCTAssertNil(ServerChoice.forWatching([:]))
    }

    func testDownloadingBreaksNearTiesByLatency() {
        let results = [
            "a": m(latency: 200, multi: 600),
            "b": m(latency: 60, multi: 560),   // menos de un 10 % más lento
            "c": m(latency: 10, multi: 300)
        ]
        XCTAssertEqual(ServerChoice.forDownloading(results), "b")
    }

    func testConnectionIsTheLimit() {
        XCTAssertTrue(ServerChoice.connectionIsTheLimit(["a": m(multi: 95), "b": m(multi: 92), "c": m(multi: 90)]))
        XCTAssertFalse(ServerChoice.connectionIsTheLimit(["a": m(multi: 600), "b": m(multi: 300)]))
        XCTAssertFalse(ServerChoice.connectionIsTheLimit(["a": m(multi: 600)]))
    }

    func testShortlistAddsCurrentAndClosest() {
        let results = [
            "a": m(quick: 500), "b": m(quick: 400), "c": m(quick: 300), "d": m(quick: 100), "e": m(quick: nil)
        ]
        XCTAssertEqual(ServerChoice.shortlist(results, count: 2, include: ["d", "a", "zzz"]), ["a", "b", "d"])
    }

    func testTravelHint() {
        XCTAssertEqual(TravelHint.evaluate(homeClosest: nil, homeChoice: "latm", nowClosest: "enam", current: "latm", changedAway: false), .none)
        XCTAssertEqual(TravelHint.evaluate(homeClosest: "latm", homeChoice: "latm", nowClosest: "enam", current: "latm", changedAway: false), .away(near: "enam"))
        XCTAssertEqual(TravelHint.evaluate(homeClosest: "latm", homeChoice: "latm", nowClosest: "latm", current: "enam", changedAway: true), .back(home: "latm"))
        // Si lo cambió en casa a propósito, no se le sugiere volver.
        XCTAssertEqual(TravelHint.evaluate(homeClosest: "latm", homeChoice: "latm", nowClosest: "latm", current: "wnam", changedAway: false), .none)
    }

    func testServersDecodeFromTheSpeedtestAnswer() throws {
        let json = #"{"success":true,"data":[{"region":"LATM","name":"nexus-268","domain":"https://x","path":"/dld/100MB.bin","url":"https://nexus-268.latm.tb-cdn.io/dld/100MB.bin","closest":true,"coordinates":{"lat":1,"lng":2}}]}"#
        let env = try JSONDecoder().decode(APIEnvelope<[CDNServer]>.self, from: Data(json.utf8))
        let server = try XCTUnwrap(env.data?.first)
        XCTAssertEqual(server.region, "latm")
        XCTAssertTrue(server.closest)
        XCTAssertEqual(CDNServer.displayName("latm"), "Latin America (LATM)")
        XCTAssertEqual(CDNServer.displayName("xyz"), "XYZ")
    }
}
