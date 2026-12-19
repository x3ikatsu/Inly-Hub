// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Bloodbook render quality and world freshness (Ry, Dec 5 2026, 11:53 PM ET: "BB game degrades over time even without
// opening the app" ... "rendering"). Pure logic (Foundation only), so it runs in the Linux HubSuite.
//
// Root cause (Hub 271081 on Ry's iPhone, v0 main and 43354fd): the renderer's perf governor kept its tier for the whole
// life of the process and never reset it. Hub stays suspended in the background for days, so the tier lived across
// every visit. Each time Bloodbook came back (tab switch, app switch, screen lock), the first one-second window
// counted the whole pause as a single frame (fps ~ 0, `windowStart` was never reset), so it read as a "slow second";
// the first real second (drawable resize, history reset) was often slow too, so the tier stepped down. Stepping back up
// needed six seconds in a row under 45% of the frame budget, which the volumetric sky never reaches on an iPhone 14 at
// 60 fps, so the world only ever got worse: at the lowest tier the scene renders at 0.24 of a 2x drawable (about
// 190 x 400 pixels upscaled to the screen), at 30 fps, with the fog and rain steps cut. That is the red blur.
//
// Now: every visit starts at full quality (tier 0); a pause, background or hitch window is thrown away instead of
// counted; the first seconds after a start are a grace period; and a lowered tier always probes its way back up.
// Nothing about quality is ever stored on disk.

import Foundation

/// One renderer's adaptive tier. Lives for one visit; `begin(now:)` on every open, foreground or new world.
public nonisolated struct BBSIQualityGovernor: Equatable, Sendable {
    /// 0 best ... maxTier cheapest (same tiers as BBSIVolumetric.quality).
    public let maxTier: Int
    public private(set) var tier = 0
    public private(set) var slowSeconds = 0
    public private(set) var fastSeconds = 0
    /// Seconds spent at a lowered tier since the last step (for the recovery probe).
    public private(set) var settledSeconds = 0
    /// After a failed probe the wait before the next one doubles (capped).
    public private(set) var probeWait: Int
    /// The last step up was a probe that has not yet held.
    public private(set) var probing = false
    var frames = 0
    var windowStart: Double = 0
    var graceUntil: Double = 0

    /// Grace after a start (shader warm-up, first drawable): nothing is judged.
    public static let grace: Double = 3
    /// A window longer than this was a pause, a background or a hitch, never a measurement.
    public static let maxWindow: Double = 1.5
    /// Two slow seconds in a row step down (unchanged).
    public static let slowToStepDown = 2
    /// Three comfortable seconds in a row step up (was six seconds under 45% of budget: unreachable).
    public static let fastToStepUp = 3
    /// A lowered tier tries one step up after this many settled seconds even if it never got "fast".
    public static let probeAfter = 12
    public static let probeAfterMax = 96

    public init(maxTier: Int) {
        self.maxTier = maxTier
        probeWait = Self.probeAfter
    }

    /// A new visit (open, return from background, a new world): full quality, all counters clear.
    public mutating func begin(now: Double) {
        tier = 0
        slowSeconds = 0; fastSeconds = 0; settledSeconds = 0
        probeWait = Self.probeAfter
        probing = false
        frames = 0
        windowStart = now
        graceUntil = now + Self.grace
    }

    /// The view paused (tab hidden, app backgrounded). The open window is dropped, so the pause is never counted.
    public mutating func pause() {
        frames = 0
        windowStart = 0
    }

    /// One presented frame. `gpuMs` is the GPU time per frame, `targetFPS` the tier's frame rate.
    /// Returns true when the tier changed.
    @discardableResult
    /// `hold`: a dimension jump is on screen (BBSIFogWall). Its seconds never count, so the jump can't cost resolution.
    public mutating func frame(now: Double, gpuMs: Double, targetFPS: Int, hold: Bool = false) -> Bool {
        if windowStart == 0 { windowStart = now; frames = 0; return false }
        frames += 1
        let span = now - windowStart
        guard span >= 1 else { return false }
        let fps = Double(frames) / span
        frames = 0
        windowStart = now
        // A pause or hitch window is thrown away; so is the start-up grace.
        if span > Self.maxWindow || now < graceUntil || !gpuMs.isFinite || gpuMs < 0 { return false }
        if hold { return false }
        let target = Double(max(targetFPS, 1))
        let budget = 1000.0 / target * 0.8
        let before = tier
        if gpuMs > budget || fps < target * 0.85 {
            slowSeconds += 1; fastSeconds = 0
        } else if gpuMs < budget * 0.7 && fps >= target * 0.95 {
            fastSeconds += 1; slowSeconds = 0
        } else {
            slowSeconds = 0; fastSeconds = 0
        }
        settledSeconds += 1
        if probing, settledSeconds > Self.probeAfter { probing = false; probeWait = Self.probeAfter }
        if slowSeconds >= Self.slowToStepDown, tier < maxTier {
            // A probe that failed waits longer next time.
            if probing { probeWait = min(probeWait * 2, Self.probeAfterMax) }
            probing = false
            tier += 1; slowSeconds = 0; fastSeconds = 0; settledSeconds = 0
        } else if tier > 0, fastSeconds >= Self.fastToStepUp {
            tier -= 1; slowSeconds = 0; fastSeconds = 0; settledSeconds = 0; probing = false
        } else if tier > 0, settledSeconds >= probeWait, slowSeconds == 0 {
            tier -= 1; slowSeconds = 0; fastSeconds = 0; settledSeconds = 0; probing = true
        }
        return tier != before
    }
}
