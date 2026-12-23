import XCTest

final class ReportTests: XCTestCase {
    func testBody() {
        let body = ReportRules.body(kind: .web, id: 812, reason: .missingFiles, comment: "  Part 2 is gone \n")
        XCTAssertEqual(body["id"] as? Int, 812)
        XCTAssertEqual(body["type"] as? String, "webdl")
        XCTAssertEqual(body["reason"] as? String, "missing_files")
        XCTAssertEqual(body["comment"] as? String, "Part 2 is gone")
        let bare = ReportRules.body(kind: .torrent, id: 1, reason: .malware, comment: " \n ")
        XCTAssertEqual(bare["type"] as? String, "torrent")
        XCTAssertNil(bare["comment"])
    }

    func testReasonsMatchTorBox() {
        XCTAssertEqual(Set(ReportReason.allCases.map(\.rawValue)),
                       ["not_working", "missing_files", "slow_download", "malware", "illicit_content"])
    }

    func testCommentLimit() {
        XCTAssertEqual(ReportRules.clip(String(repeating: "a", count: 500)).count, 500)
        XCTAssertEqual(ReportRules.clip(String(repeating: "a", count: 501)).count, 500)
        let family = ReportRules.clip(String(repeating: "👨‍👩‍👧", count: 200))
        XCTAssertLessThanOrEqual(family.unicodeScalars.count, 500)
        XCTAssertEqual(family.last, "👨‍👩‍👧")
    }

    func testPendingReportMessage() {
        let pending = ReportRules.message(for: APIError.http(409, "DUPLICATE_ITEM"))
        XCTAssertFalse(pending.contains("DUPLICATE_ITEM"))
        XCTAssertNotEqual(pending, ReportRules.message(for: APIError.http(404, nil)))
    }
}
