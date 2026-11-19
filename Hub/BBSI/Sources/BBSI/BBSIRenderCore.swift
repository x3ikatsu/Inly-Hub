import Foundation
import Metal
import QuartzCore
import simd

/// One frame to draw: a (possibly interpolated) sim state plus look inputs.
public nonisolated struct BBSIFrame: Sendable {
    public var state: BBSIState
    public var time: Double
    public var params: BBSIParams
    public var enhanced: Bool
    public var unravel: Float
    public var reduceMotion: Bool
    public var reduceFlashing: Bool
    public var living: LivingArtLook.Uniforms

    public init(state: BBSIState, time: Double, params: BBSIParams, enhanced: Bool = false, unravel: Float = 0, reduceMotion: Bool = false, reduceFlashing: Bool = false, living: LivingArtLook.Uniforms = .idle) {
        self.state = state
        self.time = time
        self.params = params
        self.enhanced = enhanced
        self.unravel = unravel
        self.reduceMotion = reduceMotion
        self.reduceFlashing = reduceFlashing
        self.living = living
    }
}

/// Look curves. Pure functions of sim time and state, so they rewind exactly.
public nonisolated enum BBSILook {
    static func smooth(_ a: Float, _ b: Float, _ x: Float) -> Float {
        let t = min(max((x - a) / (b - a), 0), 1)
        return t * t * (3 - 2 * t)
    }

    public static func breath(_ t: Double, _ p: BBSIParams) -> Float {
        Float(0.5 - 0.5 * cos(2 * Double.pi * t / Double(p.breathPeriod)))
    }

    public static func markReveal(_ t: Double, _ p: BBSIParams) -> Float {
        let base = smooth(p.markAt, p.markAt + 60, Float(t))
        let swell = 0.7 + 0.3 * Float(sin(2 * Double.pi * t / Double(p.breathPeriod * 3)))
        return base * swell * 0.5
    }

    public static func pulse(_ t: Double, _ p: BBSIParams) -> Float {
        let beat = t * Double(p.bpm) / 60
        let x = Float(beat - floor(beat))
        func bump(_ c: Float, _ w: Float) -> Float {
            let d = abs(x - c)
            return d < w ? 0.5 + 0.5 * cos(Float.pi * d / w) : 0
        }
        return bump(0.08, 0.07) + 0.6 * bump(0.30, 0.06)
    }

    /// Soft lightning envelope: slow rise, one decay, at most one strike per
    /// 4 s (sim guarantee). Reduce flashing dims it to 20% with a 0.6 s rise.
    public static func flash(_ s: BBSIState, time t: Double, reduceFlashing: Bool) -> Float {
        let dt = Float(t - Double(s.boltStep) / Double(BBSISim.stepRate))
        guard dt >= 0, dt < 4 else { return 0 }
        let rise: Float = reduceFlashing ? 0.6 : 0.18
        let env = (1 - exp(-dt / rise)) * exp(-dt / 1.0)
        return env * s.boltPower * (reduceFlashing ? 0.2 : 1)
    }

    /// Sun (day) or moon (night) placement from the local hour.
    static func sky(hour: Float) -> SIMD4<Float> {
        let a = (hour - 6) / 12 * Float.pi
        let sunElev = sin(a)
        let day = smooth(-0.12, 0.22, sunElev)
        let elev = sunElev >= 0 ? sunElev : -sunElev
        let ang = sunElev >= 0 ? a : a + Float.pi
        let x = 0.5 - 0.36 * cos(ang)
        let y: Float = 0.70 - max(elev, 0.02) * 0.52
        return SIMD4(x, y, elev, day)
    }

    static func pack(_ f: BBSIFrame, width: Float, height: Float) -> [SIMD4<Float>] {
        let p = f.params
        let s = f.state
        let t = f.time
        var u = [SIMD4<Float>](repeating: .zero, count: 11)
        u[0] = SIMD4(width, height, Float(t), f.enhanced ? 1 : 0)
        u[1] = SIMD4(s.coverNear, s.coverFar, s.tower, s.dark)
        u[2] = SIMD4(s.rain, s.haze, s.shafts, min(s.wind, 1.2))
        u[3] = SIMD4(s.windOff.x, s.windOff.y, s.windAngle, f.reduceMotion ? 1 : 0)
        let reduce = f.reduceFlashing || f.reduceMotion
        u[4] = SIMD4(s.boltPos.x, s.boltPos.y, flash(s, time: t, reduceFlashing: reduce), reduce ? 1 : 0)
        u[5] = sky(hour: s.hour)
        u[6] = SIMD4(p.grain, f.unravel, markReveal(t, p), f.reduceMotion ? 0.6 : breath(t, p))
        u[7] = SIMD4(p.offsetA, p.offsetB, p.cloudScale, p.season)
        let live = f.living
        u[8] = SIMD4(live.zoom, live.intensity, live.act, live.inkTime)
        u[9] = SIMD4(live.zoomFrom, live.fade, live.paused ? 1 : 0, live.focusY)
        u[10] = SIMD4(live.focusX, live.glitch, live.glitchSeed, live.flash)
        return u
    }
}

