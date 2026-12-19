import MetalKit
import QuartzCore
import SwiftUI

enum BBUniformPack {
    static let byteCount = 48

    static func bytes(
        res: SIMD2<Float>,
        time: Float,
        depth: Float,
        seed: Float,
        pass: Float,
        kind: Float,
        tear: Float,
        fil: Float,
        hold: Float,
        red: Float,
        core: Float
    ) -> [UInt8] {
        var raw = [UInt8](repeating: 0, count: byteCount)
        raw.withUnsafeMutableBytes { buf in
            func put(_ value: Float, _ offset: Int) {
                buf.storeBytes(of: value, toByteOffset: offset, as: Float.self)
            }
            put(res.x, 0)
            put(res.y, 4)
            put(time, 8)
            put(depth, 12)
            put(seed, 16)
            put(pass, 20)
            put(kind, 24)
            put(tear, 28)
            put(fil, 32)
            put(hold, 36)
            put(red, 40)
            put(core, 44)
        }
        return raw
    }
}

/// Shared film clock and patches. Ticked from the Metal draw loop, not @Observable.
final class DreamClock {
    static let rates: [Float] = [1, 0.78, 0.56]
    var season: BBSeason
    var film: FilmPatch
    var depth: Int = 0
    var on: Bool = true
    var play: Bool = true
    var pass: Float = 0
    var held: Float = 0
    var ended = false
    var origin: CFTimeInterval
    var onEnded: (() -> Void)?

    init(season: BBSeason, film: FilmPatch) {
        self.season = season
        self.film = film
        self.origin = CACurrentMediaTime()
    }

    func restartClock() {
        origin = CACurrentMediaTime()
        held = 0
        ended = false
    }
}

final class BloodbookMTKView: MTKView {
    /// Match the web's 2x dpr cap. 1.25x was a perf trade; 30 fps still has headroom at 2x.
    static let renderScale: CGFloat = 2.0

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
        let s = Self.renderScale
        contentScaleFactor = s
        autoResizeDrawable = false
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
        preferredFramesPerSecond = 30
        syncPaused()
    }
}

struct BloodbookMetalView: UIViewRepresentable {
    let clock: DreamClock

    func makeCoordinator() -> BloodbookRenderer { BloodbookRenderer(clock: clock) }

    func makeUIView(context: Context) -> BloodbookMTKView {
        let view = BloodbookMTKView()
        context.coordinator.attach(view)
        return view
    }

    func updateUIView(_ uiView: BloodbookMTKView, context: Context) {
        context.coordinator.clock = clock
        uiView.applyScale()
    }
}

final class BloodbookRenderer: NSObject, MTKViewDelegate {
    private weak var attachedView: MTKView?
    nonisolated(unsafe) private var hwObserver: NSObjectProtocol?

    deinit {
        if let hwObserver { NotificationCenter.default.removeObserver(hwObserver) }
    }
    var clock: DreamClock
    private var device: MTLDevice?
    private var queue: MTLCommandQueue?
    private var pipeline: MTLRenderPipelineState?
    private var uniformBuffer: MTLBuffer?
    private var lastSlot: Int = -1
    private var seenPass: Float = -1
    private var didLog = false

    init(clock: DreamClock) {
        self.clock = clock
    }

    func attach(_ view: MTKView) {
        guard let device = MTLCreateSystemDefaultDevice() else {
            Self.log("no metal device")
            return
        }
        self.device = device
        queue = device.makeCommandQueue()
        uniformBuffer = device.makeBuffer(length: 256, options: .storageModeShared)
        view.device = device
        view.delegate = self
        view.colorPixelFormat = .bgra8Unorm
        view.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        view.isOpaque = true
        view.layer.isOpaque = true
        view.backgroundColor = .black
        self.attachedView = view
        let hwOn = InlyHardwareAcceleration.isEnabledOnDevice
        view.isPaused = !hwOn
        view.enableSetNeedsDisplay = !hwOn
        if hwObserver == nil {
            hwObserver = NotificationCenter.default.addObserver(
                forName: .inlyHardwareAccelerationChanged,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                guard let self, let v = self.attachedView else { return }
                let enabled = InlyHardwareAcceleration.isEnabledOnDevice
                v.isPaused = !enabled
                v.enableSetNeedsDisplay = !enabled
                if enabled && self.pipeline == nil, let warm = MetalWarmup.bloodbookPipeline() {
                    self.device = warm.device
                    self.queue = self.queue ?? warm.queue
                    self.pipeline = warm.pipeline
                    v.device = warm.device
                }
            }
        }
        view.preferredFramesPerSecond = 30
        view.framebufferOnly = true
        if let field = view as? BloodbookMTKView { field.applyScale() }
        if let warm = MetalWarmup.bloodbookPipeline() {
            self.device = warm.device
            if queue == nil { queue = warm.queue }
            pipeline = warm.pipeline
            view.device = warm.device
            Self.log("pipeline warm")
        } else if let library = loadLibrary(device, resource: "BloodbookShaders"),
           let vs = library.makeFunction(name: "bloodbook_vertex"),
           let fs = library.makeFunction(name: "bloodbook_fragment") {
            let desc = MTLRenderPipelineDescriptor()
            desc.vertexFunction = vs
            desc.fragmentFunction = fs
            desc.colorAttachments[0].pixelFormat = view.colorPixelFormat
            desc.colorAttachments[0].isBlendingEnabled = false
            do {
                pipeline = try device.makeRenderPipelineState(descriptor: desc)
                Self.log("pipeline ok")
            } catch {
                Self.log("pipeline failed \(error)")
            }
        } else {
            Self.log("shader functions missing")
        }
    }

