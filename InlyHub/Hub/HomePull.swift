// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
//
// Home pull-to-refresh.
//
// The crossed Inly logo stays at the top of Home (HubRootView's top overlay). This file
// only drives how that mark changes while you pull:
//   idle        the crossed logo, at rest
//   pulling     the two strokes flatten toward one horizontal line, 0 to 1 with pull distance
//   armed       threshold crossed: light haptic; pulling back up past it cancels
//   refreshing  the line holds flat, pulses, and emits sparks (Reduce Motion: a simple fade)
//   ending      the line springs back into the crossed logo, pulse stops, then idle
// Reduce Motion: no flatten, no sparks, just a fade while the feed refreshes.

import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

@MainActor
@Observable
final class HomePull {
    enum Phase: Equatable { case idle, pulling, armed, refreshing, ending }

    /// Points of overscroll past the top (0 at rest). Used only for flatten progress.
    private(set) var y: CGFloat = 0
    private(set) var phase: Phase = .idle
    /// Bumped each time the pull crosses the threshold (drives the light haptic).
    private(set) var thresholdTick = 0
    /// Bumped each time a refresh starts, from a released pull or a tap on the logo (drives the medium haptic).
    private(set) var fireTick = 0
    /// Bumped when the line has sprung back into the crossed logo (drives the soft "done" haptic).
    private(set) var doneTick = 0
    /// Feed date; bumped on each refresh so the Daily and For you cards re-pick.
    var refreshedAt = Date.now

    static let threshold: CGFloat = 72
    /// Pulling back above this (after arming) cancels, so a hesitant pull doesn't refresh.
    static let cancelBelow: CGFloat = 60
    /// Flat hold. 0.90 s is long enough to read as a refresh. The mark's breath cycle is
    /// 1.6 s; this hold is the start of that breath, not a full cycle. With the spring-back
    /// below, the whole gesture is about 1.5 s.
    static let minRefresh: Duration = .milliseconds(900)
    /// Fold back into the crossed logo. 0.55 s plus the 40 ms pad in `fire` is the 0.59 s spring-back.
    static let endDuration: Double = 0.55

    private var dragging = false
    private var task: Task<Void, Never>?
    let haptics = HomePullHaptics()

    var progress: CGFloat { min(1, max(0, y / Self.threshold)) }

    /// 0 at rest (crossed logo) through 1 (single horizontal line).
    var flat: CGFloat {
        switch phase {
        case .idle, .ending: 0
        case .pulling: progress
        case .armed, .refreshing: 1
        }
    }

    /// True while the finger is down so the flatten can track the pull with no lag.
    var live: Bool { dragging && (phase == .pulling || phase == .armed || phase == .idle) }

    /// GB-49 (Ry, 26 Nov 2026): how far the logo has left its rest spot. 0 = the official logo at its normal size and
    /// place at the top; 1 = grown and lowered into the pull gap. Tracks the pull 1:1 (eased), holds at 1 while the
    /// feed refreshes and while the line springs back into the cross, then drops to 0 so the logo springs back to its
    /// original size and returns to the top.
    var lift: CGFloat {
        switch phase {
        case .idle: 0
        case .pulling: progress * progress * (3 - 2 * progress)
        case .armed, .refreshing: 1
        case .ending: returning ? 0 : 1
        }
    }
    /// Set part way through `.ending`, once the line is back in the cross: the logo then returns to the top.
    private(set) var returning = false
    /// Fraction of `.ending` spent morphing the line back into the cross before the logo returns to the top.
    static let returnAfter: Double = 0.42

    var pulse: Bool { phase == .refreshing }
    var active: Bool { phase != .idle }

    func track(overscroll: CGFloat, enabled: Bool) {
        guard enabled else {
            if y != 0 || phase != .idle { reset() }
            return
        }
        let next = max(0, overscroll)
        if next != y { y = next }
        defer { trace("track") }
        guard dragging else { return }
        switch phase {
        case .idle, .pulling:
            if next >= Self.threshold {
                phase = .armed
                thresholdTick &+= 1
                haptics.threshold()
            } else {
                if phase == .idle, next > 0 { haptics.prepare() }   // a pull is starting: wake the Taptic Engine
                let want: Phase = next > 0 ? .pulling : .idle
                if phase != want { phase = want }   // @Observable notifies on every write, even an equal one
            }
        case .armed:
            if next < Self.cancelBelow { phase = .pulling }
        case .ending:
            // A new pull while the last refresh folds back starts fresh.
            if next > 0 {
                task?.cancel()
                task = nil
                returning = false
                phase = next >= Self.threshold ? .armed : .pulling
                if phase == .armed { thresholdTick &+= 1; haptics.threshold() }
            }
        case .refreshing:
            break // repeated pulls during a refresh are ignored
        }
    }

    func phase(interacting: Bool) {
        defer { trace(interacting ? "touch-down" : "touch-up") }
        if interacting {
            dragging = true
            return
        }
        guard dragging else { return }
        dragging = false
        switch phase {
        case .armed: fire()
        case .pulling: phase = .idle
        default: break
        }
    }

    /// Tap on the Home logo (Ry t838u): same refresh as a released pull, with its haptic. Ignored mid-pull or mid-refresh.
    func tapRefresh() {
        guard phase == .idle, !dragging else { return }
        trace("tap")
        haptics.prepare(); fire()
    }

    func reset() {
        task?.cancel()
        task = nil
        dragging = false
        phase = .idle
        returning = false
        y = 0
    }

