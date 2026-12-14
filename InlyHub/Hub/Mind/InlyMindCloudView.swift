// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Mind's live point-dot cloud on Home, under the Inly logo, on the page you reach after the daily ad (Ry, 14 Dec 2026:
// "the Inly Red point dot cloud"). It draws the existing InlyMindFluidSim (no new fluid logic): every dot is solid
// #690008, depth is dot size only, no outline, no label, and each settle lands in a new free-flowing shape.
//
// Threading (Ry's phone showed 550-640 ms main-thread hangs when the sim stepped on main in a Debug build):
// the sim lives on ONE background thread (the stepper) and is never touched from anywhere else. A second background
// thread (the painter) turns the two latest finished steps into ready-to-fill paths at 60 Hz, blending between them.
// The main thread only copies the latest finished frame reference and fills four paths; it never waits on either
// thread. Pausing (off screen, backgrounded, Low Power, Reduce Motion) just flips a flag.

#if !INLY_ADMIN
import SwiftUI
import QuartzCore

nonisolated final class InlyMindCloudEngine: @unchecked Sendable {
    // Frame handed to the main thread: four paths (dot-size buckets), in logo-height units centred on the cloud.
    private let frameLock = NSLock()
    private var frame: [Path] = []
    private var frameSerial = 0

    // Flags (set from main, read by the threads). Setting them never waits on the sim.
    private let flagLock = NSLock()
    private var running = false
    private var stopped = false
    private let stepWake = DispatchSemaphore(value: 0)
    private let paintWake = DispatchSemaphore(value: 0)

    // Latest two finished steps (stepper writes, painter reads).
    private let snapLock = NSLock()
    private var n = 0
    private var prevX: [Float] = [], prevY: [Float] = [], curX: [Float] = [], curY: [Float] = []
    private var radius: [Float] = [], bucket: [UInt8] = []
    private var stepWall: Double = 0, stepInterval: Double = 1.0 / 60
    private var haveTwo = false

    // DEBUG: main-thread time spent drawing a frame, to prove the main thread stays light.
    private let statLock = NSLock()
    private var statSum = 0.0, statMax = 0.0, statCount = 0
    private var calibratedHz = 0, calibratedStepMs = 0.0

    /// Debug builds run the sim unoptimised (about 30x slower), so they use fewer, slightly larger dots. Release keeps all 5,120.
    static var dotsEach: Int {
        #if DEBUG
        return 640
        #else
        return 2560
        #endif
    }
    static var radiusBoost: Float {
        #if DEBUG
        return 1.6
        #else
        return 1
        #endif
    }
    static let awakeSeconds: Double = 22
    static let awakeEnergy: Float = 0.45

    init() {
        let t1 = Thread { [weak self] in self?.stepLoop() }
        t1.name = "inly.mind.stepper"; t1.qualityOfService = .userInitiated; t1.start()
        let t2 = Thread { [weak self] in self?.paintLoop() }
        t2.name = "inly.mind.painter"; t2.qualityOfService = .userInitiated; t2.start()
    }

    deinit { stop() }

    // MARK: Main-thread API (never blocks on the sim)

    func setRunning(_ on: Bool) {
        flagLock.lock(); let changed = running != on; running = on; flagLock.unlock()
        if changed && on { stepWake.signal(); paintWake.signal() }
    }

    func stop() {
        flagLock.lock(); stopped = true; running = false; flagLock.unlock()
        stepWake.signal(); paintWake.signal()
    }

    func latestFrame() -> [Path] {
        frameLock.lock(); defer { frameLock.unlock() }
        return frame
    }

    func recordMainDraw(_ seconds: Double) {
        statLock.lock()
        statSum += seconds; statMax = max(statMax, seconds); statCount += 1
        let report = statCount % 20 == 0
        let avg = statSum / Double(statCount), mx = statMax
        statLock.unlock()
        #if DEBUG
        if report {
            let text = String(format: "main-thread draw per frame over \(statCount) frames at t=\(Int(CACurrentMediaTime())): avg %.3f ms, max %.3f ms\n", avg * 1000, mx * 1000)
            statLock.lock(); let extra = "stepper: \(calibratedHz) steps/s, \(String(format: "%.1f", calibratedStepMs)) ms per step (background thread), \(Self.dotsEach * 2) dots\n"; statLock.unlock()
            try? (text + extra).write(toFile: NSTemporaryDirectory() + "mind-main-thread.txt", atomically: true, encoding: .utf8)
            #if targetEnvironment(simulator)
            try? (text + extra).write(toFile: "/tmp/inly-mind-main-thread.txt", atomically: true, encoding: .utf8)
            #endif
        }
        #endif
    }

    // MARK: Threads

    private func state() -> (running: Bool, stopped: Bool) {
        flagLock.lock(); defer { flagLock.unlock() }
        return (running, stopped)
    }

    private func stepLoop() {
        var cfg = InlyMindFluidConfig.dots(each: Self.dotsEach, stepHz: 60)
        var sim = InlyMindFluidSim(config: cfg)
        // Calibrate: pick the step rate this device can sustain (60 in Release; lower in Debug). Sim time stays 1/stepHz per step.
        sim.input.mindEnergy = Self.awakeEnergy
        let c0 = CACurrentMediaTime()
        for _ in 0..<3 { sim.step() }
        let per = (CACurrentMediaTime() - c0) / 3
        let hz = Float(min(60, max(12, (0.55 / max(per, 0.0005)).rounded(.down))))
        if hz < 60 { cfg.stepHz = hz; sim = InlyMindFluidSim(config: cfg) }
        let h = 1.0 / Double(cfg.stepHz)
        n = sim.count
        statLock.lock(); calibratedHz = Int(cfg.stepHz); calibratedStepMs = per * 1000; statLock.unlock()
        snapLock.lock()
        prevX = .init(repeating: 0, count: n); prevY = prevX; curX = prevX; curY = prevX
        radius = prevX; bucket = .init(repeating: 0, count: n)
        snapLock.unlock()

        var awakeFor = 0.0, resting = false, settlesAtRest = 0
        var next = CACurrentMediaTime()
        var scratchX = [Float](repeating: 0, count: n), scratchY = scratchX, scratchR = scratchX
        var scratchB = [UInt8](repeating: 0, count: n)
        while true {
            let s = state()
            if s.stopped { return }
            if !s.running { stepWake.wait(); next = CACurrentMediaTime(); continue }
            if resting {
                sim.input.mindEnergy = 0
                if sim.settleCount > settlesAtRest { resting = false; awakeFor = 0 }
            } else {
                sim.input.mindEnergy = Self.awakeEnergy
                awakeFor += h
                if awakeFor > Self.awakeSeconds { resting = true; settlesAtRest = sim.settleCount }
            }
            sim.step()
            let rMin: Float = 0.0019, rMax: Float = 0.0056
            for i in 0..<n {
                let p = sim.perspective(i)
                scratchX[i] = sim.rx[i] * p; scratchY[i] = sim.ry[i] * p
                let r = sim.radiusLH(i)
                scratchR[i] = r * Self.radiusBoost
                scratchB[i] = UInt8(min(3, max(0, Int((r - rMin) / (rMax - rMin) * 4))))
            }
            let now = CACurrentMediaTime()
            snapLock.lock()
            swap(&prevX, &curX); swap(&prevY, &curY)
            curX = scratchX; curY = scratchY
            radius = scratchR; bucket = scratchB
            haveTwo = stepWall > 0
            stepInterval = stepWall > 0 ? min(max(now - stepWall, 1.0 / 120), 0.5) : h
            stepWall = now
            if !haveTwo { prevX = curX; prevY = curY }
            snapLock.unlock()
            next += h
            let wait = next - CACurrentMediaTime()
            if wait > 0 { Thread.sleep(forTimeInterval: wait) } else { next = CACurrentMediaTime() }
        }
    }

    private func paintLoop() {
        var px: [Float] = [], py: [Float] = [], cx: [Float] = [], cy: [Float] = [], rr: [Float] = []
        var bk: [UInt8] = []
        while true {
            let s = state()
            if s.stopped { return }
            if !s.running { paintWake.wait(); continue }
            let t0 = CACurrentMediaTime()
            snapLock.lock()
            let ready = n > 0 && stepWall > 0
            var alpha: Float = 1
            if ready {
                px = prevX; py = prevY; cx = curX; cy = curY; rr = radius; bk = bucket
                alpha = Float(min(1, max(0, (t0 - stepWall) / stepInterval)))
            }
            snapLock.unlock()
            if ready {
                // Blend the two finished steps so the cloud moves at the display rate even if steps are slower.
                var paths = [Path](repeating: Path(), count: 4)
                for i in 0..<px.count {
                    let x = CGFloat(px[i] + (cx[i] - px[i]) * alpha), y = CGFloat(py[i] + (cy[i] - py[i]) * alpha)
                    let r = CGFloat(rr[i])
                    paths[Int(bk[i])].addEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
                }
                frameLock.lock(); frame = paths; frameSerial += 1; frameLock.unlock()
            }
            let wait = 1.0 / 60 - (CACurrentMediaTime() - t0)
            if wait > 0 { Thread.sleep(forTimeInterval: wait) }
        }
    }
}

