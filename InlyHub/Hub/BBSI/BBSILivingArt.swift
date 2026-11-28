// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Living artwork camera and ink state (pub-her-living-art) and the look-around camera input
// (pub-her-look-around). Lives in the BBSI package so the package and the app copy match
// (Tools/sync-bbsi.sh --check). The RR SwiftUI artwork that also uses it stays in InlyHub/Hub/LivingArt.swift.
// Only the image is affected; layout, text and controls never read this. No network.

import Foundation
import Observation
import simd

public nonisolated enum LivingArtLook: Sendable {
    /// Subtle "being drawn" look before any choice.
    public static let baseIntensity: Float = 0.26
    /// Depth 1 and 2 camera scale. Depth 0 is 1.
    public static let zoomDepth1: Float = 1.36
    public static let zoomDepth2: Float = 1.76
    public static let focusY: Float = 0.40

    public enum Act: Float, Sendable {
        case stay = 0
        case deeper = 1
        case enough = 2
    }

    public static func zoom(depth: Int) -> Float {
        switch max(0, min(depth, 2)) {
        case 0: return 1
        case 1: return zoomDepth1
        default: return zoomDepth2
        }
    }

    public static func intensity(depth: Int, act: Act) -> Float {
        switch act {
        case .enough: return 0
        case .stay: return 0.32 + 0.12 * Float(max(0, min(depth, 2)))
        case .deeper: return depth >= 2 ? 1 : 0.70
        }
    }

    /// GPU uniforms packed into the Bloodbook composite and the RR colorEffect.
    public struct Uniforms: Sendable, Equatable {
        public var zoom: Float
        public var intensity: Float
        public var act: Float
        public var inkTime: Float
        public var zoomFrom: Float
        public var fade: Float
        public var paused: Bool
        public var focusY: Float
        /// pub-her-look-around: camera focus x (0.5 = centre), the lightning glitch tear (0...1),
        /// its seed, and a single flash (0...1 toward near-white; negative = soft fade to black).
        public var focusX: Float = 0.5
        public var glitch: Float = 0
        public var glitchSeed: Float = 0
        public var flash: Float = 0
        /// GB-33 (public only; Admin leaves these at their defaults): the camera's flight into the sky
        /// for unlimited Deeper. `dolly` is km flown forward in this dimension (reset at every jump),
        /// `dimension` the world index, `jump` the zoom-through progress (-1 = none, 0...1), `levelSeed`
        /// re-seeds the procedural ink per level, and `motion` (0...1) tells the renderer the camera is moving.
        public var dolly: Float = 0
        public var dimension: Float = 0
        public var jump: Float = -1
        public var levelSeed: Float = 0
        public var motion: Float = 0
        /// GB-33 360 (public only): the camera basis and position in the sky world (x right, y up, z ahead, km).
        /// `view360` false keeps the old fixed framing.
        public var view360 = false
        public var camRight = SIMD3<Float>(1, 0, 0)
        public var camUp = SIMD3<Float>(0, 1, 0)
        public var camForward = SIMD3<Float>(0, 0, 1)
        public var camPos = SIMD3<Float>(0, 0.25, 0)

        public static let idle = Uniforms()
        public static let still = Uniforms(intensity: 0, fade: 1)

        public init(
            zoom: Float = 1,
            intensity: Float = 0.26,
            act: Float = 0,
            inkTime: Float = 0,
            zoomFrom: Float = 1,
            fade: Float = 1,
            paused: Bool = false,
            focusY: Float = 0.40
        ) {
            self.zoom = zoom
            self.intensity = intensity
            self.act = act
            self.inkTime = inkTime
            self.zoomFrom = zoomFrom
            self.fade = fade
            self.paused = paused
            self.focusY = focusY
        }
    }

    /// Eased camera + ink state, ticked on the display clock.
    public struct State: Sendable, Equatable {
        public var zoom: Float
        public var intensity: Float
        public var act: Float
        public var inkTime: Float
        public var zoomFrom: Float
        public var fade: Float
        public var zoomTarget: Float
        public var intensityTarget: Float
        /// pub-her-look-around: where the camera looks (eased toward `focusTarget`), a minimum
        /// zoom that leaves room to look around, and the lightning glitch. Defaults change nothing.
        public var focus = SIMD2<Float>(0.5, LivingArtLook.focusY)
        public var focusTarget = SIMD2<Float>(0.5, LivingArtLook.focusY)
        public var zoomFloor: Float = 1
        public var glitch: Float = 0
        public var glitchSeed: Float = 0
        public var flash: Float = 0
        /// GB-33 deep flight (public only). See `Uniforms`.
        public var dolly: Float = 0
        public var dollyTarget: Float = 0
        public var dimension: Int = 0
        public var pendingDimension: Int = 0
        public var jump: Float = -1
        public var levelSeed: Float = 0
        public var lensHold: Float = 0
        public var motion: Float = 0
        /// GB-33 360: where you look (set every frame by the host) and where the flight has carried you.
        public var view360 = false
        public var camRight = SIMD3<Float>(1, 0, 0)
        public var camUp = SIMD3<Float>(0, 1, 0)
        public var camForward = SIMD3<Float>(0, 0, 1)
        public var camPos = SIMD3<Float>(0, 0.25, 0)
        public var lookSpeed: Float = 0
        public var flown: Float = 0

        public init(
            zoom: Float = 1,
            intensity: Float = 0.26,
            act: Float = 0,
            inkTime: Float = 0,
            zoomFrom: Float = 1,
            fade: Float = 1,
            zoomTarget: Float = 1,
            intensityTarget: Float = 0.26
        ) {
            self.zoom = zoom
            self.intensity = intensity
            self.act = act
            self.inkTime = inkTime
            self.zoomFrom = zoomFrom
            self.fade = fade
            self.zoomTarget = zoomTarget
            self.intensityTarget = intensityTarget
        }

        public mutating func snap(depth: Int, act: Act) {
            let z = act == .enough ? 1 : LivingArtLook.zoom(depth: depth)
            let i = LivingArtLook.intensity(depth: depth, act: act)
            zoom = z
            zoomTarget = z
            zoomFrom = z
            fade = 1
            intensity = i
            intensityTarget = i
            self.act = act.rawValue
        }

        public mutating func choose(depth: Int, act: Act, reduceMotion: Bool) {
            self.act = act.rawValue
            let newZoom = act == .enough ? 1 : LivingArtLook.zoom(depth: depth)
            let newInt = LivingArtLook.intensity(depth: depth, act: act)
            if reduceMotion, abs(newZoom - zoom) > 0.01 {
                zoomFrom = zoom
                fade = 0
                zoom = newZoom
            } else {
                zoomFrom = zoom
                fade = 1
            }
            zoomTarget = newZoom
            intensityTarget = newInt
        }

        public mutating func tick(dt: Float, reduceMotion: Bool, paused: Bool) {
            let step = max(dt, 0)
            // Look-around eases even when the ink clock holds, so Drag still answers in Low Power Mode.
            let kF: Float = reduceMotion ? min(1, step / 0.30) : 1 - exp(-step / 0.09)
            focus += (focusTarget - focus) * kF
            #if !INLY_ADMIN
            tickDeep(step: step, reduceMotion: reduceMotion)
            #endif
            if !paused && !reduceMotion {
                inkTime += step
            }
            if reduceMotion {
                fade = min(fade + step / 0.55, 1)
                intensity += (intensityTarget - intensity) * min(1, step / 0.40)
                return
            }
            if paused { return }
            let kZ = 1 - exp(-step / 0.85)
            let kI = 1 - exp(-step / 0.70)
            zoom += (zoomTarget - zoom) * kZ
            intensity += (intensityTarget - intensity) * kI
            fade = 1
        }

        public func uniforms(paused: Bool) -> Uniforms {
            var u = Uniforms(
                zoom: max(zoom, zoomFloor),
                intensity: intensity,
                act: act,
                inkTime: inkTime,
                zoomFrom: max(zoomFrom, zoomFloor),
                fade: fade,
                paused: paused,
                focusY: focus.y
            )
            u.focusX = focus.x
            u.glitch = glitch
            u.glitchSeed = glitchSeed
            u.flash = flash
            #if !INLY_ADMIN
            u.dolly = dolly
            u.dimension = Float(dimension)
            u.jump = jump
            u.levelSeed = levelSeed
            u.motion = motion
            u.view360 = view360
            u.camRight = camRight
            u.camUp = camUp
            u.camForward = camForward
            u.camPos = camPos
            #endif
            return u
        }

        /// Where a point of the artwork (0...1, top-left origin) lands on screen right now.
        /// Mirrors the composite's camera (parallax and warp are left out; they move a few pixels).
        public func screenPoint(ofArtwork p: SIMD2<Float>) -> SIMD2<Float> {
            let z = max(max(zoom, zoomFloor), 1)
            return focus + (p - focus) * z
        }
    }
}