    private func loadLibrary(_ device: MTLDevice, resource: String) -> MTLLibrary? {
        let url = Bundle.main.url(forResource: resource, withExtension: "metal.txt")
            ?? Bundle.main.url(forResource: resource, withExtension: "txt")
        guard let url else {
            Self.log("missing shader resource \(resource)")
            return nil
        }
        do {
            let source = try String(contentsOf: url, encoding: .utf8)
            return try device.makeLibrary(source: source, options: nil)
        } catch {
            Self.log("shader compile failed \(resource): \(error)")
            return nil
        }
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        guard InlyHardwareAcceleration.isEnabledOnDevice else {
            view.isPaused = true
            view.enableSetNeedsDisplay = true
            return
        }
        let t0 = CACurrentMediaTime()
        let next = Int(t0 / (1.0 / 30.0))
        if next == lastSlot { return }
        lastSlot = next
        guard let pipeline, let queue,
              let drawable = view.currentDrawable,
              let rpd = view.currentRenderPassDescriptor,
              let cmd = queue.makeCommandBuffer(),
              let enc = cmd.makeRenderCommandEncoder(descriptor: rpd)
        else {
            if !didLog {
                didLog = true
                Self.log("draw skipped pipeline=\(pipeline != nil) drawable=\(view.drawableSize.width)x\(view.drawableSize.height) scale=\(view.contentScaleFactor)")
            }
            return
        }

        if clock.pass != seenPass {
            seenPass = clock.pass
            clock.restartClock()
        }
        let rate = DreamClock.rates[min(max(clock.depth, 0), DreamClock.rates.count - 1)]
        if clock.play { clock.held = Float((t0 - clock.origin) * Double(rate)) }
        if clock.play, !clock.ended, (t0 - clock.origin) >= clock.season.span {
            clock.ended = true
            DispatchQueue.main.async { [clock] in clock.onEnded?() }
        }

        let w = Float(view.drawableSize.width)
        let h = Float(view.drawableSize.height)
        if !clock.on || w < 1 || h < 1 {
            enc.endEncoding()
            cmd.present(drawable)
            cmd.commit()
            return
        }

        if !didLog {
            didLog = true
            LaunchClock.mark("bloodbook first draw")
            Self.log("draw \(w)x\(h) scale=\(view.contentScaleFactor) seed=\(clock.season.seed)")
        }

        var uniforms = BBUniformPack.bytes(
            res: SIMD2(w, h),
            time: clock.held,
            depth: Float(clock.depth),
            seed: Float(clock.season.seed),
            pass: clock.pass,
            kind: Float(clock.season.kind),
            tear: Float(clock.film.tear),
            fil: Float(clock.film.filament),
            hold: Float(clock.film.hold),
            red: Float(clock.film.red),
            core: Float(clock.film.core)
        )
        enc.setRenderPipelineState(pipeline)
        if let ubo = uniformBuffer {
            uniforms.withUnsafeBytes { raw in
                guard let base = raw.baseAddress else { return }
                ubo.contents().copyMemory(from: base, byteCount: BBUniformPack.byteCount)
            }
            enc.setFragmentBuffer(ubo, offset: 0, index: 0)
        } else {
            uniforms.withUnsafeBytes { raw in
                enc.setFragmentBytes(raw.baseAddress!, length: BBUniformPack.byteCount, index: 0)
            }
        }
        enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        enc.endEncoding()
        cmd.present(drawable)
        cmd.addCompletedHandler { _ in
            FrameTimer.record(bloodbook: (CACurrentMediaTime() - t0) * 1000)
        }
        cmd.commit()
    }

    private static func log(_ text: String) {
        #if DEBUG
        print("Inly bloodbook: \(text)")
        guard let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
        let url = dir.appendingPathComponent("bloodbook-debug.txt")
        let prev = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        try? (prev + text + "\n").write(to: url, atomically: true, encoding: .utf8)
        #endif
    }
}
