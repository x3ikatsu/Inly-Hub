// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// XCTests for the public-InlyHub glue (InlyHubFileTools): COMSEC-hardened cache, allowed roots, phone_3b default,
// secure purge. Runs in the iPhone simulator with InlyLocalFileSlicerTests: TESTING/unit/run-file-slicer-sim-tests.sh

#if INLY_XCTEST_HOST
@testable import InlyHub
#endif
import Foundation
import XCTest

nonisolated final class InlyHubFileToolsTests: XCTestCase {
    override func setUpWithError() throws {
        _ = InlyHubFileTools.purgeCache()
    }

    func testCacheAndFilesFoldersAreHardened() throws {
        _ = try InlyHubFileTools.makeSlicer()
        for dir in [InlyHubFileTools.cacheDirectory(), InlyHubFileTools.filesDirectory()] {
            XCTAssertTrue(InlyComsecFiles.isExcludedFromBackup(dir), "\(dir.lastPathComponent) must be excluded from backup")
            let prot = (try? FileManager.default.attributesOfItem(atPath: dir.path))?[.protectionKey] as? FileProtectionType
            // The simulator reports nil for Data Protection; only a weaker class fails.
            XCTAssertTrue(prot == nil || prot == .complete)
        }
    }

    func testImportSkimSearchZoomUnderPhoneBudget() async throws {
        let src = FileManager.default.temporaryDirectory.appendingPathComponent("hub-notes-\(UUID().uuidString).md")
        try Data("# Hub\n\n## Sync\nThe heron keyword lives here.\n".utf8).write(to: src)
        defer { try? FileManager.default.removeItem(at: src) }
        let url = try InlyHubFileTools.importFile(from: src)
        defer { InlyHubFileTools.forget(fileAt: url) }
        XCTAssertTrue(url.path.hasPrefix(InlyHubFileTools.filesDirectory().path))

        let skim = await InlyHubFileTools.run(name: "inly_file_skim", argumentsJSON: "{\"file\":\"\(url.path)\"}")
        let v = try XCTUnwrap(JSONValue.parse(skim))
        XCTAssertEqual(v["profile"]?.stringValue, "phone_3b")
        XCTAssertEqual(v["max_chars"]?.intValue, 2400)
        XCTAssertLessThanOrEqual(v.budgetLength, 2400)
        let fileId = try XCTUnwrap(v["file_id"]?.stringValue)
        let cached = InlyHubFileTools.cacheDirectory().appendingPathComponent("\(fileId).json")
        XCTAssertTrue(FileManager.default.fileExists(atPath: cached.path))
        XCTAssertTrue(InlyComsecFiles.isExcludedFromBackup(InlyHubFileTools.cacheDirectory()))

        let hit = await InlyHubFileTools.run(name: "inly_file_search", argumentsJSON: "{\"file\":\"\(fileId)\",\"query\":\"heron\"}")
        let sel = try XCTUnwrap(JSONValue.parse(hit)?["hits"]?.arrayValue?.first?["selector"])
        let zoom = await InlyHubFileTools.run(name: "inly_file_zoom", argumentsJSON: "{\"file\":\"\(fileId)\",\"selector\":\(sel.compact)}")
        XCTAssertTrue(zoom.contains("heron keyword"))

        XCTAssertTrue(InlyHubFileTools.forget(fileAt: url))
        XCTAssertFalse(FileManager.default.fileExists(atPath: cached.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }

    func testFilesOutsideAllowedRootsAreRejected() async throws {
        let outside = FileManager.default.temporaryDirectory.appendingPathComponent("outside-\(UUID().uuidString).txt")
        try Data("secret".utf8).write(to: outside)
        defer { try? FileManager.default.removeItem(at: outside) }
        let out = await InlyHubFileTools.run(name: "inly_file_skim", argumentsJSON: "{\"file\":\"\(outside.path)\"}")
        XCTAssertEqual(JSONValue.parse(out)?["code"]?.stringValue, "path_rejected")
    }

    func testPurgeCacheScrubsIndexes() async throws {
        let src = FileManager.default.temporaryDirectory.appendingPathComponent("p-\(UUID().uuidString).txt")
        try Data("one\ntwo\n".utf8).write(to: src)
        defer { try? FileManager.default.removeItem(at: src) }
        let url = try InlyHubFileTools.importFile(from: src)
        defer { InlyHubFileTools.forget(fileAt: url) }
        _ = await InlyHubFileTools.run(name: "inly_file_skim", argumentsJSON: "{\"file\":\"\(url.path)\"}")
        XCTAssertGreaterThanOrEqual(InlyHubFileTools.purgeCache(), 1)
        let left = (try? FileManager.default.contentsOfDirectory(atPath: InlyHubFileTools.cacheDirectory().path)) ?? []
        XCTAssertTrue(left.filter { $0.hasSuffix(".json") }.isEmpty)
    }
}
