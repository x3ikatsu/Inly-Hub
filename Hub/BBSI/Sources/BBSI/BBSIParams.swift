import Foundation

/// SplitMix64. Pure integer math so every device produces the same sequence.
nonisolated struct BBSIRNG: Codable, Equatable, Sendable {
    var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// [0, 1) with 24 bits, exact in Float.
    mutating func unit() -> Float { Float(next() >> 40) / Float(1 << 24) }

    mutating func range(_ a: Float, _ b: Float) -> Float { a + (b - a) * unit() }
}

/// Optional on-device signals Inly SI may use to bias a session. Never required.
/// Only pass values the user already allowed (local time and season need no
/// permission; chosen mood, journal sentiment, Health only with consent).
/// No location, no network.
public nonisolated struct BBSIBias: Codable, Equatable, Sendable {
    /// 0...23 local hour. Sets the session's starting time of day.
    public var hour: Int?
    /// 1...12 local month. Sets the season (summer towers, winter haze).
    public var month: Int?
    /// -1 (tense, wound up) ... 1 (settled).
    public var mood: Float?
    /// -1 ... 1 from on-device journal sentiment.
    public var sentiment: Float?
    /// Resting heart rate, only if Health access was granted.
    public var restingHeartRate: Float?

    public init(hour: Int? = nil, month: Int? = nil, mood: Float? = nil, sentiment: Float? = nil, restingHeartRate: Float? = nil) {
        self.hour = hour
        self.month = month
        self.mood = mood
        self.sentiment = sentiment
        self.restingHeartRate = restingHeartRate
    }

    /// Local clock and calendar only.
    public static func local(_ date: Date = Date()) -> BBSIBias {
        let c = Calendar.current
        return BBSIBias(hour: c.component(.hour, from: date), month: c.component(.month, from: date))
    }
}

/// Everything that makes a session's weather look and sound like itself.
/// Derived only from the seed (plus optional bias), so the same seed is the
/// same sky.
public nonisolated struct BBSIParams: Codable, Equatable, Sendable {
    public var seed: UInt64
    var cloudScale: Float
    /// Ceiling on storm strength for this session.
    var stormMax: Float
    var hazeBias: Float
    /// 0 winter ... 1 high summer. Summer favours towering cumulonimbus.
    var season: Float
    var windAngle: Float
    var phaseMin: Float
    var phaseMax: Float
    /// 0 clear, 1 building, 2 storm, 3 breaking, 4 after-rain.
    var startPhase: Int
    /// Local hour the sky starts at.
    var startHour: Float
    /// How fast the session leans calmer (sim seconds to half-calm).
    var calmHalf: Float
    var grain: Float
    var bpm: Float
    var breathPeriod: Float
    var markAt: Float
    var droneRoot: Float
    var offsetA: Float
    var offsetB: Float

    public static func make(seed: UInt64, bias: BBSIBias? = nil) -> BBSIParams {
        var r = BBSIRNG(seed: seed)
        let phases = [0, 1, 1, 2, 3, 4]
        var p = BBSIParams(
            seed: seed,
            cloudScale: r.range(0.9, 1.5),
            stormMax: r.range(0.72, 1.0),
            hazeBias: r.range(-0.08, 0.14),
            season: r.range(0.2, 0.8),
            windAngle: r.range(0, 6.2831853),
            phaseMin: r.range(38, 55),
            phaseMax: r.range(80, 120),
            startPhase: phases[Int(r.next() % UInt64(phases.count))],
            startHour: r.range(0, 24),
            calmHalf: r.range(420, 720),
            grain: r.range(0.5, 1.0),
            bpm: r.range(54, 62),
            breathPeriod: r.range(9.5, 12.0),
            markAt: r.range(60, 160),
            droneRoot: r.range(44, 56),
            offsetA: r.range(0, 64),
            offsetB: r.range(0, 64)
        )
        if let bias { p.apply(bias) }
        return p
    }

    /// Localized and emotional biasing. Meet the user where they are, then
    /// lead calmer: a tense start may open stormier but calms sooner.
    mutating func apply(_ b: BBSIBias) {
        if let h = b.hour { startHour = Float(max(0, min(23, h))) + 0.5 }
        if let m = b.month {
            // Northern-hemisphere default: peak summer in July.
            let x = cos(Float(m - 7) / 12 * 2 * Float.pi)
            season = 0.5 + 0.45 * x
        }
        var tense: Float = 0
        if let mood = b.mood { tense += max(0, -mood) * 0.7 }
        if let s = b.sentiment { tense += max(0, -s) * 0.3 }
        tense = min(tense, 1)
        if tense > 0.4 { startPhase = 1 } else if let mood = b.mood, mood > 0.4 { startPhase = 4 }
        calmHalf *= 1 - 0.45 * tense
        bpm -= 4 * tense
        breathPeriod += 2 * tense
        if let h = b.hour, h >= 22 || h < 5 { stormMax *= 0.85; calmHalf *= 0.85 }
        if let hr = b.restingHeartRate, hr > 40, hr < 120 { bpm = max(48, min(66, hr - 6)) }
    }
}
