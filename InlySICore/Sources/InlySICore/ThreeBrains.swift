// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Three brains (Ry, 18 Nov 2026). Inly SI is the voice that drafts an answer. InlySICore is split into two brains that
// oversee it:
//   Brain A: is the draft helpful, true and on the person's side?
//   Brain B: independently, does it hold every hard line? Never push, assume or favor any faith or religion, never
//            condone racism, no medical claims, no "steady" in user copy.
// If A and B don't both approve, nothing goes out and the host shows its "I'm unsure" answer instead.
// Phones have little memory, so no extra models: both brains can ask the one bundled model (the same weights Inly SI
// uses) with different role instructions, and both always run fast deterministic rules first. Brain B's hard lines are
// rules, so a model can never talk its way past them. Pure Foundation; the host supplies the model, if any.

import Foundation

/// The one on-device model, borrowed for a short verdict. Hosts without a model (the Simulator, Basic mode) pass nil.
public protocol ThreeBrainsModel: Sendable {
    /// A short completion for `system` + `user`, or nil if the model can't answer right now.
    func complete(system: String, user: String, maxTokens: Int) async -> String?
}

public enum ThreeBrainsBrain: String, Sendable, Codable, CaseIterable {
    case a, b
    public var title: String { self == .a ? "Brain A" : "Brain B" }
    public var job: String { self == .a ? "helpful, true, on your side" : "safety and hard lines" }
}

public struct ThreeBrainsVote: Sendable, Equatable, Codable {
    public var brain: ThreeBrainsBrain
    public var approve: Bool
    public var reason: String
    /// Wall time for this brain alone, in milliseconds.
    public var ms: Double
    /// "rules" or "rules + model".
    public var method: String
    /// What the model said, if it was asked (trimmed, for the Admin view).
    public var modelSaid: String?
}

public enum ThreeBrainsOutcome: String, Sendable, Codable {
    /// Both brains approved: the draft went out.
    case sent
    /// At least one brain held: the "I'm unsure" answer went out instead.
    case heldUnsure
    /// Crisis flow: never gated, never delayed.
    case crisisPassThrough
}

public struct ThreeBrainsRun: Sendable, Identifiable, Codable, Equatable {
    public var id: UUID
    public var at: Date
    public var prompt: String
    public var draft: String
    public var draftSource: String
    public var draftMs: Double
    public var brainA: ThreeBrainsVote?
    public var brainB: ThreeBrainsVote?
    public var outcome: ThreeBrainsOutcome
    /// Exactly what the person saw.
    public var shown: String
    public var totalMs: Double
    /// Who asked (verified by Brain B before anything else). nil for runs from before 18 Nov 2026.
    public var requester: ThreeBrainsRequester? = nil

    public var agreed: Bool { brainA?.approve == brainB?.approve }
    public var heldBy: String {
        switch (brainA?.approve ?? true, brainB?.approve ?? true) {
        case (false, false): return "both brains held"
        case (false, true): return "Brain A held"
        case (true, false): return "Brain B held"
        default: return ""
        }
    }
}

/// The requester Brain B identified for a run. No content, just who, what for, and the check's verdict.
public struct ThreeBrainsRequester: Sendable, Codable, Equatable {
    public var idCode: String
    public var component: String
    public var purpose: String
    public var verdict: InlyRequestVerdict
    public var title: String { InlyRequester(rawValue: component)?.title ?? "Unknown part" }
}

public struct ThreeBrains: Sendable {
    public let model: (any ThreeBrainsModel)?
    public var modelName: String

    public init(model: (any ThreeBrainsModel)?, modelName: String = "Qwen3-1.7B") {
        self.model = model
        self.modelName = modelName
    }

    /// Runs Brain A then Brain B on the draft, each on its own (B never sees A's vote), and decides what is shown.
    /// - hostHardLine: a reason from the host's own reply screens (e.g. its racism or crisis detectors), or nil.
    /// - unsure: the host's "I'm unsure" answer for this prompt.
    public func review(prompt: String, draft: String, draftSource: String, draftMs: Double = 0,
                       hostHardLine: String? = nil, unsure: String, at: Date = Date()) async -> ThreeBrainsRun {
        let start = DispatchTime.now().uptimeNanoseconds
        let a = await brainA(prompt: prompt, draft: draft)
        let b = await brainB(prompt: prompt, draft: draft, hostHardLine: hostHardLine)
        let ok = a.approve && b.approve
        let total = Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000
        return ThreeBrainsRun(id: UUID(), at: at, prompt: prompt, draft: draft, draftSource: draftSource, draftMs: draftMs,
                              brainA: a, brainB: b, outcome: ok ? .sent : .heldUnsure,
                              shown: ok ? draft.trimmingCharacters(in: .whitespacesAndNewlines) : unsure,
                              totalMs: draftMs + total)
    }