    private func fire() {
        phase = .refreshing
        fireTick &+= 1
        haptics.fire()
        refreshedAt = .now
        task?.cancel()
        task = Task { @MainActor in
            try? await Task.sleep(for: Self.minRefresh)
            guard !Task.isCancelled, phase == .refreshing else { return }
            // Fold first, then clear. Pulse is already off once we leave .refreshing,
            // so the sparks cannot linger on the crossed logo.
            phase = .ending
            returning = false
            // GB-49: the line springs back into the crossed logo first (still grown, in the pull gap) ...
            let total = Int(Self.endDuration * 1000) + 40
            let first = Int(Double(total) * Self.returnAfter)
            try? await Task.sleep(for: .milliseconds(first))
            guard !Task.isCancelled, phase == .ending else { return }
            // ... then the logo springs back to its original size and returns to the top.
            returning = true
            try? await Task.sleep(for: .milliseconds(total - first))
            guard !Task.isCancelled, phase == .ending else { return }
            returning = false
            phase = .idle
            y = 0
            doneTick &+= 1
            haptics.done()
        }
    }

    /// DEBUG only: `-inlyPullTrace YES` appends every pull sample to Documents/pull-trace.csv
    /// (TESTING/assets/pull_trace_check.py measures 1:1 tracking, ticks and timings from it).
    func trace(_ event: String) {
        #if DEBUG
        PullTrace.shared.log(event, y: y, phase: "\(phase)", flat: flat, ticks: (thresholdTick, fireTick, doneTick))
        #endif
    }
}

#if DEBUG
import QuartzCore
@MainActor
final class PullTrace {
    static let shared = PullTrace()
    let on = UserDefaults.standard.bool(forKey: InlySettingsKey.pullTrace.rawValue)
    private var handle: FileHandle?
    private var link: CADisplayLink?
    private init() {
        guard on else { return }
        let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("pull-trace.csv")
        FileManager.default.createFile(atPath: url.path, contents: Data("t,event,y,phase,flat,threshold_tick,fire_tick,done_tick\n".utf8))
        handle = try? FileHandle(forWritingTo: url); handle?.seekToEndOfFile()
        let l = CADisplayLink(target: Ticker.shared, selector: #selector(Ticker.frame(_:)))
        l.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        l.add(to: .main, forMode: .common); link = l
    }
    func log(_ e: String, y: CGFloat, phase: String, flat: CGFloat, ticks: (Int, Int, Int)) {
        guard on else { return }
        let line = String(format: "%.5f,%@,%.2f,%@,%.4f,%d,%d,%d\n", CACurrentMediaTime(), e, y, phase, flat, ticks.0, ticks.1, ticks.2)
        handle?.write(Data(line.utf8))
    }
    /// One row per display frame (event "frame"; y = frame duration in ms) so dropped frames show as long gaps.
    final class Ticker: NSObject {
        static let shared = Ticker()
        private var last: CFTimeInterval = 0
        @objc func frame(_ l: CADisplayLink) {
            let dt = last == 0 ? 0 : (l.timestamp - last) * 1000; last = l.timestamp
            PullTrace.shared.log("frame", y: CGFloat(dt), phase: "-", flat: 0, ticks: (0, 0, 0))
        }
    }
}
#endif

/// Haptics for the Home refresh (Ry t838u/t839u), played by HomePull itself the moment each event happens:
///   threshold crossed  light impact   (pull is armed; release now refreshes)
///   refresh starts     medium impact  (released past the threshold, or tapped the logo)
///   line settles       soft impact    (sprung back into the crossed logo)
/// UIImpactFeedbackGenerator, prepared ahead: when a pull starts or the logo is tapped (light + medium), when armed (medium), when the refresh
/// starts (soft), so the Taptic Engine is awake before each tick. One generator per tick, nothing coalesced or
/// throttled. iOS skips them when System Haptics is off (Settings > Sounds & Haptics) or in Low Power heat limits.
/// DEBUG: -inlyNoHaptics YES turns them off (to measure their cost on the Simulator).
@MainActor
final class HomePullHaptics {
    #if canImport(UIKit)
    private let light = UIImpactFeedbackGenerator(style: .light)
    private let medium = UIImpactFeedbackGenerator(style: .medium)
    private let soft = UIImpactFeedbackGenerator(style: .soft)
    #endif
    #if DEBUG
    private let off = UserDefaults.standard.bool(forKey: InlySettingsKey.noHaptics.rawValue)
    #else
    private let off = false
    #endif
    /// Played events, in order (unit tests read this; also the DEBUG trace).
    private(set) var played: [String] = []

    func prepare() {
        guard !off else { return }
        #if canImport(UIKit)
        light.prepare(); medium.prepare()
        #endif
    }
    func threshold() {
        played.append("threshold"); guard !off else { return }
        #if canImport(UIKit)
        light.impactOccurred(); medium.prepare()
        #endif
    }
    func fire() {
        played.append("fire"); guard !off else { return }
        #if canImport(UIKit)
        medium.impactOccurred(); soft.prepare()
        #endif
    }
    func done() {
        played.append("done"); guard !off else { return }
        #if canImport(UIKit)
        // A quiet landing tap once the line is back in the cross. Soft, not another firm tick.
        soft.impactOccurred(intensity: 0.5)
        #endif
    }
}

/// Kept as the hook HubRootView attaches to the Home logo; the haptics now play from HomePull directly.
struct HomePullMark: ViewModifier {
    var pull: HomePull

    func body(content: Content) -> some View {
        content
    }
}
