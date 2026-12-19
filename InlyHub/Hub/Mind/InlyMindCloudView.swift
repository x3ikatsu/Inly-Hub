// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Mind's live point-dot cloud on Home, under the Inly logo, on the page you reach after the daily ad (Ry, 14 Dec 2026:
// "the Inly Red point dot cloud"). It draws the existing InlyMindFluidSim (no new fluid logic): every dot is solid
// #690008, depth is dot size only, no outline, no label, and each settle lands in a new free-flowing shape.
//
// Dots are dynamic (Ry, 14 Dec 2026): InlyMindDotBudget picks how many from the measured step time, frame pacing,
// thermal state, Low Power Mode and idleness. Dots join and leave by growing or shrinking in SIZE, never by
// fading, and a joining dot appears beside a live one so the shape never pops or resets.
// There is always one extra dot, Mind's, at the centre of the cloud. When Mind speaks it swells and settles by size
// only. Its level is Zoey's playback level (ZoeyVoiceMeter), the one voice signal the app has.
//
// Threading: the sim lives on ONE background thread (the stepper) and is never touched from anywhere else. A second
// background thread (the painter) turns the two latest finished steps into ready-to-fill paths at 60 Hz, blending
// between them. The main thread only copies the latest finished frame and fills five paths; it never waits on either
// thread. Pausing (off screen, backgrounded, Low Power, Reduce Motion) just flips a flag.

#if !INLY_ADMIN
import SwiftUI
import QuartzCore