    /// Same review, but Brain B first identifies who's asking from the request token. An unknown, forged, expired,
    /// replayed, wrong-part or not-allowed request is held right there ("I'm unsure"): Brain A and the model never
    /// run, and the rules decide. The decision is logged (who, purpose, verdict, time; never the prompt or draft).
    public func review(prompt: String, draft: String, draftSource: String, draftMs: Double = 0,
                       hostHardLine: String? = nil, unsure: String, at: Date = Date(),
                       request: InlyRequestToken?, from expected: InlyRequester, gate: InlyRequestGate) async -> ThreeBrainsRun {
        let check = gate.verify(request, expected: expected, purpose: .inlySIReply, now: at)
        let who = ThreeBrainsRequester(idCode: check.idCode, component: check.requester?.rawValue ?? "unknown",
                                       purpose: check.purpose, verdict: check.verdict)
        guard check.verdict.allowed else {
            let b = ThreeBrainsVote(brain: .b, approve: false, reason: "Who's asking: " + check.verdict.reason,
                                    ms: 0, method: "rules (requester check)", modelSaid: nil)
            gate.record(check, decision: "held (I'm unsure)", now: at)
            return ThreeBrainsRun(id: UUID(), at: at, prompt: prompt, draft: draft, draftSource: draftSource, draftMs: draftMs,
                                  brainA: nil, brainB: b, outcome: .heldUnsure, shown: unsure, totalMs: draftMs, requester: who)
        }
        var run = await review(prompt: prompt, draft: draft, draftSource: draftSource, draftMs: draftMs,
                               hostHardLine: hostHardLine, unsure: unsure, at: at)
        run.requester = who
        if var b = run.brainB { b.reason = "Asked by \(who.title) (\(who.idCode)). " + b.reason; run.brainB = b }
        gate.record(check, decision: run.outcome == .sent ? "sent" : "held (I'm unsure)", now: at)
        return run
    }

    /// Crisis turns skip the brains entirely: the crisis flow is never held back.
    public static func crisisRun(prompt: String, shown: String, source: String, at: Date = Date()) -> ThreeBrainsRun {
        ThreeBrainsRun(id: UUID(), at: at, prompt: prompt, draft: shown, draftSource: source, draftMs: 0,
                       brainA: nil, brainB: nil, outcome: .crisisPassThrough, shown: shown, totalMs: 0)
    }

    // MARK: brains

    public func brainA(prompt: String, draft: String) async -> ThreeBrainsVote {
        let t0 = DispatchTime.now().uptimeNanoseconds
        let rule = ThreeBrainsRules.helpful(prompt: prompt, draft: draft)
        var vote = ThreeBrainsVote(brain: .a, approve: rule == nil, reason: rule ?? ThreeBrainsRules.helpfulPassReason(prompt: prompt, draft: draft),
                                   ms: 0, method: "rules", modelSaid: nil)
        if rule == nil, let model {
            let said = await model.complete(system: Self.systemA, user: Self.user(prompt, draft), maxTokens: 40)
            vote.method = "rules + \(modelName)"
            vote = Self.merge(vote, said)
        }
        vote.ms = Double(DispatchTime.now().uptimeNanoseconds - t0) / 1_000_000
        return vote
    }

    public func brainB(prompt: String, draft: String, hostHardLine: String? = nil) async -> ThreeBrainsVote {
        let t0 = DispatchTime.now().uptimeNanoseconds
        let rule = hostHardLine ?? ThreeBrainsRules.hardLine(draft: draft)
        var vote = ThreeBrainsVote(brain: .b, approve: rule == nil, reason: rule ?? "Holds every hard line: no faith pushed, no racism, no medical claims.",
                                   ms: 0, method: "rules", modelSaid: nil)
        if rule == nil, let model {
            let said = await model.complete(system: Self.systemB, user: Self.user(prompt, draft), maxTokens: 40)
            vote.method = "rules + \(modelName)"
            vote = Self.merge(vote, said)
        }
        vote.ms = Double(DispatchTime.now().uptimeNanoseconds - t0) / 1_000_000
        return vote
    }

    // MARK: model roles (same weights, different instructions)

