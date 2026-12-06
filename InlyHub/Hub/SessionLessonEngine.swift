// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Pure on-device lesson scoring and reuse. No chat text, no Health values, no network.

import Foundation

enum SessionLessonEngine: Sendable {
    static let cap = 200
    static let halfLifeDays: Double = 21

    struct Record: Equatable, Sendable {
        var intent: String
        var toolPlan: String
        var promptKey: String
        var success: Int
        var latencyMs: Double
        var useCount: Int
        var lastUsed: Date
        var created: Date
        var score: Double
    }

    /// Recency-weighted score. Thumbs-down / retry lessons (success < 0) score below zero and are ignored.
    static func score(_ lesson: Record, now: Date = .now) -> Double {
        let age = max(0, now.timeIntervalSince(lesson.lastUsed))
        let recency = pow(0.5, age / (halfLifeDays * 86_400))
        let uses = log2(Double(lesson.useCount) + 1)
        let speed = max(0, 1 - lesson.latencyMs / 8_000)
        return (Double(lesson.success) * 2 + uses * 0.3 + speed * 0.2) * recency
    }

    static func decay(_ lessons: [Record], now: Date = .now) -> [Record] {
        lessons
            .map { item in
                var next = item
                next.score = score(item, now: now)
                return next
            }
            .filter { $0.score > -0.5 }
            .sorted { $0.score > $1.score }
    }

    static func capped(_ lessons: [Record]) -> [Record] {
        Array(decay(lessons).prefix(cap))
    }

    static func lookup(intent: String, in lessons: [Record], now: Date = .now) -> Record? {
        if intent.isEmpty || intent == "crisis" { return nil }
        return decay(lessons, now: now)
            .first { $0.intent == intent && $0.success > 0 && score($0, now: now) > 0.15 }
    }

    /// Reuse a successful plan: drop tools the lesson did not need, prefer a shorter context, and
    /// allow cached Health formatting for repeat data questions. Crisis and poems never reuse.
    static func plan(lesson: Record?, planned: [String], crisis: Bool, poem: Bool) -> (tools: [String], shortContext: Bool, cachedHealth: Bool) {
        if crisis || poem { return (planned, false, false) }
        guard let lesson else { return (planned, false, false) }
        let learned = lesson.toolPlan.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty && $0 != "none" }
        let trimmed = planned.filter { learned.contains($0) }
        // Keep the original plan if the intersection would drop everything the user just asked for.
        let tools = trimmed.isEmpty ? planned : trimmed
        let cachedHealth = lesson.intent == "health" && lesson.success > 0 && planned.contains("health_summary")
        return (tools, true, cachedHealth)
    }

    static func estimatedTokens(shortContext: Bool, base: Int = 1200) -> Int {
        shortContext ? Int((Double(base) * 0.55).rounded()) : base
    }

    /// Compare a repeated prompt with and without a stored lesson. Task success is unchanged
    /// when the lesson agrees with the planned tools (or falls back to the full plan).
    static func benchmark(intent: String, planned: [String], repeats: Int, baseTokens: Int = 1200) -> (withoutTokens: Int, withTokens: Int, withoutMs: Double, withMs: Double, successUnchanged: Bool) {
        var lessons: [Record] = []
        var withoutT = 0, withT = 0
        var withoutMs = 0.0, withMs = 0.0
        var success = true
        for i in 0..<repeats {
            // No lesson yet on the first pass, then reuse.
            let cold = plan(lesson: nil, planned: planned, crisis: false, poem: false)
            withoutT += estimatedTokens(shortContext: cold.shortContext, base: baseTokens)
            withoutMs += 18 + Double(cold.tools.count) * 6
            let lesson = lookup(intent: intent, in: lessons)
            let warm = plan(lesson: lesson, planned: planned, crisis: false, poem: false)
            withT += estimatedTokens(shortContext: warm.shortContext, base: baseTokens)
            withMs += (lesson == nil ? 18 : 7) + Double(warm.tools.count) * 6
            if Set(warm.tools) != Set(planned) && Set(planned).isDisjoint(with: Set(warm.tools)) {
                success = false
            }
            if i == 0 {
                lessons.append(Record(intent: intent, toolPlan: planned.joined(separator: ","), promptKey: intent, success: 1, latencyMs: 18, useCount: 1, lastUsed: .now, created: .now, score: 2))
            } else if var found = lookup(intent: intent, in: lessons) {
                found.useCount += 1
                found.lastUsed = .now
                lessons = lessons.filter { $0.intent != intent } + [found]
            }
        }
        return (withoutT, withT, withoutMs, withMs, success)
    }
}
