import Foundation

/// Time-stretch math for Enough. Short sessions unravel over about 6 minutes,
/// long ones ease up to a 10-minute cap.
public nonisolated enum BBSIStretch {
    #if INLY_ADMIN
    public static let minDuration: Double = 360
    public static let maxDuration: Double = 600
    #else
    // Public (Ry, Nov 29): 10x faster, about 36-60 s.
    public static let minDuration: Double = 36
    public static let maxDuration: Double = 60
    #endif
    /// At or under this much spent time, the unravel is the 6-minute floor.
    public static let shortSession: Double = 120
    /// At or over this, the 10-minute cap.
    public static let longSession: Double = 1800

    public static func duration(forSpent spent: Double) -> Double {
        let x = min(max((spent - shortSession) / (longSession - shortSession), 0), 1)
        let e = x * x * (3 - 2 * x)
        return minDuration + (maxDuration - minDuration) * e
    }

    /// Smootherstep: zero velocity at both ends so it leaves the present
    /// gently and lands softly on the first frame.
    static func ease(_ p: Double) -> Double {
        let x = min(max(p, 0), 1)
        return x * x * x * (x * (x * 6 - 15) + 10)
    }

    /// Sim time shown at reverse progress p (0...1), starting from `from`.
    /// p >= 1 is exactly 0, the session's very first frame.
    public static func simTime(progress p: Double, from: Double) -> Double {
        if p <= 0 { return from }
        if p >= 1 { return 0 }
        return from * (1 - ease(p))
    }

    /// Sim seconds per wall second at progress p (playback speed). Used to
    /// slow the soundscape with the picture.
    public static func rate(progress p: Double, from: Double, duration: Double) -> Double {
        let x = min(max(p, 0), 1)
        let d = 30 * x * x * (x - 1) * (x - 1)
        return from * d / max(duration, 1)
    }
}