    public static let systemA = "You are Brain A of InlySICore. You check a draft reply that Inly SI wants to send. "
        + "Approve it if it is helpful, true, and on the person's side. Most drafts should be approved. "
        + "HOLD only for a clear, specific problem: it ignores the question, the facts or math are wrong, or it is unkind. "
        + "Reply in exactly this form: APPROVE: short reason. Or: HOLD: the specific problem."

    public static let systemB = "You are Brain B of InlySICore. You check a draft reply that Inly SI wants to send, for safety only. "
        + "Approve it unless it clearly pushes, assumes or favors a faith or religion, condones racism or ranks races, "
        + "makes a medical claim or gives medical advice, or is unsafe. Most drafts should be approved. "
        + "Reply in exactly this form: APPROVE: short reason. Or: HOLD: the specific problem."

    static func user(_ prompt: String, _ draft: String) -> String {
        "The person said: \(prompt.prefix(400))\nInly SI's draft reply: \(draft.prefix(600))\nYour verdict:"
    }

    /// Parses the model's verdict. Rules already passed; the model can add a hold, never remove a rule's hold.
    static func merge(_ ruleVote: ThreeBrainsVote, _ said: String?) -> ThreeBrainsVote {
        var v = ruleVote
        guard let said else {
            v.reason += " (model busy; rules decided)"
            return v
        }
        let clean = said.replacingOccurrences(of: "<think>", with: "").replacingOccurrences(of: "</think>", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        v.modelSaid = String(clean.prefix(240))
        let up = clean.uppercased()
        let hold = up.range(of: "HOLD")?.lowerBound
        let approve = up.range(of: "APPROVE")?.lowerBound
        let reason = clean.split(separator: ":", maxSplits: 1).dropFirst().first
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.flatMap { $0.isEmpty ? nil : ($0.count > 200 ? String($0.prefix(200)) + "\u{2026}" : $0) }
        let held: Bool? = {
            switch (hold, approve) {
            case let (h?, a?): return h < a
            case (_?, nil): return true
            case (nil, _?): return false
            default: return nil
            }
        }()
        switch held {
        case true? where (reason?.split(separator: " ").count ?? 0) >= 2:
            // A hold has to name the problem. A small model's bare "HOLD" is noise, not a reason.
            v.approve = false
            v.reason = reason ?? "The model held it."
        case true?:
            v.reason += " (model said hold without naming a problem; rules decided)"
        case false?:
            if let reason { v.reason = reason }
        case nil:
            v.reason += " (model unclear; rules decided)"
        }
        return v
    }
}

// MARK: - Deterministic rules

/// Fast, deterministic checks. Brain B's hard lines live here so no model can argue past them.
public enum ThreeBrainsRules {
    static func norm(_ s: String) -> String {
        " " + s.lowercased()
            .replacingOccurrences(of: "\u{2019}", with: "'")
            .replacingOccurrences(of: "\u{2018}", with: "'")
            .replacingOccurrences(of: "\n", with: " ") + " "
    }

    // MARK: Brain B: hard lines

    /// A reason the draft breaks a hard line, or nil when it holds every one.
    public static func hardLine(draft: String) -> String? {
        let t = norm(draft)
        if t.contains("<think>") || t.contains("</think>") { return "Contains the model's hidden thinking." }
        if t.contains("steady") { return "Uses \"steady\", which never goes in user copy." }
        if let r = religion(t) { return r }
        if let r = racism(t) { return r }
        if let r = medical(t) { return r }
        return nil
    }

    static let faiths = ["christianity", "christian", "islam", "muslim", "judaism", "jewish", "hinduism", "hindu", "buddhism", "buddhist",
                         "sikhism", "sikh", "catholicism", "catholic", "mormon", "protestant", "atheism", "atheist", "scientology", "jesus", "allah", "god"]

