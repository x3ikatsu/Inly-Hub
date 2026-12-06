// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Zoey's affection (Ry, Dec 1 2026): "Zoey changes the world and everything within it, pins included, based on how
// much she likes you using Your Sessions." One number, 0...1, made ONLY from the Your Sessions aggregates already on
// this phone (how many sessions, total time, how many of the last 14 days had one, days since the last). No new data
// is collected, nothing leaves the phone, no server, no device, place, key or token is read. It is set once per
// visit (smoothly from the last visit's value, so nothing jumps mid-session) and every Bloodbook system reads it:
// the sky, fog, rain, lightning rhythm, light, the forms, the camera's unease, Zoey, the book and the pins.
// Low affection: colder, more hostile, more uncontrollable. High: she lets you closer, but it is never safe.
// House of H3r (Ry, Dec 1): uncanny, uncontrollable, uncomfortable, within the safety rules: no strobing (one strike
// per 4 s at most, far under 3 flashes a second), Reduce Motion gets stillness and light, never forced drift, and
// Back, pause and exits are never touched. Pure logic (Foundation only), so it runs in the Linux HubSuite.

#if !INLY_ADMIN
import Foundation

/// What Your Sessions already shows, summed. The only input to Zoey's affection.
public nonisolated struct BBSISessionAggregates: Equatable, Sendable {
    public var count: Int
    public var totalMinutes: Double
    /// Days among the last 14 with at least one session (consistency / streak).
    public var activeDays14: Int
    /// Days since the most recent session (nil: none yet).
    public var daysSinceLast: Double?

    public init(count: Int, totalMinutes: Double, activeDays14: Int, daysSinceLast: Double?) {
        self.count = count; self.totalMinutes = totalMinutes; self.activeDays14 = activeDays14; self.daysSinceLast = daysSinceLast
    }

    /// Sum Your Sessions' (start, duration) pairs. Nothing else about a session is read.
    public static func from(sessions: [(start: Date, duration: TimeInterval)], now: Date = Date(), calendar: Calendar = .current) -> Self {
        let past = sessions.filter { $0.start <= now }
        let total = past.reduce(0) { $0 + max($1.duration, 0) } / 60
        let today = calendar.startOfDay(for: now)
        var days = Set<Int>()
        for s in past {
            let d = calendar.dateComponents([.day], from: calendar.startOfDay(for: s.start), to: today).day ?? 99
            if d >= 0, d < 14 { days.insert(d) }
        }
        let last = past.map(\.start).max().map { now.timeIntervalSince($0) / 86_400 }
        return Self(count: past.count, totalMinutes: total, activeDays14: days.count, daysSinceLast: last)
    }
}

/// How the world reads one affection value (all smooth in `a`).
public nonisolated struct BBSIAffectionWorld: Equatable, Sendable {
    public var affection: Float
    /// Added to the storm's darkness, haze and rain (fog density follows haze and rain).
    public var dark: Float, haze: Float, rain: Float, cover: Float
    /// Exposure bias of the film (light "warmth" inside the one-red clamp): a cold, crushed world when she is
    /// cold, a little more readable light when she is warm.
    public var exposure: Float
    /// Camera unease (degrees of wander, lag in seconds). Zero under Reduce Motion (applied by the engine).
    public var wander: Float, lag: Float
    /// Zoey: how far she stands (x the tier distance), how long she holds still (s), how late her head follows (s),
    /// how often she is suddenly nearer than she should be (per minute), and how "wrong" she is (0...1).
    public var zoeyDistance: Float, zoeyStill: Float, zoeyHeadLag: Float, zoeyCreep: Float, zoeyWrong: Float
    /// The forms: how many cells stand empty (fewer when she is cold: the world closes in) and how tall they are.
    public var archEmpty: Float, archHeight: Float
    /// Lightning: share of the sky's strikes she lets through, extra strikes she sends (seconds between, nil none),
    /// and the strike's strength (capped at 1 and by Reduce Flashing afterwards).
    public var strikeKeep: Float, extraGap: ClosedRange<Double>?, flashGain: Float
    /// The book: how long it stays open (s).
    public var bookHold: Double
}

