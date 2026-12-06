import MetalKit
import os
import SwiftUI

/// MTKView host. Draws on the main thread at the tier's frame rate; the
/// existing Bloodbook renderer is untouched and separate.
struct BBSIMetalView: UIViewRepresentable {
    let engine: BBSIFeedEngine
    /// When false (RR is showing, or the tab is offscreen) the drawable pauses.
    var isActive: Bool = true

    func makeCoordinator() -> BBSIRenderer { BBSIRenderer(engine: engine) }

    func makeUIView(context: Context) -> MTKView {
        let v = BBSIMTKView()
        context.coordinator.isActive = isActive
        context.coordinator.attach(v)
        v.isPaused = !isActive
        return v
    }

    func updateUIView(_ uiView: MTKView, context: Context) {
        context.coordinator.engine = engine
        context.coordinator.isActive = isActive
        let lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        engine.livingPaused = !isActive || lowPower
        uiView.isPaused = !isActive
        if !isActive { engine.pauseClock() }
    }
}

/// Keeps the drawable sized on layout (bounds are zero at attach time).
final class BBSIMTKView: MTKView {
    var onLayout: ((MTKView) -> Void)?
    override func layoutSubviews() {
        super.layoutSubviews()
        onLayout?(self)
    }
}

final class BBSIRenderer: NSObject, MTKViewDelegate {
    #if DEBUG && !INLY_ADMIN
    static let dbgNoAtmos = UserDefaults.standard.bool(forKey: "inlyBBNoAtmos")
    static let dbgNoIBL = UserDefaults.standard.bool(forKey: "inlyBBNoIBL")
    static let dbgNoReuse = UserDefaults.standard.bool(forKey: "inlyBBNoFogReuse")
    static let dbgNoMetalFX = UserDefaults.standard.bool(forKey: "inlyBBNoMetalFX")
    static let dbgNoGroundRefl = UserDefaults.standard.bool(forKey: "inlyBBNoGroundRefl")
    #endif
    var engine: BBSIFeedEngine
    var isActive = true
    private var gpu: BBSIGPU? = BBSIGPU.ready
    private var blankQueue: MTLCommandQueue?
    private var pro = false
    private var quality = BBSIQuality.pick(pro: false, enhanced: false, thermal: .nominal)
    private var frames = 0
    private var windowStart: CFTimeInterval = 0
    private var lastThermalCheck: CFTimeInterval = 0
    private var thermal: ProcessInfo.ThermalState = .nominal
    private let gpuMs = OSAllocatedUnfairLock(initialState: 0.0)
    #if !INLY_ADMIN
    /// Volumetric sky tier (0 best). Two slow seconds step down; six fast ones step back up.
    private var volTier = 0
    private var slowSeconds = 0
    private var fastSeconds = 0
    #endif

    init(engine: BBSIFeedEngine) { self.engine = engine }

    func attach(_ v: MTKView) {
        guard let device = gpu?.device ?? MTLCreateSystemDefaultDevice() else { return }
        pro = BBSIQuality.isPro(device)
        v.device = device
        v.delegate = self
        v.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        (v as? BBSIMTKView)?.onLayout = { [weak self] view in self?.apply(view) }
        if gpu == nil {
            blankQueue = device.makeCommandQueue()
            Task { [weak self] in
                await BBSIGPU.warm()
                guard let self, let g = BBSIGPU.ready else { return }
                self.gpu = g
                v.device = g.device
            }
        }
        v.colorPixelFormat = .bgra8Unorm
        v.framebufferOnly = true
        v.isOpaque = true
        v.backgroundColor = .black
        v.autoResizeDrawable = false
        v.enableSetNeedsDisplay = false
        apply(v)
    }

