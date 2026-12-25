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