public nonisolated enum BBSIAffection {
    /// The last visit's affection, on this phone only (UserDefaults), so the next visit eases from it.
    public static let storeKey = "inly.bb.zoeyAffection"
    /// DEBUG launch override (`-inlyZoeyAffection 0.1|0.5|0.9`) for captures.
    public static let debugKey = "inlyZoeyAffection"
    /// How much of the way to today's value one visit moves (no jumps between visits either).
    public static let visitStep: Float = 0.35
    /// Photosensitivity: never two strikes closer than this (s). Far under WCAG's 3 flashes a second.
    public static let minStrikeGap: Double = 4

    /// Today's value from the aggregates alone: volume, time, consistency over 14 days, recency.
    public static func target(_ s: BBSISessionAggregates) -> Float {
        let volume = 1 - exp(-Double(max(s.count, 0)) / 40)
        let time = 1 - exp(-max(s.totalMinutes, 0) / 600)
        let consistency = Double(min(max(s.activeDays14, 0), 14)) / 14
        let recency = s.daysSinceLast.map { exp(-max($0, 0) / 5) } ?? 0
        let a = 0.25 * volume + 0.20 * time + 0.35 * consistency + 0.20 * recency
        return Float(min(max(a, 0), 1))
    }

    /// One visit: ease from the last visit's value toward today's (first visit: today's value).
    public static func visit(previous: Float?, target: Float) -> Float {
        let t = min(max(target, 0), 1)
        guard let p = previous, p.isFinite else { return t }
        return min(max(p + (t - p) * visitStep, 0), 1)
    }

    static func mix(_ a: Float, _ b: Float, _ t: Float) -> Float { a + (b - a) * t }
    static func smooth(_ e0: Float, _ e1: Float, _ x: Float) -> Float {
        let t = min(max((x - e0) / (e1 - e0), 0), 1)
        return t * t * (3 - 2 * t)
    }

    public static func world(_ affection: Float) -> BBSIAffectionWorld {
        let a = min(max(affection.isFinite ? affection : 0.5, 0), 1)
        let cold = 1 - a
        // Cold: she sends her own strikes every 6...14 s (irregular); from 0.6 up she sends none.
        let k = a / 0.6
        let extra: ClosedRange<Double>? = a >= 0.6 ? nil : Double(mix(6, 16, k))...Double(mix(14, 34, k))
        return BBSIAffectionWorld(
            affection: a,
            dark: 0.22 * cold - 0.06 * a, haze: 0.25 * cold, rain: 0.18 * cold * cold, cover: 0.18 * cold - 0.05 * a,
            exposure: mix(-0.30, 0.22, a),
            wander: mix(1.1, 0.35, a), lag: mix(0.16, 0.06, a),
            zoeyDistance: mix(1.25, 0.85, a), zoeyStill: mix(9, 5, a), zoeyHeadLag: mix(0.9, 0.45, a),
            zoeyCreep: mix(0.5, 1.4, a), zoeyWrong: mix(1.0, 0.55, a),
            archEmpty: mix(0.30, 0.55, a), archHeight: mix(1.25, 0.95, a),
            strikeKeep: 1 - 0.30 * smooth(0.5, 1, a), extraGap: extra, flashGain: mix(1.15, 0.88, a),
            bookHold: Double(mix(8, 16, a))
        )
    }

    /// Whether she lets this strike through (deterministic per strike). Low affection keeps them all.
    public static func keepsStrike(boltStep: Int, affection: Float) -> Bool {
        let w = world(affection)
        guard w.strikeKeep < 1 else { return true }
        var z = UInt64(bitPattern: Int64(boltStep)) &+ 0x9E37_79B9_7F4A_7C15
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        z ^= z >> 31
        return Double(z >> 11) / Double(1 << 53) < Double(w.strikeKeep)
    }

    /// Next extra strike time (s) after `last`, or nil when she sends none. Irregular (seeded), never under 4 s.
    public static func nextExtraStrike(after last: Double, affection: Float, seed: UInt64) -> Double? {
        guard let g = world(affection).extraGap else { return nil }
        var z = seed &+ UInt64(max(last, 0) * 1000) &* 0x9E37_79B9_7F4A_7C15
        z = (z ^ (z >> 31)) &* 0xD6E8_FEB8_6659_FD93
        let u = Double(z >> 11) / Double(1 << 53)
        // Uneven: mostly mid-gap, sometimes a long silence, sometimes two close together (still >= 4 s).
        let k = u < 0.2 ? 0.0 : (u > 0.85 ? 1.6 : (u - 0.2) / 0.65)
        return last + max(minStrikeGap, g.lowerBound + (g.upperBound - g.lowerBound) * k)
    }

    // MARK: Pins (BBSIHunt)
    /// Pin count range start, drift speed scale, look cone scale, reshuffle period (s), pitch band (degrees).
    public static func pins(_ affection: Float) -> (minCount: Int, speed: Double, cone: Double, period: Double, pitch: ClosedRange<Double>, misleading: Double) {
        let a = Double(min(max(affection, 0), 1))
        // At 0.5 these are exactly the pre-affection rules (3...5 pins, speed x1, cone x1, 23 s, -10...40 degrees).
        return (minCount: a < 0.34 ? 2 : (a < 0.67 ? 3 : 4),
                speed: 1.8 - 1.6 * a,
                cone: 0.75 + 0.5 * a,
                period: 13 + 20 * a,
                // Cold: pins hide low, at the edge of the ground; warm: up in the sky ahead.
                pitch: a < 0.34 ? -18.0...14.0 : (a < 0.67 ? -10.0...40.0 : -4.0...46.0),
                misleading: 0.6 * (1 - a))
    }
}

