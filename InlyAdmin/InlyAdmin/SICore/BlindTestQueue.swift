// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Blind test queue (Ry, 19 Nov 2026: "I should be able to do this myself in Inly Admin"). Pure logic + storage, no
// SwiftUI, unit tested in TESTING/unit/BlindTestQueueTests.swift.
//
// Rules (blind evaluation):
//  - What Inly SI receives is exactly what Ry typed: `modelInput(typed:)` returns it unchanged. No hints, no persona
//    extras added here (the real pipeline adds its own normal system prompt, the same as for any question).
//  - The answer is recorded BEFORE grading, so the grade and Ry's correct answer can't influence it.
//  - Ry's correct answer is teacher-only: it lives in `correctAnswer` on this phone and is never passed to anything
//    Inly SI reads. It is used only later by the lesson/retest flow on the Mac (contaminated = Inly SI has seen it).
//  - Cases stay on this iPhone, encrypted at rest (complete file protection). Nothing is sent anywhere by this file.

#if !INLY_ADMIN
#error("InlyAdmin/ code is admin-only: it must be built by the InlyAdmin target with INLY_ADMIN defined.")
#endif

import Foundation

// PRIVACY (Ry, 19 Nov 2026): cases can hold a user's real times, places or schedule. They are stored ONLY in this
// phone's protected file and must never be persisted to any log viewable outside the phone (Mac, iCloud, teaching
// logs, repo). Anything exported for teaching is rewritten with placeholders ([T], [PLACE]) first.
nonisolated struct BlindTestCase: Codable, Identifiable, Equatable, Sendable {
    enum Grade: String, Codable, Sendable { case right, wrong }
    /// (a) The MODEL's result (Ry, t757u: a fallback answer is "cheating" for a model test).
    enum ModelResult: String, Codable, Sendable { case answered, abstained, unavailable, right, wrong }
    var id: UUID
    var askedAt: Date
    /// Exactly what was sent to Inly SI.
    var prompt: String
    /// The model's own draft (empty when no model ran).
    var modelDraft: String
    /// Which model / path drafted, e.g. "Inly SI · Granite 4.0 H Micro" or "Inly SI · Basic practical math".
    var model: String
    /// "sent", "heldUnsure" or "crisisPassThrough".
    var outcome: String
    var heldBy: String
    var ms: Double
    /// (b) Exactly what Inly SI showed, and where it came from.
    var answer: String
    var answerSource: String
    var answerFromModel: Bool
    var modelGrade: Grade?
    var answerGrade: Grade?
    /// Teacher-only. Never given to Inly SI; only the lesson/retest flow uses it.
    var correctAnswer: String?
    var gradedAt: Date?

    var unsureGateFired: Bool { outcome == "heldUnsure" }
    /// A real model drafted (not Basic, a rule, a typed test draft or the crisis flow).
    var modelRan: Bool { BlindTestQueue.isModelSource(model) && !modelDraft.isEmpty }
    var modelResult: ModelResult {
        if !modelRan { return .unavailable }
        if unsureGateFired { return .abstained }
        if let g = modelGrade { return g == .right ? .right : .wrong }
        return .answered
    }
    /// Only this counts in the 86 % average and certification. Abstained, unavailable and fallback answers are 0.
    var countsAsModelPass: Bool { modelResult == .right && answerFromModel }
    var status: String {
        switch modelResult {
        case .answered: "awaiting grade"
        case .right: "model passed"
        case .wrong, .abstained, .unavailable: "model not passed · queued for lesson"
        }
    }
}

