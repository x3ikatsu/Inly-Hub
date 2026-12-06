// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// The Home logo reacts to Zoey's voice (Ry's Nov 29 design, in this build 1 Dec 2026). Public InlyHub only.
//
// While Zoey's own playback is audible, a cloud of fine #690008 points taken from the master logo's own pixels swells
// and scatters out from the mark with her voice level, then settles. The mark itself is never redrawn, recoloured,
// tinted or moved: it is the same InlyAppLogo, and the points are a separate layer on top. No white; #000000 behind.
//   - Level source: ZoeyVoiceMeter (a tap on Zoey's playback nodes). Never the microphone, even during hold-to-talk.
//   - Pull to refresh (HomePull): the pull animation wins. The voice weight eases to 0 while the logo is pulled and
//     eases back after it, so nothing jumps.
//   - Reduce Motion: no moving points, only a gentle red glow whose opacity follows the voice.
//   - Cost: 30 fps, at most 320 points, and nothing runs at all while Zoey is silent.
//   - Tap (only when INLY_ZOEY_CHAT is compiled in): the logo opens Zoey's chat. With the flag off the logo takes no
//     touches and says nothing about Zoey, so the public build never offers what isn't there.

#if !INLY_ADMIN
import SwiftUI
import UIKit

/// The master logo's point set, sampled once from the InlyLogo asset's alpha channel.
@MainActor
enum ZoeyLogoPointSet {
    static let points: [(x: Double, y: Double)] = {
        guard let cg = UIImage(named: InlyAppLogo.assetName)?.cgImage else { return [] }
        let n = 128
        var bytes = [UInt8](repeating: 0, count: n * n)
        let ok = bytes.withUnsafeMutableBytes { raw -> Bool in
            guard let ctx = CGContext(data: raw.baseAddress, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue) else { return false }
            ctx.interpolationQuality = .high
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: n, height: n))
            return true
        }
        guard ok else { return [] }
        // CGContext rows run bottom-up; flip so y grows downward like SwiftUI.
        var flipped = [UInt8](repeating: 0, count: n * n)
        for y in 0..<n { for x in 0..<n { flipped[y * n + x] = bytes[(n - 1 - y) * n + x] } }
        return ZoeyLogoPoints.select(alpha: flipped, width: n, height: n)
    }()
}

/// Per-view driver: holds the value-type state between frames.
@MainActor
private final class ZoeyLogoDriver {
    var state = ZoeyLogoDriveState()
    var last: TimeInterval = 0
    func frame(now: TimeInterval, pullActive: Bool, reduceMotion: Bool) -> ZoeyLogoDriveState.Frame {
        let dt = last == 0 ? 1.0 / Double(ZoeyVoiceLevel.framesPerSecond) : min(0.2, max(0, now - last))
        last = now
        return state.step(rawLevel: ZoeyVoiceMeter.level, pullActive: pullActive, reduceMotion: reduceMotion, dt: dt)
    }
}

/// The point layer. `size` is the logo's side in points; the layer is centred on the logo and reaches beyond it.
struct ZoeyVoiceParticles: View {
    var size: CGFloat
    var pullActive: Bool = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var driver = ZoeyLogoDriver()

    var body: some View {
        // A 4 Hz check decides whether anything needs to run; the 30 fps layer exists only while Zoey is audible
        // or the reaction is still settling.
        TimelineView(.periodic(from: .now, by: 0.25)) { _ in
            if ZoeyVoiceMeter.isLive || driver.state.isSettling || pullActive {
                layer
            } else {
                Color.clear.frame(width: size, height: size)
            }
        }
        .frame(width: size, height: size)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var layer: some View {
        let reach = size * 2.4
        return TimelineView(.animation(minimumInterval: 1.0 / Double(ZoeyVoiceLevel.framesPerSecond))) { tl in
            let t = tl.date.timeIntervalSinceReferenceDate
            let f = driver.frame(now: t, pullActive: pullActive, reduceMotion: reduceMotion)
            ZStack {
                if f.glow > 0.004 {
                    Circle()
                        .fill(RadialGradient(colors: [InlyCrimson.brand.opacity(f.glow), InlyCrimson.brand.opacity(0)],
                                             center: .center, startRadius: 0, endRadius: size * 0.75))
                        .frame(width: size * 1.6, height: size * 1.6)
                }
                if f.alpha > 0.004 {
                    Canvas { ctx, canvas in
                        let origin = CGPoint(x: (canvas.width - size) / 2, y: (canvas.height - size) / 2)
                        for (i, p) in ZoeyLogoPointSet.points.enumerated() {
                            let o = ZoeyParticle.offset(index: i, base: p, swell: f.swell, scatter: f.scatter, time: t)
                            let x = origin.x + CGFloat(p.x + o.dx) * size
                            let y = origin.y + CGFloat(p.y + o.dy) * size
                            let r = CGFloat(o.radius) * max(0.6, size / 88)
                            ctx.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)),
                                     with: .color(InlyCrimson.brand.opacity(f.alpha * o.alpha)))
                        }
                    }
                    .frame(width: reach, height: reach)
                }
            }
            .frame(width: size, height: size)
        }
    }
}

extension View {
    /// The voice reaction on a Home logo, plus (only with INLY_ZOEY_CHAT) the tap that opens Zoey.
    func zoeyLogoVoice(size: CGFloat, pullActive: Bool = false, onTap: (() -> Void)? = nil) -> some View {
        modifier(ZoeyLogoVoice(size: size, pullActive: pullActive, onTap: onTap))
    }
}

private struct ZoeyLogoVoice: ViewModifier {
    var size: CGFloat
    var pullActive: Bool
    var onTap: (() -> Void)?

    func body(content: Content) -> some View {
        content
            .overlay { ZoeyVoiceParticles(size: size, pullActive: pullActive) }
            .modifier(ZoeyLogoTap(onTap: onTap))
    }
}

/// Tap to open Zoey. Compiled in only with INLY_ZOEY_CHAT, which is off in the public build (her chat isn't public yet).
private struct ZoeyLogoTap: ViewModifier {
    var onTap: (() -> Void)?
    func body(content: Content) -> some View {
        #if INLY_ZOEY_CHAT
        if let onTap {
            content
                .contentShape(Rectangle())
                .onTapGesture { onTap() }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Inly")
                .accessibilityHint("Opens Zoey")
                .accessibilityAddTraits(.isButton)
                .accessibilityIdentifier("home-logo-zoey")
        } else {
            content
        }
        #else
        content
        #endif
    }
}

#if DEBUG
/// Simulator demo (`-inlyZoeyLogoDemo YES`): Zoey's own bundled lines play through the real Calm voice engine, so the
/// meter sees genuine playback. Debug builds only; it is how the review video is recorded.
@MainActor
enum ZoeyLogoDemo {
    static var on: Bool { UserDefaults.standard.bool(forKey: "inlyZoeyLogoDemo") }
    private static var task: Task<Void, Never>?
    static func startIfNeeded() {
        guard on, task == nil else { return }
        task = Task { @MainActor in
            CalmWhisperAudio.shared.start()
            try? await Task.sleep(for: .seconds(1.5))
            let ids = ["open", "in1", "hold1", "out1", "close"]
            var i = 0
            while !Task.isCancelled {
                CalmWhisperAudio.shared.say(ids[i % ids.count])
                i += 1
                try? await Task.sleep(for: .seconds(7))
            }
        }
    }
}
#endif
#endif
