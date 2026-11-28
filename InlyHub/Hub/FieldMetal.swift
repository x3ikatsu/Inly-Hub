import MetalKit
import CoreMotion
import os
import simd
import QuartzCore
import SwiftUI

#if !INLY_ADMIN
/// CPU-side physics for the intro field, ported from intro-plate.tsx.
/// Ticked only from the Metal draw loop. Not @Observable.
/// 271028: 16 explicit-Euler substeps (same constants as the web) to stay stable.
/// 271029: same integrator, rewritten with SIMD / SoA / no allocations so a
/// Debug device build can still lock 60 fps on the iPhone 14.
nonisolated final class FieldEngine {
    enum Mode { case orbit, held, free }

    struct SimBody {
        var id: Int
        var shown: Float
        var pos: SIMD3<Float>
        var vel: SIMD3<Float>
        var mass: Float
        var radius: Float
        var axis: Float
        var spinDir: Float
        var phase: Float
        var travel: Float
        var stroke: Float
        var mode: Mode
        var hasMoon: Bool
        var moonAxis: Float
        var moonSpin: Float
        var moonPhase: Float
        var cosInc: Float
        var sinInc: Float
        var cosNode: Float
        var sinNode: Float
        var moonMass: Float
        /// Bound orbital radius around the logo (normalized field units).
        var orbitR: Float
        /// +1 or -1, the direction of the orbit.
        var orbitSign: Float
    }

    struct Hold {
        var on = false
        var id = -1
        var x: Float = 0
        var y: Float = 0
    }

    /// Stroke geometry depends only on canvas size (and the two stroke dirs).
    private struct StrokeGeom {
        var a: SIMD2<Float> = .zero
        var ab: SIMD2<Float> = .zero
        var n: SIMD2<Float> = .zero
        var cx: Float = 0
        var cy: Float = 0
        var span: Float = 1
    }

    /// Fixed-capacity storage: no Array COW, no class wrapping the bodies.
    private var sim = ContiguousArray<SimBody>()
    private var moonScratch = ContiguousArray<SIMD3<Float>>(repeating: .zero, count: 16)
    private var hold = Hold()
    private var lastStep: Float = 0
    private let logoMass: Float = 6
    /// Subtle device tilt, written by the renderer. Zero when Reduce Motion is on.
    private static let windLock = OSAllocatedUnfairLock(initialState: SIMD3<Float>.zero)
    static var wind: SIMD3<Float> {
        get { windLock.withLock { $0 } }
        set { windLock.withLock { $0 = newValue } }
    }
    private var geom0 = StrokeGeom()
    private var geom1 = StrokeGeom()
    private var geomW: Float = 0
    private var geomH: Float = 0
    let seed: Float
    let count: Int

    init() {
        #if DEBUG
        if let forced = Self.debugFloat("inlyFieldSeed") {
            seed = forced
        } else {
            seed = Float.random(in: 1...81)
        }
        if let forced = Self.debugInt("inlyFieldCount") {
            count = min(12, max(4, forced))
        } else {
            count = 4 + Int.random(in: 0..<9)
        }
        #else
        seed = Float.random(in: 1...81)
        count = 4 + Int.random(in: 0..<9)
        #endif
        sim.reserveCapacity(16)
        for i in 0..<count {
            let h2 = hash2(Float(i) + 2.9, seed + 4.2)
            let h3 = hash2(Float(i) + 6.4, seed + 9.1)
            let h4 = hash2(Float(i) + 8.8, seed + 1.6)
            let h5 = hash2(Float(i) + 12.2, seed + 6.4)
            let h6 = hash2(Float(i) + 15.1, seed + 3.3)
            let girth = 0.08 + pow(h6, 0.65) * 0.92
            let radius = 0.014 + girth * 0.018
            let axis = 0.03 + pow(h2, 0.75) * 0.08
            let spin = sqrt(0.008 / max(axis * axis * axis, 1e-4)) * 0.045
            let dir: Float = h5 < 0.4 ? -1 : 1
            let inc = 0.45 + h5 * 0.6
            let node = hash2(Float(i) + 4.4, seed + 2.2) * 6.28318
            let mass = pow(radius / 0.02, 3)
            let moonAxis = radius * (2.1 + hash2(Float(i) + 4.4, seed + 2.2) * 1.0)
            var body = SimBody(
                id: i,
                shown: 1,
                pos: .zero,
                vel: .zero,
                mass: mass,
                radius: radius,
                axis: axis,
                spinDir: spin * dir,
                phase: h4 * 6.28318,
                travel: 0.14 + h6 * 0.72,
                stroke: h3 > 0.5 ? 1 : 0,
                mode: .orbit,
                hasMoon: hash2(Float(i) + 3.3, seed + 11) <= 0.36,
                moonAxis: moonAxis,
                moonSpin: sqrt(mass / max(pow(moonAxis, 3), 1e-6)) * 0.15,
                moonPhase: h4 * 1.7,
                cosInc: cos(inc),
                sinInc: sin(inc),
                cosNode: cos(node),
                sinNode: sin(node),
                moonMass: mass * 0.08,
                orbitR: 0.2,
                orbitSign: dir
            )
            // Web also starts on a 400x800 home, then steps against the real canvas size.
            refreshGeom(w: 400, h: 800)
            let place = home(body, time: 0)
            let ahead = home(body, time: 0.016)
            body.pos = place
            // Start on the stroke, then give a circular tangential velocity around the cross
            // so the motes orbit it instead of sitting on it.
            let rxy = max(0.001, simd_length(SIMD2(place.x, place.y)))
            let orbitR = max(0.10, rxy)
            if rxy > 1e-4 {
                body.pos.x *= orbitR / rxy
                body.pos.y *= orbitR / rxy
            }
            body.orbitR = orbitR
            body.orbitSign = dir
            let vCirc = Self.circularSpeed(radius: orbitR)
            let tx = -body.pos.y / orbitR * dir
            let ty = body.pos.x / orbitR * dir
            let zOff = (ahead.z - place.z) / 0.016
            body.vel = SIMD3(tx * vCirc, ty * vCirc, zOff)
            sim.append(body)
        }
        geomW = 0
        geomH = 0
    }

    func step(time: Float, w: Float, h: Float) {
        // Same dt clamp as the web (`time - lastStep || 0.016`, max 0.033).
        let raw = lastStep == 0 ? Float(0) : time - lastStep
        let frameDt = min(0.033, max(0.001, raw == 0 ? 0.016 : raw))
        lastStep = time
        if w != geomW || h != geomH { refreshGeom(w: w, h: h) }
        if hold.on, let i = sim.firstIndex(where: { $0.id == hold.id }) {
            let scale = 1.15 / (1.15 + sim[i].pos.z)
            let span = min(w, h)
            let nx = (hold.x - w * 0.5) / (span * scale)
            let ny = (hold.y - h * 0.5) / (span * scale)
            sim[i].mode = .held
            sim[i].vel = SIMD3((nx - sim[i].pos.x) / frameDt, (ny - sim[i].pos.y) / frameDt, 0)
            sim[i].pos.x = nx
            sim[i].pos.y = ny
        }
        // 16 substeps, same constants and Euler as 271028. The work is just cheaper.
        integrate(time: time, frameDt: frameDt)
    }

    @_optimize(speed)
    private func integrate(time: Float, frameDt: Float) {
        let substeps = 16
        let dt = frameDt / Float(substeps)
        let holdId = hold.on ? hold.id : -1
        let g0 = geom0
        let g1 = geom1
        let logoMass = self.logoMass
        if moonScratch.count < sim.count {
            moonScratch = ContiguousArray<SIMD3<Float>>(repeating: .zero, count: sim.count)
        }
        moonScratch.withUnsafeMutableBufferPointer { moonBuf in
        sim.withUnsafeMutableBufferPointer { buf in
            let n = buf.count
            guard n > 0, let p = buf.baseAddress, let moonPos = moonBuf.baseAddress else { return }
            // Moons are rebuilt once per substep into the reused scratch buffer.
            for s in 0..<substeps {
                let subTime = time - frameDt + dt * Float(s + 1)
                for j in 0..<n {
                    if j < moonBuf.count, p[j].hasMoon {
                        moonPos[j] = Self.moonPosition(p[j], time: subTime)
                    }
                }
                for i in 0..<n {
                    if p[i].id == holdId { continue }
                    var f = Self.pull(origin: .zero, mass: logoMass, at: p[i].pos)
                    for j in 0..<n where j != i {
                        f += Self.pull(origin: p[j].pos, mass: p[j].mass, at: p[i].pos)
                        if p[j].hasMoon {
                            f += Self.pull(origin: moonPos[j], mass: p[j].moonMass, at: p[i].pos)
                        }
                    }
                    let place = Self.home(p[i], time: subTime, g0: g0, g1: g1)
                    let ahead = Self.home(p[i], time: subTime + 0.016, g0: g0, g1: g1)
                    let hv = (ahead - place) / 0.016
                    let d = place - p[i].pos
                    if p[i].mode == .free {
                        let off = simd_length(d)
                        let speed = simd_length(p[i].vel)
                        if off < 0.08, speed < 0.35 { p[i].mode = .orbit }
                    }
                    if p[i].mode == .orbit {
                        f += FieldEngine.wind
                    }
                    p[i].vel += f * dt
                    p[i].pos += p[i].vel * dt
                    p[i].pos.z = min(1.4, max(-1.08, p[i].pos.z))
                    if p[i].mode == .orbit, p[i].id != holdId {
                        Self.correctOrbit(&p[i], dt: dt)
                    }
                }
            }
        }
        }
    }

    @inline(__always)
    private static func pull(origin: SIMD3<Float>, mass: Float, at pos: SIMD3<Float>) -> SIMD3<Float> {
        let d = origin - pos
        let dist = simd_length(d) + 0.04
        return d * ((0.012 * mass) / (dist * dist * dist))
    }

    /// Circular speed for logo gravity: a = 0.072 * r / (r + 0.04)^3, v = sqrt(a * r).
    @inline(__always)
    static func circularSpeed(radius r: Float) -> Float {
        let soft = r + 0.04
        return r * sqrt(0.072 / max(soft * soft * soft, 1e-8))
    }

    /// Keep a bound orbit around the logo: damp radial velocity and ease radius / speed
    /// back toward the target so motes neither spiral in nor fly off.
    @inline(__always)
    private static func correctOrbit(_ body: inout SimBody, dt: Float) {
        let rvec = SIMD2(body.pos.x, body.pos.y)
        let r = simd_length(rvec)
        let target = body.orbitR
        if r < 1e-4 {
            body.pos.x = target
            body.pos.y = 0
            body.vel = SIMD3(0, body.orbitSign * circularSpeed(radius: target), body.vel.z)
            return
        }
        let rhat = rvec / r
        let vxy = SIMD2(body.vel.x, body.vel.y)
        let vRad = simd_dot(vxy, rhat)
        var vTan = vxy - rhat * vRad
        var tanLen = simd_length(vTan)
        if tanLen < 1e-5 {
            vTan = SIMD2(-rhat.y, rhat.x) * body.orbitSign
            tanLen = 1
        }
        let tHat = vTan / tanLen
        let blend = min(1, 3 * dt)
        let newR = r + (target - r) * blend
        body.pos.x = rhat.x * newR
        body.pos.y = rhat.y * newR
        let need = circularSpeed(radius: newR)
        let newTan = tanLen + (need - tanLen) * blend
        let newRad = vRad * (1 - min(1, 2.5 * dt))
        body.vel.x = tHat.x * newTan + rhat.x * newRad
        body.vel.y = tHat.y * newTan + rhat.y * newRad
    }

    @inline(__always)
    private static func home(_ body: SimBody, time: Float, g0: StrokeGeom, g1: StrokeGeom) -> SIMD3<Float> {
        let g = body.stroke != 0 ? g1 : g0
        let ang = body.phase + time * body.spinDir
        let c = cos(ang)
        let s = sin(ang)
        let on = g.a + g.ab * body.travel
        let orbit = c * body.axis
        return SIMD3(
            (on.x - g.cx) / g.span + g.n.x * orbit,
            (on.y - g.cy) / g.span + g.n.y * orbit,
            s * body.axis
        )
    }

    private func home(_ body: SimBody, time: Float) -> SIMD3<Float> {
        Self.home(body, time: time, g0: geom0, g1: geom1)
    }

    @inline(__always)
    private static func moonPosition(_ body: SimBody, time: Float) -> SIMD3<Float> {
        let ang = body.moonPhase + time * body.moonSpin
        let ca = cos(ang)
        let sa = sin(ang)
        return body.pos + SIMD3(
            (ca * body.cosNode - sa * body.cosInc * body.sinNode) * body.moonAxis,
            (ca * body.sinNode + sa * body.cosInc * body.cosNode) * body.moonAxis,
            sa * body.sinInc * body.moonAxis
        )
    }

    private func refreshGeom(w: Float, h: Float) {
        geomW = w
        geomH = h
        geom0 = Self.makeGeom(dirx: 0, diry: 1, w: w, h: h)
        geom1 = Self.makeGeom(dirx: cos(0.733), diry: sin(0.733), w: w, h: h)
    }

    private static func makeGeom(dirx: Float, diry: Float, w: Float, h: Float) -> StrokeGeom {
        let span = min(w, h)
        let cx = w * 0.5
        let cy = h * 0.5
        var tx: Float = 1e6
        var ty: Float = 1e6
        if abs(dirx) > 1e-4 { tx = (dirx > 0 ? w - cx : -cx) / dirx }
        if abs(diry) > 1e-4 { ty = (diry > 0 ? h - cy : -cy) / diry }
        let len = min(tx, ty) * 1.04
        let a = SIMD2(cx - dirx * len, cy - diry * len)
        let b = SIMD2(cx + dirx * len, cy + diry * len)
        let ab = b - a
        let mag = max(simd_length(ab), 1)
        let n = SIMD2(-ab.y / mag, ab.x / mag)
        return StrokeGeom(a: a, ab: ab, n: n, cx: cx, cy: cy, span: span)
    }

    func grab(at px: Float, py: Float, w: Float, h: Float, dpr: Float) {
        var best = -1
        var bestD: Float = 1e9
        for body in sim {
            let spot = project(body, w: w, h: h)
            let d = hypot(spot.x - px, spot.y - py)
            if d < spot.rad + 28 * dpr, d < bestD {
                best = body.id
                bestD = d
            }
        }
        guard best >= 0 else { return }
        hold.on = true
        hold.id = best
        hold.x = px
        hold.y = py
    }

    func move(to px: Float, py: Float) {
        guard hold.on else { return }
        hold.x = px
        hold.y = py
    }

    func release() {
        if hold.on, let i = sim.firstIndex(where: { $0.id == hold.id }) {
            let speed = simd_length(sim[i].vel)
            sim[i].mode = speed > 0.9 ? .free : .orbit
        }
        hold.on = false
        hold.id = -1
    }

    func pack(time: Float) -> (count: Int32, bodies: [SIMD4<Float>], shown: [Float]) {
        var draw: [(x: Float, y: Float, z: Float, radius: Float, shown: Float)] = []
        draw.reserveCapacity(16)
        for body in sim {
            draw.append((body.pos.x, body.pos.y, body.pos.z, body.radius, body.shown))
            if body.hasMoon {
                let moon = Self.moonPosition(body, time: time)
                draw.append((moon.x, moon.y, moon.z, body.radius * 0.32, 1))
            }
        }
        draw.sort { $0.z > $1.z }
        let n = min(16, draw.count)
        var packed = Array(repeating: SIMD4<Float>(repeating: 0), count: 16)
        var shown = Array(repeating: Float(0), count: 16)
        for i in 0..<n {
            packed[i] = SIMD4(draw[i].x, draw[i].y, draw[i].z, draw[i].radius)
            shown[i] = draw[i].shown
        }
        return (Int32(n), packed, shown)
    }

    private func project(_ body: SimBody, w: Float, h: Float) -> (x: Float, y: Float, rad: Float) {
        let span = min(w, h)
        let scale = 1.15 / (1.15 + body.pos.z)
        return (
            w * 0.5 + body.pos.x * span * scale,
            h * 0.5 + body.pos.y * span * scale,
            body.radius * span * scale
        )
    }

    #if DEBUG
    private static func debugFloat(_ key: String) -> Float? {
        let d = UserDefaults.standard
        if let n = d.object(forKey: key) as? NSNumber { return n.floatValue }
        if let s = d.string(forKey: key), let v = Float(s) { return v }
        return nil
    }

    private static func debugInt(_ key: String) -> Int? {
        let d = UserDefaults.standard
        if let n = d.object(forKey: key) as? NSNumber { return n.intValue }
        if let s = d.string(forKey: key), let v = Int(s) { return v }
        return nil
    }
    #endif

    private func hash2(_ x: Float, _ y: Float) -> Float {
        var px = x * 0.1031
        var py = y * 0.1031
        var pz = x * 0.1031
        px -= floor(px)
        py -= floor(py)
        pz -= floor(pz)
        let dot = px * (py + 33.33) + py * (pz + 33.33) + pz * (px + 33.33)
        px += dot
        py += dot
        pz += dot
        return (px + py) * pz - floor((px + py) * pz)
    }
}

