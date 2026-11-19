import AVFoundation
import CoreGraphics
import CoreText
import Foundation
import ImageIO
import QuartzCore
import Testing
import UniformTypeIdentifiers
@testable import BBSI

/// Perf probes and artifact capture. Artifacts are written when BBSI_OUT is
/// set (pass TEST_RUNNER_BBSI_OUT=/path to xcodebuild).
@MainActor
struct PerfTests {
    @Test func simAndGPUCost() throws {
        var lines: [String] = []
        var t = BBSITimeline(params: .make(seed: 271_045))
        let t0 = CACurrentMediaTime()
        t.step(count: 3600)
        let simMs = (CACurrentMediaTime() - t0) * 1000 / 3600
        lines.append(String(format: "weather sim step (16 substeps): %.4f ms per 1/60 s step (CPU)", simMs))

        let cache = BBSIRewindCache(t)
        let r0 = CACurrentMediaTime()
        var worst = 0.0
        for n in stride(from: 3600, through: 0, by: -1) {
            let f0 = CACurrentMediaTime()
            _ = cache.state(atStep: n)
            cache.prefetch(below: n)
            worst = max(worst, (CACurrentMediaTime() - f0) * 1000)
        }
        lines.append(String(format: "reverse replay, all 3600 steps at 1 step/frame with prefetch: %.2f ms total, worst frame %.2f ms", (CACurrentMediaTime() - r0) * 1000, worst))

        let gpu = try #require(BBSIGPU.shared)
        let w = 1206, h = 2622 // 2x-ish drawable of a 6.3" Pro
        let fr = BBSIFrame(state: t.head, time: t.seconds, params: t.params)
        let enh = BBSIFrame(state: t.head, time: t.seconds, params: t.params, enhanced: true, unravel: 0.5)
        let tiers: [(String, BBSIFrame, Float, Int)] = [
            ("Pro forward  (scene 0.50)", fr, 0.5, 60),
            ("Pro Enough   (scene 0.66, HQ)", enh, 0.66, 60),
            ("14 forward   (scene 0.42)", fr, 0.42, 30),
            ("14 Enough    (scene 0.60, HQ)", enh, 0.6, 30),
        ]
        for (name, f, s, target) in tiers {
            _ = gpu.timeFrame(f, width: w, height: h, sceneScale: s)
            var ms: [Double] = []
            for _ in 0..<40 { ms.append(gpu.timeFrame(f, width: w, height: h, sceneScale: s)) }
            let c0 = CACurrentMediaTime()
            for _ in 0..<20 { _ = gpu.timeFrame(f, width: w, height: h, sceneScale: s) }
            let wallMs = (CACurrentMediaTime() - c0) * 1000 / 20
            ms.sort()
            let med = ms[ms.count / 2], p90 = ms[Int(Double(ms.count) * 0.9)]
            lines.append(String(format: "%@ %dx%d: GPU median %.2f ms, p90 %.2f ms, wall %.2f ms/frame (target %d fps, budget %.1f ms)",
                                name, w, h, med, p90, wallMs, target, 1000 / Double(target)))
        }
        let text = lines.joined(separator: "\n")
        print("BBSI PERF\n" + text)
        if let out = Capture.outDir { try? text.write(to: out.appendingPathComponent("perf-sim.txt"), atomically: true, encoding: .utf8) }
    }
}

