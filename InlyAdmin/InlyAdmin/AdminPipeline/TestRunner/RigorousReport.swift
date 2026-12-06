// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// admin-inlysi-test-runner. The rigorous run's report, as Inly Admin reads it on-device.
// Written by ios/TESTING/tools/aggregate.py (report-phone.json). Every field is optional-tolerant so an older
// or newer report still opens. Nothing here touches the network.

#if !INLY_ADMIN
#error("InlyAdmin/ code is admin-only: it must be built by the InlyAdmin target with INLY_ADMIN defined.")
#endif

import Foundation

nonisolated struct RigorousReport: Codable, Sendable, Hashable {
    var schemaVersion: Int?
    var runId: String
    var startedAt: String?
    var finishedAt: String?
    var plannedMinutes: Int?
    var duration: Double?
    var counts: [String: Int]?
    var items: [RigorousItem]?
    var tests: [RigorousTest]
    var unexpectedNetwork: [RigorousSocket]?
    var crashes: [String]?
    var phases: [String]?
    var freeGBAtEnd: Int?
    var source: String?
    var confidence: String?
    var limits: [String]?
    /// Small JPEGs keyed by the step's shot path. Absent when images arrive separately over the relay.
    var images: [String: String]?

    var tally: (pass: Int, fail: Int, pending: Int, other: Int) {
        var p = 0, f = 0, q = 0, o = 0
        for t in tests {
            switch t.status { case "pass": p += 1; case "fail": f += 1; case "pending": q += 1; default: o += 1 }
        }
        return (p, f, q, o)
    }
}

nonisolated struct RigorousItem: Codable, Sendable, Hashable, Identifiable {
    var id: String
    var status: String
    var tests: [String]?
    var summary: String?
}

nonisolated struct RigorousTest: Codable, Sendable, Hashable, Identifiable {
    var id: String
    var name: String
    var phase: String
    var items: [String]?
    var app: String?
    var startedAt: String?
    var finishedAt: String?
    var status: String
    var steps: [RigorousStep]?
    var conversation: [RigorousTurn]?
    var failure: RigorousFailure?
    var notes: [String]?
    var source: String?
    var confidence: String?
    var console: String?
    var metrics: RigorousMetrics?
    var network: RigorousNetwork?

    var shortName: String {
        let n = name.replacingOccurrences(of: "-[", with: "").replacingOccurrences(of: "]", with: "")
        let parts = n.split(separator: " ")
        return parts.count == 2 ? "\(parts[0].replacingOccurrences(of: "RigorousUITests.", with: "")) · \(parts[1])" : n
    }
    var seconds: Double {
        guard let a = startedAt.flatMap(RigorousDates.parse), let b = finishedAt.flatMap(RigorousDates.parse) else {
            return steps?.reduce(0) { $0 + $1.dur } ?? 0
        }
        return b.timeIntervalSince(a)
    }
    /// One searchable string: everything a person might type to find this test.
    var haystack: String {
        var s = [name, phase, status, app ?? "", (items ?? []).joined(separator: " "), failure?.plain ?? "", (notes ?? []).joined(separator: " ")]
        for st in steps ?? [] { s += [st.action, st.target, st.expected, st.actual] }
        for c in conversation ?? [] { s += [c.prompt, c.response] }
        return s.joined(separator: " ").lowercased()
    }
}

nonisolated struct RigorousStep: Codable, Sendable, Hashable, Identifiable {
    var i: Int
    var t: Double
    var dur: Double
    var action: String
    var target: String
    var expected: String
    var actual: String
    var ok: Bool
    var shot: String?
    var note: String?
    var id: Int { i }
}

nonisolated struct RigorousTurn: Codable, Sendable, Hashable {
    var prompt: String
    var response: String
    var checks: [RigorousCheck]?
}

nonisolated struct RigorousCheck: Codable, Sendable, Hashable {
    var name: String
    var ok: Bool
    var detail: String
}

nonisolated struct RigorousFailure: Codable, Sendable, Hashable {
    var reason: String?
    var plain: String?
    var file: String?
    var line: Int?
    var shot: String?
}

nonisolated struct RigorousMetrics: Codable, Sendable, Hashable {
    var samples: Int?
    var peakMB: Int?
    var avgMB: Double?
    var peakCPU: Double?
}

nonisolated struct RigorousNetwork: Codable, Sendable, Hashable {
    var checked: Bool?
    var sockets: Int?
    var unexpected: [RigorousSocket]?
}

nonisolated struct RigorousSocket: Codable, Sendable, Hashable {
    var app: String?
    var proto: String?
    var addr: String?
}

/// One live line from reports/live/feed.jsonl (forwarded by the relay). All values are strings.
nonisolated struct RigorousFeedEvent: Sendable, Hashable, Identifiable {
    var id = UUID()
    var fields: [String: String]
    var type: String { fields["type"] ?? "" }
    subscript(_ k: String) -> String { fields[k] ?? "" }
    var at: Date { RigorousDates.parse(fields["at"] ?? "") ?? Date() }

    init?(line: Data) {
        guard let o = try? JSONSerialization.jsonObject(with: line) as? [String: Any] else { return nil }
        var f: [String: String] = [:]
        for (k, v) in o { f[k] = "\(v)" }
        fields = f
    }
    init(fields: [String: String]) { self.fields = fields }
}

nonisolated enum RigorousDates {
    static func parse(_ s: String) -> Date? {
        let f = ISO8601DateFormatter()
        if let d = f.date(from: s) { return d }
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.date(from: s)
    }
}

/// The plan's phases, so the live feed can show elapsed against planned time.
nonisolated enum RigorousPlan {
    static let phases: [(id: String, title: String, minutes: Int)] = [
        ("P0", "Preflight and build", 8),
        ("P1", "Inly SI brain checks", 10),
        ("P2", "Every screen, tab and sheet", 14),
        ("P3", "Inly SI conversation quality", 14),
        ("P4", "Review items, one by one", 20),
        ("P5", "Accessibility and appearance", 10),
        ("P6", "Performance, memory and privacy", 8),
        ("P7", "Crash and regression", 6),
    ]
    static var totalMinutes: Int { phases.reduce(0) { $0 + $1.minutes } }
    static func title(_ id: String) -> String { phases.first { $0.id == id }?.title ?? id }
}
