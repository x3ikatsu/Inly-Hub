// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Zoey's voice level and how the Home logo reacts to it (Ry, Nov 29 design; "this goes into this build", 1 Dec 2026).
//
// Pure maths only (Foundation, no audio, no UI), so the Linux HubSuite runs it. The level comes from ONE place: the
// tap on Zoey's own playback nodes (ZoeyVoiceMeter.swift). It never comes from the microphone, not even during
// hold-to-talk. While the Home logo is pulled (HomePull), the pull animation wins: the voice weight eases to 0 and
// eases back after the pull, so nothing jumps. Reduce Motion: no moving points, only a gentle opacity glow.

import Foundation

nonisolated enum ZoeyVoiceLevel {
    /// Zoey's bundled lines sit between about -45 dBFS (the quietest words) and -14 dBFS (the loudest) at the tap.
    static let floorDB: Float = -45
    static let ceilingDB: Float = -14
    /// ~30 fps, a few hundred points: cheap, no battery hog.
    static let framesPerSecond = 30
    static let maxPoints = 320
    /// A level older than this has stopped (the player went quiet or stopped).
    static let staleAfter: TimeInterval = 0.25

    /// Root-mean-square of one tap buffer.
    static func rms(_ samples: UnsafeBufferPointer<Float>) -> Float {
        guard !samples.isEmpty else { return 0 }
        var sum: Float = 0
        for s in samples { sum += s * s }
        return (sum / Float(samples.count)).squareRoot()
    }

    /// RMS (0...1 full scale) to a 0...1 display level, linear in dB between the floor and the ceiling.
    static func normalized(rms: Float) -> Float {
        guard rms.isFinite, rms > 0 else { return 0 }
        let db = 20 * log10(rms)
        return min(1, max(0, (db - floorDB) / (ceilingDB - floorDB)))
    }

    /// One-pole follower: fast up (the logo swells with a syllable), slower down (it settles, never flickers).
    static func smoothed(previous: Float, target: Float, dt: Double, attack: Double = 0.05, release: Double = 0.30) -> Float {
        let tau = target > previous ? attack : release
        let a = Float(1 - exp(-max(dt, 0) / max(tau, 0.001)))
        return previous + (target - previous) * a
    }

    /// The level a reader should use: zero when the last update is stale.
    static func live(level: Float, age: TimeInterval) -> Float {
        age > staleAfter ? 0 : level
    }
}

/// What the logo shows, one frame at a time. A value type so the tests can step it.
nonisolated struct ZoeyLogoDriveState: Sendable, Equatable {
    enum Mode: Sendable, Equatable { case rest, particles, glow, pull }

    struct Frame: Sendable, Equatable {
        var mode: Mode
        /// How far the points move out from the logo, as a share of the logo's size (0 = on the logo).
        var swell: Double
        /// How much the points scatter sideways.
        var scatter: Double
        /// Opacity of the red glow (Reduce Motion path).
        var glow: Double
        /// Opacity of the point layer.
        var alpha: Double
    }

    private(set) var level: Float = 0
    private(set) var glowLevel: Float = 0
    /// 1 = the voice reaction is fully allowed; 0 = the pull animation owns the logo.
    private(set) var weight: Double = 1

    /// Pull wins fast (about 0.1 s to nothing), the voice comes back slowly (about 0.5 s), both continuous.
    static let pullFallTau = 0.06
    static let pullRiseTau = 0.22

    static func voiceWeight(current: Double, pullActive: Bool, dt: Double) -> Double {
        let target = pullActive ? 0.0 : 1.0
        let tau = pullActive ? pullFallTau : pullRiseTau
        let a = 1 - exp(-max(dt, 0) / tau)
        let next = current + (target - current) * a
        return min(1, max(0, next))
    }

    var isSettling: Bool { level > 0.005 || glowLevel > 0.005 || weight < 0.999 }

    mutating func step(rawLevel: Float, pullActive: Bool, reduceMotion: Bool, dt: Double) -> Frame {
        weight = Self.voiceWeight(current: weight, pullActive: pullActive, dt: dt)
        level = ZoeyVoiceLevel.smoothed(previous: level, target: rawLevel, dt: dt)
        // The Reduce Motion glow breathes slower than the points (a gentle opacity change, nothing travels).
        glowLevel = ZoeyVoiceLevel.smoothed(previous: glowLevel, target: rawLevel, dt: dt, attack: 0.20, release: 0.60)
        let w = weight
        if pullActive, w < 0.02 {
            return Frame(mode: .pull, swell: 0, scatter: 0, glow: 0, alpha: 0)
        }
        if reduceMotion {
            let g = Double(glowLevel) * w
            return Frame(mode: g > 0.004 ? .glow : .rest, swell: 0, scatter: 0, glow: 0.45 * g, alpha: 0)
        }
        let l = Double(level)
        guard l > 0.004 else { return Frame(mode: pullActive ? .pull : .rest, swell: 0, scatter: 0, glow: 0, alpha: 0) }
        return Frame(mode: pullActive ? .pull : .particles,
                     swell: l * w,
                     scatter: l * l * w,
                     glow: 0,
                     alpha: min(1, 0.25 + 0.75 * l) * w)
    }
}