@MainActor
enum Capture {
    static var outDir: URL? {
        guard let p = ProcessInfo.processInfo.environment["BBSI_OUT"], !p.isEmpty else { return nil }
        let u = URL(fileURLWithPath: p, isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }

    static func image(_ bytes: [UInt8], _ w: Int, _ h: Int) -> CGImage? {
        let cs = CGColorSpaceCreateDeviceRGB()
        let info = CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        guard let prov = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: cs, bitmapInfo: info,
                       provider: prov, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }

    static func png(_ img: CGImage, _ url: URL) {
        guard let d = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else { return }
        CGImageDestinationAddImage(d, img, nil)
        CGImageDestinationFinalize(d)
    }

    static func label(_ bytes: inout [UInt8], _ w: Int, _ h: Int, _ text: String) {
        let cs = CGColorSpaceCreateDeviceRGB()
        bytes.withUnsafeMutableBytes { raw in
            guard let ctx = CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: cs,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return }
            let font = CTFontCreateWithName("HelveticaNeue-Medium" as CFString, CGFloat(w) / 30, nil)
            let attrs: [NSAttributedString.Key: Any] = [
                NSAttributedString.Key(kCTFontAttributeName as String): font,
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(red: 1, green: 0.89, blue: 0.88, alpha: 0.85),
            ]
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attrs))
            ctx.textPosition = CGPoint(x: CGFloat(w) * 0.06, y: CGFloat(h) * 0.035)
            CTLineDraw(line, ctx)
        }
    }

    final class Clip {
        let writer: AVAssetWriter
        let input: AVAssetWriterInput
        let adaptor: AVAssetWriterInputPixelBufferAdaptor
        let w: Int, h: Int, fps: Int32
        var n: Int64 = 0

        init?(_ url: URL, w: Int, h: Int, fps: Int32) {
            try? FileManager.default.removeItem(at: url)
            guard let wr = try? AVAssetWriter(outputURL: url, fileType: .mp4) else { return nil }
            let inp = AVAssetWriterInput(mediaType: .video, outputSettings: [
                AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: w, AVVideoHeightKey: h,
                AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 8_000_000],
            ])
            inp.expectsMediaDataInRealTime = false
            let ad = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: inp, sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: w, kCVPixelBufferHeightKey as String: h,
            ])
            wr.add(inp)
            guard wr.startWriting() else { return nil }
            wr.startSession(atSourceTime: .zero)
            writer = wr; input = inp; adaptor = ad; self.w = w; self.h = h; self.fps = fps
        }

        func append(_ bytes: [UInt8]) {
            while !input.isReadyForMoreMediaData { Thread.sleep(forTimeInterval: 0.002) }
            var pb: CVPixelBuffer?
            CVPixelBufferCreate(nil, w, h, kCVPixelFormatType_32BGRA, nil, &pb)
            guard let pb else { return }
            CVPixelBufferLockBaseAddress(pb, [])
            let dst = CVPixelBufferGetBaseAddress(pb)!
            let bpr = CVPixelBufferGetBytesPerRow(pb)
            bytes.withUnsafeBytes { src in
                for y in 0..<h { memcpy(dst + y * bpr, src.baseAddress! + y * w * 4, w * 4) }
            }
            CVPixelBufferUnlockBaseAddress(pb, [])
            adaptor.append(pb, withPresentationTime: CMTime(value: n, timescale: fps))
            n += 1
        }

        func finish() async {
            input.markAsFinished()
            await writer.finishWriting()
        }
    }

    static func wav(_ samples: [Float], _ url: URL, sr: Double = 48_000) throws {
        let fmt = AVAudioFormat(standardFormatWithSampleRate: sr, channels: 1)!
        let f = try AVAudioFile(forWriting: url, settings: [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: sr, AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 16])
        let b = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: AVAudioFrameCount(samples.count))!
        b.frameLength = AVAudioFrameCount(samples.count)
        samples.withUnsafeBufferPointer { b.floatChannelData![0].update(from: $0.baseAddress!, count: samples.count) }
        try f.write(from: b)
    }
}

