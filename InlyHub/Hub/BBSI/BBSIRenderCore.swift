import Foundation
import Metal
import QuartzCore
import simd
#if !INLY_ADMIN && canImport(MetalFX)
import MetalFX
#endif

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
    /// Realism pass (public): the hunt's world flash, amp * (0.5 - 0.5 cos), lifted inside the one-red grade.
    public var huntFlash: Float = 0
    /// Realism step 4 (public): your body (presence, sway x, sway y, breath) and Zoey's slot (direction, distance m).
    public var body: SIMD4<Float> = .zero
    public var zoey: SIMD4<Float> = .zero
    /// House of H3r (public): Zoey's affection (from Your Sessions, on device), her head tilt, head turn (rad) and
    /// how wrong she is; then the light's exposure bias (stops, the long dark holds), the mist's own wander (km)
    /// and a rain gust. Neutral defaults keep every other caller unchanged.
    public var h3r: SIMD4<Float> = SIMD4(0.5, 0, 0, 0)
    public var h3r2: SIMD4<Float> = .zero
    /// Lamps (public): the dark-hold amount (0 = steady lamps), the flicker pulse (0 dark ... 1 lit) and the pulse
    /// index (which lamps catch which pulse). Neutral defaults: every lamp steady.
    public var lamps: SIMD4<Float> = SIMD4(0, 1, 0, 0)
    /// Camera unease: scales the film drift (0 under Reduce Motion, where the engine passes 0 anyway).
    public var driftScale: Float = 1
    /// Bloodbook world flora (BBSIFlora): open book direction + bloom (dir.xyz, bloom 0...1), and
    /// flora controls (zoeyLilyBloom 0...1, zoeyLilyScale, bookLilyScale, grassEnabled).
    public var book: SIMD4<Float> = .zero
    public var flora: SIMD4<Float> = SIMD4(0, 1, 1, 1)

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

#if !INLY_ADMIN
public nonisolated extension BBSIFrame {
    /// House of H3r: the storm Zoey makes from her affection (BBSIAffection.world): darker, hazier (denser fog),
    /// wetter and more closed-in when she is cold; a rain gust on top. Shared by the engine and the Mac harness.
    mutating func applyAffectionWorld(_ w: BBSIAffectionWorld, gust: Float) {
        var wx = state.wx
        wx[0] = min(max(wx[0] + w.cover, 0), 1)
        wx[1] = min(max(wx[1] + w.cover, 0), 1)
        wx[3] = min(max(wx[3] + w.dark, 0), 1)
        wx[4] = min(max(wx[4] + w.rain + 0.18 * gust * max(wx[4], 0.15), 0), 1)
        wx[5] = min(max(wx[5] + w.haze, 0), 1)
        state.wx = wx
    }
}
#endif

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
        #if !INLY_ADMIN
        BBSIDimension.apply(&u, frame: f)
        #endif
        return u
    }
}

