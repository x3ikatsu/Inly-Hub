// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Inly Admin only (pub-inlysi-shaped-answers). Picks a shape for a finished Inly SI reply.
// Order, fixed:
//   0. Safety: crisis turn, notice, racism rule or the crisis card on screen -> no shape, ever.
//   1. Basic rules (deterministic, every engine): leave slider (Apple Maps time when opted in,
//      else the person's own minutes, else their usual trip), sleep -> breath, lists, dial,
//      plan timeline, choice pills, and fuzzy nudges to the last shape.
//   2. Language model, only for choices / lists / comparisons / plans the rules didn't catch,
//      and never after the "I'm unsure" gate asked a clarifying question:
//      Apple Intelligence (guided generation) -> bundled Inly SI model (JSON, validated).
//   3. Nothing valid -> plain text stays exactly as it was.
// Everything runs on this iPhone. The only network use is the existing opt-in Apple Maps travel time.

#if !INLY_ADMIN
#error("InlyAdmin/ code is admin-only: it must be built by the InlyAdmin target with INLY_ADMIN defined.")
#endif

import Foundation
import FoundationModels
import Observation
import SwiftUI

/// Shapes kept per reply id, on this iPhone only (UserDefaults, capped). Not synced, not uploaded.
@MainActor
@Observable
final class ShapedAnswerStore {
    static let shared = ShapedAnswerStore()
    static let key = "inly.admin.shapedAnswers.v1"
    static let cap = 60

    private(set) var specs: [UUID: ShapedSpec] = [:]
    private var order: [UUID] = []
    /// Replies where the person tapped "Words" to see the original text.
    var showWords: Set<UUID> = []
    /// Latest shape per chat, for typed fuzzy follow-ups ("a little later").
    private(set) var lastByChat: [UUID: UUID] = [:]

    private struct Saved: Codable { var id: UUID; var chat: UUID?; var spec: ShapedSpec }

    init() {
        guard let d = UserDefaults.standard.data(forKey: Self.key),
              let list = try? JSONDecoder().decode([Saved].self, from: d) else { return }
        for s in list {
            specs[s.id] = s.spec
            order.append(s.id)
            if let c = s.chat { lastByChat[c] = s.id }
        }
    }

    func spec(for id: UUID) -> ShapedSpec? { specs[id] }

    func set(_ spec: ShapedSpec, for id: UUID, chat: UUID?) {
        if specs[id] == nil { order.append(id) }
        specs[id] = spec
        if let chat { lastByChat[chat] = id }
        while order.count > Self.cap {
            let gone = order.removeFirst()
            specs[gone] = nil
            lastByChat = lastByChat.filter { $0.value != gone }
        }
        persist()
    }

    /// Control state (slider position, ticks) is kept so the answer looks the same when you come back.
    func update(_ id: UUID, _ change: (inout ShapedSpec) -> Void) {
        guard var s = specs[id] else { return }
        change(&s)
        specs[id] = s
        persist()
    }

    func last(inChat chat: UUID?) -> ShapedSpec? {
        guard let chat, let id = lastByChat[chat] else { return nil }
        return specs[id]
    }

    func clearAll() {
        specs = [:]; order = []; lastByChat = [:]; showWords = []
        UserDefaults.standard.removeObject(forKey: Self.key)
    }

    private func persist() {
        let chats = Dictionary(lastByChat.map { ($0.value, $0.key) }, uniquingKeysWith: { a, _ in a })
        let list = order.compactMap { id in specs[id].map { Saved(id: id, chat: chats[id], spec: $0) } }
        if let d = try? JSONEncoder().encode(list) { UserDefaults.standard.set(d, forKey: Self.key) }
    }
}

/// InlySICore hook (ios/InlySICore, capability si.shaped-answers, kind "shaped.used").
/// Records only the part and the action ("leaveSlider:shown", "choices:choice"), never chat text, places or options.
@MainActor
enum ShapedCoreBridge {
    static func post(_ event: String, _ spec: ShapedSpec, action: String? = nil) {
        InlySICoreHooks.shapedAnswerUsed("\(spec.kind.rawValue):\(action ?? "shown"):\(spec.source.from.rawValue)")
    }
}

@MainActor
final class ShapedAnswerEngine {
    static let shared = ShapedAnswerEngine()
    private let store = ShapedAnswerStore.shared

