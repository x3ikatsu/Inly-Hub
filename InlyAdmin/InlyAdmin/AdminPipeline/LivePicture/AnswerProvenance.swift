// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// pub-source-confidence, Inly SI part. After each reply, works out (on this iPhone, with plain rules)
// whether the answer leaned on context (memory, Health, saved places, Maps, plain math) or came through
// the "I'm unsure" gate. Only then a quiet source tag is shown under the reply. Ordinary chat gets none.
// Crisis notices and the racism rule never get a tag: crisis help stays first and uncluttered.

#if !INLY_ADMIN
#error("InlyAdmin/ code is admin-only: it must be built by the InlyAdmin target with INLY_ADMIN defined.")
#endif

import Foundation
import Observation
import SwiftUI

@MainActor
@Observable
final class AnswerProvenance {
    static let shared = AnswerProvenance()
    @ObservationIgnored private let key = "inly.admin.answerProvenance.v1"
    private var map: [String: SourceConfidence] = [:]
    @ObservationIgnored private var order: [String] = []
    private(set) var revision = 0

    init() {
        if let d = UserDefaults.standard.data(forKey: key),
           let saved = try? JSONDecoder().decode(Saved.self, from: d) {
            map = saved.map
            order = saved.order
        }
    }

    private struct Saved: Codable { var map: [String: SourceConfidence]; var order: [String] }

    func info(for id: UUID) -> SourceConfidence? { map[id.uuidString] }

    func note(replyID: UUID, userText: String, replyText: String, notice: Bool, backend: CompanionBackend,
              known: [String], healthAllowed: Bool) {
        guard let info = Self.infer(userText: userText, replyText: replyText, notice: notice, backend: backend,
                                    known: known, healthAllowed: healthAllowed) else { return }
        let k = replyID.uuidString
        if map[k] == nil { order.append(k) }
        map[k] = info
        while order.count > 300 { map.removeValue(forKey: order.removeFirst()) }
        revision += 1
        if let d = try? JSONEncoder().encode(Saved(map: map, order: order)) { UserDefaults.standard.set(d, forKey: key) }
        InlySICoreBridge.post(.answerSource, ["reply": k, "summary": info.summary])
    }

    static func engineSource(_ backend: CompanionBackend) -> InlySource {
        switch backend {
        case .rules: return InlySource(kind: .rules, detail: "Basic mode: fixed rules on this iPhone, no language model.")
        case .mlx: return InlySource(kind: .model, detail: "The Inly SI model bundled in the app, running on this iPhone.")
        case .appleIntelligence: return InlySource(kind: .model, name: "Apple Intelligence", detail: "Apple's on-device model, running on this iPhone.")
        }
    }

    /// Pure and testable. Returns nil when the answer didn't rely on context and wasn't unsure.
    static func infer(userText: String, replyText: String, notice: Bool, backend: CompanionBackend,
                      known: [String], healthAllowed: Bool) -> SourceConfidence? {
        let reply = replyText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !reply.isEmpty, !notice else { return nil }
        if CrisisResource.isCrisisMessage(reply) || CrisisDetector.match(userText) != nil { return nil }
        if let line = RacismGuard.reply(to: userText), line == reply { return nil }
        if reply == "Opening Bloodbook." { return nil }
        let low = reply.lowercased()
        let engine = engineSource(backend)

        // 1. The unsure gate asked instead of guessing.
        if low.hasPrefix("i'm not sure") || low.hasPrefix("i\u{2019}m not sure") || low.contains("so i won't guess") {
            return SourceConfidence(
                sources: [InlySource(kind: .unsure, detail: "Inly SI checked how likely it was to be right, and it wasn't sure enough to answer, so it asked you instead."), engine],
                confidence: .low,
                why: "It's better to ask than to guess. Tell Inly a bit more and it'll try again.")
        }
        // 2. Plain math from the numbers you gave.
        if let practical = CompanionPractical.answer(userText), practical.trimmingCharacters(in: .whitespacesAndNewlines) == reply {
            return SourceConfidence(sources: [InlySource(kind: .rules, detail: "Worked out with plain math from the numbers in your message.")], confidence: .high,
                                    why: "No guessing: it's arithmetic on what you typed.")
        }
        // 3. Calm map lines (the card below the chat carries its own tag).
        if reply == CompanionCalmMap.offLine || reply == CompanionCalmMap.noLocationLine { return nil }

        var sources: [InlySource] = []
        var why: [String] = []
        var conf: InlyConfidence = .fair
        let userLow = userText.lowercased()

        // 4. Leave-by / travel time answers.
        let travelCue = ["leave", "walk out", "head out", "get there", "commute", "on time"].contains { userLow.contains($0) }
        if travelCue, reply.contains(where: \.isNumber) {
            sources.append(InlySource(kind: .places, detail: "Your saved places and the trip times Inly learned from you."))
            if InlyMapsPrefs.isOn { sources.append(InlySource(kind: .maps, detail: "Apple Maps travel time (opt-in): only the start and destination went to Apple.")) }
            why.append("The time is worked out from your trip length, not made up by the model.")
        }
        // 5. Memory notes the reply echoes.
        let replyWords = Set(words(low))
        for note in known.prefix(40) {
            let nw = words(note.lowercased()).filter { $0.count > 3 }
            guard nw.count >= 2 else { continue }
            let hits = nw.filter { replyWords.contains($0) }.count
            if Double(hits) / Double(nw.count) >= 0.5 {
                sources.append(InlySource(kind: .memory, detail: "\u{201C}\(note.prefix(80))\u{201D}"))
                why.append("It used something you told Inly before. You can change or delete it in What Inly remembers.")
                break
            }
        }
        // 6. Apple Health, only if allowed and the reply talks about it.
        if healthAllowed {
            let healthCue = ["slept", "sleep", "heart rate", "resting", "steps", "hrv", "heart-rate"]
            if healthCue.contains(where: { low.contains($0) }) {
                sources.append(InlySource(kind: .sleep, name: "Apple Health", detail: "A short last-24-hours summary read on this iPhone (read only)."))
                why.append("Health numbers are readings, not a diagnosis.")
                conf = min(conf, .fair)
            }
        }
        guard !sources.isEmpty else { return nil }
        sources.append(engine)
        if backend == .rules { conf = min(conf, .some) }
        return SourceConfidence(sources: sources, confidence: conf, why: why.joined(separator: " "))
    }

    private static func words(_ s: String) -> [String] {
        s.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
    }
}

/// Puts the tag under an Inly SI reply when there is one. Adds nothing otherwise.
struct AnswerSourceFootnote: ViewModifier {
    var message: ChatMessage
    var mine: Bool

    func body(content: Content) -> some View {
        if !mine, !message.notice, let info = AnswerProvenance.shared.info(for: message.id) {
            content.safeAreaInset(edge: .bottom, alignment: .leading, spacing: 4) {
                SourceTag(info: info)
            }
        } else {
            content
        }
    }
}