/// Packed to match FieldShaders.metal FieldUniforms exactly (352 bytes).
/// Hand-written offsets so Swift tuple layout cannot zero-out body x/y/radius.
enum FieldUniformPack {
    static let byteCount = 352

    static func write(
        to ptr: UnsafeMutableRawPointer,
        length: Int,
        res: SIMD2<Float>,
        time: Float,
        star: Float,
        count: Int32,
        bodies: [SIMD4<Float>],
        shown: [Float]
    ) -> Bool {
        guard length >= byteCount else { return false }
        func put<T>(_ value: T, _ offset: Int) {
            guard offset + MemoryLayout<T>.size <= length else { return }
            ptr.storeBytes(of: value, toByteOffset: offset, as: T.self)
        }
        put(res.x, 0)
        put(res.y, 4)
        put(time, 8)
        put(star, 12)
        put(Float(count), 16)
        put(Float(0), 20)
        put(Float(0), 24)
        put(Float(0), 28)
        for i in 0..<16 {
            let b = i < bodies.count ? bodies[i] : .zero
            let o = 32 + i * 16
            put(b.x, o)
            put(b.y, o + 4)
            put(b.z, o + 8)
            put(b.w, o + 12)
        }
        for i in 0..<16 {
            put(i < shown.count ? shown[i] : Float(0), 288 + i * 4)
        }
        return true
    }
}
#endif