#if !INLY_ADMIN
// MARK: - Unlimited Deeper and dimension jumps (GB-33, public only)
//
// Deeper used to be capped at depth 2 (engine `min(2, depth + 1)` and `zoom(depth:)` clamped), so after the
// second press the zoom target never changed and the cut was skipped: Ry saw "go deeper" stop after three taps.
// Now every press flies the camera forward into fresh, procedurally rendered sky (the scene pass renders the
// zoom, it never magnifies a previous frame), then the lens relaxes back to its base, so the zoom never grows
// without bound. Every 30...50 presses (fixed per session seed) a bigger zoom carries you through a fog wall
// into a new dimension; the flight distance resets there, so no value blows up however deep you go.
public nonisolated extension LivingArtLook {
    /// Presses between dimension jumps: each span is a fixed value in 30...50, drawn from the session seed.
    static let jumpMin = 30
    static let jumpMax = 50
    /// Per press: km flown forward, the punch-in lens, the lens it relaxes back to, and how long it holds.
    static let levelDolly: Float = 1.6
    static let levelLens: Float = 1.55
    static let baseLens: Float = 1.12
    static let lensHoldSeconds: Float = 1.1
    /// Dimension jump: the bigger zoom, how far it rushes, and its length in seconds (swap at the midpoint).
    static let jumpLens: Float = 3.0
    static let jumpDolly: Float = 9.0
    static let jumpSeconds: Float = 2.4

    private static func mix64(_ x: UInt64) -> UInt64 {
        var z = x &+ 0x9E37_79B9_7F4A_7C15
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// Presses from dimension `k` to `k + 1` (always 30...50).
    static func jumpSpan(seed: UInt64, dimension k: Int) -> Int {
        let h = mix64(seed ^ (UInt64(truncatingIfNeeded: k) &* 0xD6E8_FEB8_6659_FD93))
        return jumpMin + Int(h % UInt64(jumpMax - jumpMin + 1))
    }

    /// Which dimension a depth is in, and the press count inside it (0 = just arrived).
    static func place(depth: Int, seed: UInt64) -> (dimension: Int, level: Int) {
        var d = max(depth, 0), k = 0
        while true {
            let span = jumpSpan(seed: seed, dimension: k)
            if d < span { return (k, d) }
            d -= span
            k += 1
        }
    }

    /// A small float seed per (dimension, level) for the procedural ink, kept in 0...64 so it stays exact.
    static func levelSeed(seed: UInt64, dimension: Int, level: Int) -> Float {
        let h = mix64(seed &+ UInt64(truncatingIfNeeded: dimension) &* 7919 &+ UInt64(truncatingIfNeeded: level) &* 104_729)
        return Float(h % 65_536) / 1024
    }
}

public nonisolated extension LivingArtLook.State {
    /// Public Deeper: one level further in. Returns true when this press crossed into a new dimension.
    @discardableResult
    mutating func deeper(depth: Int, seed: UInt64, reduceMotion: Bool) -> Bool {
        act = LivingArtLook.Act.deeper.rawValue
        let at = LivingArtLook.place(depth: depth, seed: seed)
        let target = jump >= 0 ? pendingDimension : dimension
        levelSeed = LivingArtLook.levelSeed(seed: seed, dimension: at.dimension, level: at.level)
        intensity = max(intensity, 0.55)
        intensityTarget = 0.78
        zoomFrom = zoom
        fade = 1
        if at.dimension != target {
            pendingDimension = at.dimension
            if reduceMotion {
                // No rush: swap the world in place; the cross-fade is the renderer's fresh history.
                dimension = at.dimension
                dolly = 0; dollyTarget = 0; zoom = 1; zoomTarget = 1; jump = -1
                camPos = SIMD3<Float>(0, 0.25, 0)
            } else {
                jump = 0
                zoomTarget = LivingArtLook.jumpLens
                dollyTarget = dolly + LivingArtLook.jumpDolly
                lensHold = 0
            }
            return true
        }
        if reduceMotion {
            dolly += LivingArtLook.levelDolly
            dollyTarget = dolly
            return false
        }
        dollyTarget += LivingArtLook.levelDolly
        if jump < 0 {
            zoomTarget = LivingArtLook.levelLens
            lensHold = LivingArtLook.lensHoldSeconds
        }
        return false
    }

    /// Resume a kept session at `depth` without the flight.
    mutating func snapDeep(depth: Int, seed: UInt64) {
        let at = LivingArtLook.place(depth: depth, seed: seed)
        dimension = at.dimension
        pendingDimension = at.dimension
        jump = -1
        dolly = Float(at.level) * LivingArtLook.levelDolly
        dollyTarget = dolly
        camPos = SIMD3<Float>(0, 0.25, dolly)
        flown = dolly
        levelSeed = LivingArtLook.levelSeed(seed: seed, dimension: at.dimension, level: at.level)
        if depth > 0 { zoom = LivingArtLook.baseLens; zoomTarget = zoom; zoomFrom = zoom }
    }

    /// Enough: fly back home (dimension 0) through the same zoom-through.
    mutating func returnHome(reduceMotion: Bool) {
        lensHold = 0
        guard dimension != 0 || jump >= 0 else {
            dollyTarget = 0
            return
        }
        pendingDimension = 0
        if reduceMotion {
            dimension = 0; dolly = 0; dollyTarget = 0; jump = -1
            camPos = SIMD3<Float>(0, 0.25, 0)
        } else {
            jump = 0
            zoomTarget = LivingArtLook.jumpLens
            dollyTarget = dolly + LivingArtLook.jumpDolly
        }
    }

    internal mutating func tickDeep(step: Float, reduceMotion: Bool) {
        let d0 = dolly, z0 = zoom
        if lensHold > 0 {
            lensHold -= step
            if lensHold <= 0 { zoomTarget = LivingArtLook.baseLens }
        }
        if reduceMotion {
            dolly = dollyTarget
        } else {
            dolly += (dollyTarget - dolly) * (1 - exp(-step / (jump >= 0 ? 0.55 : 0.9)))
        }
        // 360: Deeper flies (or falls) along wherever you are looking. Height stays under the cloud base and above
        // the ground; what can't go down or up carries on level along your heading, so a fall never just stops.
        let dd = dolly - flown
        flown = dolly
        if dd > 0 {
            var f = camForward
            if !view360 { f = SIMD3<Float>(0, 0, 1) }
            var step3 = f * dd
            step3.y *= 0.12
            let y1 = min(max(camPos.y + step3.y, 0.06), 1.15)
            let lost = abs(step3.y - (y1 - camPos.y))
            camPos.y = y1
            let h = SIMD2<Float>(f.x, f.z)
            let hl = simd_length(h)
            let hd = hl > 0.05 ? h / hl : SIMD2<Float>(0, 1)
            camPos.x += step3.x + hd.x * lost
            camPos.z += step3.z + hd.y * lost
            // A long fall drifts back up toward the usual height between presses.
        }
        camPos.y += (0.25 - camPos.y) * min(1, step / 30)
        if jump >= 0 {
            let before = jump
            jump += step / LivingArtLook.jumpSeconds
            if before < 0.5, jump >= 0.5 {
                // Inside the fog wall: swap worlds and reset the flight, hidden by the wall.
                dimension = pendingDimension
                dolly = 0
                camPos = SIMD3<Float>(0, 0.25, 0)
                dollyTarget = 1.2
                zoom = 1.9
                zoomFrom = zoom
                zoomTarget = dimension == 0 ? 1 : LivingArtLook.baseLens
            }
            if jump >= 1 { jump = -1 }
        }
        // Camera speed for the renderer: while moving, it draws each frame fresh instead of blending history.
        let v = step > 0 ? abs(dolly - d0) / step * 0.5 + abs(zoom - z0) / step * 2 : 0
        let m = jump >= 0 ? 1 : min(max(v + lookSpeed * 0.6 - 0.05, 0) * 1.5, 1)
        motion += (m - motion) * min(1, step / 0.12)
    }
}
#endif

// MARK: - Look-around camera (pub-her-look-around)

/// Shared camera input for the living artwork. Inly Admin's look-around (Drag or Motion), the
/// Bloodbook pin hunt and the lightning glitch write here; the Bloodbook engine and RR's field read
/// it. While `enabled` is false (always, in the public app) nothing about the artwork changes.
@MainActor
@Observable
public final class LivingArtCamera {
    public static let bloodbook = LivingArtCamera()
    public static let rr = LivingArtCamera()

    public var enabled = false
    /// Where the camera looks, 0...1 per axis. The visible window stays inside the artwork while
    /// this stays inside 0...1, because the window shifts by focus × (1 − 1/zoom).
    public var focus = SIMD2<Float>(0.5, LivingArtLook.focusY)
    /// Minimum camera zoom, so there is artwork beyond the screen edge to look at.
    public var zoomFloor: Float = 1
    public var glitch: Float = 0
    public var glitchSeed: Float = 0
    public var flash: Float = 0

    public init() {}
}
