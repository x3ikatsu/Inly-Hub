// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// GB-33 360: the public Bloodbook sky as a world all around you (Ry: "like a 360 video").
// The phone is a window: turn, tilt and roll it and the camera turns with you (CoreMotion device attitude,
// reference frame xArbitraryZVertical, smoothed). Drag looks around when there is no gyro (the simulator) or
// when motion look is off. Double tap recenters. Reduce Motion starts with motion look off (a calmer, drag-only
// view), drops roll and eases more slowly. Image only; layout, text and controls never move. Admin keeps its own
// look-around (HerExplore), so this whole file is public-only.

#if !INLY_ADMIN
import Foundation
import simd
#if canImport(CoreMotion) && os(iOS)
import CoreMotion
#endif

@MainActor
public final class BBSILook360 {
    /// How far the resting view looks above the horizon, so an upright phone shows mostly sky.
    public static let basePitch: Float = 12 * .pi / 180   // matches the flat view: horizon 70% down the screen
    public static let maxPitch: Float = 85 * .pi / 180

    /// Motion look on (gyro drives the camera). Off: drag only.
    public private(set) var motionOn = false
    public var motionAvailable: Bool {
        #if canImport(CoreMotion) && os(iOS)
        return manager.isDeviceMotionAvailable
        #else
        return false
        #endif
    }
    public var calm = false

    // Target and smoothed angles (radians). Yaw 0 = the sky's original "ahead", positive turns right.
    private var dragYaw: Float = 0
    private var dragPitch: Float = 0
    private var yawZero: Float = 0
    private var devYaw: Float = 0, devPitch: Float = 0, devRoll: Float = 0
    public private(set) var yaw: Float = 0
    public private(set) var pitch: Float = BBSILook360.basePitch
    public private(set) var roll: Float = 0
    /// Angular speed, rad/s (for the renderer's motion signal).
    public private(set) var speed: Float = 0
    private var haveDevice = false
    private var recenterPending = true

    /// DEBUG simulator checks: a scripted look (sweep or tour) overrides everything else.
    public var scripted: ((_ t: Double) -> SIMD2<Float>)?
    private var scriptT: Double = 0

    #if canImport(CoreMotion) && os(iOS)
    private let manager = CMMotionManager()
    #endif

    public init() {}

    public func start(calm: Bool) {
        self.calm = calm
        if !calm { setMotion(true) }
    }

    public func stop() {
        #if canImport(CoreMotion) && os(iOS)
        if manager.isDeviceMotionActive { manager.stopDeviceMotionUpdates() }
        #endif
    }

    public func setMotion(_ on: Bool) {
        #if canImport(CoreMotion) && os(iOS)
        guard manager.isDeviceMotionAvailable else { motionOn = false; return }
        if on {
            manager.deviceMotionUpdateInterval = 1.0 / 60
            if !manager.isDeviceMotionActive { manager.startDeviceMotionUpdates(using: .xArbitraryZVertical) }
            recenterPending = true
        } else if manager.isDeviceMotionActive {
            // Keep looking where the gyro left the view.
            dragYaw = yaw; dragPitch = pitch - Self.basePitch
            manager.stopDeviceMotionUpdates()
            haveDevice = false
        }
        motionOn = on
        #else
        motionOn = false
        #endif
    }

    /// Double tap: look ahead again (the gyro's current heading becomes "ahead").
    public func recenter() {
        dragYaw = 0
        dragPitch = 0
        recenterPending = true
        if !motionOn { yawZero = 0 }
    }

    /// Drag by a screen delta in points (positive x drags the world right, so the view turns left).
    public func drag(dx: Float, dy: Float, width: Float) {
        let k = 1.2 / max(width, 1)   // a full-width drag turns about 69 degrees
        dragYaw -= dx * k
        dragPitch = min(max(dragPitch + dy * k, -Self.maxPitch - Self.basePitch), Self.maxPitch - Self.basePitch)
    }

    /// VoiceOver steps.
    public func turn(by degrees: Float) { dragYaw += degrees * .pi / 180 }
    public func tilt(by degrees: Float) {
        dragPitch = min(max(dragPitch + degrees * .pi / 180, -Self.maxPitch - Self.basePitch), Self.maxPitch - Self.basePitch)
    }