/// Wall-clock frame times from Metal draw loops, for the compare note.
nonisolated enum FrameTimer: Sendable {
    private struct State: Sendable {
        var field: [Double] = []
        var fieldStep: [Double] = []
        var fieldGpu: [Double] = []
        var bloodbook: [Double] = []
        var warmup: Int = 0
    }
    private static let box = OSAllocatedUnfairLock(initialState: State())

    nonisolated static func record(field interval: Double, step: Double, gpu: Double) {
        let n = box.withLock { state -> Int in
            // Skip the first second (launch / pipeline fill) so p95 is the locked rate.
            state.warmup += 1
            if state.warmup <= 60 || interval <= 0 { return 0 }
            state.field.append(interval)
            state.fieldStep.append(step)
            state.fieldGpu.append(gpu)
            if state.field.count > 240 {
                let drop = state.field.count - 240
                state.field.removeFirst(drop)
                state.fieldStep.removeFirst(min(drop, state.fieldStep.count))
                state.fieldGpu.removeFirst(min(drop, state.fieldGpu.count))
            }
            return state.field.count
        }
        if n == 90 || n == 180 { write() }
    }

    nonisolated static func record(field ms: Double) {
        record(field: ms, step: 0, gpu: ms)
    }

    nonisolated static func record(bloodbook ms: Double) {
        let n = box.withLock { state -> Int in
            state.bloodbook.append(ms)
            if state.bloodbook.count > 240 { state.bloodbook.removeFirst(state.bloodbook.count - 240) }
            return state.bloodbook.count
        }
        if n == 90 || n == 180 { write() }
    }

    nonisolated static func write() {
        let text = summary()
        guard let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
        try? text.write(to: dir.appendingPathComponent("frame-time.txt"), atomically: true, encoding: .utf8)
    }

    nonisolated static func summary() -> String {
        box.withLock { state in
            func line(_ name: String, _ samples: [Double]) -> String {
                guard !samples.isEmpty else { return "\(name): no samples yet" }
                let avg = samples.reduce(0, +) / Double(samples.count)
                let worst = samples.max() ?? 0
                let p95 = samples.sorted()[Int(Double(samples.count - 1) * 0.95)]
                let lo = samples.min() ?? 0
                return String(
                    format: "%@: n=%d avg=%.2f ms p95=%.2f ms min=%.2f ms worst=%.2f ms (60 fps = 16.67 ms)",
                    name, samples.count, avg, p95, lo, worst
                )
            }
            return [
                line("Home field (Metal) interval", state.field),
                line("Home field step", state.fieldStep),
                line("Home field gpu", state.fieldGpu),
                line("Bloodbook dream (Metal)", state.bloodbook)
            ].joined(separator: "\n")
        }
    }
}