    private func apply(_ v: MTKView) {
        v.preferredFramesPerSecond = quality.fps
        let s = CGFloat(quality.drawableScale)
        let size = CGSize(width: v.bounds.width * s, height: v.bounds.height * s)
        if size.width > 1, size != v.drawableSize { v.drawableSize = size }
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        guard let gpu else {
            // Shaders still compiling: present black and keep the clock still.
            engine.pauseClock()
            if let d = view.currentDrawable, let rpd = view.currentRenderPassDescriptor,
               let cmd = blankQueue?.makeCommandBuffer(), let enc = cmd.makeRenderCommandEncoder(descriptor: rpd) {
                enc.endEncoding()
                cmd.present(d)
                cmd.commit()
            }
            return
        }
        let now = CACurrentMediaTime()
        if now - lastThermalCheck > 1 {
            lastThermalCheck = now
            thermal = ProcessInfo.processInfo.thermalState
        }
        let lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        engine.livingPaused = !isActive || lowPower
        if !isActive || view.window == nil || view.bounds.width < 2 {
            engine.pauseClock()
            view.isPaused = true
            return
        }
        let enhanced = engine.mode != .forward
        var q = BBSIQuality.pick(pro: pro, enhanced: enhanced, thermal: thermal)
        #if !INLY_ADMIN
        let vol = BBSIVolumetric.quality(base: q, pro: pro, enhanced: enhanced, tier: volTier, thermal: thermal, nativeScale: view.window?.screen.nativeScale ?? 2)
        q = vol.0
        gpu.volSteps = vol.1
        // Realism step 3: at the lowest tier (slow seconds or heat) the froxel fog and 3D rain step out (old streaks return).
        gpu.useAtmos = volTier < BBSIVolumetric.maxTier && thermal != .critical
        // Ground reflections step down with the fog and rain: the lowest tier keeps the mirror sky, drops the traced forms.
        gpu.groundReflLevel = volTier < BBSIVolumetric.maxTier && thermal != .critical ? 0 : 0.5
        #if DEBUG && !INLY_ADMIN
        // Capture/diagnosis hooks: `-inlyBBNoAtmos YES`, `-inlyBBNoIBL YES`, `-inlyBBNoFogReuse YES`, `-inlyBBNoGroundRefl YES`.
        if Self.dbgNoAtmos { gpu.useAtmos = false }
        gpu.setIBL(!Self.dbgNoIBL)
        gpu.setFogReuse(!Self.dbgNoReuse)
        if Self.dbgNoMetalFX { gpu.useMetalFX = false }
        // `-inlyBBNoGroundRefl YES`: the wet ground without its reflections and the lamps' pool (A/B).
        if Self.dbgNoGroundRefl { gpu.groundReflLevel = 1 }
        #endif
        #endif
        if lowPower { q.fps = min(q.fps, 24) }
        if q != quality || view.drawableSize.width < 2 { quality = q; apply(view) }

        let frame = engine.frame(now: now)
        guard let drawable = view.currentDrawable, let cmd = gpu.queue.makeCommandBuffer() else { return }
        gpu.encode(frame, sceneScale: quality.sceneScale, target: drawable.texture, cmd: cmd)
        cmd.present(drawable)
        let box = gpuMs
        cmd.addCompletedHandler { c in
            let ms = (c.gpuEndTime - c.gpuStartTime) * 1000
            box.withLock { $0 = $0 == 0 ? ms : $0 * 0.9 + ms * 0.1 }
        }
        cmd.commit()

        frames += 1
        if windowStart == 0 { windowStart = now }
        if now - windowStart >= 1 {
            let fps = Double(frames) / (now - windowStart)
            frames = 0
            windowStart = now
            engine.record(fps: fps, gpuMs: gpuMs.withLock { $0 }, quality: quality)
            #if !INLY_ADMIN
            let ms = gpuMs.withLock { $0 }
            let budget = 1000.0 / Double(max(quality.fps, 1)) * 0.8
            if ms > budget || fps < Double(quality.fps) * 0.85 {
                slowSeconds += 1; fastSeconds = 0
            } else if ms < budget * 0.45 {
                fastSeconds += 1; slowSeconds = 0
            } else {
                slowSeconds = 0; fastSeconds = 0
            }
            if slowSeconds >= 2, volTier < BBSIVolumetric.maxTier { volTier += 1; slowSeconds = 0 }
            if fastSeconds >= 6, volTier > 0 { volTier -= 1; fastSeconds = 0 }
            #endif
        }
    }
}
