import XCTest
@testable import TBox

final class AccountListTests: XCTestCase {
    func testAddsAndUpdates() {
        var list = AccountList.upsert([], key: "k1", email: nil, plan: nil)
        XCTAssertEqual(list, [SavedAccount(key: "k1", email: nil, plan: nil)])
        list = AccountList.upsert(list, key: "k1", email: "a@b.c", plan: 3)
        XCTAssertEqual(list, [SavedAccount(key: "k1", email: "a@b.c", plan: 3)])
        list = AccountList.upsert(list, key: "k2", email: "x@y.z", plan: 1)
        XCTAssertEqual(list.map(\.key), ["k1", "k2"])
    }

    func testKnownDataIsNotErased() {
        let list = AccountList.upsert([SavedAccount(key: "k1", email: "a@b.c", plan: 3)], key: "k1", email: nil, plan: nil)
        XCTAssertEqual(list, [SavedAccount(key: "k1", email: "a@b.c", plan: 3)])
    }

    func testSameEmailWithNewKeyReplacesTheOldKey() {
        let old = [SavedAccount(key: "k1", email: "A@b.c", plan: 3), SavedAccount(key: "k2", email: "x@y.z", plan: 1)]
        let list = AccountList.upsert(old, key: "k9", email: "a@B.c", plan: nil)
        XCTAssertEqual(list.map(\.key), ["k9", "k2"])
        XCTAssertEqual(list[0].plan, 3)
    }

    func testRemove() {
        let list = [SavedAccount(key: "k1", email: nil, plan: nil), SavedAccount(key: "k2", email: nil, plan: nil)]
        XCTAssertEqual(AccountList.removing(list, key: "k1").map(\.key), ["k2"])
        XCTAssertEqual(AccountList.removing(list, key: "zz").count, 2)
    }