/// Device tiers. iPhone 14 (A15) gets 30 fps and a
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
    #if !INLY_ADMIN
    // Public volumetric sky (BBSIVolumetric): noise, ping-pong history, frame counter, steps.
    private var volPipe: MTLRenderPipelineState?
    private var volTex: BBSIVolumetric.Textures?
    private var history: [MTLTexture] = []
    private var historyIndex = 0
    private var historyFrames = 0
    private var volFrame: UInt32 = 0
    var volSteps = BBSIVolumetric.Steps(view: 28, light: 4, shaft: 10)
    /// Forget accumulated frames (stills, tests, a new sky).
    func resetHistory() { historyFrames = 0; meterFrames = 0 }
    // Realism pass (BBSIFilm): the 1x1 exposure meter (ping-pong), the frame clock it adapts with, and MetalFX.
    private var meterPipe: MTLRenderPipelineState?
    private var meters: [MTLTexture] = []
    private var meterIndex = 0
    private var meterFrames = 0
    private var lastFrameTime: Double?
    /// MetalFX spatial upscaling of the scene field (2x per axis, capped at the drawable). Off where unsupported.
    var useMetalFX = true
    /// Ground reflections: 0 full, 0.5 cheap (the lowest perf tier: no traced forms, no glossy blur), 1 off (DEBUG A/B).
    var groundReflLevel: Float = 0
    private var upTex: MTLTexture?
    #if canImport(MetalFX)
    private var scaler: MTLFXSpatialScaler?
    #endif
    private var scalerKey: [Int] = []
    // Realism step 3 (BBSIAtmos): froxel fog compute passes and their volumes (inject, integrated).
    private var froxInject: MTLComputePipelineState?
    private var froxIntegrate: MTLComputePipelineState?
    private var froxTex: [MTLTexture] = []
    /// Froxel fog and 3D rain on/off (captures, tests, perf probes).
    var useAtmos = true
    // Realism step 4 (BBSIFigures): the figure pass and its target.
    private var figPipe: MTLRenderPipelineState?
    private var figTex: MTLTexture?
    // Sky IBL (BBSIIBL): env cube (mipped, pre-filtered by level) + irradiance cube, refreshed cheaply.
    private var iblEnvPipe: MTLComputePipelineState?
    private var iblIrrPipe: MTLComputePipelineState?
    private var iblEnv: MTLTexture?
    private var iblIrr: MTLTexture?
    private var iblSince = Int.max
    private var iblLastFlash: Float = -1
    private var iblLastCam = SIMD3<Float>(repeating: 1e9)
    /// Sky IBL on/off (captures, tests, perf probes).
    var useIBL = true
    // Temporal froxel reuse: last frame's camera (right, up, forward, position; lens/aspect/horizon/parity).
    private var froxPrevCam: [SIMD4<Float>]?
    private var froxIndex = 0
    private var froxParity: Float = 0
    /// Fog reuse on/off (captures, tests, perf probes).
    var useFogReuse = true
    #endif
    /// Perf probes (harness): toggles that exist in every build flavour.
    func setIBL(_ on: Bool) {
        #if !INLY_ADMIN
        useIBL = on
        #endif
    }
    func setFogReuse(_ on: Bool) {
        #if !INLY_ADMIN
        useFogReuse = on
        #endif
    }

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
        #if !INLY_ADMIN
        // Public: the source compile, every pipeline and the noise bake run off the main thread
        // (BBSIPrebuilt); the main thread only adopts the finished objects.
        guard cached == nil, !warming else { return }
        warming = true
        let t0 = CACurrentMediaTime()
        let src = BBSIShaders.source
        let pre = await Task.detached(priority: .userInitiated) { await BBSIPrebuilt.make(source: src) }.value
        let t1 = CACurrentMediaTime()
        if let pre, cached == nil { cached = BBSIGPU(prebuilt: pre) }
        compileMs = (CACurrentMediaTime() - t0) * 1000
        print(String(format: "BBSI shaders ready in %.0f ms (off main; main-thread adopt %.1f ms)", compileMs, (CACurrentMediaTime() - t1) * 1000))
        warming = false
        return
        #else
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
        #endif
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
        #if !INLY_ADMIN
        volPipe = makePipe("bbsi_scene_vol", .rgba16Float)
        meterPipe = makePipe("bbsi_film_meter", .rgba32Float)
        volTex = BBSIVolumetric.bake(device: d, queue: q, library: lib)
        froxInject = lib.makeFunction(name: "bbsi_froxel_inject").flatMap { try? d.makeComputePipelineState(function: $0) }
        froxIntegrate = lib.makeFunction(name: "bbsi_froxel_integrate").flatMap { try? d.makeComputePipelineState(function: $0) }
        figPipe = makePipe("bbsi_figures", .rgba16Float)
        iblEnvPipe = lib.makeFunction(name: "bbsi_ibl_env").flatMap { try? d.makeComputePipelineState(function: $0) }
        iblIrrPipe = lib.makeFunction(name: "bbsi_ibl_irr").flatMap { try? d.makeComputePipelineState(function: $0) }
        if volPipe == nil || volTex == nil { print("BBSI volumetric sky unavailable; using the classic sky") }
        #endif
    }

    #if !INLY_ADMIN
    /// Adopt pipelines and noise built off the main thread (no compile or bake here).
    init(prebuilt p: BBSIPrebuilt) {
        device = p.device
        queue = p.queue
        library = p.library
        scenePipe = p.scene
        volPipe = p.vol
        meterPipe = p.meter
        volTex = p.tex
        froxInject = p.froxInject
        froxIntegrate = p.froxIntegrate
        figPipe = p.figures
        iblEnvPipe = p.iblEnv
        iblIrrPipe = p.iblIrr
        if let c = p.composite { compositePipes[MTLPixelFormat.bgra8Unorm.rawValue] = c }
        if volPipe == nil || volTex == nil { print("BBSI volumetric sky unavailable; using the classic sky") }
    }

    private func volHistory(width: Int, height: Int) -> (cur: MTLTexture, prev: MTLTexture)? {
        if history.count != 2 || history[0].width != width || history[0].height != height {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: width, height: height, mipmapped: false)
            // shaderWrite too: MetalFX may read the scene field as its colour input.
            d.usage = [.renderTarget, .shaderRead, .shaderWrite]
            d.storageMode = .private
            history = (0..<2).compactMap { _ in device.makeTexture(descriptor: d) }
            historyFrames = 0
            historyIndex = 0
            guard history.count == 2 else { return nil }
        }
        return (history[historyIndex], history[1 - historyIndex])
    }

    /// The exposure meter's ping-pong pair (1x1 rgba32Float): (current to write, previous to read).
    private func meterPair() -> (cur: MTLTexture, prev: MTLTexture)? {
        if meters.count != 2 {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba32Float, width: 1, height: 1, mipmapped: false)
            d.usage = [.renderTarget, .shaderRead]
            d.storageMode = .private
            meters = (0..<2).compactMap { _ in device.makeTexture(descriptor: d) }
            meterFrames = 0
            guard meters.count == 2 else { return nil }
        }
        return (meters[meterIndex], meters[1 - meterIndex])
    }

    /// Step 4: your hands and Zoey, drawn at the scene field's resolution (a fraction of the screen's pixels) into a
    /// premultiplied (light, depth, alpha) target the composite lays over the frame. Nil when there is nothing to draw.
    static let figureScale = 2
    private func figurePass(u: inout [SIMD4<Float>], vu: inout [SIMD4<Float>], depth: MTLTexture, meter: MTLTexture?, cmd: MTLCommandBuffer) -> MTLTexture? {
        guard vu.count >= 18, vu[10].x > 0.001 || vu[11].w > 0 || vu[16].w > 0.001, let pipe = figPipe, let meter else { return nil }
        // Photoreal B&W pass: the figures (Zoey's face, your hands) render at twice the scene field, so their edges
        // and her face are not blocky; the raymarch is bounded to her and your hands, so the cost stays small.
        let fw = depth.width * Self.figureScale, fh = depth.height * Self.figureScale
        if figTex == nil || figTex!.width != fw || figTex!.height != fh {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: fw, height: fh, mipmapped: false)
            d.usage = [.renderTarget, .shaderRead]
            d.storageMode = .private
            figTex = device.makeTexture(descriptor: d)
        }
        guard let out = figTex else { return nil }
        let rp = MTLRenderPassDescriptor()
        rp.colorAttachments[0].texture = out
        rp.colorAttachments[0].loadAction = .dontCare
        rp.colorAttachments[0].storeAction = .store
        guard let enc = cmd.makeRenderCommandEncoder(descriptor: rp) else { return nil }
        let bytes = u.count * MemoryLayout<SIMD4<Float>>.stride
        enc.setRenderPipelineState(pipe)
        u.withUnsafeMutableBytes { enc.setFragmentBytes($0.baseAddress!, length: bytes, index: 0) }
        vu.withUnsafeMutableBytes { enc.setFragmentBytes($0.baseAddress!, length: $0.count, index: 1) }
        // Your hands' rig, once per frame (sway, breath and the rise as the body is given are in it).
        let body = vu[10]
        var rig = BBSIFigures.rig(offset: SIMD3(body.y, body.z + body.w, 0) - SIMD3(0, (1 - min(max(body.x, 0), 1)) * 0.22, 0))
        rig.withUnsafeMutableBytes { enc.setFragmentBytes($0.baseAddress!, length: $0.count, index: 2) }
        enc.setFragmentTexture(meter, index: 0)
        enc.setFragmentTexture(depth, index: 1)
        if let cubes = iblCubes() { enc.setFragmentTexture(cubes.env, index: 2); enc.setFragmentTexture(cubes.irr, index: 3) }
        enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        enc.endEncoding()
        return out
    }

    /// The sky IBL cubes, made once.
    private func iblCubes() -> (env: MTLTexture, irr: MTLTexture)? {
        if iblEnv == nil || iblIrr == nil {
            let d = MTLTextureDescriptor.textureCubeDescriptor(pixelFormat: .r16Float, size: BBSIIBL.envSize, mipmapped: true)
            d.usage = [.shaderRead, .shaderWrite]
            d.storageMode = .private
            iblEnv = device.makeTexture(descriptor: d)
            let d2 = MTLTextureDescriptor.textureCubeDescriptor(pixelFormat: .r16Float, size: BBSIIBL.irrSize, mipmapped: false)
            d2.usage = [.shaderRead, .shaderWrite]
            d2.storageMode = .private
            iblIrr = device.makeTexture(descriptor: d2)
            iblSince = Int.max
        }
        guard let e = iblEnv, let i = iblIrr else { return nil }
        return (e, i)
    }

    /// Bake the sky into the IBL cubes when it changed enough (BBSIIBL.needsUpdate). True when the cubes are valid.
    private func ibl(u: inout [SIMD4<Float>], vu: inout [SIMD4<Float>], cmd: MTLCommandBuffer) -> Bool {
        guard useIBL, let ep = iblEnvPipe, let ip = iblIrrPipe, let volTex, let cubes = iblCubes() else { return false }
        let flash = u[4].z
        let cam = SIMD3<Float>(vu[7].x, vu[7].y, vu[7].z) + SIMD3<Float>(0, 0, vu[2].x)
        let jump = simd_distance(cam, iblLastCam) > 0.5
        iblSince = iblSince == Int.max ? Int.max : iblSince + 1
        guard iblSince == Int.max || BBSIIBL.needsUpdate(framesSince: iblSince, flash: flash, lastFlash: iblLastFlash, cameraJump: jump) else { return true }
        guard let enc = cmd.makeComputeCommandEncoder() else { return iblSince != Int.max }
        let bytes = u.count * MemoryLayout<SIMD4<Float>>.stride
        enc.setComputePipelineState(ep)
        u.withUnsafeMutableBytes { enc.setBytes($0.baseAddress!, length: bytes, index: 0) }
        vu.withUnsafeMutableBytes { enc.setBytes($0.baseAddress!, length: $0.count, index: 1) }
        enc.setTexture(cubes.env, index: 0)
        enc.setTexture(volTex.shape, index: 1)
        enc.setTexture(volTex.detail, index: 2)
        let n = BBSIIBL.envSize
        enc.dispatchThreadgroups(MTLSize(width: (n + 7) / 8, height: (n + 7) / 8, depth: 6), threadsPerThreadgroup: MTLSize(width: 8, height: 8, depth: 1))
        enc.endEncoding()
        if let blit = cmd.makeBlitCommandEncoder() { blit.generateMipmaps(for: cubes.env); blit.endEncoding() }
        guard let enc2 = cmd.makeComputeCommandEncoder() else { return false }
        enc2.setComputePipelineState(ip)
        enc2.setTexture(cubes.env, index: 0)
        enc2.setTexture(cubes.irr, index: 1)
        let m = BBSIIBL.irrSize
        enc2.dispatchThreadgroups(MTLSize(width: (m + 7) / 8, height: (m + 7) / 8, depth: 6), threadsPerThreadgroup: MTLSize(width: 8, height: 8, depth: 1))
        enc2.endEncoding()
        iblSince = 0
        iblLastFlash = flash
        iblLastCam = cam
        return true
    }

    /// The froxel volumes: [0], [1] inject ping-pong (scattered light, extinction; last frame's is reused),
    /// [2] integrated (in-scatter, transmittance).
    private func froxVolumes() -> [MTLTexture]? {
        if froxTex.count != 3 {
            let d = MTLTextureDescriptor()
            d.textureType = .type3D
            d.pixelFormat = .rgba16Float
            d.width = BBSIAtmos.froxX; d.height = BBSIAtmos.froxY; d.depth = BBSIAtmos.froxZ
            d.usage = [.shaderRead, .shaderWrite]
            d.storageMode = .private
            froxTex = (0..<3).compactMap { _ in device.makeTexture(descriptor: d) }
            froxPrevCam = nil
            guard froxTex.count == 3 else { return nil }
        }
        return froxTex
    }

    /// Step 3: inject + integrate the froxel fog for this frame. Nil when unavailable (the composite skips fog/rain).
    /// Temporal reuse: in a calm frame only half the froxels (a checkerboard that alternates) are lit afresh; the
    /// other half are re-projected from last frame's volume through last frame's camera (fog drifts slowly). A
    /// flash, a camera jump or a missing history lights every froxel.
    private func atmos(u: inout [SIMD4<Float>], vu: inout [SIMD4<Float>], cmd: MTLCommandBuffer, ibl: Bool) -> MTLTexture? {
        guard useAtmos, let inj = froxInject, let integ = froxIntegrate, let vols = froxVolumes(),
              let cubes = iblCubes(), let enc = cmd.makeComputeCommandEncoder() else { return nil }
        let bytes = u.count * MemoryLayout<SIMD4<Float>>.stride
        let cur = vols[froxIndex], prev = vols[1 - froxIndex]
        let v360 = vu[7].w > 0.5
        let camNow: [SIMD4<Float>] = [
            v360 ? vu[4] : SIMD4(1, 0, 0, 0), v360 ? vu[5] : SIMD4(0, 1, 0, 0), v360 ? vu[6] : SIMD4(0, 0, 1, 0),
            v360 ? SIMD4(vu[7].x, vu[7].y, vu[7].z, 0) : SIMD4(0, 0.25, vu[2].x, 0),
            SIMD4(max(u[8].x, 1), u[0].x / max(u[0].y, 1), v360 ? 0.5 : 0.70, 0),
        ]
        var prevCam = froxPrevCam ?? camNow
        let reuse = useFogReuse && froxPrevCam != nil && BBSIAtmos.canReuse(flash: u[4].z, prevPos: SIMD3(prevCam[3].x, prevCam[3].y, prevCam[3].z),
                                                                          pos: SIMD3(camNow[3].x, camNow[3].y, camNow[3].z))
        prevCam[3].w = reuse ? 1 : 0
        froxParity = 1 - froxParity
        prevCam[4].w = froxParity
        enc.setComputePipelineState(inj)
        u.withUnsafeMutableBytes { enc.setBytes($0.baseAddress!, length: bytes, index: 0) }
        vu.withUnsafeMutableBytes { enc.setBytes($0.baseAddress!, length: $0.count, index: 1) }
        prevCam.withUnsafeMutableBytes { enc.setBytes($0.baseAddress!, length: $0.count, index: 2) }
        enc.setTexture(cur, index: 0)
        enc.setTexture(prev, index: 1)
        enc.setTexture(cubes.env, index: 2)
        enc.setTexture(cubes.irr, index: 3)
        let tg = MTLSize(width: 8, height: 8, depth: 1)
        enc.dispatchThreadgroups(MTLSize(width: (BBSIAtmos.froxX + 7) / 8, height: (BBSIAtmos.froxY + 7) / 8, depth: BBSIAtmos.froxZ),
                                 threadsPerThreadgroup: tg)
        enc.setComputePipelineState(integ)
        enc.setTexture(cur, index: 0)
        enc.setTexture(vols[2], index: 1)
        enc.dispatchThreadgroups(MTLSize(width: (BBSIAtmos.froxX + 7) / 8, height: (BBSIAtmos.froxY + 7) / 8, depth: 1),
                                 threadsPerThreadgroup: tg)
        enc.endEncoding()
        froxPrevCam = camNow
        froxIndex = 1 - froxIndex
        _ = ibl
        return vols[2]
    }

    /// The last written meter (exposure, log-average, sky light, horizon light), for the scene pass's sky light.
    var lastMeter: MTLTexture? { meters.count == 2 && meterFrames > 0 ? meters[1 - meterIndex] : nil }

    /// MetalFX spatial upscale of the scene field to 2x (capped at `target`). Returns the texture to composite from.
    private func upscale(_ src: MTLTexture, target: MTLTexture, cmd: MTLCommandBuffer) -> MTLTexture {
        #if canImport(MetalFX)
        guard useMetalFX, MTLFXSpatialScalerDescriptor.supportsDevice(device) else { return src }
        let ow = min(src.width * 2, target.width), oh = min(src.height * 2, target.height)
        guard ow > src.width + 8, oh > src.height + 8 else { return src }
        let key = [src.width, src.height, ow, oh]
        if scaler == nil || scalerKey != key {
            let sd = MTLFXSpatialScalerDescriptor()
            sd.inputWidth = src.width; sd.inputHeight = src.height
            sd.outputWidth = ow; sd.outputHeight = oh
            sd.colorTextureFormat = .rgba16Float
            sd.outputTextureFormat = .rgba16Float
            sd.colorProcessingMode = .hdr
            scaler = sd.makeSpatialScaler(device: device)
            scalerKey = key
            if let sc = scaler {
                let od = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: ow, height: oh, mipmapped: false)
                od.usage = sc.outputTextureUsage.union(.shaderRead)
                od.storageMode = .private
                upTex = device.makeTexture(descriptor: od)
            }
        }
        guard let sc = scaler, let out = upTex else { return src }
        sc.colorTexture = src
        sc.outputTexture = out
        sc.encode(commandBuffer: cmd)
        return out
        #else
        return src
        #endif
    }

    /// Reads the last meter (exposure, log-average, sky light, horizon light) back to the CPU. Captures and tests only.
    func readMeter() -> SIMD4<Float>? {
        guard let m = lastMeter, let buf = device.makeBuffer(length: 16, options: .storageModeShared),
              let cmd = queue.makeCommandBuffer(), let blit = cmd.makeBlitCommandEncoder() else { return nil }
        blit.copy(from: m, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(x: 0, y: 0, z: 0), sourceSize: MTLSize(width: 1, height: 1, depth: 1),
                  to: buf, destinationOffset: 0, destinationBytesPerRow: 16, destinationBytesPerImage: 16)
        blit.endEncoding()
        cmd.commit()
        cmd.waitUntilCompleted()
        return buf.contents().load(as: SIMD4<Float>.self)
    }

    /// Film inputs appended to the VU block: [8] = (dt, hunt flash, MetalFX on, fog on), [9] = (drift x, y, roll, zoom),
    /// [10] = your body (presence, sway x, sway y, breath), [11] = Zoey (direction xyz, distance m; 0 = none),
    /// [12] = (figure pass on, 0, 0, 0).
    private func filmVU(_ frame: BBSIFrame) -> [SIMD4<Float>] {
        let dt: Double
        if let last = lastFrameTime { dt = min(abs(frame.time - last), 0.1) } else { dt = 0 }
        lastFrameTime = frame.time
        let still = frame.reduceMotion || frame.living.paused
        let d = BBSIFilm.drift(t: frame.time, reduceMotion: still)
        let k = still ? 0 : max(frame.driftScale, 0)
        return [
            SIMD4(Float(dt), min(max(frame.huntFlash, 0), 1), useMetalFX ? 1 : 0, 0),
            SIMD4(Float(d.x) * k, Float(d.y) * k, Float(d.roll) * k, still ? 1 : Float(BBSIFilm.driftZoom)),
            frame.body,
            frame.zoey,
            .zero,   // [12].x = 1 when the figure pass ran this frame
            frame.h3r,
            frame.h3r2,
            SIMD4(frame.lamps.x, frame.lamps.y, frame.lamps.z, groundReflLevel),   // [15]
            frame.book,                                                             // [16] book dir + bloom
            frame.flora,                                                            // [17] zoeyBloom, zoeyScale, bookScale, grassOn
        ]
    }

    /// The 1x1 exposure meter: reads the HDR scene, adapts from last frame's value.
    private func meter(scene: MTLTexture, dt: Float, cmd: MTLCommandBuffer) -> MTLTexture? {
        guard let meterPipe, let m = meterPair() else { return nil }
        let rp = MTLRenderPassDescriptor()
        rp.colorAttachments[0].texture = m.cur
        rp.colorAttachments[0].loadAction = .dontCare
        rp.colorAttachments[0].storeAction = .store
        guard let enc = cmd.makeRenderCommandEncoder(descriptor: rp) else { return nil }
        var mu = SIMD4<Float>(dt, meterFrames == 0 ? 1 : 0, 0, 0)
        enc.setRenderPipelineState(meterPipe)
        enc.setFragmentBytes(&mu, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
        enc.setFragmentTexture(scene, index: 0)
        enc.setFragmentTexture(m.prev, index: 1)
        enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        enc.endEncoding()
        meterIndex = 1 - meterIndex
        meterFrames += 1
        return m.cur
    }
    #endif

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
        var u = BBSILook.pack(frame, width: Float(sw), height: Float(sh))
        let bytes = u.count * MemoryLayout<SIMD4<Float>>.stride
        #if !INLY_ADMIN
        if let volPipe, let volTex, let comp = compositePipe(target.pixelFormat), let h = volHistory(width: sw, height: sh) {
            let f = Float(volFrame % 4096)
            let r2 = SIMD2<Float>(0.5 + f * 0.7548776662, 0.5 + f * 0.5698402910)
            // GB-33: while the camera flies (Deeper, a dimension jump) each frame is drawn fresh instead of
            // blended with the last one, so the moving image never smears; the history comes back as it settles.
            let motion = min(max(frame.living.motion, 0), 1)
            let film = filmVU(frame)
            var vu: [SIMD4<Float>] = [
                SIMD4(f, historyFrames == 0 ? 1 : 0.12 + 0.88 * motion, Float(volSteps.view), Float(volSteps.light)),
                SIMD4(Float(volSteps.shaft), 0, r2.x - r2.x.rounded(.down), r2.y - r2.y.rounded(.down)),
            ] + BBSIDimension.vu(frame) + film
            // Sky IBL first: the scene, fog and figures are lit by this frame's storm (vu[1].y says the cubes are valid).
            let iblOK = ibl(u: &u, vu: &vu, cmd: cmd)
            vu[1].y = iblOK ? 1 : 0
            let rp1 = MTLRenderPassDescriptor()
            rp1.colorAttachments[0].texture = h.cur
            rp1.colorAttachments[0].loadAction = .dontCare
            rp1.colorAttachments[0].storeAction = .store
            if let enc = cmd.makeRenderCommandEncoder(descriptor: rp1) {
                enc.setRenderPipelineState(volPipe)
                u.withUnsafeMutableBytes { enc.setFragmentBytes($0.baseAddress!, length: bytes, index: 0) }
                vu.withUnsafeMutableBytes { enc.setFragmentBytes($0.baseAddress!, length: $0.count, index: 1) }
                enc.setFragmentTexture(h.prev, index: 0)
                enc.setFragmentTexture(volTex.shape, index: 1)
                enc.setFragmentTexture(volTex.detail, index: 2)
                enc.setFragmentTexture(volTex.blue, index: 3)
                if let cubes = iblCubes() { enc.setFragmentTexture(cubes.env, index: 4); enc.setFragmentTexture(cubes.irr, index: 5) }
                enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
                enc.endEncoding()
            }
            historyIndex = 1 - historyIndex
            historyFrames += 1
            volFrame &+= 1
            // The volumetric pass casts the real shadow volumes; skip the composite's screen-space gather.
            u[2].z = 0
            let meterTex = meter(scene: h.cur, dt: film[0].x, cmd: cmd)
            let fog = atmos(u: &u, vu: &vu, cmd: cmd, ibl: iblOK)
            if fog != nil { vu[8].w = 1 }
            let figs = figurePass(u: &u, vu: &vu, depth: h.cur, meter: meterTex, cmd: cmd)
            if figs != nil { vu[12].x = 1 }
            let shown = upscale(h.cur, target: target, cmd: cmd)
            composite(comp, u: &u, bytes: bytes, scene: shown, target: target, cmd: cmd, vu: vu, meter: meterTex, fog: fog, depth: h.cur, figures: figs)
            return
        }
        #endif
        guard let scenePipe, let comp = compositePipe(target.pixelFormat), let sceneT = scene(width: sw, height: sh) else { return }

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
        #if INLY_ADMIN
        composite(comp, u: &u, bytes: bytes, scene: sceneT, target: target, cmd: cmd)
        #else
        let film = filmVU(frame)
        composite(comp, u: &u, bytes: bytes, scene: sceneT, target: target, cmd: cmd,
                  vu: [SIMD4<Float>](repeating: .zero, count: 2) + BBSIDimension.vu(frame) + film,
                  meter: meter(scene: sceneT, dt: film[0].x, cmd: cmd))
        #endif
    }

    private func composite(_ comp: MTLRenderPipelineState, u: inout [SIMD4<Float>], bytes: Int, scene sceneT: MTLTexture, target: MTLTexture, cmd: MTLCommandBuffer, vu: [SIMD4<Float>] = [], meter meterTex: MTLTexture? = nil, fog: MTLTexture? = nil, depth: MTLTexture? = nil, figures: MTLTexture? = nil) {
        u[0].x = Float(target.width)
        u[0].y = Float(target.height)
        let rp2 = MTLRenderPassDescriptor()
        rp2.colorAttachments[0].texture = target
        rp2.colorAttachments[0].loadAction = .dontCare
        rp2.colorAttachments[0].storeAction = .store
        if let enc = cmd.makeRenderCommandEncoder(descriptor: rp2) {
            enc.setRenderPipelineState(comp)
            u.withUnsafeMutableBytes { enc.setFragmentBytes($0.baseAddress!, length: bytes, index: 0) }
            #if !INLY_ADMIN
            var vb = vu.count >= 18 ? vu : [SIMD4<Float>](repeating: .zero, count: 2) + BBSIDimension.vu(nil) + [SIMD4(0, 0, 0, 0), SIMD4(0, 0, 0, 1), .zero, .zero, .zero, SIMD4(0.5, 0, 0, 0), .zero, .zero, .zero, SIMD4(0, 1, 1, 1)]
            vb.withUnsafeMutableBytes { enc.setFragmentBytes($0.baseAddress!, length: $0.count, index: 1) }
            // No meter yet (first frame of a fallback path): the composite uses the base exposure.
            enc.setFragmentTexture(meterTex ?? sceneT, index: 1)
            // Step 3: fog volume (always a 3D texture in that slot; vu[8].w says whether to use it) and depth.
            enc.setFragmentTexture(fog ?? froxVolumes()?[2], index: 2)
            enc.setFragmentTexture(depth ?? sceneT, index: 3)
            // Step 4: the figure pass (hands, Zoey), or the scene field as a harmless stand-in when it did not run.
            enc.setFragmentTexture(figures ?? sceneT, index: 4)
            #endif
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

#if !INLY_ADMIN
/// Public sky setup built entirely off the main thread: source compile, the scene, volumetric and
/// composite pipelines (async, so the Metal compiler never blocks a thread we need) and the noise bake.
/// Metal objects are thread-safe to create; this box only hands them to the main thread once.
nonisolated struct BBSIPrebuilt: @unchecked Sendable {
    let device: MTLDevice
    let queue: MTLCommandQueue
    let library: MTLLibrary
    let scene: MTLRenderPipelineState?
    let vol: MTLRenderPipelineState?
    let composite: MTLRenderPipelineState?
    let meter: MTLRenderPipelineState?
    let froxInject: MTLComputePipelineState?
    let froxIntegrate: MTLComputePipelineState?
    let figures: MTLRenderPipelineState?
    let iblEnv: MTLComputePipelineState?
    let iblIrr: MTLComputePipelineState?
    let tex: BBSIVolumetric.Textures?

    static func make(source: String) async -> BBSIPrebuilt? {
        guard let d = MTLCreateSystemDefaultDevice(), let q = d.makeCommandQueue() else { return nil }
        let lib: MTLLibrary
        do { lib = try await d.makeLibrary(source: source, options: nil) } catch {
            print("BBSI shader compile failed: \(error)")
            return nil
        }
        func pipe(_ fn: String, _ fmt: MTLPixelFormat) async -> MTLRenderPipelineState? {
            guard let vs = lib.makeFunction(name: "bbsi_vertex"), let fs = lib.makeFunction(name: fn) else { return nil }
            let desc = MTLRenderPipelineDescriptor()
            desc.vertexFunction = vs
            desc.fragmentFunction = fs
            desc.colorAttachments[0].pixelFormat = fmt
            do { return try await d.makeRenderPipelineState(descriptor: desc) } catch {
                print("BBSI pipeline \(fn) failed: \(error)")
                return nil
            }
        }
        let vol = await pipe("bbsi_scene_vol", .rgba16Float)
        let comp = await pipe("bbsi_composite", .bgra8Unorm)
        let scene = await pipe("bbsi_scene", .rgba16Float)
        let meter = await pipe("bbsi_film_meter", .rgba32Float)
        func kernel(_ fn: String) async -> MTLComputePipelineState? {
            guard let f = lib.makeFunction(name: fn) else { return nil }
            do { return try await d.makeComputePipelineState(function: f) } catch {
                print("BBSI kernel \(fn) failed: \(error)")
                return nil
            }
        }
        let figs = await pipe("bbsi_figures", .rgba16Float)
        let inj = await kernel("bbsi_froxel_inject")
        let integ = await kernel("bbsi_froxel_integrate")
        let iblE = await kernel("bbsi_ibl_env")
        let iblI = await kernel("bbsi_ibl_irr")
        let tex = BBSIVolumetric.bake(device: d, queue: q, library: lib)
        return BBSIPrebuilt(device: d, queue: q, library: lib, scene: scene, vol: vol, composite: comp, meter: meter,
                            froxInject: inj, froxIntegrate: integ, figures: figs, iblEnv: iblE, iblIrr: iblI, tex: tex)
    }
}
#endif
