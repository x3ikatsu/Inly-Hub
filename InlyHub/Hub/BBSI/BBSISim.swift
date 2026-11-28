import Foundation
import simd

/// A touch on the sky becomes a gust, logged so replays match exactly.
/// Music (opt-in, Inly's Mic mode / song mood) is logged the same way, so Stay
/// and Enough replay the music-driven sky bit-exactly.
public nonisolated struct BBSIEvent: Codable, Equatable, Sendable {
    public nonisolated enum Kind: Int, Codable, Sendable {
        /// x, y: touch point in sim coords.
        case touch = 0
        /// x: bass hit strength 0...1.
        case bass = 1
        /// x: energy 0...1, y: valence 0...1 (song mood from metadata).
        case mood = 2
        /// x: new depth 1...2. Deeper: a harder rewrite of this sky (legacy Bloodbook depth).
        case deeper = 3
    }
    public var step: Int
    public var x: Float
    public var y: Float
    public var kind: Kind = .touch

    init(step: Int, x: Float, y: Float, kind: Kind = .touch) {
        self.step = step; self.x = x; self.y = y; self.kind = kind
    }

    private enum CodingKeys: String, CodingKey { case step, x, y, kind }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        step = try c.decode(Int.self, forKey: .step)
        x = try c.decode(Float.self, forKey: .x)
        y = try c.decode(Float.self, forKey: .y)
        // Stay files from before music events are all touches.
        kind = try c.decodeIfPresent(Kind.self, forKey: .kind) ?? .touch
    }
}

/// Weather phases of the seeded state machine.
public nonisolated enum BBSIPhase: Int, Codable, Sendable, CaseIterable {
    case clear = 0, building, storm, breaking, afterRain

    public var label: String {
        switch self {
        case .clear: return "Clear"
        case .building: return "Clouds building"
        case .storm: return "Storm"
        case .breaking: return "Storm breaking"
        case .afterRain: return "After the rain"
        }
    }

    /// Targets: coverNear, coverFar, tower, dark, rain, haze, shafts, wind.
    var target: SIMD8<Float> {
        switch self {
        case .clear: return SIMD8(0.16, 0.30, 0.15, 0.08, 0.00, 0.18, 0.30, 0.25)
        case .building: return SIMD8(0.34, 0.82, 0.80, 0.38, 0.00, 0.25, 0.20, 0.50)
        case .storm: return SIMD8(0.93, 0.96, 1.00, 0.90, 0.90, 0.50, 0.00, 0.95)
        case .breaking: return SIMD8(0.72, 0.28, 0.65, 0.45, 0.22, 0.40, 0.90, 0.50)
        case .afterRain: return SIMD8(0.28, 0.20, 0.25, 0.16, 0.03, 0.65, 0.60, 0.20)
        }
    }
}

/// The full deterministic weather state (~200 bytes): where every value is,
/// how fast it is moving (momentum), the phase clock and the lightning clock.
public nonisolated struct BBSIState: Codable, Equatable, Sendable {
    public internal(set) var step: Int
    var phase: Int
    var phaseStep: Int
    var phaseLen: Int
    /// coverNear, coverFar, tower, dark, rain, haze, shafts, wind.
    var wx: SIMD8<Float>
    var wv: SIMD8<Float>
    var windAngle: Float
    var windAngleV: Float
    var windOff: SIMD2<Float>
    var gust: Float
    /// Local hour, advances slowly (one sky hour per ten minutes).
    var hour: Float
    var boltStep: Int
    var boltPos: SIMD2<Float>
    var boltPower: Float
    var nextBolt: Int
    var rng: BBSIRNG

    public var seconds: Double { Double(step) / Double(BBSISim.stepRate) }
    public var weatherPhase: BBSIPhase { BBSIPhase(rawValue: phase) ?? .clear }

    var coverNear: Float { wx[0] }
    var coverFar: Float { wx[1] }
    var tower: Float { wx[2] }
    var dark: Float { wx[3] }
    var rain: Float { wx[4] }
    var haze: Float { wx[5] }
    var shafts: Float { wx[6] }
    var wind: Float { wx[7] + gust }

    public var lightningRate: Float {
        BBSILook.smooth(0.45, 0.85, dark) * BBSILook.smooth(0.3, 0.75, rain)
    }

    /// Bit-exact fingerprint, used by tests and the debug overlay.
    public var fingerprint: UInt64 {
        var h: UInt64 = 0xCBF2_9CE4_8422_2325
        func mix(_ x: UInt64) { h = (h ^ x) &* 0x0000_0100_0000_01B3 }
        func f(_ v: Float) { mix(UInt64(v.bitPattern)) }
        for x in [step, phase, phaseStep, phaseLen, boltStep, nextBolt] { mix(UInt64(bitPattern: Int64(x))) }
        for i in 0..<8 { f(wx[i]); f(wv[i]) }
        for v in [windAngle, windAngleV, windOff.x, windOff.y, gust, hour, boltPos.x, boltPos.y, boltPower] { f(v) }
        mix(rng.state)
        return h
    }
}