nonisolated final class InlyMindCloudEngine: @unchecked Sendable {
    static let capacity = InlyMindDotBudget.maxDots
    static let stepHz: Float = 30
    static let awakeSeconds: Double = 22
    static let awakeEnergy: Float = 0.45
    /// Seconds for a dot to grow in or shrink out.
    static let rampSeconds: Float = 0.8
    /// Mind's own dot, in logo heights (bigger than any cloud dot), and how far its size swells with the voice.
    static let mindRadiusLH: Float = 0.0115
    static let mindSwell: Float = 0.9

    // Frame handed to the main thread: five paths (four dot-size buckets and Mind's dot), in logo-height units.
    private let frameLock = NSLock()
    private var frame: [Path] = []

    // Flags (set from main, read by the threads). Setting them never waits on the sim.
    private let flagLock = NSLock()
    private var running = false
    private var stopped = false
    private var externalLevel: Float?
    private var openedAt = CACurrentMediaTime()
    private let stepWake = DispatchSemaphore(value: 0)
    private let paintWake = DispatchSemaphore(value: 0)

    // Latest two finished steps (stepper writes, painter reads).
    private let snapLock = NSLock()
    private var activeN = 0
    private var prevX: [Float] = [], prevY: [Float] = [], curX: [Float] = [], curY: [Float] = []
    private var radius: [Float] = [], bucket: [UInt8] = []
    private var stepWall: Double = 0, stepInterval: Double = 1.0 / 30

    // Stats (DEBUG proof that main stays light, and the input to the dot budget).
    private let statLock = NSLock()
    private var statSum = 0.0, statMax = 0.0, statCount = 0, recentMainMaxMs = 0.0
    private var statDots = 0, statStepMs = 0.0

    init() {
        let t1 = Thread { [weak self] in self?.stepLoop() }
        t1.name = "inly.mind.stepper"; t1.qualityOfService = .userInitiated; t1.start()
        let t2 = Thread { [weak self] in self?.paintLoop() }
        t2.name = "inly.mind.painter"; t2.qualityOfService = .userInitiated; t2.start()
    }

    deinit { stop() }

    // MARK: Main-thread API (never blocks on the sim)

    func setRunning(_ on: Bool) {
        flagLock.lock()
        let changed = running != on
        running = on
        if on && changed { openedAt = CACurrentMediaTime() }
        flagLock.unlock()
        if changed && on { stepWake.signal(); paintWake.signal() }
    }

    func setExternalLevel(_ v: Float?) {
        flagLock.lock(); externalLevel = v; flagLock.unlock()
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
        recentMainMaxMs = max(recentMainMaxMs * 0.97, seconds * 1000)
        let report = statCount % 60 == 0
        let avg = statSum / Double(statCount), mx = statMax, dots = statDots, stepMs = statStepMs, count = statCount
        statLock.unlock()
        #if DEBUG && targetEnvironment(simulator)
        if report {
            let text = String(format: "main-thread draw over %d frames: avg %.3f ms, max %.3f ms; dots now %d; stepper %.1f ms/step\n", count, avg * 1000, mx * 1000, dots, stepMs)
            try? text.write(toFile: "/tmp/inly-mind-main-thread.txt", atomically: true, encoding: .utf8)
        }
        #endif
    }

    // MARK: Threads

    private func state() -> (running: Bool, stopped: Bool, ext: Float?, openedAt: Double) {
        flagLock.lock(); defer { flagLock.unlock() }
        return (running, stopped, externalLevel, openedAt)
    }

    /// Mind's level, 0...1: the explicit input if one is set, else Zoey's playback level.
    private func mindLevel(ext: Float?) -> Float {
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "inlyMindSpeak") { return Float(0.5 + 0.5 * sin(CACurrentMediaTime() * 7.5)) }
        #endif
        return max(ext ?? 0, ZoeyVoiceMeter.box.read())
    }

    private func stepLoop() {
        let cap = Self.capacity
        let cfg = InlyMindFluidConfig.dots(each: cap / 2, stepHz: Self.stepHz)
        let sim = InlyMindFluidSim(config: cfg)
        let h = 1.0 / Double(Self.stepHz)
        let dt = Float(h)
        var budget = InlyMindDotBudget()
        var targetCloud = InlyMindDotBudget.startDots - 1
        var scale = [Float](repeating: 0, count: cap)
        var dormant = [Bool](repeating: true, count: cap)
        for i in 0..<targetCloud { scale[i] = 1; dormant[i] = false }
        var activeEnd = targetCloud
        sim.setActiveCount(activeEnd)
        snapLock.lock()
        prevX = .init(repeating: 0, count: cap); prevY = prevX; curX = prevX; curY = prevX
        radius = prevX; bucket = .init(repeating: 0, count: cap)
        snapLock.unlock()

        var scratchX = [Float](repeating: 0, count: cap), scratchY = scratchX, scratchR = scratchX
        var scratchB = [UInt8](repeating: 0, count: cap)
        var awakeFor = 0.0, resting = false, settlesAtRest = 0
        var emaStepMs = 0.0
        var lastControl = CACurrentMediaTime()
        var lastActive = CACurrentMediaTime()
        var rampNeeded = true
        var rng: UInt64 = 0x1A7E_5EED
        var next = CACurrentMediaTime()
        while true {
            let s = state()
            if s.stopped { return }
            if !s.running { stepWake.wait(); next = CACurrentMediaTime(); continue }
            let t0 = CACurrentMediaTime()

            // Energy: awake for a spell, rest until the cloud settles (the sim reseeds on settle), then awake again.
            if resting {
                sim.input.mindEnergy = 0
                if sim.settleCount > settlesAtRest { resting = false; awakeFor = 0 }
            } else {
                sim.input.mindEnergy = Self.awakeEnergy
                awakeFor += h
                if awakeFor > Self.awakeSeconds { resting = true; settlesAtRest = sim.settleCount }
            }

            // Dot budget, about twice a second.
            if t0 - lastControl >= 0.5 {
                lastControl = t0
                if mindLevel(ext: s.ext) > 0.02 { lastActive = t0 }
                lastActive = max(lastActive, s.openedAt)
                statLock.lock(); let mainMax = recentMainMaxMs; statLock.unlock()
                let thermal = InlyMindDotBudget.Thermal(rawValue: ProcessInfo.processInfo.thermalState.rawValue) ?? .nominal
                var total = budget.update(.init(stepMs: emaStepMs, stepBudgetMs: h * 1000, mainDrawMaxMs: mainMax, thermal: thermal,
                                                lowPower: ProcessInfo.processInfo.isLowPowerModeEnabled, idleSeconds: t0 - lastActive))
                #if DEBUG
                let forced = UserDefaults.standard.integer(forKey: "inlyMindDots")
                if forced > 0 { total = min(max(forced, 1), InlyMindDotBudget.maxDots) }
                #endif
                let newCloud = total - 1
                if newCloud != targetCloud { targetCloud = newCloud; rampNeeded = true }
            }

            // Grow or shrink dots by size. New dots wake beside a live dot; nothing pops.
            if rampNeeded {
                var partial = false
                var activations = 0
                var maxI = -1
                for i in 0..<cap {
                    let goal: Float = i < targetCloud ? 1 : 0
                    var sc = scale[i]
                    if sc != goal {
                        if goal == 1 {
                            if dormant[i] {
                                if activations >= 64 { partial = true; continue }
                                var j = 0
                                var found = false
                                for _ in 0..<6 {
                                    rng = rng &* 6364136223846793005 &+ 1442695040888963407
                                    j = Int((rng >> 33) % UInt64(max(activeEnd, 1)))
                                    if !dormant[j] && scale[j] > 0.5 { found = true; break }
                                }
                                if found { sim.respawn(i, near: j, jitterLH: 0.012, entropy: rng) }
                                dormant[i] = false
                                activations += 1
                            }
                            sc = min(1, sc + dt / Self.rampSeconds)
                        } else {
                            sc = max(0, sc - dt / Self.rampSeconds)
                            if sc == 0 { dormant[i] = true }
                        }
                        scale[i] = sc
                        if sc != goal { partial = true }
                    }
                    if sc > 0 { maxI = i }
                }
                activeEnd = maxI + 1
                sim.setActiveCount(activeEnd)
                rampNeeded = partial
            }

            sim.step()

            let rMin: Float = 0.0019, rMax: Float = 0.0056
            // Sparse clouds get slightly larger dots so they still read as a cloud (size only).
            let boost = 1 + 0.8 * (1 - min(1, Float(targetCloud + 1) / 2500))
            for i in 0..<activeEnd {
                let p = sim.perspective(i)
                scratchX[i] = sim.rx[i] * p; scratchY[i] = sim.ry[i] * p
                let r = sim.radiusLH(i)
                let sc = scale[i]
                scratchR[i] = r * boost * (sc * sc * (3 - 2 * sc))
                scratchB[i] = UInt8(min(3, max(0, Int((r - rMin) / (rMax - rMin) * 4))))
            }
            let now = CACurrentMediaTime()
            snapLock.lock()
            let oldN = activeN
            swap(&prevX, &curX); swap(&prevY, &curY)
            for i in 0..<activeEnd { curX[i] = scratchX[i]; curY[i] = scratchY[i]; radius[i] = scratchR[i]; bucket[i] = scratchB[i] }
            if stepWall == 0 { for i in 0..<activeEnd { prevX[i] = curX[i]; prevY[i] = curY[i] } }
            else if activeEnd > oldN { for i in oldN..<activeEnd { prevX[i] = curX[i]; prevY[i] = curY[i] } }
            activeN = activeEnd
            stepInterval = stepWall > 0 ? min(max(now - stepWall, 1.0 / 120), 0.5) : h
            stepWall = now
            snapLock.unlock()

            let cost = (CACurrentMediaTime() - t0) * 1000
            emaStepMs = emaStepMs == 0 ? cost : emaStepMs * 0.8 + cost * 0.2
            statLock.lock(); statDots = activeEnd + 1; statStepMs = emaStepMs; statLock.unlock()

            next += h
            let wait = next - CACurrentMediaTime()
            if wait > 0 { Thread.sleep(forTimeInterval: wait) } else { next = CACurrentMediaTime() }
        }
    }

    private func paintLoop() {
        var px: [Float] = [], py: [Float] = [], cx: [Float] = [], cy: [Float] = [], rr: [Float] = []
        var bk: [UInt8] = []
        var mind: Float = 0
        while true {
            let s = state()
            if s.stopped { return }
            if !s.running { paintWake.wait(); continue }
            let t0 = CACurrentMediaTime()
            snapLock.lock()
            let n = activeN
            let ready = stepWall > 0 && n >= 0
            var alpha: Float = 1
            if ready {
                px = Array(prevX[0..<n]); py = Array(prevY[0..<n]); cx = Array(curX[0..<n]); cy = Array(curY[0..<n])
                rr = Array(radius[0..<n]); bk = Array(bucket[0..<n])
                alpha = Float(min(1, max(0, (t0 - stepWall) / stepInterval)))
            }
            snapLock.unlock()
            if ready {
                // Blend the two finished steps so the cloud moves at the display rate even if steps are slower.
                var paths = [Path](repeating: Path(), count: 5)
                for i in 0..<n where rr[i] > 0.00005 {
                    let x = CGFloat(px[i] + (cx[i] - px[i]) * alpha), y = CGFloat(py[i] + (cy[i] - py[i]) * alpha)
                    let r = CGFloat(rr[i])
                    paths[Int(bk[i])].addEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
                }
                // Mind's dot: always there, at the centre. It swells with Mind's voice and settles, by size only.
                mind = ZoeyVoiceLevel.smoothed(previous: mind, target: mindLevel(ext: s.ext), dt: 1.0 / 60)
                let mr = CGFloat(Self.mindRadiusLH * (1 + Self.mindSwell * mind))
                paths[4].addEllipse(in: CGRect(x: -mr, y: -mr, width: mr * 2, height: mr * 2))
                frameLock.lock(); frame = paths; frameLock.unlock()
            }
            let wait = 1.0 / 60 - (CACurrentMediaTime() - t0)
            if wait > 0 { Thread.sleep(forTimeInterval: wait) }
        }
    }
}

struct InlyMindCloudView: View {
    /// True while the page is on screen.
    var visible: Bool
    /// Mind's speaking level, 0...1, if the host has one. Nil means "use Zoey's playback level" (the app's voice signal).
    var speakingLevel: Float? = nil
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
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: !running)) { timeline in
            Canvas(rendersAsynchronously: false) { ctx, size in
                let t0 = CACurrentMediaTime()
                guard let engine else { return }
                // Read the clock so each tick redraws. Otherwise the canvas can keep the last frame and Mind's dot never changes size.
                _ = timeline.date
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
            engine?.setExternalLevel(speakingLevel)
            engine?.setRunning(running)
        }
        .onDisappear { onScreen = false; engine?.setRunning(false) }
        .onChange(of: running) { _, now in engine?.setRunning(now) }
        .onChange(of: speakingLevel) { _, v in engine?.setExternalLevel(v) }
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)) { _ in
            lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        }
    }
}
#endif
