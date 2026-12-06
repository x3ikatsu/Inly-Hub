// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// pub-her-look-around: the world Bloodbook / RR builds for each visit (t568u "its always dynamic, even the
// world it builds each time"). Pure and deterministic: the same seed always builds the same world, so the
// test runner can rebuild any world from the seed logged to InlySICore (`-inlyWorldSeed <n>` in Debug).

#if !INLY_ADMIN
#error("InlyAdmin/ code is admin-only: it must be built by the InlyAdmin target with INLY_ADMIN defined.")
#endif

import Foundation

/// What a world is seeded from. Every field is coarse and on this iPhone; nothing here leaves it.
struct HerWorldInputs: Codable, Equatable, Sendable {
    var hour: Int
    var weather: String          // "storm" / "rain" / "clear" / "unknown" (opt-in weather only)
    var moonAgeTenths: Int       // moon age in tenths of a day
    var worldSeed: UInt64        // the living world's own seed
    var worldStep: Int           // how far the living world has run
    var tensionPct: Int
    var minutesAway: Int
    var credulityPct: Int        // share of wrong-on-purpose reports that were believed
    var skepticismPct: Int       // share of reliable reports that were doubted
    var visit: Int               // per-world visit counter, so two visits never repeat

    /// Folds every input into one 64-bit seed (SplitMix64 steps).
    var seed: UInt64 {
        var h: UInt64 = 0x1D7E_5EED_0000_0000 ^ worldSeed
        func mix(_ v: UInt64) { var r = LWRandom(state: h ^ v); h = r.next() }
        mix(UInt64(hour)); mix(UInt64(truncatingIfNeeded: weather.hashValueStable)); mix(UInt64(moonAgeTenths))
        mix(UInt64(worldStep)); mix(UInt64(tensionPct)); mix(UInt64(minutesAway / 20)); mix(UInt64(credulityPct))
        mix(UInt64(skepticismPct)); mix(UInt64(visit))
        return h == 0 ? 1 : h
    }
}

private extension String {
    /// FNV-1a: stable across launches (Swift's hashValue is not).
    var hashValueStable: UInt64 {
        var h: UInt64 = 0xcbf2_9ce4_8422_2325
        for b in utf8 { h ^= UInt64(b); h = h &* 0x100_0000_01b3 }
        return h
    }
}

struct HerPin: Identifiable, Hashable, Sendable {
    var id: String { report.id }
    /// Position in the artwork, 0...1, top-left origin (world space: stays put while you look around).
    var position: SIMD2<Float>
    /// 1 = found from the first Deeper, 2 = only at the second Deeper (less reliable).
    var layer: Int
    var report: LWReport
}

struct HerWorld: Sendable {
    var world: LWWorld
    var seed: UInt64
    var inputs: HerWorldInputs?
    /// Camera framing within the artwork for this world.
    var framing: SIMD2<Float>
    var pins: [HerPin]
    /// Chance per minute, while Deeper, that lightning glitches you somewhere else (Bloodbook only).
    var glitchPerMinute: Double
    /// Seed for a fresh Bloodbook sky (BBSI) in this world; a kept Stay still wins.
    var skySeed: UInt64

    var misleadingCount: Int { pins.filter { $0.report.misleading }.count }
    var meanReliability: Double { pins.isEmpty ? 0 : pins.map(\.report.reliability).reduce(0, +) / Double(pins.count) }

    /// Builds the whole world from one seed. `stormy` / `tension` / `credulity` shape it; same inputs, same world.
    static func build(_ w: LWWorld, seed: UInt64, inputs: HerWorldInputs?, stormy: Bool, rainy: Bool, night: Bool,
                      moonEdge: Bool, tension: Double, credulity: Double, at date: Date = Date()) -> HerWorld {
        var rng = LWRandom(state: seed)
        let framing = SIMD2<Float>(Float(0.28 + 0.44 * rng.unit()), Float(0.28 + 0.30 * rng.unit()))
        let skySeed = max(1, rng.next())
        var pins: [HerPin] = []
        if w == .bloodbook {
            var tags: Set<String> = ["any"]
            if night { tags.insert("night") }
            if rainy { tags.insert("rain") }
            if stormy { tags.insert("storm") }
            if moonEdge { tags.insert("moon") }
            if tension < 0.2 { tags.insert("calm") }
            let pool = LWStory.templates(w).filter { tags.contains($0.tag) }
            let all = pool.isEmpty ? LWStory.templates(w) : pool
            let count1 = 2 + (rng.unit() < 0.5 ? 1 : 0) + (tension > 0.6 ? 1 : 0)
            let count2 = 2 + (rng.unit() < 0.5 ? 1 : 0) + (stormy ? 1 : 0)
            var spots: [SIMD2<Float>] = []
            func spot() -> SIMD2<Float> {
                var best = SIMD2<Float>(0.5, 0.5)
                var bestGap: Float = -1
                for _ in 0..<14 {
                    let p = SIMD2<Float>(Float(0.07 + 0.86 * rng.unit()), Float(0.10 + 0.78 * rng.unit()))
                    let gap = spots.map { simd_distance_2($0, p) }.min() ?? 1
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
                    // Wrong on purpose more often deeper in, and more often for a reader who believes too easily.
                    let misleading = rng.unit() < 0.15 + 0.15 * Double(layer) + 0.20 * credulity
                    let rel = max(0.08, min(0.95, t.reliability + (rng.unit() - 0.5) * 0.2 - (layer == 2 ? 0.15 : 0)))
                    let r = LWReport(id: "bloodbook-pin-\(tag)-\(layer)-\(i)", at: date, headline: t.headline,
                                     body: misleading ? t.body + " Another account says the opposite." : t.body,
                                     sourceName: t.source, sourceDetail: t.detail, reliability: rel, misleading: misleading, depth: layer)
                    pins.append(HerPin(position: spot(), layer: layer, report: r))
                }
            }
        }
        let glitch = w == .bloodbook ? 0.02 + (stormy ? 0.05 : 0) + tension * 0.03 + rng.unit() * 0.01 : 0
        return HerWorld(world: w, seed: seed, inputs: inputs, framing: framing, pins: pins, glitchPerMinute: glitch, skySeed: skySeed)
    }

    /// The next location after a lightning glitch: derived from this seed, so a glitch replays exactly.
    static func glitchSeed(after seed: UInt64, count: Int) -> UInt64 {
        var r = LWRandom(state: seed ^ (0x6C17_C400_0000_0000 &+ UInt64(count)))
        return max(1, r.next())
    }
}

@inline(__always) private func simd_distance_2(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> Float {
    let d = a - b
    return (d.x * d.x + d.y * d.y).squareRoot()
}