#if !INLY_ADMIN
struct IntroFieldView: View {
    var body: some View {
        FieldMetalView()
            .background(Color.black)
            .ignoresSafeArea()
    }
}

/// Renders at 2x (web dpr cap) and upscales to the panel.
final class FieldMTKView: MTKView {
    override init(frame frameRect: CGRect, device: (any MTLDevice)?) {
        super.init(frame: frameRect, device: device)
        watchLife()
    }

    required init(coder: NSCoder) {
        super.init(coder: coder)
        watchLife()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    private func watchLife() {
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(enterBackground), name: UIApplication.didEnterBackgroundNotification, object: nil)
        center.addObserver(self, selector: #selector(enterForeground), name: UIApplication.willEnterForegroundNotification, object: nil)
    }

    @objc private func enterBackground() { isPaused = true }

    @objc private func enterForeground() { syncPaused() }

    func syncPaused() {
        let active = window != nil && !isHidden && UIApplication.shared.applicationState != .background
        isPaused = !active
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        applyScale()
        syncPaused()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        applyScale()
    }

    func applyScale() {
        // Web caps devicePixelRatio at 2. Render at 2x and let the layer
        // upscale into the 3x panel (do not leave a 2x drawable unscaled).
        let s: CGFloat = 2
        autoResizeDrawable = false
        contentScaleFactor = s
        let w = bounds.width * s
        let h = bounds.height * s
        if w > 1, h > 1, abs(drawableSize.width - w) > 0.5 || abs(drawableSize.height - h) > 0.5 {
            drawableSize = CGSize(width: w, height: h)
        }
        isOpaque = true
        layer.isOpaque = true
        layer.magnificationFilter = .linear
        layer.minificationFilter = .linear
        backgroundColor = .black
        enableSetNeedsDisplay = false
        preferredFramesPerSecond = 60
        syncPaused()
    }
}

struct FieldMetalView: UIViewRepresentable {
    func makeCoordinator() -> FieldRenderer { FieldRenderer() }