@MainActor
struct CaptureTests {
    /// Quick look-dev sheet: each phase at small size (BBSI_OUT only).
    @Test(.enabled(if: CaptureTests.enabled)) func lookdevSheet() throws {
        let out = try #require(Capture.outDir)
        let gpu = try #require(BBSIGPU.shared)
        let w = 300, h = 652
        let (t, found) = Self.findMoments(seed: 271_045, bias: BBSIBias(month: 7))
        var sheet = [UInt8](repeating: 0, count: w * 6 * h * 4)
        var col = 0
        for (_, step) in found.sorted(by: { $0.value < $1.value }).prefix(5) {
            let st = t.state(atStep: step)
            let b = gpu.renderBGRA(BBSIFrame(state: st, time: st.seconds, params: t.params), width: w, height: h, sceneScale: 0.5)
            for y in 0..<h { for x in 0..<(w * 4) { sheet[(y * w * 6 + col * w) * 4 + x] = b[y * w * 4 + x] } }
            col += 1
        }
        var day = BBSITimeline(params: .make(seed: 4242, bias: BBSIBias(hour: 17, month: 7)))
        day.step(count: 70 * 60)
        let b = gpu.renderBGRA(BBSIFrame(state: day.head, time: day.seconds, params: day.params), width: w, height: h, sceneScale: 0.5)
        for y in 0..<h { for x in 0..<(w * 4) { sheet[(y * w * 6 + 5 * w) * 4 + x] = b[y * w * 4 + x] } }
        if let img = Capture.image(sheet, w * 6, h) { Capture.png(img, out.appendingPathComponent("_lookdev.png")) }
    }

    nonisolated static var enabled: Bool { !(ProcessInfo.processInfo.environment["BBSI_OUT"] ?? "").isEmpty }

    /// Find a seed's first well-settled moment in each phase, plus a lit storm.
    static func findMoments(seed: UInt64, bias: BBSIBias? = nil, maxMinutes: Int = 20) -> (BBSITimeline, [String: Int]) {
        var t = BBSITimeline(params: .make(seed: seed, bias: bias))
        var found: [String: Int] = [:]
        for _ in 0..<(maxMinutes * 3600) {
            t.stepForward()
            let s = t.head
            let name = "\(s.phase)-" + s.weatherPhase.label.lowercased().replacingOccurrences(of: " ", with: "-")
            if found[name] == nil, s.phaseStep == min(38 * 60, s.phaseLen - 60) { found[name] = s.step }
            if s.phase == 2, found["2-storm-lightning"] == nil, s.step - s.boltStep == 20, s.boltPower > 0.3 { found["2-storm-lightning"] = s.step }
            if found.count >= 6 { break }
        }
        return (t, found)
    }

    @Test(.enabled(if: CaptureTests.enabled)) func stills() throws {
        let out = try #require(Capture.outDir)
        let gpu = try #require(BBSIGPU.shared)
        let w = 1206, h = 2622
        var log: [String] = []
        for seed: UInt64 in [271_045, 8_675_309] {
            let (t, found) = Self.findMoments(seed: seed, bias: BBSIBias(month: 7))
            for (name, step) in found.sorted(by: { $0.value < $1.value }) {
                let st = t.state(atStep: step)
                let fr = BBSIFrame(state: st, time: st.seconds, params: t.params)
                let bytes = gpu.renderBGRA(fr, width: w, height: h, sceneScale: 0.5)
                let file = "bbsi-weather-seed\(seed)-\(name)-t\(Int(st.seconds))s.png"
                if let img = Capture.image(bytes, w, h) { Capture.png(img, out.appendingPathComponent(file)) }
                log.append(String(format: "%@  hour %.1f  cover %.2f/%.2f tower %.2f dark %.2f rain %.2f haze %.2f shafts %.2f", file, st.hour, st.coverNear, st.coverFar, st.tower, st.dark, st.rain, st.haze, st.shafts))
            }
        }
        // Same storm moment, enhanced (Enough quality), for comparison.
        let (t, found) = Self.findMoments(seed: 271_045, bias: BBSIBias(month: 7))
        if let step = found["2-storm"] ?? found.values.max() {
            let st = t.state(atStep: step)
            let hq = gpu.renderBGRA(BBSIFrame(state: st, time: st.seconds, params: t.params, enhanced: true, unravel: 0.3), width: w, height: h, sceneScale: 0.75)
            if let img = Capture.image(hq, w, h) { Capture.png(img, out.appendingPathComponent("bbsi-weather-seed271045-storm-ENHANCED.png")) }
        }
        // Localized time of day: same seed at 3 local hours.
        for hour in [2, 7, 18] {
            var tt = BBSITimeline(params: .make(seed: 4242, bias: BBSIBias(hour: hour, month: 11)))
            tt.step(count: 50 * 60)
            let b = gpu.renderBGRA(BBSIFrame(state: tt.head, time: tt.seconds, params: tt.params), width: w, height: h, sceneScale: 0.5)
            if let img = Capture.image(b, w, h) { Capture.png(img, out.appendingPathComponent("bbsi-weather-seed4242-local-\(hour)h-november.png")) }
        }
        try log.joined(separator: "\n").write(to: out.appendingPathComponent("weather-stills.txt"), atomically: true, encoding: .utf8)
    }

