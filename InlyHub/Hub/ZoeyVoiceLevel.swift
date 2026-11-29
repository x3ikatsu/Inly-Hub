// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Home logo voice reaction (29 Nov 2026). One shared playback-level source for the Home header mark and the
// nav-bar Home slot. Driven only from Zoey's output / player node, never from the microphone, so the iPhone's
// mic indicator never lights for this animation. Updates are cheap (a few smoothed bands, about 90 Hz) and
// the heavy work stays off the main thread.
//
// Opening Zoey goes through ZoeyChatRoute.open(): the route carries no house, title, or other context, and
// nothing is written to her memory here. Callers must not attach H3r (or LUV) state.

import Foundation
#if canImport(AVFoundation)
import AVFoundation
#endif
#if canImport(QuartzCore)
import QuartzCore
#endif
#if canImport(Accelerate)
import Accelerate
#endif

#if INLY_ZOEY_CHAT && !INLY_ADMIN
/// Shared playback meter. The views only read `level`, `bands`, and `isPlaying`.
@MainActor
@Observable
final class ZoeyVoiceLevel {
    static let shared = ZoeyVoiceLevel()

    /// Smoothed overall level, 0...1.
    private(set) var level: CGFloat = 0
    /// Smoothed low / mid / high bands, 0...1, already heavy-smoothed (calm, not jittery).
    private(set) var bands: SIMD3<Float> = .zero
    /// True while Zoey's playback is producing level (or the debug fake is running).
    private(set) var isPlaying: Bool = false

    /// DEBUG / simulator: `-inlyZoeyVoiceFake YES` (also read from UserDefaults, like the other `-inly*` flags).
    static let fakeArgument = "-inlyZoeyVoiceFake"
    static let fakeKey = "inlyZoeyVoiceFake"

    /// About 90 Hz published updates.
    private static let publishHz: Double = 90
    private static let attack: Float = 0.18   // heavy rise, close to HomeMarkView.follow
    private static let release: Float = 0.28  // heavier fall, so it settles like breath
    nonisolated private static let floor: Float = 0.03

    private var fake = false
    private var started = false
    private var smooth: SIMD3<Float> = .zero
    private var smoothLevel: Float = 0
    private var lastPublish: CFTimeInterval = 0
    #if canImport(AVFoundation)
    private var tapped: AVAudioNode?
    #endif
    #if canImport(QuartzCore)
    private var link: CADisplayLink?
    #endif
    private var fakeStart: CFTimeInterval = 0

    private init() {}

    /// Call once from the hub. Safe to call again. Starts the fake meter when the launch argument is on.
    func start() {
        guard !started else { return }
        started = true
        fake = Self.fakeEnabled
        if fake { startFake() }
    }

    /// Attach to Zoey's playback or player output node. Never pass the input / microphone node.
    #if canImport(AVFoundation)
    func attachPlayback(_ node: AVAudioNode) {
        start()
        // Playback / mixer output only. Never the microphone (engine.inputNode).
        if node is AVAudioInputNode { return }
        detach()
        let format = node.outputFormat(forBus: 0)
        guard format.channelCount > 0, format.sampleRate > 0 else { return }
        tapped = node
        let want = AVAudioFrameCount(max(256, min(1024, format.sampleRate / 40)))
        node.installTap(onBus: 0, bufferSize: want, format: format) { [weak self] buffer, _ in
            self?.consume(buffer)
        }
    }
    #endif

    func detach() {
        #if canImport(AVFoundation)
        if let node = tapped {
            node.removeTap(onBus: 0)
            tapped = nil
        }
        #endif
    }

    private static var fakeEnabled: Bool {
        let args = ProcessInfo.processInfo.arguments
        if let i = args.firstIndex(of: fakeArgument) {
            if args.indices.contains(i + 1) {
                let v = args[i + 1].lowercased()
                if v == "no" || v == "0" || v == "false" { return false }
            }
            return true
        }
        return UserDefaults.standard.bool(forKey: fakeKey)
    }

    private func startFake() {
        #if canImport(QuartzCore)
        fakeStart = CACurrentMediaTime()
        let l = CADisplayLink(target: FakeTick.shared, selector: #selector(FakeTick.tick(_:)))
        l.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 90)
        l.add(to: .main, forMode: .common)
        link = l
        #else
        fakeStart = ProcessInfo.processInfo.systemUptime
        #endif
    }