/// Fixed-timestep weather sim: 60 steps per sim second, 16 explicit-Euler
/// substeps each (the Field renderer's approach). Critically damped springs
/// pull every weather value toward the current phase's target, so fronts
/// roll in and out with momentum instead of snapping. No wall clock and no
/// Float.random: the same seed and events always give the same sky.
nonisolated enum BBSISim {
    static let stepRate = 60
    static let substeps = 16
    /// Lightning never strikes more often than once per 4 s (photosensitivity).
    static let minBoltGap = 4 * 60
    /// A bass strike in a clear sky is a faint, distant flash.
    static let musicBoltFloor: Float = 0.3

    static func phaseLength(_ r: inout BBSIRNG, _ p: BBSIParams) -> Int {
        Int(r.range(p.phaseMin, p.phaseMax) * Float(stepRate))
    }

    static func initial(_ params: BBSIParams) -> BBSIState {
        var rng = BBSIRNG(seed: params.seed ^ 0xA5A5_5A5A_C3C3_3C3C)
        let phase = BBSIPhase(rawValue: params.startPhase) ?? .clear
        var wx = target(phase, params, calm: 0)
        // Start partway toward the phase so the first sky is already alive.
        wx = wx * 0.85 + BBSIPhase.clear.target * 0.15
        let len = phaseLength(&rng, params)
        return BBSIState(
            step: 0, phase: phase.rawValue, phaseStep: Int(rng.range(0, 0.4) * Float(len)), phaseLen: len,
            wx: wx, wv: .zero, windAngle: params.windAngle, windAngleV: 0,
            windOff: SIMD2(rng.range(0, 50), rng.range(0, 50)), gust: 0, hour: params.startHour,
            boltStep: -100_000, boltPos: .zero, boltPower: 0, nextBolt: Int(rng.range(2, 6) * Float(stepRate)), rng: rng
        )
    }

    /// 0 at the start of a session, rising toward 1: storms soften over time.
    static func calm(_ seconds: Float, _ p: BBSIParams) -> Float {
        seconds / (seconds + p.calmHalf)
    }

    static func target(_ phase: BBSIPhase, _ p: BBSIParams, calm: Float) -> SIMD8<Float> {
        var t = phase.target
        let cap = p.stormMax * (1 - 0.55 * calm)
        t[2] = t[2] * (0.55 + 0.45 * p.season) * (0.6 + 0.4 * cap)
        t[3] *= cap
        t[4] *= cap
        t[5] = min(max(t[5] + p.hazeBias + 0.15 * (1 - p.season), 0), 1)
        t[7] *= 0.7 + 0.3 * cap
        return t
    }

    static func nextPhase(_ s: inout BBSIState, _ p: BBSIParams) -> Int {
        let calm = Self.calm(Float(s.seconds), p)
        let u = s.rng.unit()
        switch BBSIPhase(rawValue: s.phase) ?? .clear {
        case .clear: return u < 0.72 - 0.3 * calm ? BBSIPhase.building.rawValue : BBSIPhase.afterRain.rawValue
        case .building: return u < 0.75 - 0.45 * calm ? BBSIPhase.storm.rawValue : BBSIPhase.clear.rawValue
        case .storm: return BBSIPhase.breaking.rawValue
        case .breaking: return BBSIPhase.afterRain.rawValue
        case .afterRain: return u < 0.5 + 0.3 * calm ? BBSIPhase.clear.rawValue : BBSIPhase.building.rawValue
        }
    }

    /// Advance exactly one fixed step (1/60 sim second).
    static func advance(_ s: inout BBSIState, _ params: BBSIParams, events: [BBSIEvent]) {
        for e in events where e.step == s.step {
            switch e.kind {
            case .touch:
                s.gust = min(s.gust + 0.35, 0.6)
                s.windAngleV += (e.x > 0 ? 1 : -1) * 0.02
            case .bass:
                let st = min(max(e.x, 0), 1)
                // Rain and the deck swell with the rhythm; each hit is a small gust.
                s.wv[4] += 0.05 * st
                s.wv[3] += 0.02 * st
                s.gust = min(s.gust + 0.12 * st, 0.6)
                // Strong hits strike, but never inside the 4 s photosensitivity gap.
                if st >= 0.5, s.step - s.boltStep >= minBoltGap {
                    s.boltStep = s.step
                    s.boltPos = SIMD2(s.rng.range(-9, 9), s.rng.range(12, 34))
                    s.boltPower = st * max(s.lightningRate, musicBoltFloor)
                    s.nextBolt = max(s.nextBolt, s.step + minBoltGap)
                }
            case .mood:
                // Energetic or dark songs lean the sky stormier; settled songs lean clearer.
                let energy = min(max(e.x, 0), 1) - 0.45
                let dark = 0.5 - min(max(e.y, 0), 1)
                s.wv[2] += 0.012 * energy
                s.wv[3] += 0.012 * (energy + 0.5 * dark)
                s.wv[4] += 0.008 * energy
                s.wv[6] -= 0.01 * energy
            case .deeper:
                // Port of web/iOS Deeper: depth 0→1→2 hardens the picture
                // (inly-hand.ts: "Deeper asks the swarm for a harder rewrite").
                // In the sky that means more tower, dark and rain, fewer shafts.
                // Stronger at depth 2. Never forces a bolt (photosensitivity).
                let d = min(max(e.x, 0), 2)
                let k = d / 2
                #if INLY_ADMIN
                let g: Float = 1
                #else
                // GB-33: public Deeper has no cap. Past depth 2 a press no longer piles on dark and rain
                // (that turned deep levels murky); it builds taller towers and opens the light instead.
                let g: Float = e.x > 2.5 ? 0 : 1
                if e.x > 2.5 {
                    s.wv[2] += 0.05
                    s.wv[3] -= 0.04
                    s.wv[6] += 0.06
                }
                #endif
                s.wv[2] += (0.10 + 0.12 * k) * g
                s.wv[3] += (0.14 + 0.16 * k) * g
                s.wv[4] += (0.10 + 0.14 * k) * g
                s.wv[6] -= 0.06 * k * g
                s.gust = min(s.gust + (0.15 + 0.1 * k) * max(g, 0.4), 0.6)
            }
        }
        s.phaseStep += 1
        if s.phaseStep >= s.phaseLen {
            s.phase = nextPhase(&s, params)
            s.phaseStep = 0
            s.phaseLen = phaseLength(&s.rng, params)
            if s.phase == BBSIPhase.storm.rawValue { s.phaseLen = Int(Float(s.phaseLen) * 0.8) }
        }
        let tgt = target(BBSIPhase(rawValue: s.phase) ?? .clear, params, calm: calm(Float(s.seconds), params))

        if s.lightningRate > 0.15, s.step >= s.nextBolt {
            s.boltStep = s.step
            s.boltPos = SIMD2(s.rng.range(-9, 9), s.rng.range(12, 34))
            s.boltPower = s.rng.range(0.5, 1.0) * s.lightningRate
            let gap = Int(s.rng.range(5, 13) / max(s.lightningRate, 0.3) * Float(stepRate))
            s.nextBolt = s.step + max(gap, minBoltGap)
        } else if s.step >= s.nextBolt {
            s.nextBolt = s.step + Int(s.rng.range(1, 3) * Float(stepRate))
        }

        let h: Float = 1.0 / Float(stepRate * substeps)
        // Far sky leads (fronts arrive from the horizon), overhead follows.
        var k = SIMD8<Float>(repeating: 0.022)
        k[1] = 0.06
        let c = 2 * k.squareRoot()
        for _ in 0..<substeps {
            s.wv += ((tgt - s.wx) * k - s.wv * c) * h
            s.wx += s.wv * h
            s.windAngleV += (-s.windAngleV * 0.05 + 0.0004 * sin(s.windOff.x * 0.05)) * h
            s.windAngle += s.windAngleV * h
            let w = s.wx[7] + s.gust
            s.windOff += SIMD2(cos(s.windAngle), sin(s.windAngle)) * (0.05 + 0.35 * w) * h
            s.gust *= 1 - 0.35 * h
        }
        s.wx = simd_clamp(s.wx, SIMD8(repeating: 0), SIMD8(repeating: 1))
        s.hour += 1.0 / (600 * Float(stepRate))
        if s.hour >= 24 { s.hour -= 24 }
        s.step += 1
    }

    /// Render-only blend between two consecutive steps (motion interpolation).
    static func lerp(_ a: BBSIState, _ b: BBSIState, _ f: Float) -> BBSIState {
        guard f > 0 else { return a }
        guard f < 1 else { return b }
        var o = b
        o.wx = simd_mix(a.wx, b.wx, SIMD8(repeating: f))
        o.windOff = simd_mix(a.windOff, b.windOff, SIMD2(repeating: f))
        o.windAngle = a.windAngle + (b.windAngle - a.windAngle) * f
        o.gust = a.gust + (b.gust - a.gust) * f
        if abs(b.hour - a.hour) < 1 { o.hour = a.hour + (b.hour - a.hour) * f }
        return o
    }
}