    func makeUIView(context: Context) -> FieldMTKView {
        let view = FieldMTKView()
        context.coordinator.attach(view)
        let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(FieldRenderer.pan(_:)))
        pan.maximumNumberOfTouches = 1
        view.addGestureRecognizer(pan)
        return view
    }

    func updateUIView(_ uiView: FieldMTKView, context: Context) {
        uiView.applyScale()
    }
}

nonisolated final class FieldRenderer: NSObject, MTKViewDelegate {
    let engine = FieldEngine()
    private var device: MTLDevice?
    private var queue: MTLCommandQueue?
    private var pipeline: MTLRenderPipelineState?
    private var uniformBuffer: MTLBuffer?
    private var started: CFTimeInterval = CACurrentMediaTime()
    private var lastDraw: CFTimeInterval = 0
    private var didLog = false
    private var motion: CMMotionManager?

    func attach(_ view: MTKView) {
        guard let device = MTLCreateSystemDefaultDevice() else { return }
        self.device = device
        queue = device.makeCommandQueue()
        // 256-byte aligned shared buffer; setFragmentBytes can be misaligned on device.
        uniformBuffer = device.makeBuffer(length: 512, options: .storageModeShared)
        view.device = device
        view.delegate = self
        view.colorPixelFormat = .bgra8Unorm
        view.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        view.isOpaque = true
        view.layer.isOpaque = true
        view.backgroundColor = .black
        view.isPaused = false
        view.enableSetNeedsDisplay = false
        view.preferredFramesPerSecond = 60
        view.framebufferOnly = true
        (view.layer as? CAMetalLayer)?.maximumDrawableCount = 3
        view.isMultipleTouchEnabled = false
        view.autoResizeDrawable = false
        if let field = view as? FieldMTKView { field.applyScale() }
        startTilt()
        if let warm = MetalWarmup.fieldPipeline() {
            self.device = warm.device
            if queue == nil { queue = warm.queue }
            pipeline = warm.pipeline
            view.device = warm.device
        } else if let library = loadLibrary(device, resource: "FieldShaders"),
           let vs = library.makeFunction(name: "field_vertex"),
           let fs = library.makeFunction(name: "field_fragment") {
            let desc = MTLRenderPipelineDescriptor()
            desc.vertexFunction = vs
            desc.fragmentFunction = fs
            desc.colorAttachments[0].pixelFormat = view.colorPixelFormat
            desc.colorAttachments[0].isBlendingEnabled = false
            do {
                pipeline = try device.makeRenderPipelineState(descriptor: desc)
            } catch {
                #if DEBUG
                print("Inly: field pipeline failed \(error)")
                #endif
            }
        } else {
            #if DEBUG
            print("Inly: field shader functions missing")
            #endif
        }
    }

    private func loadLibrary(_ device: MTLDevice, resource: String) -> MTLLibrary? {
        let url = Bundle.main.url(forResource: resource, withExtension: "metal.txt")
            ?? Bundle.main.url(forResource: resource, withExtension: "txt")
        guard let url else {
            #if DEBUG
            print("Inly: missing shader resource \(resource)")
            #endif
            return nil
        }
        do {
            let source = try String(contentsOf: url, encoding: .utf8)
            return try device.makeLibrary(source: source, options: nil)
        } catch {
            #if DEBUG
            print("Inly: shader compile failed \(resource): \(error)")
            #endif
            if let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first {
                try? "compile failed \(resource): \(error)".write(
                    to: dir.appendingPathComponent("field-debug.txt"),
                    atomically: true,
                    encoding: .utf8
                )
            }
            return nil
        }
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        // Step first so the 16-substep integrate overlaps the previous
        // frame's GPU work and does not hold a drawable while running.
        let now = CACurrentMediaTime()
        let interval = lastDraw == 0 ? 0 : (now - lastDraw) * 1000
        lastDraw = now
        let w = Float(view.drawableSize.width)
        let h = Float(view.drawableSize.height)
        guard w > 1, h > 1 else { return }
        let time = Float(now - started)
        let tStep = CACurrentMediaTime()
        engine.step(time: time, w: w, h: h)
        let pack = engine.pack(time: time)
        let stepMs = (CACurrentMediaTime() - tStep) * 1000
        if !didLog {
            didLog = true
            LaunchClock.mark("field first draw")
            Self.writeDebug(w: w, h: h, scale: Float(view.contentScaleFactor), pack: pack)
        }
        guard let pipeline, let queue,
              let ubo = uniformBuffer,
              let drawable = view.currentDrawable,
              let rpd = view.currentRenderPassDescriptor,
              let cmd = queue.makeCommandBuffer(),
              let enc = cmd.makeRenderCommandEncoder(descriptor: rpd)
        else { return }
        let tEnc = CACurrentMediaTime()
        guard FieldUniformPack.write(
            to: ubo.contents(),
            length: ubo.length,
            res: SIMD2(w, h),
            time: time,
            star: 0.4,
            count: pack.count,
            bodies: pack.bodies,
            shown: pack.shown
        ) else { return }
        enc.setRenderPipelineState(pipeline)
        enc.setFragmentBuffer(ubo, offset: 0, index: 0)
        enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        enc.endEncoding()
        cmd.present(drawable)
        cmd.addCompletedHandler { _ in
            let gpuMs = (CACurrentMediaTime() - tEnc) * 1000
            FrameTimer.record(field: interval, step: stepMs, gpu: gpuMs)
        }
        cmd.commit()
    }


    private func startTilt() {
        guard !UIAccessibility.isReduceMotionEnabled else {
            FieldEngine.wind = .zero
            return
        }
        let motion = CMMotionManager()
        guard motion.isAccelerometerAvailable else { return }
        motion.accelerometerUpdateInterval = 1.0 / 30.0
        motion.startAccelerometerUpdates(to: OperationQueue.main) { data, _ in
            guard let a = data?.acceleration else { return }
            // Device y is up in portrait; field y is down in NDC, so flip.
            let x = Float(max(-1, min(1, a.x))) * 0.06
            let y = Float(max(-1, min(1, -a.y))) * 0.06
            FieldEngine.wind = SIMD3(x, y, 0)
        }
        self.motion = motion
    }

    @objc func pan(_ g: UIPanGestureRecognizer) {
        guard let view = g.view as? MTKView else { return }
        let loc = g.location(in: view)
        let scale = view.contentScaleFactor
        // WebGL pixels: origin bottom-left.
        let px = Float(loc.x * scale)
        let py = Float(view.drawableSize.height) - Float(loc.y * scale)
        let w = Float(view.drawableSize.width)
        let h = Float(view.drawableSize.height)
        let dpr = Float(min(2, scale))
        switch g.state {
        case .began:
            engine.grab(at: px, py: py, w: w, h: h, dpr: dpr)
        case .changed:
            engine.move(to: px, py: py)
        default:
            engine.release()
        }
    }
}

extension FieldRenderer {
    nonisolated static func writeDebug(w: Float, h: Float, scale: Float, pack: (count: Int32, bodies: [SIMD4<Float>], shown: [Float])) {
        var lines = [
            "drawable \(w)x\(h) scale=\(scale) count=\(pack.count)"
        ]
        for i in 0..<min(Int(pack.count), pack.bodies.count) {
            let b = pack.bodies[i]
            lines.append(String(format: "body[%d] xy=(%.4f, %.4f) z=%.4f r=%.4f shown=%.2f", i, b.x, b.y, b.z, b.w, i < pack.shown.count ? pack.shown[i] : 0))
        }
        let text = lines.joined(separator: "\n")
        #if DEBUG
        if let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first {
            try? text.write(to: dir.appendingPathComponent("field-debug.txt"), atomically: true, encoding: .utf8)
        }
        print("Inly field: \(text)")
        #endif
    }
}
#endif
