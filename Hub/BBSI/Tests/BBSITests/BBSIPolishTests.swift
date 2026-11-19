import Foundation
import Testing
@testable import BBSI

/// Polish pass coverage: the new cloud, tower, shaft and rain shading must
/// stay a pure function of the frame (rewind and Enough's landing rely on it).
@Suite(.serialized)
struct PolishTests {
    @Test func polishedShadersAreDeterministic() throws {
        let gpu = try #require(BBSIGPU.shared)
        var t = BBSITimeline(params: .make(seed: 271_045, bias: BBSIBias(hour: 13, month: 7)))
        for target in [35, 77, 185] {
            t.step(count: target * 60 - t.head.step)
            for enh in [false, true] {
                let f = BBSIFrame(state: t.head, time: t.seconds, params: t.params, enhanced: enh)
                let a = gpu.renderBGRA(f, width: 201, height: 437, sceneScale: enh ? 0.66 : 0.5)
                let b = gpu.renderBGRA(f, width: 201, height: 437, sceneScale: enh ? 0.66 : 0.5)
                #expect(!a.isEmpty)
                #expect(a == b)
                // Not black and not blown out.
                let mean = a.enumerated().filter { $0.offset % 4 == 2 }.reduce(0) { $0 + Int($1.element) } / max(a.count / 4, 1)
                #expect(mean > 3 && mean < 200)
            }
        }
    }
}
