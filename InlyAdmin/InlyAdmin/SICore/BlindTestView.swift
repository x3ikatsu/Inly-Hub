// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// "Ask Inly SI (blind test)" (Ry, 19 Nov 2026). Type a question; it goes to Inly SI's real pipeline exactly as typed
// (draft → Core's two brains → "I'm unsure" gate), with no hints. Shows the raw answer, which model answered and
// whether the unsure gate fired. Ry t757u ("so it cheated"): the MODEL's result and the answer that was SHOWN (and its
// source: model vs Basic/CompanionPractical fallback) are recorded and graded separately; a fallback never counts as a
// model pass. Ry marks it Right or Wrong (optionally typing the correct answer, which Inly SI
// never sees). Cases go to the on-phone teaching queue (BlindTestQueue). Admin look: black field, thin red line.

#if !INLY_ADMIN
#error("InlyAdmin/ code is admin-only: it must be built by the InlyAdmin target with INLY_ADMIN defined.")
#endif

import SwiftUI
import InlySICore

@MainActor
@Observable
final class BlindTestModel {
    static let shared = BlindTestModel()
    let queue = BlindTestQueue(url: BlindTestQueue.defaultURL)
    var running = false
    var current: BlindTestCase?
    var version = 0

    func ask(_ typed: String) async {
        let prompt = BlindTestQueue.modelInput(typed: typed)
        guard !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !running else { return }
        running = true; defer { running = false }
        let t0 = Date()
        // The same path as Admin's Three brains box: Inly SI drafts, both brains review, the gate answers if held.
        let run = await AdminThreeBrains.test(prompt: prompt, draftOverride: nil)
        current = queue.record(prompt: prompt, modelDraft: run.draft, model: run.draftSource, outcome: run.outcome.rawValue,
                               heldBy: run.heldBy, ms: Date().timeIntervalSince(t0) * 1000, answer: run.shown,
                               solverAnswered: CompanionPractical.answer(prompt) != nil)
        version += 1
    }

    func grade(model m: BlindTestCase.Grade?, shown: BlindTestCase.Grade?, correct: String) {
        guard let c = current else { return }
        queue.grade(c.id, model: m, shown: shown, correctAnswer: correct)
        current = queue.cases.first { $0.id == c.id }
        version += 1
    }
}

