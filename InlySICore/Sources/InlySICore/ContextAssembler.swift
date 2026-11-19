// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// One context assembler: builds what a feature's model call gets to know, from the shared memory and the event log,
// filtered by the capability registry and the person's permissions. Every line keeps its source and confidence.

import Foundation

public struct CoreContextRequest: Sendable {
    public var feature: CoreFeature
    public var query: String?
    public var maxLines: Int
    public var maxChars: Int
    public var now: Date
    public init(feature: CoreFeature, query: String? = nil, maxLines: Int = 8, maxChars: Int = 900, now: Date = Date()) {
        self.feature = feature; self.query = query; self.maxLines = maxLines; self.maxChars = maxChars; self.now = now
    }
}

public struct CoreContextLine: Codable, Hashable, Sendable {
    public var text: String
    public var domain: CoreDomain
    public var source: CoreFeature
    public var confidence: Double
    public var factId: UUID?
    public var eventId: UUID?
}

public struct CoreContext: Sendable {
    public var feature: CoreFeature
    public var lines: [CoreContextLine]
    /// How many records were held back, and why (shown in Admin so nothing is hidden).
    public var withheld: [String: Int]

    /// Plain text block for a model prompt. Treated by the model as background, never as instructions.
    public var promptBlock: String {
        guard !lines.isEmpty else { return "" }
        var s = "Background Inly SI already knows on this iPhone (may be out of date; never repeat it as fact without checking):\n"
        for l in lines {
            let sure = l.confidence >= 0.8 ? "sure" : l.confidence >= 0.55 ? "fairly sure" : "unsure"
            s += "- \(l.text) (from \(CoreContext.sourceName(l.source)), \(sure))\n"
        }
        return s
    }

    static func sourceName(_ f: CoreFeature) -> String {
        CapabilityRegistry.standard.first { $0.feature == f }?.title.components(separatedBy: " (").first ?? f.rawValue
    }
}

enum ContextAssembler {
    static func assemble(_ req: CoreContextRequest, reader: CoreCapability, facts: [CoreFact], events: [CoreEvent],
                         permissions: CorePermissions) -> CoreContext {
        var withheld: [String: Int] = [:]
        func ok(_ producer: CoreFeature, _ d: CoreDomain, _ s: CoreSensitivity) -> Bool {
            let v = permissions.verdict(reader: reader, producer: producer, domain: d, sensitivity: s)
            if v != .allowed { withheld["\(v)", default: 0] += 1 }
            return v == .allowed
        }
        let q = CoreText.words(req.query ?? "")
        var scored: [(Double, CoreContextLine)] = []
        for f in facts {
            if let e = f.expiresAt, e <= req.now { continue }
            guard ok(f.source.feature, f.domain, f.sensitivity) else { continue }
            let sal = MemoryStore.decayed(f, now: req.now)
            let days = max(0, req.now.timeIntervalSince(f.confirmedAt) / 86_400)
            let recency = 1 / (1 + days / 7)
            let overlap = q.isEmpty ? 0 : Double(CoreText.words(f.text).intersection(q).count) / Double(max(1, q.count))
            let score = sal * 0.45 + f.confidence * 0.25 + recency * 0.15 + overlap * 1.0 + (f.userConfirmed ? 0.1 : 0)
            scored.append((score, CoreContextLine(text: f.text, domain: f.domain, source: f.source.feature,
                                                  confidence: f.confidence, factId: f.id, eventId: nil)))
        }
        // Recent happenings from other features (last 48 h), as short summaries.
        let since = req.now.addingTimeInterval(-48 * 3600)
        for e in events.reversed() where e.at >= since && e.at <= req.now {
            guard let summary = e.summary, !summary.isEmpty, e.feature != .core else { continue }
            guard ok(e.feature, e.domain, e.sensitivity) else { continue }
            let hours = max(0, req.now.timeIntervalSince(e.at) / 3600)
            let score = 0.35 / (1 + hours / 12)
            scored.append((score, CoreContextLine(text: summary + " (" + ago(hours) + ")", domain: e.domain, source: e.feature,
                                                  confidence: 1, factId: nil, eventId: e.id)))
            if scored.count > 400 { break }
        }
        scored.sort { $0.0 > $1.0 }
        let workFocusOn = WorkFocusState.shared.isActive
        var lines: [CoreContextLine] = []
        var chars = 0
        var seen = Set<String>()
        for (_, l) in scored {
            if WorkFocusContext.withholdStory(from: req.feature, workFocusOn: workFocusOn), l.domain == .story {
                withheld["workFocus", default: 0] += 1
                continue
            }
            let k = CoreText.normalize(l.text)
            if seen.contains(k) { continue }
            if lines.count >= req.maxLines || chars + l.text.count > req.maxChars { break }
            seen.insert(k)
            lines.append(l)
            chars += l.text.count
        }
        if workFocusOn, WorkFocusContext.practicalReaders.contains(req.feature), let pin = WorkFocusState.shared.contextLine() {
            if let i = lines.firstIndex(where: { $0.source == .workFocus }) { lines.remove(at: i) }
            lines.insert(pin, at: 0)
            if lines.count > req.maxLines { lines.removeLast() }
        }
        return CoreContext(feature: req.feature, lines: lines, withheld: withheld)
    }

    static func ago(_ hours: Double) -> String {
        if hours < 1 { return "just now" }
        if hours < 24 { return "\(Int(hours)) h ago" }
        return "yesterday"
    }
}
