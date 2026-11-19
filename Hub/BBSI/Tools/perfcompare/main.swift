// Native GPU cost harness (macOS): same frames and tiers as PerfTests, run
// against any source tree so pass N and pass N+1 compare 1:1 on one GPU.
import Foundation
import QuartzCore

@main
struct PerfCompare {
    static func main() {
        guard let gpu = BBSIGPU.shared else { print("no gpu"); return }
        var a = BBSITimeline(params: .make(seed: 271_045)); a.step(count: 3600)
        var b = BBSITimeline(params: .make(seed: 8_675_309, bias: BBSIBias(hour: 16, month: 7)))
        while !(b.head.phase == BBSIPhase.storm.rawValue && b.head.phaseStep == min(38 * 60, b.head.phaseLen - 60)) { b.stepForward() }
        let w = 1206, h = 2622
        for (fname, t) in [("perf frame (seed 271045, 60 s)", a), ("storm towers (seed 8675309)", b)] {
            let fr = BBSIFrame(state: t.head, time: t.seconds, params: t.params)
            let enh = BBSIFrame(state: t.head, time: t.seconds, params: t.params, enhanced: true, unravel: 0.5)
            for (name, f, s) in [("Pro forward 0.50", fr, Float(0.5)), ("Pro Enough 0.66 HQ", enh, Float(0.66)), ("14 forward 0.42", fr, Float(0.42)), ("14 Enough 0.60 HQ", enh, Float(0.6))] {
                for _ in 0..<5 { _ = gpu.timeFrame(f, width: w, height: h, sceneScale: s) }
                var ms: [Double] = []
                for _ in 0..<60 { ms.append(gpu.timeFrame(f, width: w, height: h, sceneScale: s)) }
                ms.sort()
                print(String(format: "%@ | %@: GPU median %.2f ms, p90 %.2f ms", fname, name, ms[30], ms[54]))
            }
        }
    }
}