/// Device tiers. iPhone 14 (A15, no Apple Intelligence) gets 30 fps and a
/// smaller field; Pro (A17+) gets 60 fps. Thermal pressure steps both down.
public nonisolated struct BBSIQuality: Equatable, Sendable {
    public var fps: Int
    /// Scene field resolution as a fraction of the drawable.
    public var sceneScale: Float
    public var drawableScale: Float

    public static func pick(pro: Bool, enhanced: Bool, thermal: ProcessInfo.ThermalState) -> BBSIQuality {
        var q = pro
            ? BBSIQuality(fps: 60, sceneScale: enhanced ? 0.66 : 0.5, drawableScale: 2)
            : BBSIQuality(fps: 30, sceneScale: enhanced ? 0.6 : 0.42, drawableScale: 2)
        switch thermal {
        case .serious:
            q.fps = 30
            q.sceneScale *= 0.75
        case .critical:
            q.fps = 30
            q.sceneScale *= 0.5
            q.drawableScale = 1.5
        default:
            break
        }
        return q
    }

    /// A17 Pro and newer report Apple GPU family 9. The simulator does not
    /// expose real families, so there the simulated model name decides.
    public static func isPro(_ device: MTLDevice) -> Bool {
        #if targetEnvironment(simulator)
        let name = ProcessInfo.processInfo.environment["SIMULATOR_DEVICE_NAME"] ?? ""
        return name.contains("Pro")
        #else
        return device.supportsFamily(.apple9)
        #endif
    }
}

/// GPU side: compiles the shaders once and encodes scene + composite passes.
public final class BBSIGPU {
    let device: MTLDevice
    let queue: MTLCommandQueue
    private var scenePipe: MTLRenderPipelineState?
    private var compositePipes: [MTLPixelFormat.RawValue: MTLRenderPipelineState] = [:]
    private var library: MTLLibrary?
    private var sceneTex: MTLTexture?

    private static var cached: BBSIGPU?
    private static var warming = false
    static var compileMs: Double = 0

    /// Synchronous access (tests, captures). Compiles on first use.
    static var shared: BBSIGPU? {
        if cached == nil { cached = BBSIGPU() }
        return cached
    }

    /// Non-blocking: nil until `warm()` (or `shared`) has compiled the shaders.
    static var ready: BBSIGPU? { cached }

    /// Compile the shaders off the main thread. Call early (e.g. from the
    /// app's MetalWarmup) so the feed's first frame never waits.
    public static func warm() async {
        guard cached == nil, !warming, let d = MTLCreateSystemDefaultDevice(), let q = d.makeCommandQueue() else { return }
        warming = true
        let t0 = CACurrentMediaTime()
        do {
            let lib = try await d.makeLibrary(source: BBSIShaders.source, options: nil)
            if cached == nil { cached = BBSIGPU(device: d, queue: q, library: lib) }
        } catch {
            print("BBSI shader compile failed: \(error)")
        }
        compileMs = (CACurrentMediaTime() - t0) * 1000
        print(String(format: "BBSI shaders ready in %.0f ms", compileMs))
        warming = false
    }

    convenience init?() {
        guard let d = MTLCreateSystemDefaultDevice(), let q = d.makeCommandQueue() else { return nil }
        let t0 = CACurrentMediaTime()
        guard let lib = try? d.makeLibrary(source: BBSIShaders.source, options: nil) else {
            print("BBSI shader compile failed")
            return nil
        }
        Self.compileMs = (CACurrentMediaTime() - t0) * 1000
        self.init(device: d, queue: q, library: lib)
    }

    init(device d: MTLDevice, queue q: MTLCommandQueue, library lib: MTLLibrary) {
        device = d
        queue = q
        library = lib
        scenePipe = makePipe("bbsi_scene", .rgba16Float)
    }