    private static func wrap(_ a: Float) -> Float {
        var x = a.truncatingRemainder(dividingBy: 2 * .pi)
        if x > .pi { x -= 2 * .pi }
        if x < -.pi { x += 2 * .pi }
        return x
    }

    private func readDevice() {
        #if canImport(CoreMotion) && os(iOS)
        guard motionOn, let m = manager.deviceMotion else { return }
        let q = m.attitude.quaternion
        let rot = simd_quatd(ix: q.x, iy: q.y, iz: q.z, r: q.w)
        // Device axes in the reference frame (z up); the back of the screen (-z) is where you look.
        let f = rot.act(SIMD3<Double>(0, 0, -1)), u = rot.act(SIMD3<Double>(0, 1, 0))
        // Sky world: x right, y up, z ahead  <-  reference (x, z, y).
        let fw = SIMD3<Float>(Float(f.x), Float(f.z), Float(f.y)), uw = SIMD3<Float>(Float(u.x), Float(u.z), Float(u.y))
        let y = atan2(fw.x, fw.z)
        let p = asin(min(max(fw.y, -1), 1))
        let r0 = SIMD3<Float>(cos(y), 0, -sin(y))
        let u0 = SIMD3<Float>(-sin(y) * sin(p), cos(p), -cos(y) * sin(p))
        let r = atan2(simd_dot(uw, r0), simd_dot(uw, u0))
        if recenterPending { yawZero = y; recenterPending = false }
        devYaw = y; devPitch = p; devRoll = r
        haveDevice = true
        #endif
    }

    public func tick(dt: Float) {
        var tYaw: Float, tPitch: Float, tRoll: Float = 0
        if let s = scripted {
            scriptT += Double(dt)
            let a = s(scriptT)
            tYaw = a.x; tPitch = a.y
        } else {
            readDevice()
            if motionOn, haveDevice {
                tYaw = devYaw - yawZero + dragYaw
                tPitch = devPitch + Self.basePitch + dragPitch
                tRoll = calm ? 0 : devRoll
            } else {
                tYaw = dragYaw
                tPitch = Self.basePitch + dragPitch
            }
        }
        tPitch = min(max(tPitch, -Self.maxPitch), Self.maxPitch)
        let tau: Float = scripted != nil ? 0.02 : (calm ? 0.25 : 0.07)
        let k = dt > 0 ? 1 - exp(-dt / tau) : 0
        let y0 = yaw, p0 = pitch, r0 = roll
        yaw = Self.wrap(yaw + Self.wrap(tYaw - yaw) * k)
        pitch += (tPitch - pitch) * k
        roll += Self.wrap(tRoll - roll) * k
        let d = abs(Self.wrap(yaw - y0)) + abs(pitch - p0) + abs(Self.wrap(roll - r0))
        speed = dt > 0 ? d / dt : 0
    }

    /// Camera basis in the sky world: right, up, forward.
    public var basis: (right: SIMD3<Float>, up: SIMD3<Float>, forward: SIMD3<Float>) {
        let f = SIMD3<Float>(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch))
        let r0 = SIMD3<Float>(cos(yaw), 0, -sin(yaw))
        let u0 = SIMD3<Float>(-sin(yaw) * sin(pitch), cos(pitch), -cos(yaw) * sin(pitch))
        let r = r0 * cos(roll) - u0 * sin(roll)
        let u = u0 * cos(roll) + r0 * sin(roll)
        return (r, u, f)
    }

    /// Spoken heading, e.g. "facing behind you, looking up".
    public var spokenHeading: String {
        let deg = Int((Self.wrap(yaw) * 180 / .pi).rounded())
        let face: String
        switch deg {
        case -30...30: face = "facing ahead"
        case 31...140: face = "facing right"
        case -140 ... -31: face = "facing left"
        default: face = "facing behind you"
        }
        let pd = Int(((pitch - Self.basePitch) * 180 / .pi).rounded())
        let look = pd > 25 ? ", looking up" : (pd < -25 ? ", looking down" : "")
        return face + look
    }
}
#endif
