// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Unit tests for BlindTestQueue (Admin "Ask Inly SI (blind test)", 19 Nov 2026), incl. Ry t757u ("so it cheated"):
// the model's result and the shown answer + its source are separate, and a fallback never counts as a model pass.
// Run: TESTING/unit/run-blind-test-tests.sh
import Foundation

@main
struct BlindTestQueueTests {
    static func main() {
        var passed = 0, failed = 0
        func check(_ n: String, _ ok: Bool) { if ok { passed += 1; print("PASS \(n)") } else { failed += 1; print("FAIL \(n)") } }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("inly-blind-\(UUID().uuidString)")
        let url = dir.appendingPathComponent("cases.json")
        let typed = "  What's 15% of 80?\n"
        check("prompt reaches Inly SI verbatim (spaces/newline kept)", BlindTestQueue.modelInput(typed: typed) == typed)
        let q = BlindTestQueue(url: url)
        let modelName = "Inly SI · Granite 4.0 Micro"

        // 1. Model answered and was sent.
        let m = q.record(prompt: typed, modelDraft: "12", model: modelName, outcome: "sent", heldBy: "", ms: 40, answer: "12", solverAnswered: true)
        check("model answered: result answered, awaiting grade", m.modelResult == .answered && m.status == "awaiting grade" && m.correctAnswer == nil)
        check("model answered: source is the model", m.answerFromModel && m.answerSource == "model · \(modelName)" && !m.unsureGateFired)

        // 2. The leave-by shape: model drafted, gate held it, Basic solver answered (and was right).
        let h = q.record(prompt: "leave-by", modelDraft: "Leave at 6:50", model: modelName, outcome: "heldUnsure", heldBy: "Brain A held",
                         ms: 10, answer: "Leave by [T-22 min]…", solverAnswered: true)
        check("held: gate fired, model abstained", h.unsureGateFired && h.modelResult == .abstained)
        check("held: shown answer source is the Basic/CompanionPractical fallback", !h.answerFromModel && h.answerSource.contains("CompanionPractical"))
        q.grade(h.id, model: .right, shown: .right, correctAnswer: nil)
        let h2 = q.cases.first { $0.id == h.id }!
        check("held: a model grade can't be given to an abstained draft", h2.modelGrade == nil && h2.modelResult == .abstained)
        check("held + fallback right: shown graded right separately", h2.answerGrade == .right)
        check("fallback right is NOT a model pass", !h2.countsAsModelPass && h2.status.hasPrefix("model not passed"))

        // 3. Held, no solver answer: hedge question.
        let hq = q.record(prompt: "vague", modelDraft: "x", model: modelName, outcome: "heldUnsure", heldBy: "B", ms: 1, answer: "Which one?", solverAnswered: false)
        check("held without solver: source is the unsure question", hq.answerSource.contains("unsure") && !hq.answerFromModel)

        // 4. No model ran (Basic drafted, e.g. simulator) — even 'sent' is a fallback.
        let b = q.record(prompt: "b", modelDraft: "12", model: "Inly SI · Basic practical math", outcome: "sent", heldBy: "", ms: 1, answer: "12", solverAnswered: true)
        check("Basic draft: model unavailable, source fallback", b.modelResult == .unavailable && !b.answerFromModel && b.answerSource.hasPrefix("fallback"))
        q.grade(b.id, model: .right, shown: .right, correctAnswer: nil)
        check("Basic draft right is NOT a model pass", q.cases.first { $0.id == b.id }?.countsAsModelPass == false)
        check("test draft / racism rule / crisis are not models", !BlindTestQueue.isModelSource("your test draft") && !BlindTestQueue.isModelSource("racism rule (Ry's fixed line)") && !BlindTestQueue.isModelSource("crisis flow (never gated)"))
        check("crisis source label", BlindTestQueue.answerSource(outcome: "crisisPassThrough", model: "crisis flow (never gated)", solverAnswered: false).fromModel == false)

        // 5. Model graded right and wrong.
        q.grade(m.id, model: .right, shown: .right, correctAnswer: "ignored")
        let m2 = q.cases.first { $0.id == m.id }!
        check("model right + shown from model = model pass", m2.modelResult == .right && m2.countsAsModelPass)
        check("model right drops any typed correct answer", m2.correctAnswer == nil)
        let w = q.record(prompt: "w", modelDraft: "13", model: modelName, outcome: "sent", heldBy: "", ms: 1, answer: "13", solverAnswered: false)
        let secret = "The right answer is SECRET-XYZ"
        q.grade(w.id, model: .wrong, shown: .wrong, correctAnswer: "  \(secret)  ")
        let w2 = q.cases.first { $0.id == w.id }!
        check("model wrong: kept trimmed correct answer, not a pass", w2.modelResult == .wrong && w2.correctAnswer == secret && !w2.countsAsModelPass)
        check("model input never contains the correct answer", !BlindTestQueue.modelInput(typed: w.prompt).contains("SECRET-XYZ"))
        check("answer recorded unchanged after grading", q.cases.first { $0.id == h.id }?.answer == "Leave by [T-22 min]…")

        // Tally/average: model-only. m pass; h abstained; hq abstained; b unavailable; w wrong → 1/5 = 20 %.
        check("tally is model-only", q.tally == (1, 4, 0))
        check("model average counts fallbacks as 0", q.modelAverage == 0.2)
        check("lesson queue holds everything the model didn't pass", q.lessonQueue.count == 4)

        // Persistence
        let q2 = BlindTestQueue(url: url)
        check("persists across launches", q2.cases.count == 5 && q2.cases.first { $0.id == w.id }?.correctAnswer == secret
              && q2.cases.first { $0.id == h.id }?.answerFromModel == false)
        q2.grade(UUID(), model: .right, shown: .right, correctAnswer: nil)
        check("unknown id is ignored", q2.tally == (1, 4, 0))
        let e = q2.record(prompt: "q3", modelDraft: "a", model: modelName, outcome: "sent", heldBy: "", ms: 1, answer: "a", solverAnswered: false)
        q2.grade(e.id, model: .wrong, shown: .wrong, correctAnswer: "   ")
        check("blank correct answer stored as none", q2.cases.first { $0.id == e.id }?.correctAnswer == nil)
        try? FileManager.default.removeItem(at: dir)
        print("\(passed)/\(passed + failed) passed")
        exit(failed == 0 ? 0 : 1)
    }
}
