import XCTest

/// Pruebas con una copia recortada de status.torbox.app/index.json (06-dic-2026).
final class ServiceStatusTests: XCTestCase {
    private static let fixture = #"""
{"data":{"id":"214994","type":"status_page","attributes":{"aggregate_state":"degraded"}},"included":[{"id":"262947","type":"status_page_section","attributes":{"name":"Main Resources","position":0}},{"id":"306330","type":"status_page_section","attributes":{"name":"CDN","position":1}},{"id":"262950","type":"status_page_section","attributes":{"name":"Storage Integrations","position":2}},{"id":"262951","type":"status_page_section","attributes":{"name":"Web Downloads Service","position":3}},{"id":"364642","type":"status_page_section","attributes":{"name":"Torrent Service","position":5}},{"id":"8563667","type":"status_page_resource","attributes":{"status_page_section_id":262947,"resource_id":3208974,"resource_type":"Monitor","public_name":"API","explanation":"","position":0,"availability":0.999649,"status":"operational","status_not_updated_since":null,"status_history":[{"day":"2026-12-04","status":"operational","downtime_duration":0,"maintenance_duration":0},{"day":"2026-12-05","status":"operational","downtime_duration":0,"maintenance_duration":0},{"day":"2026-12-06","status":"operational","downtime_duration":0,"maintenance_duration":0}]}},{"id":"8563668","type":"status_page_resource","attributes":{"status_page_section_id":262947,"resource_id":3208973,"resource_type":"Monitor","public_name":"Database","explanation":"","position":1,"availability":0.999673,"status":"operational","status_not_updated_since":null,"status_history":[{"day":"2026-12-04","status":"operational","downtime_duration":0,"maintenance_duration":0},{"day":"2026-12-05","status":"operational","downtime_duration":0,"maintenance_duration":0},{"day":"2026-12-06","status":"operational","downtime_duration":0,"maintenance_duration":0}]}},{"id":"8563669","type":"status_page_resource","attributes":{"status_page_section_id":262947,"resource_id":3208907,"resource_type":"Monitor","public_name":"Website","explanation":"","position":3,"availability":0.999998,"status":"operational","status_not_updated_since":null,"status_history":[{"day":"2026-12-04","status":"operational","downtime_duration":0,"maintenance_duration":0},{"day":"2026-12-05","status":"operational","downtime_duration":0,"maintenance_duration":0},{"day":"2026-12-06","status":"operational","downtime_duration":0,"maintenance_duration":0}]}},{"id":"8564346","type":"status_page_resource","attributes":{"status_page_section_id":262951,"resource_id":422005,"resource_type":"Heartbeat","public_name":"Web Downloads API","explanation":"","position":0,"availability":1.0,"status":"operational","status_not_updated_since":null,"status_history":[{"day":"2026-12-04","status":"operational","downtime_duration":0,"maintenance_duration":0},{"day":"2026-12-05","status":"operational","downtime_duration":0,"maintenance_duration":0},{"day":"2026-12-06","status":"operational","downtime_duration":0,"maintenance_duration":0}]}},{"id":"8719529","type":"status_page_resource","attributes":{"status_page_section_id":306330,"resource_id":442880,"resource_type":"Heartbeat","public_name":"LATM CDN","explanation":"","position":2,"availability":1.0,"status":"operational","status_not_updated_since":null,"status_history":[{"day":"2026-12-04","status":"operational","downtime_duration":0,"maintenance_duration":0},{"day":"2026-12-05","status":"operational","downtime_duration":0,"maintenance_duration":0},{"day":"2026-12-06","status":"operational","downtime_duration":0,"maintenance_duration":0}]}},{"id":"8719533","type":"status_page_resource","attributes":{"status_page_section_id":306330,"resource_id":442884,"resource_type":"Heartbeat","public_name":"WNAM CDN","explanation":"","position":5,"availability":1.0,"status":"operational","status_not_updated_since":null,"status_history":[{"day":"2026-12-04","status":"operational","downtime_duration":0,"maintenance_duration":0},{"day":"2026-12-05","status":"operational","downtime_duration":0,"maintenance_duration":0},{"day":"2026-12-06","status":"operational","downtime_duration":0,"maintenance_duration":0}]}},{"id":"8719543","type":"status_page_resource","attributes":{"status_page_section_id":306330,"resource_id":442894,"resource_type":"Heartbeat","public_name":"SEUR CDN","explanation":"","position":12,"availability":0.999893,"status":"not_monitored","status_not_updated_since":null,"status_history":[{"day":"2026-12-04","status":"operational","downtime_duration":0,"maintenance_duration":0},{"day":"2026-12-05","status":"operational","downtime_duration":0,"maintenance_duration":0},{"day":"2026-12-06","status":"operational","downtime_duration":0,"maintenance_duration":0}]}},{"id":"9032459","type":"status_page_resource","attributes":{"status_page_section_id":306330,"resource_id":511963,"resource_type":"Heartbeat","public_name":"ZAFR CDN","explanation":"","position":17,"availability":1.0,"status":"degraded","status_not_updated_since":null,"status_history":[{"day":"2026-12-04","status":"degraded","downtime_duration":16906.756261,"maintenance_duration":57600.0},{"day":"2026-12-05","status":"degraded","downtime_duration":57600.0,"maintenance_duration":28800.0},{"day":"2026-12-06","status":"degraded","downtime_duration":20578.570787086,"maintenance_duration":0}]}},{"id":"9051374","type":"status_page_resource","attributes":{"status_page_section_id":364642,"resource_id":67895,"resource_type":"ManuallyTrackedItem","public_name":"Public torrents","explanation":"","position":0,"availability":1.0,"status":"operational","status_not_updated_since":null,"status_history":[{"day":"2026-12-04","status":"operational","downtime_duration":0,"maintenance_duration":0},{"day":"2026-12-05","status":"operational","downtime_duration":0,"maintenance_duration":0},{"day":"2026-12-06","status":"operational","downtime_duration":0,"maintenance_duration":0}]}},{"id":"9051375","type":"status_page_resource","attributes":{"status_page_section_id":364642,"resource_id":67896,"resource_type":"ManuallyTrackedItem","public_name":"Private torrents","explanation":"","position":1,"availability":1.0,"status":"operational","status_not_updated_since":null,"status_history":[{"day":"2026-12-04","status":"operational","downtime_duration":0,"maintenance_duration":0},{"day":"2026-12-05","status":"operational","downtime_duration":0,"maintenance_duration":0},{"day":"2026-12-06","status":"operational","downtime_duration":0,"maintenance_duration":0}]}},{"id":"8563674","type":"status_page_resource","attributes":{"status_page_section_id":262950,"resource_id":3208953,"resource_type":"Monitor","public_name":"WebDAV Service","explanation":"","position":0,"availability":0.999916,"status":"operational","status_not_updated_since":null,"status_history":[]}},{"id":"1145438","type":"status_report","attributes":{"title":"ZAFR CDN maintenance","report_type":"maintenance","starts_at":"2026-12-04T14:00:00.000Z","ends_at":"2026-12-05T14:00:00.000Z","affected_resources":[{"status_page_resource_id":"9032459","status":"maintenance"}],"aggregate_state":"resolved"},"relationships":{"status_updates":{"data":[{"id":"6203117","type":"status_update"},{"id":"6198312","type":"status_update"}]}}},{"id":"6203117","type":"status_update","attributes":{"message":"Maintenance ended","published_at":"2026-12-05T14:00:00.000Z","published_at_timezone":null,"notify_subscribers":false,"affected_resources":[]}},{"id":"6198312","type":"status_update","attributes":{"message":"The ZAFR (South Africa) CDN region is in maintenance for the next 24 hours. Traffic for the region is redirected to Cloudflare in the meantime, so downloads continue to work.","published_at":"2026-12-04T14:00:00.000Z","published_at_timezone":null,"notify_subscribers":false,"affected_resources":[]}}]}
"""#

    /// La página, con algunos servicios cambiados a otro estado.
    private func page(_ changes: [String: String] = [:]) throws -> StatusPage {
        var root = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(Self.fixture.utf8)) as? [String: Any])
        var included = try XCTUnwrap(root["included"] as? [[String: Any]])
        for i in included.indices {
            guard var a = included[i]["attributes"] as? [String: Any], let name = a["public_name"] as? String,
                  let status = changes[name] else { continue }
            a["status"] = status
            included[i]["attributes"] = a
        }
        root["included"] = included
        let data = try JSONSerialization.data(withJSONObject: root)
        return try XCTUnwrap(StatusPage.parse(data))
    }

    func testParsesSectionsResourcesAndReports() throws {
        let p = try page()
        XCTAssertTrue(p.sections.contains { $0.name == "Main Resources" })
        let latm = try XCTUnwrap(p.resources.first { $0.name == "LATM CDN" })
        XCTAssertEqual(latm.cdnCode, "latm")
        XCTAssertEqual(latm.status, .operational)
        XCTAssertNotNil(latm.availability)
        XCTAssertFalse(latm.history.isEmpty)
        XCTAssertEqual(p.resources.first { $0.name == "ZAFR CDN" }?.status, .degraded)
        XCTAssertEqual(p.resources.first { $0.name == "SEUR CDN" }?.status, .notMonitored)
        let report = try XCTUnwrap(p.reports.first)
        XCTAssertFalse(report.title.isEmpty)
        XCTAssertFalse(report.updates.isEmpty)
    }

    func testOtherServersDoNotCount() throws {
        // ZAFR (Sudáfrica) está degradado en la copia: a quien usa LATM no le afecta.
        XCTAssertEqual(ServiceSummary.make(try page(), accountCDN: "latm").level, .ok)
        XCTAssertEqual(ServiceSummary.make(try page(), accountCDN: "zafr").level, .degraded)
        XCTAssertEqual(ServiceSummary.make(try page(), accountCDN: "auto").level, .ok)
    }

    func testLevels() throws {
        let down = ServiceSummary.make(try page(["API": "downtime"]), accountCDN: "latm")
        XCTAssertEqual(down.level, .down)
        let torrents = ServiceSummary.make(try page(["Public torrents": "downtime"]), accountCDN: "latm")
        XCTAssertEqual(torrents.level, .degraded)
        XCTAssertEqual(torrents.affected.count, 1)
        let maint = ServiceSummary.make(try page(["LATM CDN": "maintenance"]), accountCDN: "latm")
        XCTAssertEqual(maint.level, .maintenance)
        XCTAssertEqual(ServiceSummary.make(nil, accountCDN: "latm").level, .unknown)
        XCTAssertNil(StatusPage.parse(Data("<html></html>".utf8)))
    }

    func testOutagesOnlyCountDowntimeOfWhatTheAppUses() throws {
        XCTAssertEqual(ServiceSummary.outages(try page(["Public torrents": "degraded"]), accountCDN: "latm"), [])
        XCTAssertEqual(ServiceSummary.outages(try page(["Website": "downtime"]), accountCDN: "latm"), [])
        XCTAssertEqual(ServiceSummary.outages(try page(["WNAM CDN": "downtime"]), accountCDN: "latm"), [])
        XCTAssertEqual(ServiceSummary.outages(try page(["LATM CDN": "downtime", "API": "downtime"]), accountCDN: "latm"),
                       ["API", "LATM CDN"])
    }

    func testOutageNotifications() {
        XCTAssertEqual(ServiceSummary.change(previous: [], now: []), .none)
        XCTAssertEqual(ServiceSummary.change(previous: [], now: ["API"]), .down(["API"]))
        XCTAssertEqual(ServiceSummary.change(previous: ["API"], now: ["API"]), .none)
        XCTAssertEqual(ServiceSummary.change(previous: ["API"], now: ["API", "LATM CDN"]), .down(["LATM CDN"]))
        XCTAssertEqual(ServiceSummary.change(previous: ["API", "LATM CDN"], now: ["API"]), .none)
        XCTAssertEqual(ServiceSummary.change(previous: ["API"], now: []), .back)
    }

    func testNameList() {
        XCTAssertEqual(ServiceSummary.list([]), "")
        XCTAssertEqual(ServiceSummary.list(["A"]), "A")
        XCTAssertTrue(ServiceSummary.list(["A", "B"]).contains("B"))
        XCTAssertTrue(ServiceSummary.list(["A", "B", "C", "D"]).contains("2"))
    }
}