struct BlindTestView: View {
    var onClose: () -> Void
    @State private var model = BlindTestModel.shared
    @State private var typed = ""
    @State private var correct = ""
    @State private var modelPick: BlindTestCase.Grade?
    @State private var shownPick: BlindTestCase.Grade?
    @FocusState private var focused: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header
                Text("Your question goes to Inly SI exactly as you type it, with no hints. Grade it after you see the answer. A correct answer you type stays here for the lesson and retest; Inly SI never sees it.")
                    .font(AdminTheme.text(12.5)).foregroundStyle(AdminTheme.muted).fixedSize(horizontal: false, vertical: true)
                TextField("Ask Inly SI anything", text: $typed, axis: .vertical)
                    .lineLimit(2...6)
                    .font(AdminTheme.text(15)).foregroundStyle(AdminTheme.fg)
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 10).stroke(AdminTheme.line.opacity(0.8), lineWidth: 0.6))
                    .focused($focused)
                    .accessibilityIdentifier("admin.blindTest.input")
                Button {
                    focused = false
                    let q = typed
                    correct = ""; modelPick = nil; shownPick = nil
                    Task { await model.ask(q) }
                } label: {
                    Text(model.running ? "Inly SI is answering…" : "Ask Inly SI")
                        .font(AdminTheme.text(15, weight: .semibold)).frame(maxWidth: .infinity).padding(.vertical, 10)
                }
                .buttonStyle(.plain).foregroundStyle(AdminTheme.fg)
                .background(Capsule().fill(AdminTheme.line.opacity(model.running ? 0.4 : 0.9)))
                .disabled(model.running || typed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityIdentifier("admin.blindTest.ask")
                if let c = model.current { result(c) }
                history
            }
            .padding(16).padding(.bottom, 30)
        }
        .background(AdminTheme.bg.ignoresSafeArea())
        .background(AdminCrossField(intense: 0.1).ignoresSafeArea())
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .preferredColorScheme(.dark)
        .accessibilityIdentifier("admin.blindTest")
    }

    private var header: some View {
        HStack {
            Text("ASK INLY SI · BLIND TEST").font(AdminTheme.text(11, weight: .semibold)).tracking(1.2).foregroundStyle(AdminTheme.lineHot)
            Spacer()
            Button(action: onClose) {
                Image(systemName: "xmark").font(.system(size: 14, weight: .semibold)).foregroundStyle(AdminTheme.fg)
                    .frame(width: 32, height: 32).background(Circle().stroke(AdminTheme.line.opacity(0.7), lineWidth: 0.6))
            }
            .accessibilityLabel("Close").accessibilityIdentifier("admin.blindTest.close")
        }
    }

    private func label(_ t: String) -> some View {
        Text(t).font(AdminTheme.mono(10, weight: .semibold)).tracking(1).foregroundStyle(AdminTheme.muted)
    }

    static func modelResultText(_ c: BlindTestCase) -> String {
        switch c.modelResult {
        case .answered: "Model result: answered · not graded yet"
        case .right: "Model result: right"
        case .wrong: "Model result: wrong"
        case .abstained: "Model result: abstained (\u{201C}I'm unsure\u{201D} gate held it) · counts as not passed"
        case .unavailable: "Model result: no model answer (\(c.model)) · counts as not passed"
        }
    }

    private func result(_ c: BlindTestCase) -> some View {
        let graded = c.gradedAt != nil
        let modelCanBeGraded = c.modelRan && !c.unsureGateFired
        return VStack(alignment: .leading, spacing: 10) {
            // (a) THE MODEL
            label("1 · THE MODEL'S OWN ANSWER")
            Text(c.modelRan ? c.modelDraft : "(no model ran: \(c.model))")
                .font(AdminTheme.text(14)).foregroundStyle(AdminTheme.fg.opacity(0.9)).textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("admin.blindTest.modelDraft")
            VStack(alignment: .leading, spacing: 3) {
                Text("Model: \(c.model)").accessibilityIdentifier("admin.blindTest.model")
                Text(c.unsureGateFired ? "\u{201C}I'm unsure\u{201D} gate: fired (\(c.heldBy))" : c.outcome == "crisisPassThrough" ? "\u{201C}I'm unsure\u{201D} gate: not used (crisis flow)" : "\u{201C}I'm unsure\u{201D} gate: did not fire")
                    .accessibilityIdentifier("admin.blindTest.gate")
                Text(Self.modelResultText(c)).foregroundStyle(c.modelResult == .right ? AdminTheme.fg : c.modelResult == .answered ? AdminTheme.muted : AdminTheme.lineHot)
                    .accessibilityIdentifier("admin.blindTest.modelResult")
                Text(String(format: "%.1f s", c.ms / 1000))
            }
            .font(AdminTheme.mono(11)).foregroundStyle(AdminTheme.muted)
            if modelCanBeGraded && !graded {
                HStack(spacing: 10) { pick("Model right", .right, $modelPick, "model"); pick("Model wrong", .wrong, $modelPick, "model") }
            }
            Rectangle().fill(AdminTheme.line.opacity(0.5)).frame(height: 0.6)
            // (b) WHAT WENT OUT
            label("2 · WHAT INLY SI SHOWED, UNEDITED")
            Text(c.answer.isEmpty ? "(no answer)" : c.answer)
                .font(AdminTheme.text(15)).foregroundStyle(AdminTheme.fg).textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("admin.blindTest.answer")
            Text("Source: \(c.answerSource)")
                .font(AdminTheme.mono(11)).foregroundStyle(c.answerFromModel ? AdminTheme.muted : AdminTheme.lineHot)
                .accessibilityIdentifier("admin.blindTest.source")
            if !c.answerFromModel {
                Text("A fallback answer never counts as a model pass, even when it's right.")
                    .font(AdminTheme.text(12)).foregroundStyle(AdminTheme.muted)
            }
            if !graded {
                HStack(spacing: 10) { pick("Shown right", .right, $shownPick, "shown"); pick("Shown wrong", .wrong, $shownPick, "shown") }
                TextField("Correct answer (optional, Inly SI never sees it)", text: $correct, axis: .vertical)
                    .lineLimit(1...4).font(AdminTheme.text(14)).foregroundStyle(AdminTheme.fg).padding(10)
                    .background(RoundedRectangle(cornerRadius: 8).stroke(AdminTheme.line.opacity(0.6), lineWidth: 0.6))
                    .accessibilityIdentifier("admin.blindTest.correct")
                Button { model.grade(model: modelPick, shown: shownPick, correct: correct) } label: {
                    Text("Save grade").font(AdminTheme.text(14, weight: .semibold)).frame(maxWidth: .infinity).padding(.vertical, 8)
                }
                .buttonStyle(.plain).foregroundStyle(AdminTheme.fg)
                .background(Capsule().fill(AdminTheme.line.opacity(0.9)))
                .disabled(shownPick == nil || (modelCanBeGraded && modelPick == nil))
                .accessibilityIdentifier("admin.blindTest.save")
            } else {
                Text("\(c.countsAsModelPass ? "Model passed" : "Model not passed · queued for the lesson and a blind retest") · shown answer \(c.answerGrade == .right ? "right" : c.answerGrade == .wrong ? "wrong" : "not graded")")
                    .font(AdminTheme.text(13, weight: .semibold)).foregroundStyle(c.countsAsModelPass ? AdminTheme.fg : AdminTheme.lineHot)
                    .accessibilityIdentifier("admin.blindTest.graded")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(14)
        .background(RoundedRectangle(cornerRadius: 12).stroke(AdminTheme.line.opacity(0.7), lineWidth: 0.6))
    }

    private func pick(_ title: String, _ g: BlindTestCase.Grade, _ sel: Binding<BlindTestCase.Grade?>, _ what: String) -> some View {
        Button { sel.wrappedValue = g } label: {
            Text(title).font(AdminTheme.text(13, weight: .semibold)).frame(maxWidth: .infinity).padding(.vertical, 8)
        }
        .buttonStyle(.plain).foregroundStyle(AdminTheme.fg)
        .background(Capsule().fill(sel.wrappedValue == g ? (g == .right ? AdminTheme.fg.opacity(0.25) : AdminTheme.lineHot.opacity(0.35)) : Color.clear))
        .background(Capsule().stroke(g == .right ? AdminTheme.fg.opacity(0.6) : AdminTheme.lineHot, lineWidth: 0.8))
        .accessibilityIdentifier("admin.blindTest.\(what).\(g.rawValue)")
        .accessibilityAddTraits(sel.wrappedValue == g ? .isSelected : [])
    }

    private var history: some View {
        let t = model.queue.tally
        let _ = model.version
        return VStack(alignment: .leading, spacing: 6) {
            Text("TEACHING QUEUE · ON THIS IPHONE").font(AdminTheme.mono(10, weight: .semibold)).tracking(1).foregroundStyle(AdminTheme.muted)
            Text("Model: \(t.modelRight) passed · \(t.modelNotPassed) not passed (wrong, abstained or no model) · \(t.ungraded) not graded\(model.queue.modelAverage.map { String(format: " · model average %.1f%%", $0 * 100) } ?? "")")
                .font(AdminTheme.mono(11)).foregroundStyle(AdminTheme.fg).accessibilityIdentifier("admin.blindTest.tally")
            ForEach(model.queue.cases.prefix(10)) { c in
                Text("\(c.countsAsModelPass ? "✓" : c.modelResult == .answered ? "·" : "✗") \(c.prompt)")
                    .font(AdminTheme.text(12.5)).foregroundStyle(AdminTheme.muted).lineLimit(1)
            }
        }
    }
}
