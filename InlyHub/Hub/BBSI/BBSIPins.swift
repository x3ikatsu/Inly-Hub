import Foundation
import simd

/// Public Bloodbook pin hunt: the same generator Inly Admin uses (HerWorld.build), seeded from
/// this session's sky seed. A new Enough session rebuilds spots, count and reliability from the
/// new seed. Admin still owns its own LookAround copy and does not read these types.
public nonisolated struct BBSIPinReport: Hashable, Sendable, Equatable {
    public var id: String
    public var at: Date
    public var headline: String
    public var body: String
    public var sourceName: String
    public var sourceDetail: String
    public var reliability: Double
    /// Wrong on purpose. Never revealed by the UI; the reader decides.
    public var misleading: Bool
    public var depth: Int
}

public nonisolated struct BBSIPin: Identifiable, Hashable, Sendable, Equatable {
    public var id: String { report.id }
    /// Position in the artwork, 0...1, top-left origin (world space).
    public var position: SIMD2<Float>
    /// 1 = found from the first Deeper, 2 = only at the second Deeper (less reliable).
    public var layer: Int
    public var report: BBSIPinReport
}

public nonisolated struct BBSIPinWorld: Equatable, Sendable {
    public var seed: UInt64
    public var pins: [BBSIPin]
    /// Camera framing within the artwork for this world (kept so the builder matches Admin).
    public var framing: SIMD2<Float>
    /// Seed Admin would use for a fresh sky; public already has a session seed.
    public var skySeed: UInt64

    public var misleadingCount: Int { pins.filter(\.report.misleading).count }
    public var meanReliability: Double {
        pins.isEmpty ? 0 : pins.map(\.report.reliability).reduce(0, +) / Double(pins.count)
    }

    public func visible(depth: Int) -> [BBSIPin] { pins.filter { $0.layer <= depth } }

    /// 0 (hidden) ... 1 (vivid): faint at first, stronger the deeper in and the nearer the middle of the view.
    public static func strength(screen: SIMD2<Float>, zoom: Float) -> Float {
        let zf = min(max((zoom - 1.2) / (LivingArtLook.zoomDepth2 - 1.2), 0), 1)
        let d = ((screen.x - 0.5) * (screen.x - 0.5) + (screen.y - 0.5) * (screen.y - 0.5)).squareRoot()
        let near = 1 - min(d / 0.5, 1)
        return min(1, 0.10 + 0.5 * zf + 0.4 * near * near)
    }

    /// Night from a session bias hour, same window as Admin's living-world conditions (21..<5).
    public static func night(hour: Int?) -> Bool {
        guard let hour else { return false }
        return hour >= 21 || hour < 5
    }

    /// Builds the pin world from one seed. Same inputs, same world (Admin's HerWorld.build for Bloodbook).
    public static func build(seed: UInt64, stormy: Bool = false, rainy: Bool = false, night: Bool = false,
                             moonEdge: Bool = false, tension: Double = 0.5, credulity: Double = 0,
                             at date: Date = Date()) -> BBSIPinWorld {
        var rng = PinRandom(state: seed)
        let framing = SIMD2<Float>(Float(0.28 + 0.44 * rng.unit()), Float(0.28 + 0.30 * rng.unit()))
        let skySeed = max(1, rng.next())
        var pins: [BBSIPin] = []
        var tags: Set<String> = ["any"]
        if night { tags.insert("night") }
        if rainy { tags.insert("rain") }
        if stormy { tags.insert("storm") }
        if moonEdge { tags.insert("moon") }
        if tension < 0.2 { tags.insert("calm") }
        let pool = Self.templates.filter { tags.contains($0.tag) }
        let all = pool.isEmpty ? Self.templates : pool
        let count1 = 2 + (rng.unit() < 0.5 ? 1 : 0) + (tension > 0.6 ? 1 : 0)
        let count2 = 2 + (rng.unit() < 0.5 ? 1 : 0) + (stormy ? 1 : 0)
        var spots: [SIMD2<Float>] = []
        func spot() -> SIMD2<Float> {
            var best = SIMD2<Float>(0.5, 0.5)
            var bestGap: Float = -1
            for _ in 0..<14 {
                let p = SIMD2<Float>(Float(0.07 + 0.86 * rng.unit()), Float(0.10 + 0.78 * rng.unit()))
                let gap = spots.map { pinDistance($0, p) }.min() ?? 1
                if gap > 0.16 { best = p; bestGap = gap; break }
                if gap > bestGap { best = p; bestGap = gap }
            }
            spots.append(best)
            return best
        }
        let tag = String(seed, radix: 16)
        for (layer, n) in [(1, count1), (2, count2)] {
            let preferred = all.filter { layer == 1 ? $0.depth <= 1 : $0.depth >= 1 }
            let source = preferred.isEmpty ? all : preferred
            for i in 0..<n {
                let t = rng.pick(source)
                let misleading = rng.unit() < 0.15 + 0.15 * Double(layer) + 0.20 * credulity
                let rel = max(0.08, min(0.95, t.reliability + (rng.unit() - 0.5) * 0.2 - (layer == 2 ? 0.15 : 0)))
                let r = BBSIPinReport(id: "bloodbook-pin-\(tag)-\(layer)-\(i)", at: date, headline: t.headline,
                                      body: t.body,   // lore is found, never explained: a wrong pin says nothing about being wrong
                                      sourceName: t.source, sourceDetail: t.detail, reliability: rel,
                                      misleading: misleading, depth: layer)
                pins.append(BBSIPin(position: spot(), layer: layer, report: r))
            }
        }
        return BBSIPinWorld(seed: seed, pins: pins, framing: framing, skySeed: skySeed)
    }

    fileprivate struct Template {
        var headline: String
        var body: String
        var source: String
        var detail: String
        var reliability: Double
        var depth: Int
        var tag: String
    }

    /// Bloodbook reports only (Admin's LWStory.templates(.bloodbook)).
    fileprivate static let templates: [Template] = [
        Template(headline: "The lamp at the gate went out", body: "Someone saw the gate lamp die just after the bells. The wick was still warm.", source: "The night keeper's log", detail: "Kept by the keeper every hour, in ink.", reliability: 0.82, depth: 0, tag: "any"),
        Template(headline: "Footprints in the wet ash", body: "A trail of bare footprints crosses the yard and stops at the well.", source: "A stable boy", detail: "He was awake. He was also frightened.", reliability: 0.6, depth: 0, tag: "rain"),
        Template(headline: "The book turned its own page", body: "In the reading room, the red book lay open to a page no one had marked.", source: "The librarian's note", detail: "Written in a hurry, unsigned.", reliability: 0.55, depth: 1, tag: "night"),
        Template(headline: "A name was added to the margin", body: "The ink is fresh. The handwriting matches no one in the house.", source: "A torn margin", detail: "Found, not given. No one admits to it.", reliability: 0.35, depth: 1, tag: "any"),
        Template(headline: "The storm spoke through the chimney", body: "Between thunderclaps, the hearth seemed to repeat the last thing said in the room.", source: "Overheard in the kitchen", detail: "Third-hand, retold twice.", reliability: 0.3, depth: 2, tag: "storm"),
        Template(headline: "Under the full moon, the well had no bottom", body: "A lowered lantern kept falling long after the rope ran out.", source: "The well-digger", detail: "Known to drink.", reliability: 0.25, depth: 2, tag: "moon"),
        Template(headline: "The bells rang thirteen", body: "Most of the house slept through it. The keeper counted twice.", source: "The night keeper's log", detail: "Kept by the keeper every hour, in ink.", reliability: 0.78, depth: 0, tag: "night"),
        Template(headline: "Nothing happened at all", body: "A quiet watch. The keeper wrote only the hour and the weather.", source: "The night keeper's log", detail: "Kept by the keeper every hour, in ink.", reliability: 0.9, depth: 0, tag: "calm"),
    ]
}

/// SplitMix64: same seed and step, same world (Admin's LWRandom).
private nonisolated struct PinRandom {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
    mutating func unit() -> Double { Double(next() >> 11) / Double(1 << 53) }
    mutating func pick<T>(_ a: [T]) -> T { a[Int(next() % UInt64(a.count))] }
}

@inline(__always) private nonisolated func pinDistance(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> Float {
    let d = a - b
    return (d.x * d.x + d.y * d.y).squareRoot()
}
