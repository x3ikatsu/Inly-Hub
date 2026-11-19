// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Inly SI teaching report (Ry, 18 Nov 2026), "Mac - Inly Admin Network". Pure model + rules, no UI, so it can be
// unit-tested outside the app (TESTING/unit/run-teaching-tests.sh).
// Rules, recomputed on the phone from the cases rather than trusting the Mac's summary:
// - Everyday: PASS only if the average of scored cases is >= 0.86 exactly (Ry: "it needs a 86% average to pass,
//   always, no excuses"). No rounding, no dropped cases; a case where the student was unavailable scores 0;
//   contaminated cases are listed but not scored; no scored cases is FAIL.
// - Certification (Ry, t731u): 4 multi-section exams. A quiz passes at >= 0.90. Certified only if at least 3 of the
//   4 passed AND the overall score across the passed quizzes is >= 0.90. The latest attempt of each exam counts.
import Foundation

nonisolated struct TeachingScore: Codable, Sendable, Equatable {
    var total: Double?
    var max: Double?
}

nonisolated struct TeachingCase: Codable, Sendable, Equatable, Identifiable {
    var case_id: String?
    var ts: String?
    var area: String?
    var problem: String?
    var action: String?
    var student: String?
    var student_blind_answer: String?
    var student_self_explanation: String?
    var mistake_explanation: String?
    var blind: Bool?
    var contaminated: Bool?
    var score: TeachingScore?
    var lesson: String?
    var lesson_status: String?
    var retest_passed: Bool?
    var student_unavailable: Bool?
    var id: String { case_id ?? ts ?? "case" }

    /// nil = not scored (contaminated). 0 when the student gave no answer.
    var value: Decimal? {
        if contaminated == true { return nil }
        if student_unavailable == true || (student_blind_answer ?? "").isEmpty { return 0 }
        guard let t = score?.total else { return 0 }
        let m = (score?.max ?? 1) == 0 ? 1 : (score?.max ?? 1)
        return Decimal(string: String(t))! / Decimal(string: String(m))!
    }
}

nonisolated struct ExamSection: Codable, Sendable, Equatable {
    var name: String
    var correct: Int
    var total: Int
}

nonisolated struct ExamResult: Codable, Sendable, Equatable {
    var exam_id: String
    var title: String?
    var attempt: Int?
    var taken_at: String?
    var sections: [ExamSection]
    var score: Decimal {
        let c = sections.reduce(0) { $0 + $1.correct }, t = sections.reduce(0) { $0 + $1.total }
        return t == 0 ? 0 : Decimal(c) / Decimal(t)
    }
}

nonisolated enum TeachingVerdict: String, Sendable { case pass = "PASS", fail = "FAIL" }

nonisolated enum TeachingRules {
    static let everydayThreshold = Decimal(string: "0.86")!
    static let quizThreshold = Decimal(string: "0.90")!
    static let certOverallThreshold = Decimal(string: "0.90")!
    static let examsTotal = 4
    static let examsNeeded = 3

    static func average(_ values: [Decimal]) -> Decimal? {
        guard !values.isEmpty else { return nil }
        return values.reduce(0, +) / Decimal(values.count)
    }

    static func everyday(_ cases: [TeachingCase]) -> (average: Decimal?, scored: Int, verdict: TeachingVerdict) {
        let vals = cases.compactMap(\.value)
        guard let avg = average(vals) else { return (nil, 0, .fail) }
        return (avg, vals.count, avg >= everydayThreshold ? .pass : .fail)
    }

    struct Certification: Sendable, Equatable {
        var taken: Int
        var passed: Int
        var overallPassed: Decimal?
        var certified: Bool
        var latest: [ExamResult]
    }

    static func certification(_ results: [ExamResult]) -> Certification {
        var latest: [String: ExamResult] = [:]
        for r in results {
            if let cur = latest[r.exam_id], (cur.attempt ?? 0) > (r.attempt ?? 0) { continue }
            latest[r.exam_id] = r
        }
        let list = latest.values.sorted { $0.exam_id < $1.exam_id }
        let passed = list.filter { $0.score >= quizThreshold }
        var c = 0, t = 0
        for r in passed { for s in r.sections { c += s.correct; t += s.total } }
        let overall: Decimal? = t == 0 ? nil : Decimal(c) / Decimal(t)
        let ok = passed.count >= examsNeeded && (overall ?? 0) >= certOverallThreshold
        return Certification(taken: list.count, passed: passed.count, overallPassed: overall, certified: ok, latest: list)
    }

    static func percent(_ d: Decimal?) -> String {
        guard let d else { return "—" }
        var v = d * 100, r = Decimal()
        NSDecimalRound(&r, &v, 1, .down)   // display only, rounded down so 85.99 never reads as 86
        return "\(r)%"
    }
}

nonisolated struct TeachingBundle: Codable, Sendable {
    var cases: [TeachingCase]
    var exam_results: [ExamResult]
    var lessons_md: String?

    static func decode(_ d: Data) -> TeachingBundle? {
        guard let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return nil }
        func arr<T: Decodable>(_ k: String, _ t: T.Type) -> [T] {
            (o[k] as? [Any] ?? []).compactMap { x in
                (try? JSONSerialization.data(withJSONObject: x)).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
            }
        }
        return TeachingBundle(cases: arr("cases", TeachingCase.self), exam_results: arr("exam_results", ExamResult.self),
                              lessons_md: o["lessons_md"] as? String)
    }

    var failures: [TeachingCase] {
        cases.filter { c in if let v = c.value { return v < TeachingRules.everydayThreshold } else { return false } }
    }

    struct LessonCounts: Sendable, Equatable { var proposed = 0, accepted = 0, rejected = 0 }
    var lessonCounts: LessonCounts {
        var l = LessonCounts()
        for c in cases {
            switch c.lesson_status { case "accepted": l.accepted += 1; case "rejected": l.rejected += 1; case "proposed": l.proposed += 1; default: break }
        }
        return l
    }
}
