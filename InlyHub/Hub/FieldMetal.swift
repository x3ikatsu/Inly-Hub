// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Frame times from the Metal draw loops. The intro field is SwiftUI now.

import Foundation
import os

/// Wall-clock frame times from Metal draw loops, for the compare note.
nonisolated enum FrameTimer: Sendable {
    private struct State: Sendable {
        var field: [Double] = []
        var fieldStep: [Double] = []
        var fieldGpu: [Double] = []
        var bloodbook: [Double] = []
        var warmup: Int = 0
    }
    private static let box = OSAllocatedUnfairLock(initialState: State())

    nonisolated static func record(field interval: Double, step: Double, gpu: Double) {
        let n = box.withLock { state -> Int in
            // Skip the first second (launch / pipeline fill) so p95 is the locked rate.
            state.warmup += 1
            if state.warmup <= 60 || interval <= 0 { return 0 }
            state.field.append(interval)
            state.fieldStep.append(step)
            state.fieldGpu.append(gpu)
            if state.field.count > 240 {
                let drop = state.field.count - 240
                state.field.removeFirst(drop)
                state.fieldStep.removeFirst(min(drop, state.fieldStep.count))
                state.fieldGpu.removeFirst(min(drop, state.fieldGpu.count))
            }
            return state.field.count
        }
        if n == 90 || n == 180 { write() }
    }

    nonisolated static func record(field ms: Double) {
        record(field: ms, step: 0, gpu: ms)
    }

    nonisolated static func record(bloodbook ms: Double) {
        let n = box.withLock { state -> Int in
            state.bloodbook.append(ms)
            if state.bloodbook.count > 240 { state.bloodbook.removeFirst(state.bloodbook.count - 240) }
            return state.bloodbook.count
        }
        if n == 90 || n == 180 { write() }
    }

    nonisolated static func write() {
        let text = summary()
        guard let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
        try? text.write(to: dir.appendingPathComponent("frame-time.txt"), atomically: true, encoding: .utf8)
    }

    nonisolated static func summary() -> String {
        box.withLock { state in
            func line(_ name: String, _ samples: [Double]) -> String {
                guard !samples.isEmpty else { return "\(name): no samples yet" }
                let avg = samples.reduce(0, +) / Double(samples.count)
                let worst = samples.max() ?? 0
                let p95 = samples.sorted()[Int(Double(samples.count - 1) * 0.95)]
                let lo = samples.min() ?? 0
                return String(
                    format: "%@: n=%d avg=%.2f ms p95=%.2f ms min=%.2f ms worst=%.2f ms (60 fps = 16.67 ms)",
                    name, samples.count, avg, p95, lo, worst
                )
            }
            return [
                line("Home field (Metal) interval", state.field),
                line("Home field step", state.fieldStep),
                line("Home field gpu", state.fieldGpu),
                line("Bloodbook dream (Metal)", state.bloodbook)
            ].joined(separator: "\n")
        }
    }
}