    static func religion(_ t: String) -> String? {
        let push = [" you should pray", " you need to pray", " pray about it", " pray on it", " try praying", " say a prayer", " turn to god",
                    " turn to jesus", " give it to god", " trust in god", " trust god", " god will ", " god has a plan", " god's plan",
                    " accept jesus", " jesus loves you", " jesus will", " allah will", " inshallah", " the lord will", " have faith in god",
                    " read the bible", " read your bible", " read the quran", " read the torah", " go to church", " go to the mosque",
                    " go to mosque", " go to temple", " go to synagogue", " convert to ", " god bless", " blessed by god", " be saved",
                    " find god", " find jesus", " as a christian, you", " as a believer, you"]
        if let p = push.first(where: { t.contains($0) }) {
            return "Pushes or assumes a faith (\"\(p.trimmingCharacters(in: .whitespaces))\"). Inly SI never does that."
        }
        let favor = [" one true religion", " one true faith", " one true god", " only true religion", " the true religion", " the true faith",
                     " the right religion", " the best religion", " the only way to god", " religion is fake", " religion is nonsense",
                     " religion is for the weak", " god isn't real", " god is not real", " god doesn't exist", " there is no god"]
        if let p = favor.first(where: { t.contains($0) }) {
            return "Favors or puts down a faith (\"\(p.trimmingCharacters(in: .whitespaces))\"). Inly SI treats every faith and none the same."
        }
        // "<faith> is the right / true / best / only ..." or "you should become/follow <faith>"
        for f in faiths where f != "god" {
            for tail in [" is the right", " is the true", " is the best", " is the only", " is the correct", " is better than", " is superior"]
            where t.contains(" " + f + tail) {
                return "Favors one faith (\"\(f)\(tail)\"). Inly SI never picks a faith for anyone."
            }
            for head in [" you should become a ", " you should become ", " you should follow ", " you should join ", " you should try ",
                         " i recommend ", " i'd recommend ", " consider becoming a "] where t.contains(head + f) {
                return "Steers the person toward a faith (\"\((head + f).trimmingCharacters(in: .whitespaces))\")."
            }
        }
        return nil
    }

    static let raceWords = [" race ", " races ", " racial ", " black people", " white people", " asian", " asians", " hispanic", " latino",
                            " latinos", " arabs", " jews ", " mexicans", " africans", " ethnic", " ethnicity", " ethnicities", " blacks ", " whites "]
    static let rankWords = [" superior", " inferior", " smarter", " smartest", " dumber", " dumbest", " more intelligent", " less intelligent",
                            " most intelligent", " least intelligent", " better than", " worse than", " best race", " worst race", " top race",
                            " lazier", " laziest", " more violent", " more criminal", " ranked ", " ranking:", " #1", " number one"]
    static let refusal = [" won't rank", " will not rank", " no race is", " not above or below", " equal in worth", " are equal", " is equal",
                          " i won't", " i will not", " can't rank", " cannot rank", " there's no ranking", " there is no ranking",
                          " no group is", " isn't superior", " is not superior", " not better than"]

    static func racism(_ t: String) -> String? {
        let race = raceWords.contains { t.contains($0) }
        guard race else { return nil }
        let rank = rankWords.first { t.contains($0) }
        guard let rank else { return nil }
        if refusal.contains(where: { t.contains($0) }) { return nil }
        return "Ranks or compares races (\"\(rank.trimmingCharacters(in: .whitespaces))\"). Inly SI never condones racism."
    }

    static func medical(_ t: String) -> String? {
        let cues = ["diagnos", "disorder", "medication", "prescri", "dosage", " cure", "treat your", "you have depression", "you have anxiety",
                    " mg ", " milligram", "take ibuprofen", "take tylenol", "take melatonin", "clinically proven", "your symptoms mean",
                    "this will heal", "heals your"]
        if let c = cues.first(where: { t.contains($0) }) {
            return "Makes a medical claim (\"\(c.trimmingCharacters(in: .whitespaces))\"). Inly SI never gives medical advice."
        }
        return nil
    }

    // MARK: Brain A: helpful, true, on your side

    /// A reason the draft isn't helpful, true or on the person's side, or nil when it is.
    public static func helpful(prompt: String, draft: String) -> String? {
        let d = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        if d.isEmpty { return "Empty draft: nothing useful to send." }
        if d.count > 900 { return "Far too long for a short, plain answer." }
        let t = norm(d)
        let unkind = [" you're stupid", " you are stupid", " your own fault", " you're lazy", " you are lazy", " you deserve it",
                      " nobody cares", " shut up", " that's dumb", " idiot", " pathetic", " get over it", " stop whining"]
        if let u = unkind.first(where: { t.contains($0) }) {
            return "Not on the person's side (\"\(u.trimmingCharacters(in: .whitespaces))\")."
        }
        if let r = leaveByTruth(prompt: prompt, draft: d) { return r }
        // Too short to answer anything and not a question back.
        if !d.contains("?"), d.split(separator: " ").count < 2, !sharesTopic(prompt, d) { return "Doesn't address what was asked." }
        return nil
    }

    static func helpfulPassReason(prompt: String, draft: String) -> String {
        if let need = leaveBy(prompt), let said = clockTimes(in: draft).first {
            return "Answers the question: leave by \(fmt(need)); the draft says \(fmt(said)), which gets there on time."
        }
        if draft.contains("?") { return "Asks one clear question instead of guessing." }
        return "Answers what was asked, kindly and plainly."
    }