    private func makePipe(_ fn: String, _ fmt: MTLPixelFormat) -> MTLRenderPipelineState? {
        guard let lib = library, let vs = lib.makeFunction(name: "bbsi_vertex"), let fs = lib.makeFunction(name: fn) else { return nil }
        let desc = MTLRenderPipelineDescriptor()
        desc.vertexFunction = vs
        desc.fragmentFunction = fs
        desc.colorAttachments[0].pixelFormat = fmt
        return try? device.makeRenderPipelineState(descriptor: desc)
    }

    private func compositePipe(_ fmt: MTLPixelFormat) -> MTLRenderPipelineState? {
        if let p = compositePipes[fmt.rawValue] { return p }
        let p = makePipe("bbsi_composite", fmt)
        compositePipes[fmt.rawValue] = p
        return p
    }

    private func scene(width: Int, height: Int) -> MTLTexture? {
        if let t = sceneTex, t.width == width, t.height == height { return t }
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: width, height: height, mipmapped: false)
        d.usage = [.renderTarget, .shaderRead]
        d.storageMode = .private
        sceneTex = device.makeTexture(descriptor: d)
        return sceneTex
    }

    /// Encode both passes into `target`.
    func encode(_ frame: BBSIFrame, sceneScale: Float, target: MTLTexture, cmd: MTLCommandBuffer) {
        let tw = target.width, th = target.height
        let sw = max(16, Int(Float(tw) * sceneScale)), sh = max(16, Int(Float(th) * sceneScale))
        guard let scenePipe, let comp = compositePipe(target.pixelFormat), let sceneT = scene(width: sw, height: sh) else { return }
        var u = BBSILook.pack(frame, width: Float(sw), height: Float(sh))
        let bytes = u.count * MemoryLayout<SIMD4<Float>>.stride

        let rp1 = MTLRenderPassDescriptor()
        rp1.colorAttachments[0].texture = sceneT
        rp1.colorAttachments[0].loadAction = .dontCare
        rp1.colorAttachments[0].storeAction = .store
        if let enc = cmd.makeRenderCommandEncoder(descriptor: rp1) {
            enc.setRenderPipelineState(scenePipe)
            u.withUnsafeMutableBytes { enc.setFragmentBytes($0.baseAddress!, length: bytes, index: 0) }
            enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            enc.endEncoding()
        }
        u[0].x = Float(tw)
        u[0].y = Float(th)
        let rp2 = MTLRenderPassDescriptor()
        rp2.colorAttachments[0].texture = target
        rp2.colorAttachments[0].loadAction = .dontCare
        rp2.colorAttachments[0].storeAction = .store
        if let enc = cmd.makeRenderCommandEncoder(descriptor: rp2) {
            enc.setRenderPipelineState(comp)
            u.withUnsafeMutableBytes { enc.setFragmentBytes($0.baseAddress!, length: bytes, index: 0) }
            enc.setFragmentTexture(sceneT, index: 0)
            enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            enc.endEncoding()
        }
    }

    /// Offscreen render for tests, captures and stills. Returns BGRA8 bytes.
    func renderBGRA(_ frame: BBSIFrame, width: Int, height: Int, sceneScale: Float) -> [UInt8] {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        d.usage = [.renderTarget, .shaderRead]
        d.storageMode = .shared
        guard let tex = device.makeTexture(descriptor: d), let cmd = queue.makeCommandBuffer() else { return [] }
        encode(frame, sceneScale: sceneScale, target: tex, cmd: cmd)
        cmd.commit()
        cmd.waitUntilCompleted()
        var out = [UInt8](repeating: 0, count: width * height * 4)
        out.withUnsafeMutableBytes { raw in
            tex.getBytes(raw.baseAddress!, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        }
        return out
    }

    /// GPU time for one frame, ms (perf probe).
    func timeFrame(_ frame: BBSIFrame, width: Int, height: Int, sceneScale: Float) -> Double {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        d.usage = [.renderTarget]
        d.storageMode = .private
        guard let tex = device.makeTexture(descriptor: d), let cmd = queue.makeCommandBuffer() else { return -1 }
        encode(frame, sceneScale: sceneScale, target: tex, cmd: cmd)
        cmd.commit()
        cmd.waitUntilCompleted()
        return (cmd.gpuEndTime - cmd.gpuStartTime) * 1000
    }
}
