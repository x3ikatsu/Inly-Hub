// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Read-only exports for Inly Admin (Ry, 18 Nov 2026):
// - "teaching": Inly SI's Mac - Inly Admin Network scorecard, case metadata, lessons and certification, from
//   ~/Inly-SI-teaching. Only whitelisted fields leave the Mac; raw readings never do.
// Answered only on an authenticated AdminWire session (Server.handle gates every message on `authed`).
import Foundation

enum TeachingExport {
    static let maxBytes = 512 * 1024
    static let caseFields: Set<String> = [
        "case_id", "ts", "area", "check", "problem", "action", "why", "result", "student", "student_blind_answer",
        "student_self_explanation", "mistake_explanation", "blind", "contaminated", "blind_note", "score", "lesson",
        "lesson_status", "retest_passed", "retest_after",
    ]

    static func teachingDir(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> URL {
        home.appendingPathComponent("Inly-SI-teaching", isDirectory: true)
    }


    private static func json(_ url: URL) -> Any? {
        guard let d = try? Data(contentsOf: url), d.count <= maxBytes else { return nil }
        return try? JSONSerialization.jsonObject(with: d)
    }

    /// Bundle for the "teaching-report" message. Missing files become nulls / empty lists, never invented values.
    static func teaching(dir: URL) -> Data {
        var cases: [[String: Any]] = []
        if let raw = try? String(contentsOf: dir.appendingPathComponent("mac-inly-admin-network.jsonl"), encoding: .utf8) {
            for line in raw.split(separator: "\n") where !line.isEmpty {
                guard let o = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any] else { continue }
                cases.append(o.filter { caseFields.contains($0.key) })
            }
        }
        var exams: [Any] = []
        let resDir = dir.appendingPathComponent("exams/results", isDirectory: true)
        for f in ((try? FileManager.default.contentsOfDirectory(atPath: resDir.path)) ?? []).sorted() where f.hasSuffix(".json") {
            if let o = json(resDir.appendingPathComponent(f)) { exams.append(o) }
        }
        var lessons: String? = nil
        if let d = try? Data(contentsOf: dir.appendingPathComponent("lessons.md")), d.count <= maxBytes {
            lessons = String(data: d, encoding: .utf8)
        }
        let out: [String: Any] = [
            "kind": "teaching", "format": 1,
            "scorecard": json(dir.appendingPathComponent("scorecard.json")) ?? NSNull(),
            "cases": cases, "exam_results": exams,
            "lessons_md": lessons ?? NSNull(),
        ]
        return (try? JSONSerialization.data(withJSONObject: out, options: [.sortedKeys])) ?? Data("{}".utf8)
    }

}