    func testRoundTripAndBadData() {
        let list = [SavedAccount(key: "k1", email: "a@b.c", plan: 2), SavedAccount(key: "k2", email: nil, plan: nil)]
        XCTAssertEqual(AccountList.decode(AccountList.encode(list)), list)
        XCTAssertEqual(AccountList.decode(nil), [])
        XCTAssertEqual(AccountList.decode("no es json"), [])
        XCTAssertEqual(AccountList.decode(#"[{"key":""}]"#), [])
    }

    func testPlanNames() {
        XCTAssertEqual(AccountList.planName(0), "Free")
        XCTAssertEqual(AccountList.planName(3), "Standard")
        XCTAssertNil(AccountList.planName(nil))
    }
}

final class CastWireTests: XCTestCase {
    func testVarint() {
        XCTAssertEqual([UInt8](CastWire.varint(0)), [0])
        XCTAssertEqual([UInt8](CastWire.varint(127)), [127])
        XCTAssertEqual([UInt8](CastWire.varint(300)), [0xAC, 0x02])
    }

    func testFrameRoundTrip() throws {
        let long = String(repeating: "ñ", count: 400)
        let m = CastWire.Message(source: "sender-0", destination: "receiver-0",
                                 namespace: CastWire.Channel.receiver, payload: #"{"type":"GET_STATUS","x":""# + long + #""}"#)
        var buffer = CastWire.frame(m) + CastWire.frame(m).prefix(7)
        let body = try XCTUnwrap(try CastWire.takeFrame(from: &buffer))
        XCTAssertEqual(CastWire.decode(body), m)
        XCTAssertEqual(buffer.count, 7)
        XCTAssertNil(try CastWire.takeFrame(from: &buffer))
    }

    func testKnownBytes() {
        let m = CastWire.Message(source: "a", destination: "b", namespace: "n", payload: "{}")
        XCTAssertEqual([UInt8](CastWire.frame(m)),
                       [0, 0, 0, 17, 0x08, 0, 0x12, 1, 0x61, 0x1A, 1, 0x62, 0x22, 1, 0x6E, 0x28, 0, 0x32, 2, 0x7B, 0x7D])
    }

    func testFrameWorksOnASlice() throws {
        let m = CastWire.Message(source: "a", destination: "b", namespace: "n", payload: "{}")
        var buffer = Data([9, 9]) + CastWire.frame(m)
        buffer = buffer.dropFirst(2)
        let body = try XCTUnwrap(try CastWire.takeFrame(from: &buffer))
        XCTAssertEqual(CastWire.decode(body), m)
        XCTAssertTrue(buffer.isEmpty)
    }

    func testOversizedAndBrokenFrames() {
        var huge = Data([0x7F, 0xFF, 0xFF, 0xFF, 1, 2])
        XCTAssertThrowsError(try CastWire.takeFrame(from: &huge))
        XCTAssertNil(CastWire.decode(Data([0x12, 0x50, 0x61])))
        XCTAssertNil(CastWire.decode(Data([0xFF])))
        XCTAssertNil(CastWire.decode(Data()))
    }

    private func event(_ namespace: String, _ payload: String) -> CastWire.Event {
        CastWire.event(CastWire.Message(source: "x", destination: "*", namespace: namespace, payload: payload))
    }

    func testReceiverStatus() {
        let payload = #"{"type":"RECEIVER_STATUS","status":{"applications":[{"appId":"CC1AD845","sessionId":"s1","transportId":"t1"}],"volume":{"level":0.5,"muted":false}}}"#
        XCTAssertEqual(event(CastWire.Channel.receiver, payload),
                       .receiver(.init(transportID: "t1", sessionID: "s1", volume: 0.5, muted: false)))
        let other = #"{"type":"RECEIVER_STATUS","status":{"applications":[{"appId":"OTRA","transportId":"t9"}],"volume":{"level":1}}}"#
        XCTAssertEqual(event(CastWire.Channel.receiver, other), .receiver(.init(transportID: nil, sessionID: nil, volume: 1, muted: nil)))
    }

    func testMediaStatus() {
        let payload = #"{"type":"MEDIA_STATUS","status":[{"mediaSessionId":4,"playerState":"PLAYING","currentTime":12.5,"media":{"duration":600}}]}"#
        XCTAssertEqual(event(CastWire.Channel.media, payload),
                       .media(.init(sessionID: 4, state: "PLAYING", position: 12.5, duration: 600, idleReason: nil)))
        XCTAssertEqual(event(CastWire.Channel.media, #"{"type":"MEDIA_STATUS","status":[]}"#), .noMedia)
        let idle = #"{"type":"MEDIA_STATUS","status":[{"mediaSessionId":4,"playerState":"IDLE","idleReason":"ERROR"}]}"#
        XCTAssertEqual(event(CastWire.Channel.media, idle),
                       .media(.init(sessionID: 4, state: "IDLE", position: nil, duration: nil, idleReason: "ERROR")))
    }

    func testOtherEvents() {
        XCTAssertEqual(event(CastWire.Channel.heartbeat, #"{"type":"PING"}"#), .ping)
        XCTAssertEqual(event(CastWire.Channel.media, #"{"type":"LOAD_FAILED"}"#), .loadFailed(nil))
        XCTAssertEqual(event(CastWire.Channel.media, #"{"type":"LOAD_FAILED","requestId":7}"#), .loadFailed(7))
        // Una carga reemplazada por otra no es un rechazo.
        XCTAssertEqual(event(CastWire.Channel.media, #"{"type":"LOAD_CANCELLED","requestId":7}"#), .other)
        // La marca que T-Box puso al mandar el video vuelve en el estado.
        if case .media(let s) = event(CastWire.Channel.media, #"{"type":"MEDIA_STATUS","status":[{"mediaSessionId":1,"playerState":"PLAYING","media":{"duration":10,"customData":{"tbox":"abc"}}}]}"#) {
            XCTAssertEqual(s.mark, "abc")
        } else { XCTFail("no media status") }
        XCTAssertEqual(CastManager.Saved(deviceID: "a", deviceName: "b", title: "c", mark: "d", mayLackAudio: false,
                                         at: Date().addingTimeInterval(-13 * 3600)).isFresh(), false)
        XCTAssertEqual(CastManager.Saved(deviceID: "a", deviceName: "b", title: "c", mark: "d", mayLackAudio: false,
                                         at: Date().addingTimeInterval(-3600)).isFresh(), true)
        XCTAssertEqual(event(CastWire.Channel.receiver, #"{"type":"INVALID_REQUEST"}"#), .other)
        XCTAssertEqual(event(CastWire.Channel.receiver, #"{"type":"LAUNCH_ERROR"}"#), .launchFailed)
        XCTAssertEqual(event(CastWire.Channel.connection, #"{"type":"CLOSE"}"#), .closed)
        XCTAssertEqual(event(CastWire.Channel.media, "basura"), .other)
    }

    func testContentTypes() {
        XCTAssertEqual(CastWire.contentTypes(forFile: "a/b/Peli.MP4"), ["video/mp4"])
        XCTAssertEqual(CastWire.contentTypes(forFile: "x.mkv"), ["video/mp4", "video/x-matroska"])
        XCTAssertEqual(CastWire.contentTypes(forFile: "x.mp3"), ["audio/mpeg"])
        XCTAssertEqual(CastWire.contentTypes(forFile: "sin-extension"), ["video/mp4"])
    }

    func testLoadRequest() {
        let json = CastWire.loadRequest(url: URL(string: "https://example.com/v.mp4")!, title: "V", contentType: "video/mp4",
                                        startAt: -3, requestID: 7)
        XCTAssertEqual(json["type"] as? String, "LOAD")
        XCTAssertEqual(json["currentTime"] as? Double, 0)
        let media = json["media"] as? [String: Any]
        XCTAssertEqual(media?["contentId"] as? String, "https://example.com/v.mp4")
        XCTAssertEqual(media?["streamType"] as? String, "BUFFERED")
    }

    func testManualDevice() {
        XCTAssertEqual(CastDevice.manual(" 192.168.1.20 ")?.name, "192.168.1.20")
        XCTAssertNil(CastDevice.manual(""))
        XCTAssertNil(CastDevice.manual("http://x/y"))
    }
}

final class AccountExtrasTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private func iso(_ offset: TimeInterval) -> String { ISO8601DateFormatter().string(from: now.addingTimeInterval(offset)) }

    private func torrent(active: Bool = true, finished: Bool = true, longTerm: Bool = false, expires: String?) throws -> Torrent {
        let exp = expires.map { "\"\($0)\"" } ?? "null"
        let json = """
        {"id":7,"name":"Sample","size":10,"progress":1,"download_state":"uploading","download_finished":\(finished),
         "download_present":true,"active":\(active),"long_term_seeding":\(longTerm),"expires_at":\(exp)}
        """
        return try JSONDecoder().decode(Torrent.self, from: Data(json.utf8))
    }

    func testSeedingEndNeedsAnActiveFinishedTorrentWithAFutureDate() throws {
        XCTAssertEqual(try torrent(expires: iso(3600)).seedingEnd(now: now), now.addingTimeInterval(3600))
        XCTAssertNil(try torrent(expires: nil).seedingEnd(now: now))
        XCTAssertNil(try torrent(expires: iso(-60)).seedingEnd(now: now))
        XCTAssertNil(try torrent(active: false, expires: iso(3600)).seedingEnd(now: now))
        XCTAssertNil(try torrent(finished: false, expires: iso(3600)).seedingEnd(now: now))
        XCTAssertNil(try torrent(longTerm: true, expires: iso(3600)).seedingEnd(now: now))
    }

    func testSeedingEndsSoonMeansWithinADay() throws {
        XCTAssertTrue(try torrent(expires: iso(23 * 3600)).seedingEndsSoon(now: now))
        XCTAssertFalse(try torrent(expires: iso(25 * 3600)).seedingEndsSoon(now: now))
    }

    func testSeedingAlertFiresTwoHoursBeforeWithinAWeek() throws {
        let soon = try torrent(expires: iso(5 * 3600))
        let late = try torrent(expires: iso(3600))          // ya pasó el momento del aviso
        let far = try torrent(expires: iso(9 * 86_400))
        let plan = SeedingAlertRule.plan([soon, late, far], now: now)
        XCTAssertEqual(plan.count, 1)
        XCTAssertEqual(plan.first?.fire, now.addingTimeInterval(3 * 3600))
    }

    func testUserStatsReadsTotalsAndDays() throws {
        let json = """
        {"general":{"total_downloaded":100,"total_uploaded":40,"ratio":0.4,"airlocked_downloads":5,"airlock_storage_limit":50},
         "bandwidth":[{"date":"2026-01-02T00:00:00Z","bytes_downloaded":30},{"date":"2026-01-01T00:00:00Z","bytes_downloaded":0},
                      {"date":"bad","bytes_downloaded":9}]}
        """
        let stats = UserStats(try JSONDecoder().decode(JSONValue.self, from: Data(json.utf8)))
        XCTAssertEqual(stats.days.map(\.bytes), [0, 30])
        XCTAssertEqual(stats.periodTotal, 30)
        XCTAssertEqual(stats.busiest?.bytes, 30)
        XCTAssertEqual(stats.ratio, 0.4)
        XCTAssertEqual(stats.airlockLimit, 50)
        XCTAssertNil(UserStats(try JSONDecoder().decode(JSONValue.self, from: Data("{}".utf8))).busiest)
    }

    func testTorBoxSettingsReadsValuesAndDefaults() throws {
        let json = #"{"seed_torrents":3,"allow_zipped":false,"append_filename_to_links":true,"email_notifications":true}"#
        let s = TorBoxSettings(try JSONDecoder().decode(JSONValue.self, from: Data(json.utf8)))
        XCTAssertEqual(s.seedTorrents, 3)
        XCTAssertFalse(s.allowZipped)
        XCTAssertTrue(s.appendFilename)
        XCTAssertTrue(s.emailNotifications)
        XCTAssertFalse(s.telegramNotifications)
        XCTAssertEqual(TorBoxSettings(try JSONDecoder().decode(JSONValue.self, from: Data(#"{"seed_torrents":9}"#.utf8))).seedTorrents, 1)
    }

    func testTorrentFileCheck() {
        XCTAssertTrue(TorrentFileCheck.looksLikeTorrent(Data("d8:announce10:http://a.b4:infod4:name1:xee".utf8)))
        XCTAssertFalse(TorrentFileCheck.looksLikeTorrent(Data(#"{"success":false,"error":"X","detail":"nope"}"#.utf8)))
        XCTAssertEqual(TorrentFileCheck.fileName(for: "A/B: C?"), "A B  C.torrent")
        XCTAssertEqual(TorrentFileCheck.fileName(for: "x.torrent"), "x.torrent")
        XCTAssertEqual(TorrentFileCheck.fileName(for: "  "), "torrent.torrent")
    }
}

final class ProFeaturesTests: XCTestCase {
    private func json(_ s: String) throws -> JSONValue { try JSONDecoder().decode(JSONValue.self, from: Data(s.utf8)) }

    func testStreamInfoReadsTracksQualityAndIntro() throws {
        let info = StreamInfo(try json("""
        {"hls_url":"https://example.com/a/master.m3u8","intro_information":{"start_time":60,"end_time":95},
         "metadata":{"video":{"height":1080},
           "audios":[{"codec":"truehd","channel_layout":"7.1","language_full":"English","title":"English"},
                     {"codec":"aac","language":"spa","default":true}],
           "subtitles":[{"language_full":"Spanish","title":"Forced","codec":"subrip"}]}}
        """))
        XCTAssertEqual(info.hlsURL?.absoluteString, "https://example.com/a/master.m3u8")
        XCTAssertEqual(info.audios.map(\.label), ["English · TRUEHD 7.1", "spa · AAC"])
        XCTAssertEqual(info.defaultAudio, 1)
        XCTAssertEqual(info.subtitles.first?.label, "Spanish · Forced · SUBRIP")
        XCTAssertEqual(info.lowerQualities.map(\.height), [720, 480, 360, 240, 144])
        XCTAssertEqual(info.lowerQualities.first?.index, 4)
        XCTAssertEqual(info.introEnd, 95)
    }

    func testStreamInfoWithoutData() throws {
        let info = StreamInfo(try json(#"{"intro_information":{"start_time":0,"end_time":0},"metadata":{}}"#))
        XCTAssertNil(info.hlsURL)
        XCTAssertNil(info.introEnd)
        XCTAssertEqual(info.defaultAudio, 0)
        XCTAssertEqual(info.lowerQualities.count, 8)
    }

    func testCastAudioByCodec() {
        XCTAssertTrue(StreamInfo.castPlaysAudio("aac"))
        XCTAssertTrue(StreamInfo.castPlaysAudio(nil))
        XCTAssertFalse(StreamInfo.castPlaysAudio("truehd"))
        XCTAssertFalse(StreamInfo.castPlaysAudio("dts"))
    }

    func testRSSFeedReadsAndBuildsPayload() throws {
        let feed = try XCTUnwrap(RSSFeed(try json("""
        {"id":4,"name":"Feed","url":"https://example.org/rss","do_regex":"1080p","dont_regex":null,"scan_interval":5,
         "dont_older_than":null,"type":"usenet","torrent_seeding":7,"status":"paused"}
        """)))
        XCTAssertEqual(feed.scanInterval, 10)
        XCTAssertEqual(feed.torrentSeeding, 1)
        XCTAssertTrue(feed.isPaused)
        let edit = feed.payload(creating: false)
        XCTAssertEqual(edit["rss_feed_id"] as? Int, 4)
        XCTAssertNil(edit["url"])
        XCTAssertNil(edit["dont_older_than"])
        XCTAssertEqual(edit["rss_type"] as? String, "usenet")
        let new = feed.payload(creating: true)
        XCTAssertEqual(new["url"] as? String, "https://example.org/rss")
        XCTAssertNil(new["rss_feed_id"])
        XCTAssertNil(RSSFeed(try json(#"{"name":"x"}"#)))
    }

    func testRSSFilterVerdicts() {
        XCTAssertEqual(RSSFilter.verdict(name: "Show.S01E01.1080p", wanted: "1080p|2160p", unwanted: "CAM|TS"), .accepted)
        XCTAssertEqual(RSSFilter.verdict(name: "Show.S01E01.720p", wanted: "1080p|2160p", unwanted: ""), .notWanted)
        XCTAssertEqual(RSSFilter.verdict(name: "Show.1080p.cam", wanted: "1080p", unwanted: "CAM"), .excluded)
        XCTAssertEqual(RSSFilter.verdict(name: "Anything", wanted: "", unwanted: ""), .accepted)
        XCTAssertEqual(RSSFilter.verdict(name: "Anything", wanted: "(", unwanted: ""), .badPattern)
        XCTAssertFalse(RSSFilter.isValid("["))
        XCTAssertTrue(RSSFilter.isValid(""))
    }

    func testRSSItem() throws {
        let item = try XCTUnwrap(RSSItem(try json(#"{"id":1,"name":"A","downloaded":true,"ignored":false,"status":"ok"}"#)))
        XCTAssertTrue(item.downloaded)
        XCTAssertFalse(item.ignored)
    }
}

/// El reproductor propio (MKV y demás): nombres de pistas y créditos de las piezas que trae.
final class EnginePlayerTests: XCTestCase {
    private let es = Locale(identifier: "es")

    func testTrackLabelShowsLanguageNameAndFormat() {
        XCTAssertEqual(EngineTrackLabel.text(name: "", language: "spa", codec: "srt", channels: 0, locale: es), "Español · SRT")
        XCTAssertEqual(EngineTrackLabel.text(name: "Commentary", language: "eng", codec: "aac", channels: 1, locale: es),
                       "Inglés · Commentary · AAC 1.0")
    }

    func testTrackLabelSkipsUnknownLanguageAndRepeatedName() {
        XCTAssertEqual(EngineTrackLabel.text(name: "Track 1", language: "und", codec: "ac3", channels: 6, locale: es), "Track 1 · AC3 5.1")
        XCTAssertEqual(EngineTrackLabel.text(name: " español ", language: "es", codec: "eac3", channels: 8, locale: es), "Español · EAC3 7.1")
        XCTAssertEqual(EngineTrackLabel.text(name: "", language: nil, codec: "dts", channels: 3, locale: es), "DTS 3ch")
    }

    func testPreferredLanguagesAreCodesWithoutRepeats() {
        let codes = EngineTrackLabel.preferredLanguages
        XCTAssertEqual(codes.count, Set(codes).count)
        XCTAssertFalse(codes.contains { $0.contains("-") || $0.contains("_") })
    }

    private var root: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    }

    func testEveryCreditBringsItsLicenseText() throws {
        let folder = root.appendingPathComponent("TBox/Licenses")
        for file in Credits.files {
            let text = try String(contentsOf: folder.appendingPathComponent(file + ".txt"), encoding: .utf8)
            XCTAssertGreaterThan(text.count, 300, file)
        }
        let onDisk = try FileManager.default.contentsOfDirectory(atPath: folder.path)
            .filter { $0.hasSuffix(".txt") }.map { String($0.dropLast(4)) }
        XCTAssertEqual(Set(onDisk), Set(Credits.files))
    }

    func testCreditsNameTheVersionsTheProjectPins() throws {
        let project = try String(contentsOf: root.appendingPathComponent("project.yml"), encoding: .utf8)
        for (package, version) in [("AetherEngine", Credits.engineVersion), ("FFmpegBuild", Credits.ffmpegBuildVersion),
                                   ("LibDovi", Credits.dolbyVisionVersion)] {
            XCTAssertTrue(project.contains("/\(package)\n    exactVersion: \(version)\n"), package)
        }
    }

    func testCreditsLinkToTheExactSource() {
        XCTAssertEqual(Set(Credits.all.map(\.id)).count, Credits.all.count)
        for credit in Credits.all {
            XCTAssertEqual(credit.source.scheme, "https")
            XCTAssertFalse(credit.files.isEmpty, credit.name)
        }
        let engine = Credits.all.first { $0.name == "AetherEngine" }
        XCTAssertEqual(engine?.source.lastPathComponent, Credits.engineVersion)
        XCTAssertEqual(engine?.files, ["AetherEngine.LGPL-3.0", "GPL-3.0"])
        XCTAssertEqual(Credits.items(.player).count + Credits.items(.app).count, Credits.all.count)
    }
}
