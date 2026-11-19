// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Living artwork camera and ink state (pub-her-living-art) and the look-around camera input
// (pub-her-look-around). Lives in the BBSI package so the package and the app copy match
// (Tools/sync-bbsi.sh --check). The RR SwiftUI artwork that also uses it stays in InlyHub/Hub/LivingArt.swift.
// Only the image is affected; layout, text and controls never read this. No network.

import Foundation
import Observation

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