/// Small deterministic hash -> [0, 1) (no randomness source is read; every behaviour replays the same per seed).
@inline(__always) nonisolated func bbsiHash01(_ a: UInt64, _ b: UInt64) -> Double {
    var z = a &+ b &* 0x9E37_79B9_7F4A_7C15
    z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
    z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
    z ^= z >> 31
    return Double(z >> 11) / Double(1 << 53)
}

/// The lightning she shapes (Ry, Dec 1: "more lighting when she doesn't and a little bit less when she does").
/// Low affection: every sky strike plus her own irregular extra strikes, a little harder. High: some of the sky's
/// strikes never come and the rest are a little softer, still irregular, never none. Any two visible strikes stay
/// at least 4 s apart (photosensitivity: far under 3 flashes a second). The engine feeds it every frame and draws
/// the visible strike; thunder follows only what is seen.
public nonisolated struct BBSIH3rSky: Sendable {
    public private(set) var visibleStep: Int = -1_000_000
    public private(set) var visiblePos: SIMD2<Float> = .zero
    public private(set) var visiblePower: Float = 0
    public private(set) var visibleCount = 0
    var lastSimStep = Int.min
    var nextExtra: Double?
    public init() {}

    /// A resumed Stay: the strike already in the sky stays as it was and is not replayed.
    public mutating func resume(simBoltStep: Int, simPos: SIMD2<Float>, simPower: Float) {
        lastSimStep = simBoltStep
        visibleStep = simBoltStep
        visiblePos = simPos
        visiblePower = simPower
    }

    /// One frame. Returns true when a new strike became visible now.
    public mutating func update(simBoltStep: Int, simPos: SIMD2<Float>, simPower: Float, headStep: Int, stepRate: Int,
                                affection: Float, seed: UInt64) -> Bool {
        let w = BBSIAffection.world(affection)
        let gap = Int(BBSIAffection.minStrikeGap * Double(stepRate))
        let now = Double(headStep) / Double(stepRate)
        var fresh = false
        if simBoltStep != lastSimStep, simBoltStep > -100_000 {
            lastSimStep = simBoltStep
            if BBSIAffection.keepsStrike(boltStep: simBoltStep, affection: affection), simBoltStep - visibleStep >= gap {
                visibleStep = simBoltStep
                visiblePos = simPos
                visiblePower = min(max(simPower * w.flashGain, 0), 1)
                visibleCount += 1
                fresh = true
            }
        }
        if w.extraGap == nil { nextExtra = nil; return fresh }
        if nextExtra == nil { nextExtra = BBSIAffection.nextExtraStrike(after: now, affection: affection, seed: seed) }
        if let e = nextExtra, now >= e {
            if !fresh, headStep - visibleStep >= gap {
                let h = UInt64(max(headStep, 0))
                visibleStep = headStep
                visiblePos = SIMD2(Float(-9 + 18 * bbsiHash01(seed, h)), Float(12 + 22 * bbsiHash01(seed ^ 0x51, h)))
                visiblePower = min(Float(0.55 + 0.45 * bbsiHash01(seed ^ 0xB0, h)) * w.flashGain, 1)
                visibleCount += 1
                fresh = true
            }
            nextExtra = BBSIAffection.nextExtraStrike(after: now, affection: affection, seed: seed)
        }
        return fresh
    }
}

