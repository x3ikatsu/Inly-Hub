// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Mind's live point-dot cloud on Home, under the Inly logo, on the page you reach after the daily ad (Ry, 14 Dec 2026:
// "the Inly Red point dot cloud"). It draws the existing InlyMindFluidSim (no new renderer logic): every dot is solid
// #690008 fully solid, depth is dot size only, no outline, no label, and each settle lands in a new free-flowing shape.
// It pauses when off screen, backgrounded, in Low Power Mode, or with Reduce Motion (then it shows one still frame).

#if !INLY_ADMIN
import SwiftUI

/// Drives the sim from the display clock. Mind's own energy comes in here: awake for a spell, then rest until the cloud
/// settles (the sim reseeds on settle), then awake again, so each settle is a new form.
@MainActor
final class InlyMindCloudDriver {
    let sim: InlyMindFluidSim
    private var last: Date?
    private var awakeFor: Double = 0
    private var resting = false
    private var settlesAtRest = 0
    static let awakeSeconds: Double = 22
    static let awakeEnergy: Float = 0.45

    init() {
        var c = InlyMindFluidConfig()
        c.stepHz = 60   // one fixed step per frame at 60 fps (the sim scales its move limit with stepHz)
        sim = InlyMindFluidSim(config: c)
    }

    func tick(_ now: Date) {
        let dt = last.map { min(now.timeIntervalSince($0), 0.1) } ?? 1.0 / 60
        last = now
        if resting {
            sim.input.mindEnergy = 0
            if sim.settleCount > settlesAtRest { resting = false; awakeFor = 0 }
        } else {
            sim.input.mindEnergy = Self.awakeEnergy
            awakeFor += dt
            if awakeFor > Self.awakeSeconds { resting = true; settlesAtRest = sim.settleCount }
        }
        sim.advance(by: dt)
    }

    /// Forget the last frame time so a long pause is not simulated as one huge step.
    func pause() { last = nil }
}

struct InlyMindCloudView: View {
    /// True while the page is on screen.
    var visible: Bool
    @State private var driver = InlyMindCloudDriver()
    @State private var onScreen = false
    @State private var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// #690008, opaque. The only colour this view draws.
    private static let inlyRed = Color(red: 105.0 / 255, green: 0, blue: 8.0 / 255)

    private var running: Bool {
        visible && HubNavPolicy.pointFieldAnimates(onScreen: onScreen, active: scenePhase == .active, lowPower: lowPower, reduceMotion: reduceMotion)
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: !running)) { tl in
            Canvas(rendersAsynchronously: false) { ctx, size in
                if running { driver.tick(tl.date) } else { driver.pause() }
                let sim = driver.sim
                let lh = min(size.width * 0.46, size.height * 0.46)
                let cx = size.width / 2, cy = size.height / 2
                // Four size buckets, one fill each: dot size is the only depth cue.
                var paths = [Path](repeating: Path(), count: 4)
                let rMin: Float = 0.0019, rMax: Float = 0.0056 * 1.0
                for i in 0..<sim.count {
                    let r = sim.radiusLH(i)
                    let b = min(3, max(0, Int((r - rMin) / (rMax - rMin) * 4)))
                    let p = sim.perspective(i)
                    let px = cx + CGFloat(sim.rx[i] * p) * lh, py = cy + CGFloat(sim.ry[i] * p) * lh
                    let rr = CGFloat(r) * lh
                    paths[b].addEllipse(in: CGRect(x: px - rr, y: py - rr, width: rr * 2, height: rr * 2))
                }
                for p in paths { ctx.fill(p, with: .color(Self.inlyRed)) }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear { onScreen = true }
        .onDisappear { onScreen = false }
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)) { _ in
            lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        }
    }
}
#endif
