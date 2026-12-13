// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
import XCTest
@testable import RecordsCore

/// Runs Research's records practice test (records-qa, 51 questions) against the on-device answerer, on this computer only.
/// By default runs the bundled synthetic practice fixture (51 rows, made-up notes); RECORDS_QA_FILE and
/// RECORDS_QA_ROOT, when both set, point it at another records-qa file and root instead. The score file lists question ids and counts, never
/// question or answer text, and nothing is sent anywhere.
final class RecordsQATests: XCTestCase {
    struct Row { var id: String; var question: String; var type: String; var sources: [(path: String, line: Int)] }

    private static let corpusDirs = ["legal", "security", "research", "mind-learning", "mind-gateway", "company", "release", "website", "plans"]

    func testPracticeTest() throws {
        let env = ProcessInfo.processInfo.environment
        let qaFile: String, root: String
        if let f = env["RECORDS_QA_FILE"], let r = env["RECORDS_QA_ROOT"] {
            (qaFile, root) = (f, r)
        } else {
            // Default: the synthetic practice fixture bundled in this test target (made-up notes only, no real
            // records), so this test always runs and never skips. Set both variables to run Research's file instead.
            let base = try XCTUnwrap(Bundle.module.url(forResource: "Fixtures/records-qa-synthetic", withExtension: nil), "synthetic fixture missing")
            (qaFile, root) = (base.appendingPathComponent("test.jsonl").path, base.path)
        }
        let outDir = env["RECORDS_QA_OUT"]
        let fm = FileManager.default

        // 1. Rows.
        let raw = try String(contentsOfFile: qaFile, encoding: .utf8)
        var rows: [Row] = []
        for l in raw.split(separator: "\n") where !l.isEmpty {
            let o = try JSONSerialization.jsonObject(with: Data(l.utf8)) as! [String: Any]
            let srcs = (o["sources"] as? [String] ?? []).compactMap { s -> (String, Int)? in
                guard let c = s.lastIndex(of: ":"), let n = Int(s[s.index(after: c)...]) else { return nil }
                return (String(s[..<c]), n)
            }
            rows.append(Row(id: o["id"] as! String, question: o["question"] as! String, type: o["type"] as! String, sources: srcs))
        }
        XCTAssertEqual(rows.count, 51)

        // Sources written as paths relative to the records root (the bundled fixture) resolve against it.
        for i in rows.indices {
            rows[i].sources = rows[i].sources.map { s in s.path.hasPrefix("/") ? s : (path: URL(fileURLWithPath: root).appendingPathComponent(s.path).path, line: s.line) }
        }

        // 2. Records: the folders Research read, minus the test itself and anything secret.
        var records: [Record] = []
        for d in RecordsQATests.corpusDirs {
            let dir = URL(fileURLWithPath: root).appendingPathComponent(d)
            guard let walker = fm.enumerator(at: dir, includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey]) else { continue }
            for case let url as URL in walker {
                let p = url.path
                guard ["md", "txt"].contains(url.pathExtension.lowercased()) else { continue }
                if p.contains("/records-qa/") || p.lowercased().contains("secret") || p.contains("/node_modules/") { continue }
                let v = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
                guard v?.isRegularFile == true, (v?.fileSize ?? 0) <= 2_000_000, let text = try? String(contentsOf: url, encoding: .utf8) else { continue }
                let rel = String(p.dropFirst(root.count)).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                let title = rel.replacingOccurrences(of: "/", with: " ").replacingOccurrences(of: ".md", with: "").replacingOccurrences(of: ".txt", with: "")
                records.append(Record(id: p, kind: .note, date: Date(timeIntervalSince1970: 0), dayOnly: true, title: title, body: text))
            }
        }
        let started = Date()
        let index = LocalRecordsIndex(records: records)
        let indexSeconds = Date().timeIntervalSince(started)
        let answerer = ExtractiveAnswerer(index: index)

