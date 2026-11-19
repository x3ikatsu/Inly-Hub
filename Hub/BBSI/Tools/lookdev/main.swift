// macOS look-dev harness: compiles the module's pure files natively and
// renders a contact sheet of weather states (no simulator needed).
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

@main
struct LookDev {
    static func main() {
        let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "lookdev.png"
        guard let gpu = BBSIGPU.shared else { print("no gpu"); return }
        let w = 420, h = 912
        var frames: [[UInt8]] = []
        var labels: [String] = []
        var t = BBSITimeline(params: .make(seed: 271_045, bias: BBSIBias(month: 7)))
        var got = Set<Int>()
        for _ in 0..<(60 * 900) {
            t.stepForward()
            let s = t.head
            if !got.contains(s.phase), s.phaseStep == min(38 * 60, s.phaseLen - 60) {
                got.insert(s.phase)
                frames.append(gpu.renderBGRA(BBSIFrame(state: s, time: s.seconds, params: t.params), width: w, height: h, sceneScale: 0.5))
                labels.append(String(format: "%@ h%.1f c%.2f/%.2f t%.2f d%.2f r%.2f", s.weatherPhase.label, s.hour, s.coverNear, s.coverFar, s.tower, s.dark, s.rain))
            }
            if got.count == 5 { break }
        }
        for hour in [7, 17] {
            var d = BBSITimeline(params: .make(seed: 4242, bias: BBSIBias(hour: hour, month: 7)))
            d.step(count: 70 * 60)
            frames.append(gpu.renderBGRA(BBSIFrame(state: d.head, time: d.seconds, params: d.params), width: w, height: h, sceneScale: 0.5))
            labels.append("seed4242 \(hour)h \(d.head.weatherPhase.label)")
        }
        let n = frames.count
        var sheet = [UInt8](repeating: 0, count: w * n * h * 4)
        for (c, b) in frames.enumerated() {
            for y in 0..<h { for x in 0..<(w * 4) { sheet[(y * w * n + c * w) * 4 + x] = b[y * w * 4 + x] } }
        }
        let cs = CGColorSpaceCreateDeviceRGB()
        let info = CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        let prov = CGDataProvider(data: Data(sheet) as CFData)!
        let img = CGImage(width: w * n, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * n * 4, space: cs, bitmapInfo: info, provider: prov, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
        let dst = CGImageDestinationCreateWithURL(URL(fileURLWithPath: out) as CFURL, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dst, img, nil)
        CGImageDestinationFinalize(dst)
        print(labels.joined(separator: "\n"))
    }
}