    fileprivate func fakeStep(_ now: CFTimeInterval) {
        let t = now - fakeStart
        // Calm speech-like envelope: slow breath plus soft syllables. No hard beats, no bars.
        let breath = 0.55 + 0.45 * Float(0.5 - 0.5 * cos(t * 2 * Double.pi / 3.6))
        let syl = 0.35 + 0.65 * Float(max(0, sin(t * 2 * Double.pi * 2.4)))
        let syl2 = 0.35 + 0.65 * Float(max(0, sin(t * 2 * Double.pi * 2.4 + 0.7)))
        let raw = SIMD3<Float>(breath * syl, breath * (0.6 * syl + 0.4 * syl2), breath * syl2)
        publish(raw, talking: true)
    }

    #if canImport(AVFoundation)
    nonisolated private func consume(_ buffer: AVAudioPCMBuffer) {
        guard let ch = buffer.floatChannelData else { return }
        let n = Int(buffer.frameLength)
        guard n > 8 else { return }
        let frames = UnsafeBufferPointer(start: ch[0], count: n)
        var sum: Float = 0
        var low: Float = 0
        var mid: Float = 0
        var high: Float = 0
        // Cheap 3-band energy: block RMS plus two one-pole split points. No FFT, no allocations.
        var lp: Float = 0
        var bp: Float = 0
        let aLow: Float = 0.08
        let aMid: Float = 0.28
        for i in 0..<n {
            let x = frames[i]
            sum += x * x
            lp += aLow * (x - lp)
            let h = x - lp
            bp += aMid * (h - bp)
            let hi = h - bp
            low += lp * lp
            mid += bp * bp
            high += hi * hi
        }
        let inv = 1 / Float(n)
        func amp(_ e: Float) -> Float {
            let r = sqrt(e * inv)
            return max(0, min(1, (r - Self.floor) / (0.22 - Self.floor)))
        }
        let raw = SIMD3<Float>(amp(low), amp(mid), amp(high))
        let rms = amp(sum)
        let talking = rms > 0.04
        DispatchQueue.main.async { [weak self] in
            self?.publish(raw, talking: talking)
        }
    }
    #endif

    private func publish(_ raw: SIMD3<Float>, talking: Bool) {
        let now = ProcessInfo.processInfo.systemUptime
        if now - lastPublish < (1 / Self.publishHz) { return }
        lastPublish = now
        func step(_ cur: Float, _ target: Float) -> Float {
            let coef = target > cur ? Self.attack : Self.release
            // coef is a time constant in seconds; convert at ~90 Hz.
            let a = 1 - exp(-1 / (coef * Float(Self.publishHz)))
            return cur + (target - cur) * a
        }
        let t0 = talking ? raw.x : 0
        let t1 = talking ? raw.y : 0
        let t2 = talking ? raw.z : 0
        smooth = SIMD3(step(smooth.x, t0), step(smooth.y, t1), step(smooth.z, t2))
        let peak = max(smooth.x, max(smooth.y, smooth.z))
        smoothLevel = step(smoothLevel, talking ? peak : 0)
        let shown = smoothLevel > 0.02
        level = CGFloat(min(max(smoothLevel, 0), 1))
        bands = SIMD3(smooth.x, smooth.y, smooth.z)
        if isPlaying != shown { isPlaying = shown }
        HomeMarkMotion.shared.voiceDidUpdate(talking: shown)
    }

    #if canImport(QuartzCore)
    final class FakeTick: NSObject {
        static let shared = FakeTick()
        @objc func tick(_ l: CADisplayLink) {
            MainActor.assumeIsolated {
                ZoeyVoiceLevel.shared.fakeStep(l.timestamp)
            }
        }
    }
    #endif
}

/// The only way the Home logo and the off-Home nav mark open Zoey.
/// `open()` takes no title, house, or other context and writes nothing to her memory.
@MainActor
enum ZoeyChatRoute {
    static weak var presenter: ChatPresenter?

    static func bind(_ chat: ChatPresenter) {
        presenter = chat
    }

    static func open() {
        presenter?.open()
    }

    static func close() {
        presenter?.close()
    }
}
#endif
