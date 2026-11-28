//
//  InlyLocalFileSlicerTests.swift
//  XCTest suite for InlyLocalFileSlicer (public Inly Hub only).
//
//  PDF tests need PDFKit and media tests need AVFoundation (Apple platforms).
//  Everything else also runs in the Linux harness on the Inly SI Mind box.
//

import Foundation
import XCTest
#if canImport(InlyHub)
@testable import InlyHub
#elseif canImport(InlyLocalFileSlicer)
@testable import InlyLocalFileSlicer
#endif

nonisolated final class InlyLocalFileSlicerTests: XCTestCase {
    private var tmp: URL!
    private var files: URL!
    private var slicer: InlyLocalFileSlicer!

    override func setUpWithError() throws {
        tmp = FileManager.default.temporaryDirectory.appendingPathComponent("inly-fs-tests-\(UUID().uuidString)")
        files = tmp.appendingPathComponent("files")
        try FileManager.default.createDirectory(at: files, withIntermediateDirectories: true)
        slicer = try InlyLocalFileSlicer(cacheDirectory: tmp.appendingPathComponent("cache"), allowedRoots: [files])
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tmp)
    }

    // MARK: fixtures

    @discardableResult
    private func write(_ name: String, _ text: String) throws -> URL {
        let url = files.appendingPathComponent(name)
        try Data(text.utf8).write(to: url)
        return url
    }

    /// Same minimal multi-page PDF the Python tests generate (Helvetica, uncompressed, valid xref).
    static func makePDF(_ pages: [[String]]) -> Data {
        func esc(_ s: String) -> String { s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "(", with: "\\(").replacingOccurrences(of: ")", with: "\\)") }
        let n = pages.count
        let fontId = 3 + 2 * n
        var objs: [String] = []
        objs.append("<< /Type /Catalog /Pages 2 0 R >>")
        objs.append("<< /Type /Pages /Kids [\((0 ..< n).map { "\(3 + 2 * $0) 0 R" }.joined(separator: " "))] /Count \(n) >>")
        for (i, lines) in pages.enumerated() {
            objs.append("<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Contents \(4 + 2 * i) 0 R /Resources << /Font << /F1 \(fontId) 0 R >> >> >>")
            let stream = (["BT", "/F1 12 Tf", "14 TL", "72 720 Td"] + lines.map { "(\(esc($0))) Tj T*" } + ["ET"]).joined(separator: "\n")
            objs.append("<< /Length \(stream.utf8.count) >>\nstream\n\(stream)\nendstream")
        }
        objs.append("<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>")
        var out = "%PDF-1.4\n"
        var offsets: [Int] = []
        for (i, body) in objs.enumerated() {
            offsets.append(out.utf8.count)
            out += "\(i + 1) 0 obj\n\(body)\nendobj\n"
        }
        let xref = out.utf8.count
        out += "xref\n0 \(objs.count + 1)\n0000000000 65535 f \n"
        for off in offsets { out += String(format: "%010d 00000 n \n", off) }
        out += "trailer\n<< /Size \(objs.count + 1) /Root 1 0 R >>\nstartxref\n\(xref)\n%%EOF\n"
        return Data(out.utf8)
    }

    static let markdown = """
    # Inly Hub Notes

    Intro paragraph for the public Inly Hub app.

    ## Privacy

    Vault files are excluded from iCloud backup.
    Push payloads stay generic until Face ID unlocks.

    ## Sync

    Phone to Mind sync pads payloads into fixed buckets.
    The magnolia keyword lives only here.

    ```python
    # not a heading
    ```

    ### Revocation

    One-tap device revocation from Mind.

    """

    static let srt = """
    1
    00:00:01,000 --> 00:00:04,500
    Welcome to the Inly SI Mind walkthrough.

    2
    00:00:05,000 --> 00:00:09,000
    First we cover the 10 GB GPU budget.

    3
    00:00:40,000 --> 00:00:44,000
    Then the phone model and its tight context.

    4
    00:01:10,000 --> 00:01:15,250
    Finally the <i>pelican</i> sync protocol.

    """

    private func assertBudget(_ v: JSONValue, _ limit: Int, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertLessThanOrEqual(v.budgetLength, limit, file: file, line: line)
        XCTAssertEqual(v["max_chars"]?.intValue, limit, file: file, line: line)
        XCTAssertNotNil(v["truncated"]?.boolValue, file: file, line: line)
    }

    private func assertWire(_ v: JSONValue, _ tool: String, file: StaticString = #filePath, line: UInt = #line) {
        let required: [String: [String]] = [
            "inly_file_skim": ["tool", "file_id", "sha256", "name", "kind", "size_bytes", "profile", "stats", "toc_total", "toc_detail", "toc", "toc_returned", "truncated", "max_chars"],
            "inly_file_search": ["tool", "file_id", "sha256", "name", "kind", "profile", "query", "total_matches", "hits", "truncated", "max_chars"],
            "inly_file_zoom": ["tool", "file_id", "sha256", "kind", "profile", "citation", "returned", "clamped", "total_chars", "returned_chars", "truncated", "max_chars", "content"],
        ]
        for key in required[tool]! { XCTAssertNotNil(v[key], "\(tool) missing \(key)", file: file, line: line) }
        XCTAssertEqual(v["tool"]?.stringValue, tool, file: file, line: line)
    }

    // MARK: budgets / wire

    func testProfilesMatchMindContract() {
        XCTAssertEqual(InlyFileSliceProfile.phone3b.maxChars, 2400)
        XCTAssertEqual(InlyFileSliceProfile.mind10gb.maxChars, 6000)
        XCTAssertEqual(InlyFileSliceProfile.phone3b.topK, 5)
        XCTAssertEqual(InlyFileSliceWire.toolNames, ["inly_file_skim", "inly_file_search", "inly_file_zoom"])
        XCTAssertThrowsError(try InlyLocalFileSlicer.resolveBudget(profile: .phone3b, maxChars: 100))
    }

    func testCompactJSONMatchesPython() {
        let v = JSONValue.obj(["a": .string("é\"\\\n\t✓"), "b": .array([.int(1), .double(2.5), .double(30), .bool(true), .null])])
        XCTAssertEqual(v.compact, "{\"a\":\"é\\\"\\\\\\n\\t✓\",\"b\":[1,2.5,30.0,true,null]}")
        XCTAssertEqual(JSONValue.string("é✓").budgetLength, 4)
        XCTAssertEqual(JSONValue.parse(v.compact), v)  // ordered round-trip
        XCTAssertEqual(JSONValue.parse("{\"z\":1,\"a\":\"\\u00e9\\ud83d\\ude00\"}")?.compact, "{\"z\":1,\"a\":\"é😀\"}")
        XCTAssertNil(JSONValue.parse("{\"a\":}"))
    }

    func testSHA256KnownVector() throws {
        XCTAssertEqual(InlySHA256.hex(of: Data("abc".utf8)), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        let url = try write("abc.txt", "abc")
        XCTAssertEqual(try InlySHA256.hex(ofFile: url), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    }

    // MARK: cache

    func testSHA256CacheReuseAndInvalidation() throws {
        let md = try write("notes.md", Self.markdown)
        let first = try slicer.index(md)
        XCTAssertFalse(first.cacheHit)
        XCTAssertTrue(first.fileId.hasPrefix("f_"))
        XCTAssertEqual(first.fileId.count, 26)
        let again = try slicer.index(md)
        XCTAssertTrue(again.cacheHit)
        XCTAssertEqual(first.fileId, again.fileId)
        // cache file is private
        let cacheFile = tmp.appendingPathComponent("cache/\(first.fileId).json")
        let perms = try FileManager.default.attributesOfItem(atPath: cacheFile.path)[.posixPermissions] as? NSNumber
        XCTAssertEqual(perms?.intValue, 0o600)
        // change -> stale zoom, then a new file_id
        try Data((Self.markdown + "\n## New Section\nadded later\n").utf8).write(to: md)
        XCTAssertThrowsError(try slicer.zoom(first.fileId, selector: .obj(["line_start": .int(1), "line_end": .int(2)]))) { err in
            XCTAssertEqual((err as? InlyFileSliceError)?.code, .staleIndex)
        }
        let changed = try slicer.index(md)
        XCTAssertFalse(changed.cacheHit)
        XCTAssertNotEqual(changed.fileId, first.fileId)
    }

    // MARK: markdown / text

    func testMarkdownSkimSearchZoom() throws {
        let md = try write("notes.md", Self.markdown)
        let skim = try slicer.skim(md.path)
        assertWire(skim, "inly_file_skim")
        assertBudget(skim, 2400)
        let heads = skim["toc"]!.arrayValue!.map { ($0["heading"]?.stringValue, $0["line_start"]?.intValue) }
        XCTAssertEqual(heads.map { $0.0 }, ["Inly Hub Notes", "Privacy", "Sync", "Revocation"])
        XCTAssertEqual(heads.map { $0.1 }, [1, 5, 10, 19])
        XCTAssertEqual(skim["stats"]?["lines"]?.intValue, 21)

        let search = try slicer.search(md.path, query: "magnolia")
        assertWire(search, "inly_file_search")
        let hit = search["hits"]!.arrayValue![0]
        XCTAssertEqual(hit["selector"], .obj(["line_start": .int(10), "line_end": .int(18)]))

        let zoom = try slicer.zoom(md.path, selector: .obj(["line_start": .int(12), "line_end": .int(13)]))
        assertWire(zoom, "inly_file_zoom")
        XCTAssertEqual(zoom["content"]?.stringValue, "12| Phone to Mind sync pads payloads into fixed buckets.\n13| The magnolia keyword lives only here.")
        XCTAssertEqual(zoom["returned"], .obj(["line_start": .int(12), "line_end": .int(13)]))
        XCTAssertEqual(zoom["citation"]?["sha256"], zoom["sha256"])
    }

    func testInvalidSelectorsAndTraversal() throws {
        let md = try write("notes.md", Self.markdown)
        for bad: JSONValue in [
            .obj([:]), .obj(["pages": .array([.int(1), .int(2)])]), .obj(["line_start": .int(0), "line_end": .int(2)]),
            .obj(["line_start": .int(5), "line_end": .int(2)]), .obj(["line_start": .string("1"), "line_end": .int(2)]),
        ] {
            XCTAssertThrowsError(try slicer.zoom(md.path, selector: bad)) { err in
                XCTAssertEqual((err as? InlyFileSliceError)?.code, .invalidSelector, "\(bad.compact)")
            }
        }
        let secretDir = tmp.appendingPathComponent("secret")
        try FileManager.default.createDirectory(at: secretDir, withIntermediateDirectories: true)
        let secret = secretDir.appendingPathComponent("keys.txt")
        try Data("private".utf8).write(to: secret)
        XCTAssertThrowsError(try slicer.index(files.appendingPathComponent("../secret/keys.txt"))) { err in
            XCTAssertEqual((err as? InlyFileSliceError)?.code, .pathRejected)
        }
        let link = files.appendingPathComponent("innocent.txt")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: secret)
        XCTAssertThrowsError(try slicer.skim(link.path)) { err in
            XCTAssertEqual((err as? InlyFileSliceError)?.code, .pathRejected)
        }
        XCTAssertThrowsError(try slicer.skim("f_../../etc/passwd"))
    }

    // MARK: CSV

    func testCSVSkimSearchZoom() throws {
        var rows = ["name,device,gb,active,joined"]
        for i in 1 ... 60 { rows.append("user\(i),\(i % 2 == 1 ? "iPhone" : "Mind"),\(i * 2),\(i % 3 == 0 ? "false" : "true"),2026-11-\(String(format: "%02d", (i % 28) + 1))") }
        rows.append("owl,\"Owl, Tablet\",7,false,2026-11-01")
        let csv = try write("users.csv", rows.joined(separator: "\n") + "\n")
        let skim = try slicer.skim(csv.path)
        let sheet = skim["toc"]!.arrayValue![0]
        XCTAssertEqual(sheet["rows"]?.intValue, 61)
        XCTAssertEqual(sheet["types"], .obj(["name": .string("string"), "device": .string("string"), "gb": .string("int"), "active": .string("bool"), "joined": .string("date")]))
        let hit = try slicer.search(csv.path, query: "Owl Tablet")["hits"]!.arrayValue![0]
        XCTAssertEqual(hit["selector"], .obj(["sheet": .string("users"), "row_start": .int(61), "row_end": .int(61)]))
        let col = try slicer.search(csv.path, query: "joined")["hits"]!.arrayValue![0]
        XCTAssertEqual(col["selector"]?["columns"], .array([.string("joined")]))
        let zoom = try slicer.zoom(csv.path, selector: .obj(["sheet": .string("users"), "row_start": .int(42), "row_end": .int(43), "columns": .array([.string("name"), .string("gb")])]))
        XCTAssertEqual(zoom["content"]?.stringValue, "row\tname\tgb\n42\tuser42\t84\n43\tuser43\t86")
        XCTAssertEqual(zoom["returned"], .obj(["sheet": .string("users"), "row_start": .int(42), "row_end": .int(43)]))
    }

    // MARK: SRT / VTT

    func testSRTBucketsSearchZoom() throws {
        let srt = try write("walkthrough.srt", Self.srt)
        let skim = try slicer.skim(srt.path)
        XCTAssertEqual(skim["kind"]?.stringValue, "transcript")
        XCTAssertEqual(skim["stats"]?["cues"]?.intValue, 4)
        XCTAssertEqual(skim["stats"]?["duration_sec"]?.doubleValue, 75.25)
        let buckets = skim["toc"]!.arrayValue!.map { [$0["start_sec"]!.doubleValue!, $0["end_sec"]!.doubleValue!, Double($0["cues"]!.intValue!)] }
        XCTAssertEqual(buckets, [[0, 30, 2], [30, 60, 1], [60, 75.25, 1]])
        let hit = try slicer.search(srt.path, query: "pelican sync")["hits"]!.arrayValue![0]
        XCTAssertEqual(hit["selector"]?["start_sec"]?.doubleValue, 70)
        XCTAssertEqual(hit["selector"]?["end_sec"]?.doubleValue, 75.25)
        let zoom = try slicer.zoom(srt.path, selector: .obj(["start_sec": .double(4), "end_sec": .double(10)]))
        XCTAssertEqual(zoom["content"]?.stringValue,
                       "[00:00:01.000 --> 00:00:04.500] Welcome to the Inly SI Mind walkthrough.\n[00:00:05.000 --> 00:00:09.000] First we cover the 10 GB GPU budget.")
        XCTAssertEqual(zoom["returned"]?["start_sec"]?.doubleValue, 1)
        XCTAssertEqual(zoom["returned"]?["end_sec"]?.doubleValue, 9)
    }

    func testVTTParse() throws {
        let vtt = try write("intro.vtt", "WEBVTT\n\nNOTE comment\n\n00:00.500 --> 00:03.000\nHello from the VTT file.\n\nintro-2\n00:00:31.000 --> 00:00:35.000\nSkim cheap then zoom selectively.\n")
        XCTAssertEqual(try slicer.skim(vtt.path)["stats"]?["cues"]?.intValue, 2)
        let hit = try slicer.search(vtt.path, query: "zoom selectively")["hits"]!.arrayValue![0]
        XCTAssertEqual(hit["selector"]?["start_sec"]?.doubleValue, 31)
    }

    // MARK: hard budget caps

    func testHardBudgetCapsAcrossProfiles() throws {
        var big = ""
        for i in 0 ..< 300 { big += "## Section \(i)\n" + String(repeating: "lorem ipsum dolor ünïcode ✓ ", count: 20) + "\n" }
        let url = try write("big.md", big)
        let phone = try slicer.skim(url.path, profile: .phone3b)
        let mind = try slicer.skim(url.path, profile: .mind10gb)
        assertBudget(phone, 2400)
        assertBudget(mind, 6000)
        XCTAssertEqual(phone["toc_detail"]?.stringValue, "compact")
        XCTAssertGreaterThan(mind["toc"]!.arrayValue!.count, phone["toc"]!.arrayValue!.count)
        let sel = JSONValue.obj(["line_start": .int(1), "line_end": .int(600)])
        let zp = try slicer.zoom(url.path, selector: sel, profile: .phone3b)
        let zm = try slicer.zoom(url.path, selector: sel, profile: .mind10gb)
        assertBudget(zp, 2400)
        assertBudget(zm, 6000)
        XCTAssertEqual(zp["truncated"]?.boolValue, true)
        XCTAssertEqual(zp["content"]?.stringValue?.unicodeScalars.count, zp["returned_chars"]?.intValue)
        XCTAssertLessThan(zp["returned"]!["line_end"]!.intValue!, zm["returned"]!["line_end"]!.intValue!)
        for limit in stride(from: 768, through: 900, by: 11) {
            assertBudget(try slicer.skim(url.path, maxChars: limit), limit)
            assertBudget(try slicer.zoom(url.path, selector: sel, maxChars: limit), limit)
            assertBudget(try slicer.search(url.path, query: "lorem section", topK: 20, maxChars: limit), limit)
        }
    }

    func testToolDispatch() throws {
        let md = try write("notes.md", Self.markdown)
        let skim = slicer.callTool(name: "inly_file_skim", arguments: .obj(["file": .string(md.path)]))
        let fileId = skim["file_id"]!.stringValue!
        let out = slicer.callTool(name: "inly_file_zoom", argumentsJSON: "{\"file\":\"\(fileId)\",\"selector\":{\"line_start\":21,\"line_end\":21},\"profile\":\"mind_10gb\"}")
        XCTAssertTrue(out.contains("One-tap device revocation"))
        let err = slicer.callTool(name: "inly_file_skim", arguments: .obj(["file": .string("/etc/passwd")]))
        XCTAssertEqual(err["code"]?.stringValue, "path_rejected")
        XCTAssertEqual(slicer.callTool(name: "inly_shell", arguments: .obj([:]))["code"]?.stringValue, "unknown_tool")
        XCTAssertEqual(slicer.callTool(name: "inly_file_skim", arguments: .obj(["file": .string("x"), "rm": .int(1)]))["code"]?.stringValue, "invalid_arguments")
    }

    // MARK: PDF (PDFKit)

    #if canImport(PDFKit)
    func testPDFSkimSearchZoomAndTruncation() throws {
        let pages: [[String]] = [
            ["1. Introduction", "Inly SI Mind runs local models at home."],
            ["2. Hardware Budget", "The Intel Arc B570 has 10 GB of VRAM."],
            ["3. Phone Model", "InlySICore runs a 3.4B model on iPhone."],
            ["4. Sister Link", "X25519 and ChaCha20-Poly1305 protect the zebra quartz link."],
            ["5. Appendix"] + (0 ..< 40).map { "Filler line \($0) about appendix details." },
        ]
        let url = files.appendingPathComponent("mind-notes.pdf")
        try Self.makePDF(pages).write(to: url)
        let skim = try slicer.skim(url.path, profile: .mind10gb)
        XCTAssertEqual(skim["stats"]?["pages"]?.intValue, 5)
        XCTAssertEqual(skim["stats"]?["extractor"]?.stringValue, "pdfkit")
        let hit = try slicer.search(url.path, query: "zebra quartz")["hits"]!.arrayValue![0]
        XCTAssertEqual(hit["selector"], .obj(["pages": .array([.int(4), .int(4)])]))
        let zoom = try slicer.zoom(url.path, selector: .obj(["pages": .array([.int(2), .int(2)])]))
        XCTAssertTrue(zoom["content"]!.stringValue!.contains("10 GB of VRAM"))
        XCTAssertFalse(zoom["content"]!.stringValue!.contains("3.4B"))
        let cut = try slicer.zoom(url.path, selector: .obj(["pages": .array([.int(1), .int(5)])]), maxChars: 800)
        assertBudget(cut, 800)
        XCTAssertEqual(cut["truncated"]?.boolValue, true)
        XCTAssertTrue(try slicer.index(url).cacheHit)
    }
    #endif

    // MARK: media (AVFoundation)

    #if canImport(AVFoundation)
    /// 2 seconds of 8 kHz mono 16-bit PCM silence, built in memory.
    static func makeWAV(seconds: Int = 2, rate: Int = 8000) -> Data {
        let samples = seconds * rate
        var d = Data()
        func u32(_ v: UInt32) { var x = v.littleEndian; withUnsafeBytes(of: &x) { d.append(contentsOf: $0) } }
        func u16(_ v: UInt16) { var x = v.littleEndian; withUnsafeBytes(of: &x) { d.append(contentsOf: $0) } }
        d.append(contentsOf: Array("RIFF".utf8)); u32(UInt32(36 + samples * 2)); d.append(contentsOf: Array("WAVE".utf8))
        d.append(contentsOf: Array("fmt ".utf8)); u32(16); u16(1); u16(1); u32(UInt32(rate)); u32(UInt32(rate * 2)); u16(2); u16(16)
        d.append(contentsOf: Array("data".utf8)); u32(UInt32(samples * 2)); d.append(Data(count: samples * 2))
        return d
    }

    func testMediaDurationAndSidecarTranscript() throws {
        let wav = files.appendingPathComponent("tone.wav")
        try Self.makeWAV().write(to: wav)
        try write("tone.vtt", "WEBVTT\n\n00:00:00.500 --> 00:00:01.500\nA calm tone for testing.\n")
        let skim = try slicer.skim(wav.path)
        XCTAssertEqual(skim["kind"]?.stringValue, "media")
        XCTAssertEqual(skim["stats"]?["probe"]?.stringValue, "avfoundation")
        XCTAssertEqual(skim["stats"]?["duration_sec"]?.doubleValue ?? 0, 2.0, accuracy: 0.05)
        XCTAssertEqual(skim["stats"]?["transcript"]?.stringValue, "tone.vtt")
        let zoom = try slicer.zoom(wav.path, selector: .obj(["start_sec": .double(0), "end_sec": .double(1)]))
        XCTAssertTrue(zoom["content"]!.stringValue!.contains("calm tone"))
    }
    #endif
}
