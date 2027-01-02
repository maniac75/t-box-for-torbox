import XCTest

/// Responde en lugar de TorBox, sin red. Cada prueba deja en `reply` lo que TorBox contestaría.
final class FakeTorBox: URLProtocol {
    static var reply: (URLRequest) throws -> (status: Int, body: String) = { _ in (200, "{}") }
    static var requests: [URLRequest] = []

    static func api(_ reply: @escaping (URLRequest) throws -> (status: Int, body: String)) -> TorBoxAPI {
        Self.reply = reply
        requests = []
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [FakeTorBox.self]
        return TorBoxAPI(apiKey: "test-key", configuration: config)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        Self.requests.append(request)
        do {
            let r = try Self.reply(request)
            let response = HTTPURLResponse(url: request.url!, statusCode: r.status, httpVersion: nil,
                                           headerFields: ["Content-Type": "application/json"])!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data(r.body.utf8))
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }
}

/// true si la operación lanza un error.
private func fails(_ work: () async throws -> Void) async -> Bool {
    do { try await work(); return false } catch { return true }
}

/// Lo que TorBox contesta no debe darse por bueno cuando no lo es.
final class TorBoxAnswersTests: XCTestCase {
    func testDeletingConversationsChecksTheAnswer() async {
        let refused = FakeTorBox.api { _ in (200, #"{"success":false,"detail":"no"}"#) }
        let one = await fails { try await refused.deleteAssistantConversation("abc") }
        let all = await fails { try await refused.deleteAllAssistantConversations() }
        XCTAssertTrue(one)
        XCTAssertTrue(all)
        // Una respuesta aceptada, aunque venga sin cuerpo, sigue siendo un borrado.
        for body in [#"{"success":true,"data":null}"#, ""] {
            let accepted = FakeTorBox.api { _ in (200, body) }
            let failed = await fails { try await accepted.deleteAssistantConversation("abc") }
            XCTAssertFalse(failed, body)
        }
    }

    func testMissingSettingsAreNotShownAsReal() async throws {
        let none = FakeTorBox.api { _ in (200, #"{"success":true,"data":{"id":1}}"#) }
        let settings = await fails { _ = try await none.torBoxSettings() }
        let server = await fails { _ = try await none.cdnSelection() }
        XCTAssertTrue(settings)
        XCTAssertTrue(server)

        let real = FakeTorBox.api { _ in
            (200, #"{"success":true,"data":{"settings":{"allow_zipped":0,"email_notifications":1,"cdn_selection":null}}}"#)
        }
        let read = try await real.torBoxSettings()
        XCTAssertFalse(read.allowZipped)
        XCTAssertTrue(read.emailNotifications)
        let code = try await real.cdnSelection()
        XCTAssertEqual(code, CDNServer.autoCode)
    }

    func testAsksForEveryHashInBatches() async throws {
        let hashes = (0..<250).map { String(format: "%040x", $0) }
        // TorBox tiene guardados todos: ninguno debe quedar como «habrá que descargarlo».
        let api = FakeTorBox.api { request in
            let asked = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems?
                .filter { $0.name == "hash" }.compactMap(\.value) ?? []
            XCTAssertLessThanOrEqual(asked.count, 100)
            return (200, #"{"success":true,"data":["# + asked.map { "{\"hash\":\"\($0)\"}" }.joined(separator: ",") + "]}")
        }
        let cached = try await api.cachedHashes(hashes)
        XCTAssertEqual(cached, Set(hashes))
        XCTAssertEqual(FakeTorBox.requests.count, 3)
    }
}

/// Si la página de estado cambia los nombres de sus estados, no se puede decir que todo anda bien.
final class StatusFormatTests: XCTestCase {
    private func page(api: String, torrents: String) -> StatusPage? {
        StatusPage.parse(Data(#"""
        {"included":[
        {"id":"1","type":"status_page_section","attributes":{"name":"Main Resources","position":0}},
        {"id":"2","type":"status_page_section","attributes":{"name":"Torrent Service","position":1}},
        {"id":"10","type":"status_page_resource","attributes":{"status_page_section_id":1,"public_name":"API","status":"\#(api)"}},
        {"id":"11","type":"status_page_resource","attributes":{"status_page_section_id":2,"public_name":"Public torrents","status":"\#(torrents)"}}
        ]}
        """#.utf8))
    }

    func testUnknownNamesAreNotOK() throws {
        XCTAssertNil(page(api: "up", torrents: "up"))
        XCTAssertEqual(ServiceSummary.make(page(api: "up", torrents: "up"), accountCDN: nil).level, .unknown)
        XCTAssertEqual(ServiceSummary.make(try XCTUnwrap(page(api: "outage", torrents: "operational")), accountCDN: nil).level, .unknown)
        XCTAssertEqual(ServiceSummary.make(try XCTUnwrap(page(api: "outage", torrents: "downtime")), accountCDN: nil).level, .degraded)
        XCTAssertEqual(ServiceSummary.make(try XCTUnwrap(page(api: "operational", torrents: "otro")), accountCDN: nil).level, .ok)
        XCTAssertEqual(ServiceSummary.make(try XCTUnwrap(page(api: "not_monitored", torrents: "operational")), accountCDN: nil).level, .ok)
    }
}

/// «No hay» y «no se pudo leer» son cosas distintas.
final class ReadOrFailTests: XCTestCase {
    func testWebhook() async throws {
        let set = FakeTorBox.api { _ in (200, #"{"success":true,"data":{"settings":{"webhook_url":"https://example.com/hook"}}}"#) }
        let url = try await set.webhookURL()
        XCTAssertEqual(url, "https://example.com/hook")
        for body in [#"{"success":true,"data":{"settings":{"webhook_url":""}}}"#, #"{"success":true,"data":{"settings":{"webhook_url":null}}}"#] {
            let none = FakeTorBox.api { _ in (200, body) }
            let empty = try await none.webhookURL()
            XCTAssertNil(empty)
        }
        for reply: (Int, String) in [(500, "{}"), (200, "<html>"), (200, #"{"success":true,"data":{}}"#), (200, #"{"success":false}"#)] {
            let broken = FakeTorBox.api { _ in reply }
            let failed = await fails { _ = try await broken.webhookURL() }
            XCTAssertTrue(failed, reply.1)
            let old = await broken.currentWebhookURL()
            XCTAssertNil(old)
        }
    }

    func testConversationIsGoneOnlyIfTorBoxSaysSo() async throws {
        for reply: (Int, String) in [(404, "{}"), (400, #"{"success":false,"error":"ITEM_NOT_FOUND"}"#)] {
            let gone = FakeTorBox.api { _ in reply }
            let thread = try await gone.assistantConversationIfExists("abc")
            XCTAssertNil(thread)
        }
        let offline = FakeTorBox.api { _ in throw URLError(.notConnectedToInternet) }
        let down = FakeTorBox.api { _ in (502, "") }
        let b = await fails { _ = try await down.assistantConversationIfExists("abc") }
        XCTAssertTrue(b)
        FakeTorBox.reply = { _ in throw URLError(.notConnectedToInternet) }
        let a = await fails { _ = try await offline.assistantConversationIfExists("abc") }
        XCTAssertTrue(a)
    }

    func testDamagedAccountListIsNotAnEmptyOne() {
        XCTAssertNil(AccountList.read("no es json"))
        XCTAssertEqual(AccountList.read("[]"), [])
        let saved = [SavedAccount(key: "k1", email: "a@b.c", plan: 2), SavedAccount(key: "k2", email: nil, plan: nil)]
        XCTAssertEqual(AccountList.read(AccountList.encode(saved)), saved)
        let merged = AccountList.merge(saved: saved, current: [SavedAccount(key: "k2", email: "x@y.z", plan: 1), SavedAccount(key: "k3", email: nil, plan: nil)])
        XCTAssertEqual(merged.map(\.key), ["k1", "k2", "k3"])
        XCTAssertEqual(merged[1].email, "x@y.z")
    }

    func testEachAccountKeepsItsTopic() throws {
        let store = try XCTUnwrap(UserDefaults(suiteName: "tbox.tests.topics"))
        store.removePersistentDomain(forName: "tbox.tests.topics")
        XCTAssertNil(AccountTopics.topic(for: "a", in: store))
        AccountTopics.set("tbox-1", for: "a", in: store)
        AccountTopics.set("tbox-2", for: "b", in: store)
        XCTAssertEqual(AccountTopics.topic(for: "a", in: store), "tbox-1")
        AccountTopics.set(nil, for: "a", in: store)
        XCTAssertNil(AccountTopics.topic(for: "a", in: store))
        XCTAssertEqual(AccountTopics.topic(for: "b", in: store), "tbox-2")
        XCTAssertEqual(AccountTopics.topic(inWebhook: "https://ntfy.sh/tbox-abc"), "tbox-abc")
        XCTAssertNil(AccountTopics.topic(inWebhook: "https://ntfy.sh/otro"))
        XCTAssertNil(AccountTopics.topic(inWebhook: "https://example.com/tbox-abc"))
    }

    func testEnteringAnAccountKeepsTheCurrentTopicIfNoneIsSaved() throws {
        let store = try XCTUnwrap(UserDefaults(suiteName: "tbox.tests.entering"))
        store.removePersistentDomain(forName: "tbox.tests.entering")
        // Ajustes restaurados sin sesión: el tema vigente no se pierde al entrar.
        XCTAssertEqual(AccountTopics.entering("a", current: "tbox-1", in: store), "tbox-1")
        XCTAssertNil(AccountTopics.entering("a", current: nil, in: store))
        AccountTopics.set("tbox-2", for: "a", in: store)
        XCTAssertEqual(AccountTopics.entering("a", current: nil, in: store), "tbox-2")
        XCTAssertEqual(AccountTopics.entering("a", current: "tbox-1", in: store), "tbox-2")
    }

    func testUpdateIsConfirmedOnlyWithARecentCheck() {
        let now = Date()
        XCTAssertTrue(UpdateChecker.isFresh(checkedAt: now.addingTimeInterval(-3600), failed: false, now: now))
        XCTAssertFalse(UpdateChecker.isFresh(checkedAt: now.addingTimeInterval(-3600), failed: true, now: now))
        XCTAssertFalse(UpdateChecker.isFresh(checkedAt: now.addingTimeInterval(-90_000), failed: false, now: now))
        XCTAssertFalse(UpdateChecker.isFresh(checkedAt: nil, failed: false, now: now))
    }
}

/// Cuándo se reintenta la biblioteca, cuándo se calla un corte y qué cuenta como «no hay cupos».
final class LibraryRetryTests: XCTestCase {
    func testRetriesSoonAndThenLessOften() {
        var retry = RefreshRetry()
        XCTAssertFalse(retry.isDue())
        var waits: [Int] = []
        for _ in 0..<6 {
            retry.failed()
            var rounds = 1
            while !retry.isDue() { rounds += 1 }
            waits.append(rounds)
        }
        XCTAssertEqual(waits, [1, 2, 4, 8, 12, 12])
        retry.succeeded()
        XCTAssertFalse(retry.isDue())
        XCTAssertEqual(retry, RefreshRetry())
    }

    func testAShortCutIsHiddenOnlyWithSomethingOnScreen() {
        XCTAssertTrue(RefreshRetry.hides(transientOnly: true, failures: 1, hasSomethingToShow: true))
        XCTAssertFalse(RefreshRetry.hides(transientOnly: true, failures: 1, hasSomethingToShow: false))
        XCTAssertFalse(RefreshRetry.hides(transientOnly: true, failures: 3, hasSomethingToShow: true))
        XCTAssertFalse(RefreshRetry.hides(transientOnly: false, failures: 1, hasSomethingToShow: true))
    }

    func testOnlyAnAnswerFromTorBoxIsARefusal() {
        XCTAssertTrue(TorBoxAPI.isRefusal(APIError.api("limit")))
        XCTAssertTrue(TorBoxAPI.isRefusal(APIError.http(400, "limit")))
        for error: Error in [URLError(.notConnectedToInternet), APIError.http(401, nil), APIError.http(500, nil), APIError.http(429, nil), APIError.decoding("x"), APIError.noKey] {
            XCTAssertFalse(TorBoxAPI.isRefusal(error))
        }
    }
}