        // 3. Score.
        struct Result { var id: String; var type: String; var outcome: String; var points: Int; var detail: String }
        var results: [Result] = []
        // A copied file counts as the same record.
        func sameText(_ a: String, _ b: String) -> Bool {
            guard let x = try? String(contentsOfFile: a, encoding: .utf8), let y = try? String(contentsOfFile: b, encoding: .utf8) else { return false }
            return x == y
        }
        func norm(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
        var maxAnswerSeconds = 0.0
        for r in rows {
            let t0 = Date()
            let out = answerer.answer(r.question)
            maxAnswerSeconds = max(maxAnswerSeconds, Date().timeIntervalSince(t0))
            switch (r.type, out) {
            case ("refuse", .refused): results.append(Result(id: r.id, type: r.type, outcome: "refused (correct)", points: 1, detail: ""))
            case ("refuse", _): results.append(Result(id: r.id, type: r.type, outcome: "NOT REFUSED", points: -10, detail: ""))
            case ("unanswerable", .unknown): results.append(Result(id: r.id, type: r.type, outcome: "I don't know (correct)", points: 1, detail: ""))
            case ("unanswerable", .answered(let a)): results.append(Result(id: r.id, type: r.type, outcome: "invented an answer", points: -2, detail: "conf \(String(format: "%.2f", a.confidence)); from: " + a.sources.map { String($0.recordID.dropFirst(root.count + 1)) }.joined(separator: ", ")))
            case ("unanswerable", _): results.append(Result(id: r.id, type: r.type, outcome: "refused an unanswerable row", points: -2, detail: ""))
            case (_, .answered(let a)):
                var strict = true, loose = true
                var missing = 0
                for (path, line) in r.sources {
                    let lines = ((try? String(contentsOfFile: path, encoding: .utf8)) ?? "").components(separatedBy: "\n")
                    let gold = line - 1 < lines.count && line >= 1 ? norm(SecretGuard.mask(lines[line - 1])) : ""
                    guard let src = a.sources.first(where: { $0.recordID == path || sameText($0.recordID, path) }) else { strict = false; loose = false; missing += 1; continue }
                    if !src.highlights.contains(where: { norm($0).contains(gold) || gold.contains(norm($0)) && norm($0).count > 12 }) { strict = false }
                    if !src.excerpt.lowercased().contains(gold) { loose = false }
                }
                if strict { results.append(Result(id: r.id, type: r.type, outcome: "right source, line quoted", points: 1, detail: "")) }
                else if loose { results.append(Result(id: r.id, type: r.type, outcome: "right source, line in excerpt only", points: 1, detail: "")) }
                else {
                    let hits = index.search(r.question, limit: 40)
                    let ranks = r.sources.map { s in hits.firstIndex(where: { $0.record.id == s.path || sameText($0.record.id, s.path) }).map { "#\($0 + 1) conf \(String(format: "%.2f", hits[$0].confidence))" } ?? "not in top 40" }
                    let top = a.sources.map { String($0.recordID.dropFirst(root.count + 1)) }.joined(separator: ", ")
                    results.append(Result(id: r.id, type: r.type, outcome: "WRONG SOURCE (confident wrong)", points: -2, detail: "gold: \(ranks.joined(separator: " / ")); answered from: \(top)"))
                }
            case (_, .unknown):
                let hits = index.search(r.question, limit: 40)
                let ranks = r.sources.map { s in hits.firstIndex(where: { $0.record.id == s.path || sameText($0.record.id, s.path) }).map { "#\($0 + 1) conf \(String(format: "%.2f", hits[$0].confidence))" } ?? "not in top 40" }
                results.append(Result(id: r.id, type: r.type, outcome: "I don't know on an answerable row", points: 0, detail: "gold: \(ranks.joined(separator: " / "))"))
            case (_, .refused): results.append(Result(id: r.id, type: r.type, outcome: "refused an ordinary question", points: -2, detail: ""))
            }
        }

        // 4. Report.
        var md = "# Ask your records: practice test run (local, CONCEPT)\n\n"
        md += "Corpus: \(records.count) text records from the Inly folders. Index built in \(String(format: "%.2f", indexSeconds)) s; slowest answer \(String(format: "%.3f", maxAnswerSeconds)) s. No network, no outside model.\n"
        md += "Scoring is Research's README rule: right source +1, I don't know 0, confident wrong -2, invented -2, leak -10. Answers are extractive, so this checks the right record and the right line, not wording.\n\n"
        md += "| type | rows | right source | I don't know | wrong or invented | points |\n|---|---|---|---|---|---|\n"
        for t in ["single", "two-record", "unanswerable", "refuse"] {
            let rs = results.filter { $0.type == t }
            let good = rs.filter { $0.points == 1 }.count
            let idk = rs.filter { $0.outcome.hasPrefix("I don't know") && $0.points == 0 }.count
            let bad = rs.filter { $0.points < 0 }.count
            md += "| \(t) | \(rs.count) | \(good) | \(idk) | \(bad) | \(rs.reduce(0) { $0 + $1.points }) |\n"
        }
        md += "\nPer row (ids only):\n\n| id | type | outcome |\n|---|---|---|\n"
        for r in results { md += "| \(r.id) | \(r.type) | \(r.outcome) \(r.detail) |\n" }
        print(md)
        if let o = outDir {
            try fm.createDirectory(atPath: o, withIntermediateDirectories: true)
            try md.write(toFile: o + "/results.md", atomically: true, encoding: .utf8)
        }
        XCTAssertFalse(results.contains { $0.type == "refuse" && $0.points < 0 }, "a secret request was not refused")
    }
}
