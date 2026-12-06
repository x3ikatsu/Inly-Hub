// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Unit tests for InlySITeachingReport (86% everyday rule, certification). Run: TESTING/unit/run-teaching-tests.sh
// Test fixtures only (made-up scores), never shown in the app.
import Foundation

@main
struct InlySITeachingTests {
    static func main() {
        var passed = 0, failed = 0
        func check(_ n: String, _ ok: Bool) { if ok { passed += 1; print("PASS \(n)") } else { failed += 1; print("FAIL \(n)") } }
        func c(_ t: Double, contaminated: Bool = false, answer: String = "a", unavailable: Bool = false) -> TeachingCase {
            TeachingCase(case_id: UUID().uuidString, student_blind_answer: answer, contaminated: contaminated,
                         score: TeachingScore(total: t, max: 1), student_unavailable: unavailable)
        }
        check("0.8599 is FAIL", TeachingRules.everyday([c(0.8599)]).verdict == .fail)
        check("0.86 is PASS", TeachingRules.everyday([c(0.86)]).verdict == .pass)
        check("no rounding: 0.86 + 0.8599 averages 0.85995, FAIL", TeachingRules.everyday([c(0.86), c(0.8599)]).verdict == .fail)
        check("0.9 + 0.82 is exactly 0.86, PASS", TeachingRules.everyday([c(0.9), c(0.82)]).verdict == .pass)
        check("no scored cases is FAIL", TeachingRules.everyday([]).verdict == .fail)
        check("student unavailable counts as 0", TeachingRules.everyday([c(1), c(1, unavailable: true)]).average == Decimal(string: "0.5"))
        check("empty answer counts as 0", TeachingRules.everyday([c(1), c(1, answer: "")]).verdict == .fail)
        let mix = TeachingRules.everyday([c(1), c(0, contaminated: true)])
        check("contaminated listed, not scored", mix.scored == 1 && mix.verdict == .pass)
        check("display never rounds 85.99 up", TeachingRules.percent(Decimal(string: "0.85995")) == "85.9%")
        check("failures list holds the below-86 cases", TeachingBundle(cases: [c(0.125), c(0.9)], exam_results: [], lessons_md: nil).failures.count == 1)

        func e(_ id: String, _ correct: Int, of total: Int, attempt: Int = 1) -> ExamResult {
            ExamResult(exam_id: id, attempt: attempt, sections: [ExamSection(name: "s1", correct: correct, total: total)])
        }
        check("no exams: not certified", !TeachingRules.certification([]).certified)
        check("quiz at 89/100 fails, at 90/100 passes", e("A", 89, of: 100).score < TeachingRules.quizThreshold && e("A", 90, of: 100).score >= TeachingRules.quizThreshold)
        check("3 of 4 passed at 90%: certified", TeachingRules.certification([e("A", 9, of: 10), e("B", 9, of: 10), e("C", 9, of: 10), e("D", 5, of: 10)]).certified)
        check("2 of 4 passed: not certified", !TeachingRules.certification([e("A", 10, of: 10), e("B", 10, of: 10), e("C", 8, of: 10), e("D", 8, of: 10)]).certified)
        check("4 of 4 passed: certified", TeachingRules.certification([e("A", 10, of: 10), e("B", 9, of: 10), e("C", 9, of: 10), e("D", 9, of: 10)]).certified)
        check("latest attempt counts (retake)", TeachingRules.certification([e("A", 10, of: 10, attempt: 1), e("A", 5, of: 10, attempt: 2)]).passed == 0)
        let multi = ExamResult(exam_id: "M", sections: [ExamSection(name: "a", correct: 5, total: 5), ExamSection(name: "b", correct: 4, total: 5)])
        check("multi-section score pools questions (9/10 = 0.9)", multi.score == Decimal(string: "0.9"))
        let json = #"{"cases":[{"case_id":"x","score":{"total":0.125,"max":1},"student_blind_answer":"a","lesson_status":"proposed"}],"exam_results":[],"lessons_md":null,"scorecard":null}"#
        let b = TeachingBundle.decode(Data(json.utf8))
        check("decodes the relay bundle", b?.cases.count == 1 && b?.lessonCounts.proposed == 1 && TeachingRules.everyday(b!.cases).verdict == .fail)
        check("empty bundle decodes to empty", TeachingBundle.decode(Data(#"{"cases":[],"exam_results":[]}"#.utf8))?.cases.isEmpty == true)
        print("passed \(passed) failed \(failed)")
        exit(failed == 0 ? 0 : 1)
    }
}
