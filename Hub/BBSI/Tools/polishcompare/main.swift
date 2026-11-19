// Before/after look harness: renders fixed (seed, hour, phase) moments
// natively on macOS so the old and new shaders can be compared 1:1.
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

@main
struct PolishCompare {
    static func save(_ b: [UInt8], _ w: Int, _ h: Int, _ path: String) {
        let cs = CGColorSpaceCreateDeviceRGB()
        let info = CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        let prov = CGDataProvider(data: Data(b) as CFData)!
        let img = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: cs, bitmapInfo: info, provider: prov, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
        let dst = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dst, img, nil)
        CGImageDestinationFinalize(dst)
    }
    static func main() {
        let dir = CommandLine.arguments[1], tag = CommandLine.arguments[2]
        let only = CommandLine.arguments.count > 3 ? CommandLine.arguments[3] : ""
        guard let gpu = BBSIGPU.shared else { print("no gpu"); return }
        let w = 603, h = 1311
        let cases: [(String, UInt64, Int, Int)] = [
            ("1-day-overhead-clouds", 271_045, 13, BBSIPhase.building.rawValue),
            ("2-storm-towers", 271_045, 13, BBSIPhase.storm.rawValue),
            ("2b-storm", 8_675_309, 16, BBSIPhase.storm.rawValue),
            ("4-storm-seed1234567", 1_234_567, 14, BBSIPhase.storm.rawValue),
            ("5-storm-seed4242", 4242, 11, BBSIPhase.storm.rawValue),
            ("3-after-rain-shafts", 271_045, 13, BBSIPhase.afterRain.rawValue),
            ("3b-breaking-shafts", 271_045, 13, BBSIPhase.breaking.rawValue),
        ]
        for (name, seed, hour, phase) in cases where only.isEmpty || name.hasPrefix(only) {
            var t = BBSITimeline(params: .make(seed: seed, bias: BBSIBias(hour: hour, month: 7)))
            var done = false
            for _ in 0..<(60 * 1500) {
                t.stepForward()
                let s = t.head
                if s.phase == phase, s.phaseStep == min(38 * 60, s.phaseLen - 60) {
                    for enh in [false, true] {
                        let b = gpu.renderBGRA(BBSIFrame(state: s, time: s.seconds, params: t.params, enhanced: enh), width: w, height: h, sceneScale: enh ? 0.66 : 0.5)
                        save(b, w, h, "\(dir)/\(name)\(enh ? "-enhanced" : "")-\(tag).png")
                    }
                    print(String(format: "%@ seed %llu hour %.1f t=%.0fs c%.2f/%.2f tw%.2f d%.2f r%.2f sh%.2f", name, seed, s.hour, s.seconds, s.coverNear, s.coverFar, s.tower, s.dark, s.rain, s.shafts))
                    done = true
                    break
                }
            }
            if !done { print("\(name): not found") }
        }
    }
}
