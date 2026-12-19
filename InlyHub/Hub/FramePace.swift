import os
import QuartzCore
import SwiftUI

/// Touch probe plus a frame-rate hint. On ProMotion this asks for 120 while
/// the user is interacting, then rests at 80 — never 30, and never capped at 60.
/// `CADisableMinimumFrameDurationOnPhone` in Info.plist is what actually
/// unlocks 120 Hz for SwiftUI / Core Animation.
final class FramePace: NSObject {
    static let shared = FramePace()
    private var link: CADisplayLink?
    private var quiet: Timer?
    private var hooked = false
    /// Last touch-down anywhere in the window (CACurrentMediaTime).
    private(set) var lastTouch: CFTimeInterval = 0

    /// True when no finger has gone down for `seconds`. Used to start one-time heavy builds between gestures.
    func untouched(for seconds: CFTimeInterval) -> Bool {
        CACurrentMediaTime() - lastTouch >= seconds
    }

    /// Hardware-accelerated ranges (ProMotion 120/80 Hz; clamped to 60 Hz on iPhone 14).
    private static let hwInteractive = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
    private static let hwResting = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 80)
    /// Software fallback ranges when hardware acceleration is OFF (60 Hz interactive, 30 Hz resting).
    private static let swInteractive = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
    private static let swResting = CAFrameRateRange(minimum: 24, maximum: 60, preferred: 30)

    private static var interactive: CAFrameRateRange {
        InlyHardwareAcceleration.isEnabledOnDevice ? hwInteractive : swInteractive
    }
    private static var resting: CAFrameRateRange {
        InlyHardwareAcceleration.isEnabledOnDevice ? hwResting : swResting
    }

    func applyHardwareAccelerationProfile() {
        link?.preferredFrameRateRange = Self.interactive
    }

    func attach(_ window: UIWindow) {
        guard !hooked else { return }
        hooked = true
        let probe = PaceProbe(frame: window.bounds)
        probe.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        probe.isUserInteractionEnabled = true
        probe.backgroundColor = .clear
        window.addSubview(probe)
        let link = CADisplayLink(target: self, selector: #selector(tick))
        link.preferredFrameRateRange = Self.interactive
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    func note() {
        lastTouch = CACurrentMediaTime()
        link?.preferredFrameRateRange = Self.interactive
        quiet?.invalidate()
        quiet = Timer.scheduledTimer(withTimeInterval: 0.6, repeats: false) { _ in
            Task { @MainActor in
                FramePace.shared.settle()
            }
        }
    }

    private func settle() {
        link?.preferredFrameRateRange = Self.resting
    }

    @objc private func tick() {}
}

private final class PaceProbe: UIView {
    override func didMoveToWindow() {
        super.didMoveToWindow()
        if let window { FramePace.shared.attach(window) }
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        FramePace.shared.note()
        return nil
    }
}

struct PaceAnchor: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView {
        let view = UIView(frame: .zero)
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        DispatchQueue.main.async {
            if let window = view.window { FramePace.shared.attach(window) }
        }
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {}
}


/// Process start to first Metal / first SwiftUI frame, written to Documents/launch-time.txt.
nonisolated enum LaunchClock: Sendable {
    static let start = CACurrentMediaTime()
    private struct State: Sendable {
        var lines: [String] = []
        var written = false
    }
    private static let box = OSAllocatedUnfairLock(initialState: State())

    static func mark(_ name: String) {
        let ms = (CACurrentMediaTime() - start) * 1000
        let line = String(format: "%@ %.1f ms", name, ms)
        let snapshot = box.withLock { state -> [String] in
            state.lines.append(line)
            return state.lines
        }
        #if DEBUG
        print("Inly launch: \(line)")
        #endif
        guard let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
        try? snapshot.joined(separator: "\n").write(to: dir.appendingPathComponent("launch-time.txt"), atomically: true, encoding: .utf8)
    }
}

/// Main-thread hang log (over 100 ms between run-loop turns). Written to Documents/hangs.txt.
final class HangProbe {
    static let shared = HangProbe()
    private struct State: Sendable {
        var installed = false
        var last = CACurrentMediaTime()
        var lines: [String] = []
        var hangCount = 0
        var totalMs: Double = 0
    }
    private let box = OSAllocatedUnfairLock(initialState: State())
    /// Set and called from the main run loop only.
    var onLongHang: ((Double) -> Void)?

    var hangCount: Int { box.withLock { $0.hangCount } }
    var totalMs: Double { box.withLock { $0.totalMs } }

    static func install() { shared.install() }

    private func install() {
        let already = box.withLock { state -> Bool in
            if state.installed { return true }
            state.installed = true
            state.last = CACurrentMediaTime()
            return false
        }
        if already { return }
        let observer = CFRunLoopObserverCreateWithHandler(kCFAllocatorDefault, CFRunLoopActivity.beforeWaiting.rawValue, true, 0) { [self] _, _ in
            let now = CACurrentMediaTime()
            let result: (dt: Double, n: Int, line: String, snapshot: [String], total: Double)? = self.box.withLock { state in
                let dt = (now - state.last) * 1000
                state.last = now
                guard dt >= 100 else { return nil }
                state.hangCount += 1
                state.totalMs += dt
                let n = state.hangCount
                let line = String(format: "hang %.0f ms at +%.0f ms (n=%d)", dt, (now - LaunchClock.start) * 1000, n)
                state.lines.append(line)
                return (dt, n, line, state.lines, state.totalMs)
            }
            guard let result else { return }
            #if DEBUG
            print("Inly \(result.line)")
            #endif
            self.write(result.snapshot, count: result.n, total: result.total)
            if result.dt >= 2000 {
                self.onLongHang?(result.dt)
            }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
        LaunchClock.mark("hang probe on")
    }

    private func write(_ snapshot: [String], count: Int, total: Double) {
        guard let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
        let summary = String(format: "hangs %d  total %.0f ms\n", count, total)
        try? (summary + snapshot.joined(separator: "\n")).write(to: dir.appendingPathComponent("hangs.txt"), atomically: true, encoding: .utf8)
    }
}

/// Tap-to-visible timing for the dock and Settings. Written to Documents/response-time.txt.
enum ResponseClock {
    private static let lock = NSLock()
    private static var pending: (name: String, at: CFTimeInterval)?
    private static var lines: [String] = []

    static func tap(_ name: String) {
        lock.lock()
        pending = (name, CACurrentMediaTime())
        lock.unlock()
    }

    static func shown(_ name: String) {
        lock.lock()
        let p = pending
        pending = nil
        lock.unlock()
        guard let p else { return }
        let ms = (CACurrentMediaTime() - p.at) * 1000
        let line = String(format: "%@ %.1f ms", name, ms)
        #if DEBUG
        #if DEBUG
        print("Inly response: \(line)")
        #endif
        #endif
        lock.lock()
        lines.append(line)
        let snapshot = lines
        lock.unlock()
        guard let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
        try? snapshot.joined(separator: "\n").write(to: dir.appendingPathComponent("response-time.txt"), atomically: true, encoding: .utf8)
    }
}