nonisolated final class BlindTestQueue: @unchecked Sendable {
    let url: URL
    private(set) var cases: [BlindTestCase] = []

    init(url: URL) {
        self.url = url
        if let d = try? Data(contentsOf: url), let c = try? Self.decoder.decode([BlindTestCase].self, from: d) { cases = c }
    }

    static var defaultURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("InlyAdmin/BlindTests/cases.json")
    }

    /// What Inly SI gets: the typed prompt, verbatim.
    static func modelInput(typed: String) -> String { typed }

    /// Draft sources that are a language model, not a solver or rule.
    static func isModelSource(_ s: String) -> Bool {
        let l = s.lowercased()
        if l.contains("basic") || l.contains("test draft") || l.contains("crisis") || l.contains("rule") { return false }
        return l.contains("granite") || l.contains("qwen") || l.contains("mlx")
    }

    /// Where the shown answer came from: the model's draft, or a fallback.
    static func answerSource(outcome: String, model: String, solverAnswered: Bool) -> (label: String, fromModel: Bool) {
        if outcome == "crisisPassThrough" { return ("crisis flow (fixed text)", false) }
        if outcome == "heldUnsure" {
            return (solverAnswered ? "fallback · Basic / CompanionPractical solver" : "fallback · \u{201C}I'm unsure\u{201D} question", false)
        }
        return isModelSource(model) ? ("model · \(model)", true) : ("fallback · \(model)", false)
    }

    @discardableResult
    func record(prompt: String, modelDraft: String, model: String, outcome: String, heldBy: String, ms: Double,
                answer: String, solverAnswered: Bool, at: Date = Date()) -> BlindTestCase {
        let src = Self.answerSource(outcome: outcome, model: model, solverAnswered: solverAnswered)
        let c = BlindTestCase(id: UUID(), askedAt: at, prompt: prompt, modelDraft: modelDraft, model: model, outcome: outcome,
                              heldBy: heldBy, ms: ms, answer: answer, answerSource: src.label, answerFromModel: src.fromModel,
                              modelGrade: nil, answerGrade: nil, correctAnswer: nil, gradedAt: nil)
        cases.insert(c, at: 0)
        save()
        return c
    }

    /// Grade the model's own draft (only when it answered) and, separately, the answer that was shown.
    /// Grading happens after the answer exists. A typed correct answer is kept only if something was wrong or the
    /// model didn't answer (it's a lesson); otherwise it's dropped.
    func grade(_ id: UUID, model: BlindTestCase.Grade?, shown: BlindTestCase.Grade?, correctAnswer: String?, at: Date = Date()) {
        guard let i = cases.firstIndex(where: { $0.id == id }) else { return }
        if cases[i].modelRan && !cases[i].unsureGateFired { cases[i].modelGrade = model }
        cases[i].answerGrade = shown
        let typed = correctAnswer?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let lesson = cases[i].modelResult != .right || shown == .wrong
        cases[i].correctAnswer = (lesson && !typed.isEmpty) ? typed : nil
        cases[i].gradedAt = at
        save()
    }

    /// Everything the model didn't get right by itself (wrong, abstained, unavailable), once graded or decided.
    var lessonQueue: [BlindTestCase] { cases.filter { [.wrong, .abstained, .unavailable].contains($0.modelResult) } }
    /// Model-only tally. Fallback answers never count as model passes.
    var tally: (modelRight: Int, modelNotPassed: Int, ungraded: Int) {
        (cases.filter(\.countsAsModelPass).count,
         cases.filter { [.wrong, .abstained, .unavailable].contains($0.modelResult) }.count,
         cases.filter { $0.modelResult == .answered }.count)
    }
    /// Strict model average for the 86 % rule: model passes / all cases decided (abstained/unavailable = 0).
    var modelAverage: Double? {
        let decided = cases.filter { $0.modelResult != .answered }
        return decided.isEmpty ? nil : Double(decided.filter(\.countsAsModelPass).count) / Double(decided.count)
    }

    private func save() {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard let d = try? Self.encoder.encode(cases) else { return }
        #if os(iOS)
        try? d.write(to: url, options: [.atomic, .completeFileProtection])
        #else
        try? d.write(to: url, options: [.atomic])
        #endif
    }

    private static var encoder: JSONEncoder { let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; e.outputFormatting = [.sortedKeys]; return e }
    private static var decoder: JSONDecoder { let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d }
}