    /// Called once a reply has finished. Never changes the stored reply text.
    func shape(user raw: String, reply: ChatMessage, session: CompanionSession) async {
        let user = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !user.isEmpty, !reply.notice, !reply.text.isEmpty, !Task.isCancelled else { return }
        // 0. Safety first.
        if CrisisDetector.match(user) != nil || CrisisDetector.match(reply.text) != nil { return }
        if RacismGuard.match(user) != nil { return }
        if session.surface == .crisis || CrisisResource.isCrisisMessage(reply.text) { return }
        if UntrustedEnvelope.containsEnvelope(user) { return }
        // The calm map already answered "where can I go"; don't stack another control on it.
        if session.calmMap != nil { return }
        let chat = session.currentSessionID
        let calmAsked = CompanionRules.offersCalm(user) || ShapedRules.isSleep(user)

        guard let spec = await pick(user: user, reply: reply.text, chat: chat, calmAsked: calmAsked),
              let valid = ShapedValidator.validate(spec, userText: user, fromModel: spec.source.from == .model, calmAsked: calmAsked)
        else { return }
        guard !reply.notice, session.surface != .crisis else { return }
        store.set(valid, for: reply.id, chat: chat)
        // The breath surface replaces the separate breathing card, so the person sees one calm thing, not two.
        if valid.kind == .breath { session.dismissBreathingOffer() }
        ShapedCoreBridge.post("shapedAnswer", valid)
        if !UIAccessibility.isReduceMotionEnabled { UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.5) }
    }

    private func pick(user: String, reply: String, chat: UUID?, calmAsked: Bool) async -> ShapedSpec? {
        // Fuzzy nudge to the last shape in this chat ("a little later", "less rain").
        if let n = ShapedRules.nudge(user), let last = store.last(inChat: chat), let next = ShapedRules.apply(n, to: last) {
            return next
        }
        if let leave = await leaveSpec(user) { return leave }
        if let basic = ShapedRules.basic(user) { return basic }
        guard ShapedRules.modelShapeable(user), !gateAsked(reply: reply, user: user) else { return nil }
        if case .available = SystemLanguageModel.default.availability {
            return await ShapedAppleShaper.shape(user: user, reply: reply)
        }
        #if canImport(MLX)
        if InlySIEngineCoreState.loaded {
            return await ShapedMLXShaper.shape(user: user, reply: reply)
        }
        #endif
        return nil
    }

    /// The "I'm unsure" gate asked a question instead of answering: no confident control on top of it.
    private func gateAsked(reply: String, user: String) -> Bool {
        reply == InlySIUnsureGate.hedge(for: user) || reply.hasPrefix("I'm not sure")
    }

    /// Leave slider with the real travel time: Apple Maps (opt-in) beats the typed minutes, which beat the usual trip.
    private func leaveSpec(_ user: String) async -> ShapedSpec? {
        let saved = SavedPlaces.all().map(\.name)
        guard let ask = ShapedRules.leaveAsk(user, saved: saved) else { return nil }
        if InlyMapsPrefs.isOn, let place = ask.place {
            let travelMode: TravelMode = ask.mode == "walk" ? .walking : ask.mode == "transit ride" ? .transit : ask.mode == "drive" ? .driving
                : RouteMemoryStore.load().stat(for: place)?.mode ?? (ask.trip == nil ? .driving : .walking)
            let outcome = await InlyTravelTimes.outcome(for: TravelAsk(arrive: ask.arrive, place: place, mode: travelMode, buffer: nil), mode: travelMode)
            if case .minutes(let m) = outcome, m > 0, m <= 600 {
                return ShapedRules.leaveSpec(arrive: ask.arrive, trip: m, mode: travelMode.noun, place: place, from: .appleMaps)
            }
        }
        if let trip = ask.trip {
            return ShapedRules.leaveSpec(arrive: ask.arrive, trip: trip, mode: ask.mode, place: ask.place, from: .yourWords)
        }
        if let place = ask.place, let usual = RouteMemoryStore.load().stat(for: place) {
            return ShapedRules.leaveSpec(arrive: ask.arrive, trip: usual.minutes, cushion: CompanionTravel.cushion(for: usual.minutes, buffer: usual.buffer),
                                         mode: usual.mode.noun, place: place, from: .usualTrip)
        }
        return nil
    }
}

// MARK: - Apple Intelligence (guided generation: the output can only be these fields)

@Generable
nonisolated enum ShapedGenKind {
    case choices, checklist, compare, timeline, none
}

@Generable
nonisolated enum ShapedGenSure {
    case high, medium, low
}

@Generable
nonisolated struct ShapedGenCard {
    @Guide(description: "Short title, under 30 characters")
    var title: String
    @Guide(description: "One to three short points, each under 50 characters", .maximumCount(3))
    var points: [String]
}