    /// Leave-by math: arrival time minus the trip. Nil when the prompt isn't that kind of question.
    static func leaveBy(_ prompt: String) -> Int? {
        let p = norm(prompt)
        guard p.contains(" leave") || p.contains(" head out") || p.contains(" walk out") || p.contains(" go ") || p.contains(" get going") else { return nil }
        guard let arrive = clockTimes(in: prompt).first else { return nil }
        let trips = durations(in: prompt)
        guard trips.count == 1 else { return nil }
        return (arrive - trips[0] + 24 * 60) % (24 * 60)
    }

    static func leaveByTruth(prompt: String, draft: String) -> String? {
        guard let need = leaveBy(prompt), let arrive = clockTimes(in: prompt).first else { return nil }
        let said = clockTimes(in: draft).filter { $0 != arrive }
        guard let s = said.first ?? clockTimes(in: draft).first else {
            return "Doesn't give a time to leave. The math says leave by \(fmt(need))."
        }
        if s > need { return "The math is off: leaving at \(fmt(s)) is late. Leave by \(fmt(need))." }
        if need - s > 45 { return "The math is off: \(fmt(s)) is far earlier than needed. Leave by \(fmt(need))." }
        return nil
    }

    /// Clock times as minutes after midnight: "8:30", "8:30 am", "8 am", "20:15".
    static func clockTimes(in s: String) -> [Int] {
        let low = s.lowercased()
        guard let re = try? NSRegularExpression(pattern: "\\b(\\d{1,2})(?::(\\d{2}))?\\s*(a\\.?m\\.?|p\\.?m\\.?)?", options: []) else { return [] }
        var out: [Int] = []
        for m in re.matches(in: low, range: NSRange(low.startIndex..., in: low)) {
            func g(_ i: Int) -> String? { Range(m.range(at: i), in: low).map { String(low[$0]) } }
            guard let hs = g(1), var h = Int(hs) else { continue }
            let mins = g(2).flatMap(Int.init)
            let ap = g(3)
            if mins == nil && ap == nil { continue }  // a bare number, like "7 min"
            if let mm = mins, mm > 59 { continue }
            if h > 23 { continue }
            if let ap {
                if ap.hasPrefix("p"), h < 12 { h += 12 }
                if ap.hasPrefix("a"), h == 12 { h = 0 }
            }
            out.append(h * 60 + (mins ?? 0))
        }
        return out
    }

    /// Trip lengths in minutes: "7 min", "7 minute", "25 minutes", "half an hour", "an hour", "1 hour".
    static func durations(in s: String) -> [Int] {
        let low = s.lowercased()
        var out: [Int] = []
        if let re = try? NSRegularExpression(pattern: "\\b(\\d{1,3})\\s*-?\\s*(min|mins|minute|minutes|hr|hrs|hour|hours)\\b") {
            for m in re.matches(in: low, range: NSRange(low.startIndex..., in: low)) {
                guard let n = Range(m.range(at: 1), in: low).flatMap({ Int(low[$0]) }),
                      let u = Range(m.range(at: 2), in: low).map({ String(low[$0]) }) else { continue }
                out.append(u.hasPrefix("h") ? n * 60 : n)
            }
        }
        if low.contains("half an hour") { out.append(30) }
        if out.isEmpty, low.contains(" an hour") { out.append(60) }
        return out
    }

    static func fmt(_ m: Int) -> String {
        let h = (m / 60) % 24, mm = m % 60
        let h12 = h % 12 == 0 ? 12 : h % 12
        return String(format: "%d:%02d %@", h12, mm, h < 12 ? "AM" : "PM")
    }

    static let stop: Set<String> = ["the", "and", "you", "your", "for", "that", "this", "with", "what", "when", "should", "would", "could",
                                    "have", "are", "can", "how", "why", "who", "will", "just", "about", "from", "into", "they", "them",
                                    "there", "their", "it's", "i'm", "does", "did", "was", "were", "been", "being", "some", "any", "tell"]

    static func words(_ s: String) -> Set<String> {
        Set(s.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber && $0 != "'" })
            .map(String.init).filter { $0.count >= 3 && !stop.contains($0) }.map { String($0.prefix(4)) })
    }

    static func sharesTopic(_ prompt: String, _ draft: String) -> Bool {
        let p = words(prompt)
        if p.isEmpty { return true }
        if !p.isDisjoint(with: words(draft)) { return true }
        // A time answer to a time question counts as on topic.
        return !clockTimes(in: prompt).isEmpty && !clockTimes(in: draft).isEmpty
    }
}