    @Test(.enabled(if: CaptureTests.enabled)) func forwardClips() async throws {
        let out = try #require(Capture.outDir)
        let gpu = try #require(BBSIGPU.shared)
        let w = 604, h = 1312
        let (base, found) = Self.findMoments(seed: 271_045, bias: BBSIBias(month: 7))
        // Real-time 12 s around a lightning strike in the storm.
        let strike = found["2-storm-lightning"] ?? found["2-storm"] ?? 600
        var t = BBSITimeline(params: base.params)
        t.step(count: max(strike - 18 - 4 * 60, 0))
        let clip = try #require(Capture.Clip(out.appendingPathComponent("bbsi-weather-forward-storm-realtime-12s.mp4"), w: w, h: h, fps: 30))
        for _ in 0..<(12 * 30) {
            t.step(count: 2)
            clip.append(gpu.renderBGRA(BBSIFrame(state: t.head, time: t.seconds, params: t.params), width: w, height: h, sceneScale: 0.5))
        }
        await clip.finish()

        // Time-lapse: 6 sim minutes in 18 s (20x), a front rolling through.
        var tl = BBSITimeline(params: base.params)
        let lapse = try #require(Capture.Clip(out.appendingPathComponent("bbsi-weather-forward-TIMELAPSE-20x-6min.mp4"), w: w, h: h, fps: 30))
        for i in 0..<(18 * 30) {
            tl.step(count: 40)
            var b = gpu.renderBGRA(BBSIFrame(state: tl.head, time: tl.seconds, params: tl.params), width: w, height: h, sceneScale: 0.5)
            if i % 1 == 0 { Capture.label(&b, w, h, "forward \u{00B7} TIMELAPSE 20\u{00D7} \u{00B7} \(tl.head.weatherPhase.label)") }
            lapse.append(b)
        }
        await lapse.finish()
    }

