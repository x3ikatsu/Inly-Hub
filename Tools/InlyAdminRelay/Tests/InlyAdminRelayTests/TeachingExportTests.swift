// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
import XCTest
@testable import InlyAdminRelay

final class TeachingExportTests: XCTestCase {
    private func tmp() -> URL {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("te-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }
    private func obj(_ d: Data) -> [String: Any] { (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] ?? [:] }

    func testEmptyFolderGivesEmptyBundleNotFakeData() {
        let o = obj(TeachingExport.teaching(dir: tmp()))
        XCTAssertTrue(o["scorecard"] is NSNull)
        XCTAssertEqual((o["cases"] as? [Any])?.count, 0)
        XCTAssertEqual((o["exam_results"] as? [Any])?.count, 0)
        XCTAssertTrue(o["lessons_md"] is NSNull)
    }

    func testOnlyWhitelistedCaseFieldsLeaveTheMac() throws {
        let d = tmp()
        let line = #"{"case_id":"c1","score":{"total":0.5,"max":1},"readings":{"secret":"x"},"lesson":"L","blind":true}"#
        try line.write(to: d.appendingPathComponent("mac-inly-admin-network.jsonl"), atomically: true, encoding: .utf8)
        try #"{"status":"FAIL","average":0.5}"#.write(to: d.appendingPathComponent("scorecard.json"), atomically: true, encoding: .utf8)
        try "# lessons".write(to: d.appendingPathComponent("lessons.md"), atomically: true, encoding: .utf8)
        let o = obj(TeachingExport.teaching(dir: d))
        let c = (o["cases"] as? [[String: Any]])?.first ?? [:]
        XCTAssertEqual(c["case_id"] as? String, "c1")
        XCTAssertNil(c["readings"], "raw readings must not be exported")
        XCTAssertEqual((o["scorecard"] as? [String: Any])?["status"] as? String, "FAIL")
        XCTAssertEqual(o["lessons_md"] as? String, "# lessons")
    }

    func testExamResultsAreRead() throws {
        let d = tmp(); let r = d.appendingPathComponent("exams/results", isDirectory: true)
        try FileManager.default.createDirectory(at: r, withIntermediateDirectories: true)
        try #"{"exam_id":"E1","score":0.9}"#.write(to: r.appendingPathComponent("E1-1.json"), atomically: true, encoding: .utf8)
        XCTAssertEqual((obj(TeachingExport.teaching(dir: d))["exam_results"] as? [Any])?.count, 1)
    }


}