/// Where the points sit and how they move. Base positions are sampled from the master logo's own pixels
/// (ZoeyLogoPoints.select); this only offsets them. Deterministic, so a frame is a pure function of its inputs.
nonisolated enum ZoeyParticle {
    struct Offset: Sendable, Equatable { var dx: Double; var dy: Double; var alpha: Double; var radius: Double }

    private static func hash(_ i: Int, _ salt: Double) -> Double {
        let x = sin(Double(i) * 12.9898 + salt * 78.233) * 43758.5453
        return x - x.rounded(.down)
    }

    /// `base` is the point's place on the logo in 0...1 square coordinates. Offsets are in the same units.
    static func offset(index i: Int, base: (x: Double, y: Double), swell: Double, scatter: Double, time: Double) -> Offset {
        guard swell > 0 else { return Offset(dx: 0, dy: 0, alpha: 0, radius: 1) }
        let cx = base.x - 0.5, cy = base.y - 0.5
        let len = max((cx * cx + cy * cy).squareRoot(), 0.0001)
        let ux = cx / len, uy = cy / len
        let reach = 0.06 + 0.60 * hash(i, 1)                       // each point has its own reach
        let drift = sin(time * (1.2 + 1.6 * hash(i, 2)) + hash(i, 3) * 6.2831853)
        let out = swell * reach * (0.75 + 0.25 * drift)
        let side = scatter * 0.30 * (hash(i, 4) - 0.5) * 2 * (0.6 + 0.4 * drift)
        let dx = ux * out + (-uy) * side
        let dy = uy * out + ux * side
        let travelled = min(1, (dx * dx + dy * dy).squareRoot() / 0.66)
        return Offset(dx: dx, dy: dy, alpha: (1 - 0.65 * travelled) * (0.55 + 0.45 * hash(i, 5)), radius: 0.8 + 1.1 * hash(i, 6))
    }
}

/// Picks the point set from the master logo's alpha channel.
nonisolated enum ZoeyLogoPoints {
    /// `alpha` is `w * h` bytes, row-major, 0...255. Returns at most `maxCount` points on opaque pixels, in 0...1 square
    /// coordinates, spread evenly over the mark (a fixed stride, so the same logo always gives the same points).
    static func select(alpha: [UInt8], width w: Int, height h: Int, maxCount: Int = ZoeyVoiceLevel.maxPoints, threshold: UInt8 = 128) -> [(x: Double, y: Double)] {
        guard w > 0, h > 0, alpha.count >= w * h, maxCount > 0 else { return [] }
        var opaque: [Int] = []
        opaque.reserveCapacity(w * h / 4)
        for i in 0..<(w * h) where alpha[i] >= threshold { opaque.append(i) }
        guard !opaque.isEmpty else { return [] }
        let step = max(1, Int((Double(opaque.count) / Double(maxCount)).rounded(.up)))
        var out: [(x: Double, y: Double)] = []
        var k = 0
        while k < opaque.count, out.count < maxCount {
            let p = opaque[k]
            out.append((x: (Double(p % w) + 0.5) / Double(w), y: (Double(p / w) + 0.5) / Double(h)))
            k += step
        }
        return out
    }
}