@Generable
nonisolated struct ShapedGenStep {
    @Guide(description: "Minutes after midnight, only if the person gave this time", .range(0...1439))
    var minutes: Int
    @Guide(description: "What happens, under 40 characters")
    var label: String
}

@Generable
nonisolated struct ShapedGen {
    @Guide(description: "choices = the person is picking between options they named; checklist = they want a list; compare = they asked to compare two or three things; timeline = they gave a plan with times; none = words are better")
    var kind: ShapedGenKind
    @Guide(description: "One short plain sentence, under 100 characters. No advice about health, no tips lists.")
    var line: String
    @Guide(description: "For choices: two to four short options from the person's own words", .maximumCount(4))
    var options: [String]
    @Guide(description: "For checklist: up to eight short items", .maximumCount(8))
    var items: [String]
    @Guide(description: "For compare: two or three cards", .maximumCount(3))
    var cards: [ShapedGenCard]
    @Guide(description: "For timeline: the person's own times in order", .maximumCount(8))
    var steps: [ShapedGenStep]
    @Guide(description: "How sure you are that this shape fits the question")
    var sure: ShapedGenSure
}

@MainActor
enum ShapedAppleShaper {
    static let instructions = """
    You choose a small interface part for a private on-device companion's answer. Only use what the person said and the reply. \
    Never invent facts about the person. Never give medical advice. If plain words are better, choose none.
    """

    static func shape(user: String, reply: String) async -> ShapedSpec? {
        let prompt = "Person: \(user.prefix(400))\nReply: \(reply.prefix(600))\nPick the part."
        let work = Task { () -> ShapedGen? in
            let session = LanguageModelSession(instructions: instructions)
            return try? await session.respond(to: prompt, generating: ShapedGen.self,
                                              options: GenerationOptions(temperature: 0.2, maximumResponseTokens: 260)).content
        }
        let timeout = Task { try? await Task.sleep(for: .seconds(8)); work.cancel() }
        defer { timeout.cancel() }
        guard let g = await work.value else { return nil }
        let sure: ShapedSure = g.sure == .high ? .high : g.sure == .medium ? .medium : .low
        let source = ShapedSource(from: .model, sure: sure, note: "Apple Intelligence, on this iPhone")
        var spec: ShapedSpec
        switch g.kind {
        case .none: return nil
        case .choices: spec = ShapedSpec(kind: .choices, line: g.line, source: source, options: g.options)
        case .checklist: spec = ShapedSpec(kind: .checklist, line: g.line, source: source, items: g.items)
        case .compare: spec = ShapedSpec(kind: .compare, line: g.line, source: source, cards: g.cards.map { ShapedCard(title: $0.title, points: $0.points) })
        case .timeline: spec = ShapedSpec(kind: .timeline, line: g.line, source: source, steps: g.steps.map { ShapedStep(at: $0.minutes, label: $0.label) })
        }
        spec.v = 1
        return ShapedValidator.validate(spec, userText: user, fromModel: true, calmAsked: false)
    }
}

// MARK: - Bundled Inly SI model (IBM Granite 4.0 Micro, MLX): JSON, then validated. Only if already loaded.
// Public line: IBM Granite 4.0 Micro, fine-tuned by Inly, running entirely on this iPhone, with a rule-based Basic fallback.

#if canImport(MLX)
@MainActor
enum ShapedMLXShaper {
    static let system = """
    You turn a companion's reply into one small interface part. Output only one JSON object, nothing else. \
    Schema: {"v":1,"kind":"choices|checklist|compare|timeline|text","line":"short sentence","source":{"from":"model","sure":"high|medium|low"},\
    "options":["..."],"items":["..."],"cards":[{"title":"...","points":["..."]}],"steps":[{"at":minutesAfterMidnight,"label":"..."}]}. \
    Use only the person's words and the reply. No medical advice. If unsure, use "sure":"low".
    """

    static func shape(user: String, reply: String) async -> ShapedSpec? {
        let message = "Person: \(user.prefix(300))\nReply: \(reply.prefix(400))"
        let work = Task { () -> String? in
            await InlySIEngineCore.shared.generate(system: system, turns: [], message: message, maxTokens: 220, temperature: 0.2, topP: 0.9) { _ in }?.text
        }
        let timeout = Task { try? await Task.sleep(for: .seconds(10)); work.cancel() }
        defer { timeout.cancel() }
        guard let text = await work.value else { return nil }
        return ShapedValidator.decodeModel(text, userText: user)
    }
}
#endif