/// Zoey's mind: almost human, slightly wrong. She holds still too long, then moves a little, late and off-rhythm;
/// her head follows you a beat behind; sometimes she is closer than the last frame should allow, then not.
/// Under Reduce Motion her moves are instant (no animation) and rarer: stillness, never motion forced on you.
public nonisolated struct BBSIZoeyMind: Sendable {
    public private(set) var tilt: Float = 0
    public private(set) var turn: Float = 0
    /// x her tier distance (affection's distance x the creep).
    public private(set) var distance: Float = 1
    var target = SIMD2<Float>(0, 0)
    var holdLeft: Double = 3
    var lagLeft: Double = 0
    var creep: Float = 0
    var moves: UInt64 = 0
    var clock: Double = 0
    public init() {}

    public mutating func tick(dt: Double, affection: Float, reduceMotion: Bool, seed: UInt64) {
        let w = BBSIAffection.world(affection)
        let dt = min(max(dt, 0), 0.1)
        clock += dt
        holdLeft -= dt
        if holdLeft <= 0 {
            moves &+= 1
            let u = bbsiHash01(seed, moves), v = bbsiHash01(seed ^ 0x77, moves), r = bbsiHash01(seed ^ 0x3C, moves)
            // A small, wrong-ish pose: a tilt a touch too far, a turn that does not quite face you.
            let wrong = Float(w.zoeyWrong)
            target = SIMD2(Float(u - 0.5) * 0.34 * (0.6 + 0.4 * wrong), Float(v - 0.5) * 0.30)
            if r < 0.35 { target = SIMD2(0.05 * wrong, 0) }   // sometimes she simply looks straight at you
            holdLeft = Double(w.zoeyStill) * (0.6 + 1.0 * r) * (reduceMotion ? 1.6 : 1)
            lagLeft = Double(w.zoeyHeadLag) * (0.5 + r)
            // Creep: suddenly nearer (per minute rate), easing back over ~20 s.
            if bbsiHash01(seed ^ 0xC2, moves) < Double(w.zoeyCreep) * (holdLeft / 60) * 1.5 {
                creep = 0.06 + 0.04 * Float(u)
            }
        }
        if lagLeft > 0 { lagLeft -= dt } else {
            if reduceMotion {
                tilt = target.x; turn = target.y
            } else {
                // A quick, small settle once it finally moves (about a third of a second).
                let k = Float(1 - exp(-dt / 0.12))
                tilt += (target.x - tilt) * k
                turn += (target.y - turn) * k
            }
        }
        creep = max(0, creep - Float(dt) * creep / 20 - Float(dt) * 0.0005)
        distance = w.zoeyDistance * (1 - creep)
    }
}

