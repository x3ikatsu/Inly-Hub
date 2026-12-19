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
        if context.coordinator.engine !== engine { context.coordinator.governorNeedsBegin = true }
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
    private weak var attachedView: MTKView?
    nonisolated(unsafe) private var hwObserver: NSObjectProtocol?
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
    /// Volumetric sky tier (0 best), per visit only (BBSIQualityGovernor): every open, return from the background
    /// and new world starts at full quality; pauses are never counted as slow; a lowered tier probes back up.
    /// Never stored on disk.
    private var governor = BBSIQualityGovernor(maxTier: BBSIVolumetric.maxTier)
    private var volTier: Int { governor.tier }
    var governorNeedsBegin = true
    private var wasDrawing = false
    nonisolated(unsafe) private var observers: [NSObjectProtocol] = []
    #endif

    init(engine: BBSIFeedEngine) {
        self.engine = engine
        super.init()
        #if !INLY_ADMIN
        let nc = NotificationCenter.default
        // Leaving the app ends the visit's measurements; coming back is a new visit at full quality.
        observers.append(nc.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.governor.pause(); self?.governorNeedsBegin = true }
        })
        observers.append(nc.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.governorNeedsBegin = true }
        })
        #endif
    }

    deinit {
        if let hwObserver { NotificationCenter.default.removeObserver(hwObserver) }
        #if !INLY_ADMIN
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        #endif
    }

    func attach(_ v: MTKView) {
        guard let device = gpu?.device ?? MTLCreateSystemDefaultDevice() else { return }
        pro = BBSIQuality.isPro(device)
        v.device = device
        v.delegate = self
        v.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        (v as? BBSIMTKView)?.onLayout = { [weak self] view in self?.apply(view) }
        if gpu == nil && InlyHardwareAcceleration.isEnabledOnDevice {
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
        self.attachedView = v
        let hwOn = InlyHardwareAcceleration.isEnabledOnDevice
        v.isPaused = !hwOn
        v.enableSetNeedsDisplay = !hwOn
        if hwObserver == nil {
            hwObserver = NotificationCenter.default.addObserver(
                forName: .inlyHardwareAccelerationChanged,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                guard let self, let view = self.attachedView else { return }
                let enabled = InlyHardwareAcceleration.isEnabledOnDevice
                view.isPaused = !enabled
                view.enableSetNeedsDisplay = !enabled
                if enabled {
                    self.governor.begin(now: CACurrentMediaTime())
                    self.apply(view)
                    if self.gpu == nil {
                        Task { [weak self, weak view] in
                            await BBSIGPU.warm()
                            let warmed = await MainActor.run { BBSIGPU.ready }
                            guard let self, let g = warmed else { return }
                            self.gpu = g
                            view?.device = g.device
                        }
                    }
                } else {
                    self.engine.pauseClock()
                }
            }
        }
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
        guard InlyHardwareAcceleration.isEnabledOnDevice else {
            engine.pauseClock()
            view.isPaused = true
            view.enableSetNeedsDisplay = true
            return
        }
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
            #if !INLY_ADMIN
            if wasDrawing { governor.pause(); governorNeedsBegin = true }
            wasDrawing = false
            #endif
            return
        }
        #if !INLY_ADMIN
        if governorNeedsBegin || !wasDrawing {
            governor.begin(now: now)
            governorNeedsBegin = false
            gpuMs.withLock { $0 = 0 }
            frames = 0
            windowStart = 0
            gpu.resetHistory()
            #if DEBUG
            print(String(format: "BBQ begin tier %d", governor.tier))
            #endif
        }
        wasDrawing = true
        #endif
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
        if q != quality || view.drawableSize.width < 2 {
            #if DEBUG && !INLY_ADMIN
            print(String(format: "BBQ quality tier %d scene %.3f drawable %.1f fps %d", volTier, q.sceneScale, q.drawableScale, q.fps))
            #endif
            quality = q; apply(view)
        }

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
        if windowStart == 0 || now - windowStart > BBSIQualityGovernor.maxWindow { windowStart = now; frames = 1 }
        if now - windowStart >= 1 {
            let fps = Double(frames) / (now - windowStart)
            frames = 0
            windowStart = now
            engine.record(fps: fps, gpuMs: gpuMs.withLock { $0 }, quality: quality)
        }
        #if !INLY_ADMIN
        let before = governor.tier
        governor.frame(now: now, gpuMs: gpuMs.withLock { $0 }, targetFPS: quality.fps)
        #if DEBUG
        if governor.tier != before { print("BBQ tier \(before) -> \(governor.tier)") }
        #endif
        #endif
    }
}