struct InlyMindCloudView: View {
    /// True while the page is on screen.
    var visible: Bool
    @State private var engine: InlyMindCloudEngine?
    @State private var onScreen = false
    @State private var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// #690008, fully solid. The only colour this view draws.
    private static let inlyRed = Color(red: 105.0 / 255, green: 0, blue: 8.0 / 255)

    private var running: Bool {
        visible && HubNavPolicy.pointFieldAnimates(onScreen: onScreen, active: scenePhase == .active, lowPower: lowPower, reduceMotion: reduceMotion)
    }

    var body: some View {
        // The display clock only redraws while running; the engine itself is paused with a flag.
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: !running)) { _ in
            Canvas(rendersAsynchronously: false) { ctx, size in
                let t0 = CACurrentMediaTime()
                guard let engine else { return }
                let frame = engine.latestFrame()
                let lh = min(size.width * 0.46, size.height * 0.46)
                ctx.translateBy(x: size.width / 2, y: size.height / 2)
                ctx.scaleBy(x: lh, y: lh)
                for p in frame { ctx.fill(p, with: .color(Self.inlyRed)) }
                engine.recordMainDraw(CACurrentMediaTime() - t0)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear {
            onScreen = true
            if engine == nil { engine = InlyMindCloudEngine() }
            engine?.setRunning(running)
        }
        .onDisappear { onScreen = false; engine?.setRunning(false) }
        .onChange(of: running) { _, now in engine?.setRunning(now) }
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)) { _ in
            lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        }
    }
}
#endif