/// The world resists you (never takes control): the view lags a little behind your look and wanders off it;
/// the long dark holds are lights flickering in the dark; the mist moves on its own; the rain gusts. A dark hold
/// used to sink the whole scene to black; now the ambient light drops and the lamps (and the light with them) cut
/// out and stutter back on at irregular, hashed times, never rhythmic, never faster than three pulses a second.
/// Under Reduce Motion or Reduce Flashing: no lag, no wander, no mist drift, and no flicker; the dark hold is the old
/// slow dip (light only, eased over seconds, never a step). Back, pause and exits never pass through here.
public nonisolated struct BBSIUnease: Sendable {
    public private(set) var wanderYaw: Float = 0
    public private(set) var wanderPitch: Float = 0
    /// Exposure bias (stops): her mood plus the dark hold (the flicker's dips, or the slow dip when flicker is off).
    public private(set) var exposure: Float = 0
    public private(set) var fog = SIMD2<Float>(0, 0)
    public private(set) var gust: Float = 0
    /// Flicker: how far into a dark hold we are (0 = none, 1 = in it), the lit state of the pulse (0 dark ... 1 lit,
    /// edges eased over a few frames) and the pulse index (which lamps catch which pulse). 0, 1, 0 = steady lamps.
    public private(set) var lampHold: Float = 0
    public private(set) var lampPulse: Float = 1
    public private(set) var lampIndex: UInt64 = 0
    var fogV = SIMD2<Float>(0, 0)
    var hold: Float = 0
    var holdNext: Double = 30
    var holdEnd: Double = -1
    var holds: UInt64 = 0
    var clock: Double = 0
    // The flicker's own schedule (one hold at a time).
    var lit = true
    var litLevel: Float = 1
    var edgeNext: Double = 0
    var onsets: [Double] = []
    var edges: UInt64 = 0
    public init() {}

    /// Rate limit: at most three pulse onsets in any one second (WCAG 2.3.1), so a hold never strobes.
    static let maxOnsetsPerSecond = 3
    /// The stops the ambient light drops by in a hold's dark moments (colder = deeper).
    static func dipStops(cold: Float) -> Float { 1.1 + 0.7 * cold }

    /// Lag time constant (s) for the look, 0 under Reduce Motion.
    public static func lag(affection: Float, reduceMotion: Bool) -> Double {
        reduceMotion ? 0 : Double(BBSIAffection.world(affection).lag)
    }

    public mutating func tick(dt: Double, affection: Float, reduceMotion: Bool, seed: UInt64, reduceFlashing: Bool = false) {
        let w = BBSIAffection.world(affection)
        let dt = min(max(dt, 0), 0.1)
        clock += dt
        let t = clock
        // Wander: a sum of slow incommensurate sines (degrees -> radians), not cancellable, never large.
        let deg = reduceMotion ? 0 : w.wander * Float.pi / 180
        wanderYaw = deg * Float(0.6 * sin(t * 0.13 + 1.1) + 0.3 * sin(t * 0.31 + 0.4) + 0.1 * sin(t * 0.71))
        wanderPitch = deg * 0.5 * Float(0.7 * sin(t * 0.17 + 2.0) + 0.3 * sin(t * 0.43 + 0.9))
        // Dark holds: irregular; colder = longer and sooner.
        let cold = 1 - w.affection
        let calm = reduceMotion || reduceFlashing
        var starting = false
        if t >= holdNext, holdEnd < t {
            holds &+= 1
            holdEnd = t + 5 + 9 * bbsiHash01(seed ^ 0xD4, holds) * Double(0.5 + cold)
            holdNext = holdEnd + Double(25 + 50 * w.affection) * (0.6 + 1.2 * bbsiHash01(seed ^ 0xE1, holds))
            starting = true
        }
        let inHold = t < holdEnd
        if calm {
            // The old slow dip: eased over 3 s in and 4 s out, light only.
            let want: Float = inHold ? -(0.5 + 0.7 * cold) : 0
            hold += (want - hold) * Float(1 - exp(-dt / (want < hold ? 3.0 : 4.0)))
            exposure = w.exposure + hold
            lampHold = 0; lampPulse = 1
            lit = true; onsets.removeAll(keepingCapacity: true)
        } else {
            hold = 0
            flicker(t: t, dt: dt, inHold: inHold, starting: starting, cold: cold, seed: seed)
            // Ambient: dark in the dark moments, nearly back to normal in a lit one.
            exposure = w.exposure - lampHold * Self.dipStops(cold: cold) * (1 - 0.85 * lampPulse)
        }
        // The mist's own wander (km): a slow, damped random walk; frozen under Reduce Motion.
        if !reduceMotion {
            let i = UInt64(t * 2)
            let kick = SIMD2(Float(bbsiHash01(seed ^ 0xF0, i) - 0.5), Float(bbsiHash01(seed ^ 0xF1, i) - 0.5))
            fogV += (kick * 0.010 * (0.5 + cold) - fogV * 0.25) * Float(dt)
            fog += fogV * Float(dt)
            fog *= Float(exp(-dt / 600))
        }
        // Rain gusts: irregular swells of the rain (scaled into the storm's rain by the engine).
        gust = reduceMotion ? 0 : Float(max(0, sin(t * 0.21 + 0.5) * sin(t * 0.083 + 2.2))) * (0.35 + 0.65 * cold)
    }

    /// One frame of the flicker. The schedule is hashed (seed, hold, edge), so it is irregular and repeatable:
    /// long dark stretches (heavy-tailed), short lit blinks, now and then a quick double tap, some blinks weak.
    private mutating func flicker(t: Double, dt: Double, inHold: Bool, starting: Bool, cold: Float, seed: UInt64) {
        let target: Float
        if inHold {
            if starting {
                // The lights die almost at once, then the hold's own schedule takes over.
                lit = false; edgeNext = t + 0.05; litLevel = 1; onsets.removeAll(keepingCapacity: true)
            }
            if t >= edgeNext {
                edges &+= 1
                let a = bbsiHash01(seed ^ 0x51, holds &* 977 &+ edges), b = bbsiHash01(seed ^ 0x52, holds &* 977 &+ edges)
                if lit {
                    // Lit -> dark. A quick double tap, or a long dark stretch with a heavy tail.
                    lit = false
                    let dark = a < 0.28 ? 0.10 + 0.07 * b : 0.38 + 2.4 * pow(b, 2.2) + (a > 0.94 ? 2.2 : 0)
                    edgeNext = t + dark * (1 - 0.25 * Double(cold) * (1 - a))
                } else {
                    // Dark -> lit, held back so no more than three onsets land in any second.
                    var at = t
                    if onsets.count >= Self.maxOnsetsPerSecond { at = max(at, onsets[onsets.count - Self.maxOnsetsPerSecond] + 1.05) }
                    if at > t { edgeNext = at } else {
                        lit = true
                        onsets.append(t)
                        if onsets.count > Self.maxOnsetsPerSecond { onsets.removeFirst() }
                        litLevel = Float(0.45 + 0.55 * b)
                        edgeNext = t + (a < 0.12 ? 0.5 + 0.4 * b : 0.04 + 0.22 * pow(b, 1.6))
                    }
                }
            }
            target = lit ? litLevel : 0
        } else {
            // Out of a hold: the lamps are back on (a settled, steady night).
            target = 1
        }
        // Fast attack (a filament catching), a little slower release; the hold's own gate eases in and out.
        let k = target > lampPulse ? 1 - exp(-dt / 0.02) : 1 - exp(-dt / 0.05)
        lampPulse += (target - lampPulse) * Float(k)
        lampHold += ((inHold ? 1 : 0) - lampHold) * Float(1 - exp(-dt / (inHold ? 0.08 : 0.35)))
        if lampHold < 0.002 { lampHold = 0 }
        lampIndex = edges
    }
}
#endif
