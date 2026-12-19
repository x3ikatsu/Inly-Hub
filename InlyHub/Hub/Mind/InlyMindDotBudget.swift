// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// How many dots Mind's cloud draws right now (Ry, 14 Dec 2026: "point dot cloud is very demanding, change it so the
// number of dots are dynamic, but keep a single dot for mind so you know when he's talking").
//
// Pure maths (Foundation only), so the Linux HubSuite runs it. The count steps DOWN fast when steps are slow, the frame
// pacing slips, the phone warms up, Low Power Mode is on, or nothing has happened for a while. It ramps back UP gently
// when there is headroom. It never goes below 1 (the Mind dot) and never above 5,120. The cloud view turns the count
// into dot SIZE changes (dots shrink or grow); nothing here touches colour or opacity.

import Foundation

nonisolated struct InlyMindDotBudget: Sendable {
    static let maxDots = 5120
    static let startDots = 960
    static let minDots = 1

    nonisolated enum Thermal: Int, Sendable { case nominal = 0, fair, serious, critical }

    nonisolated struct Input: Sendable {
        /// Average wall time of one sim step on the stepper thread, ms.
        var stepMs: Double
        /// What one step may cost (1000 / steps per second), ms.
        var stepBudgetMs: Double
        /// Recent worst main-thread draw time, ms.
        var mainDrawMaxMs: Double
        var thermal: Thermal
        var lowPower: Bool
        /// Seconds since Mind last spoke or the page was last opened.
        var idleSeconds: Double
    }

    /// Current (fractional) target, 1...5120.
    private(set) var target: Double = Double(InlyMindDotBudget.startDots)

    init() {}

    /// The most dots the situation allows.
    static func ceiling(thermal: Thermal, lowPower: Bool, idleSeconds: Double) -> Int {
        var c = maxDots
        switch thermal {
        case .nominal: break
        case .fair: c = min(c, 3072)
        case .serious: c = min(c, 768)
        case .critical: c = minDots
        }
        if lowPower {
            c = min(c, 1280)
            if idleSeconds >= 20 { c = minDots }
        }
        if idleSeconds >= 30 { c = min(c, 1280) }
        if idleSeconds >= 120 { c = min(c, 256) }
        return max(minDots, c)
    }

    /// Call about twice a second. Returns the dot count to aim for (Mind dot included).
    mutating func update(_ i: Input) -> Int {
        let cap = Double(Self.ceiling(thermal: i.thermal, lowPower: i.lowPower, idleSeconds: i.idleSeconds))
        let slow = i.stepMs > 0.55 * i.stepBudgetMs || i.mainDrawMaxMs > 6
        let fast = i.stepMs < 0.35 * i.stepBudgetMs && i.mainDrawMaxMs < 3
        if target > cap {
            target = max(cap, target * 0.85)          // toward the ceiling, smoothly
        } else if slow {
            target = target * 0.8                      // step down quickly
        } else if fast {
            target = min(cap, target * 1.06 + 8)       // ramp up gently
        }
        target = min(max(target, Double(Self.minDots)), Double(Self.maxDots))
        return min(Self.maxDots, max(Self.minDots, Int(target.rounded())))
    }
}