    @Test(.enabled(if: CaptureTests.enabled)) func enoughReverseClip() async throws {
        let out = try #require(Capture.outDir)
        let gpu = try #require(BBSIGPU.shared)
        let w = 604, h = 1312
        let store = BBSIStore(directory: URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("bbsi-cap-\(UUID().uuidString)"))
        let e = BBSIFeedEngine(store: store, seed: 271_045, audio: false)
        _ = ReverseTests.run(e, seconds: 300, dt: 0.1)
        e.enough()
        let d = e.unravelDuration
        let clipSeconds = 18.0
        let speed = d / clipSeconds
        let clip = try #require(Capture.Clip(out.appendingPathComponent("bbsi-weather-enough-reverse-PREVIEW-\(Int(speed))x-speed.mp4"), w: w, h: h, fps: 30))
        let frames = Int(clipSeconds * 30)
        for i in 0...frames {
            let p = Double(i) / Double(frames)
            let fr = e.unravelFrame(progress: p)
            var b = gpu.renderBGRA(fr, width: w, height: h, sceneScale: 0.75)
            let left = Int(((1 - p) * d).rounded(.up))
            Capture.label(&b, w, h, String(format: "Enough \u{00B7} PREVIEW %d\u{00D7} \u{00B7} %d:%02d left \u{00B7} %@", Int(speed), left / 60, left % 60, fr.state.weatherPhase.label))
            clip.append(b)
        }
        let first = gpu.renderBGRA(e.unravelFrame(progress: 1), width: w, height: h, sceneScale: 0.75)
        for i in 0..<60 {
            var b = first
            let fade = Float(i) / 60
            for k in stride(from: 0, to: b.count, by: 4) { for c in 0..<3 { b[k + c] = UInt8(Float(b[k + c]) * (1 - fade)) } }
            Capture.label(&b, w, h, "first sky \u{00B7} gentle close")
            clip.append(b)
        }
        await clip.finish()
        if let img = Capture.image(first, w, h) { Capture.png(img, out.appendingPathComponent("bbsi-weather-enough-final-first-sky.png")) }
        let s0 = BBSISim.initial(e.params)
        let fwd0 = gpu.renderBGRA(BBSIFrame(state: s0, time: 0, params: e.params, enhanced: true, unravel: 1), width: w, height: h, sceneScale: 0.75)
        #expect(fwd0 == first)
        try String(format: "session %.0f s, unravel %.0f s, preview %.1fx", e.timeline.seconds, d, speed).write(to: out.appendingPathComponent("enough-preview.txt"), atomically: true, encoding: .utf8)
    }

    @Test(.enabled(if: CaptureTests.enabled)) func soundscapeSamples() throws {
        let out = try #require(Capture.outDir)
        let p = BBSIParams.make(seed: 271_045)
        let v = BBSIVoice(params: p, restore: nil)
        v.set { $0.master = 0.8; $0.reveal = 0.3; $0.rain = 0.85; $0.wind = 0.8; $0.dark = 0.9; $0.thunderAt = 3; $0.thunderPower = 0.9 }
        var fwd = AudioTests.render(v, seconds: 20)
        let stay = BBSICue.stay.samples(sampleRate: 48_000, root: p.droneRoot)
        for i in 0..<stay.count { fwd[48_000 * 12 + i] += stay[i] }
        try Capture.wav(fwd, out.appendingPathComponent("bbsi-soundscape-storm-20s-rain-wind-thunder-stay-cue.wav"))

        // Last 40 s of an Enough, real time: rewind slows, pitch sinks, fades to silence.
        let d = 360.0, from = 150.0
        var tail: [Float] = []
        let w = BBSIVoice(params: p, restore: nil)
        let n = 512
        var buf = [Float](repeating: 0, count: n)
        var wall = d - 40
        while wall < d + 4 {
            let prog = min(wall / d, 1)
            w.set {
                $0.master = 0.8
                $0.unravel = Float(prog)
                $0.rate = -BBSIStretch.rate(progress: prog, from: from, duration: d)
                $0.simTime = BBSIStretch.simTime(progress: prog, from: from)
                $0.rain = Float(0.5 * (1 - prog))
                $0.wind = Float(0.6 * (1 - prog))
            }
            buf.withUnsafeMutableBufferPointer { w.render(left: $0.baseAddress!, right: nil, frames: n, sampleRate: 48_000) }
            tail += buf
            wall += Double(n) / 48_000
        }
        try Capture.wav(tail, out.appendingPathComponent("bbsi-soundscape-enough-last40s-to-silence.wav"))
        let cue = BBSICue.enough.samples(sampleRate: 48_000, root: p.droneRoot)
        try Capture.wav(cue, out.appendingPathComponent("bbsi-cue-enough.wav"))
        try Capture.wav(stay, out.appendingPathComponent("bbsi-cue-stay.wav"))
    }
}
