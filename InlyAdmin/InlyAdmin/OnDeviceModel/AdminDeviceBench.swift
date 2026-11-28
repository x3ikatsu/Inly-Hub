// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Inly Admin only (19 Nov 2026, big push, Ry pt857u). On-device Granite bench: the same sealed held-out 88 + everyday/values
// cases the Mac Swift bench runs (~/InlySI-mlx-work/pub-granite-bench), but on the iPhone itself, inside the app.
// Off unless the launch asks for it: environment INLY_DEVICE_BENCH=1 or launch argument -inlyDeviceBench.
// Inputs (copied over USB into the app's Documents): inly-bench/in/parity_test.json, inly-bench/in/cases.json.
// Outputs: inly-bench/out/ rows.jsonl (one row per item, written as it goes, so a jetsam kill keeps what finished),
// swift_rows.json, bench-log.txt, device.json, status.txt. Also printed to stdout for `devicectl ... --console`.
// Only the model's own answers are graded (on the Mac); gate hedges, Basic, crisis and racism replies are separate columns.
// Never in the public app: this folder is compiled only by the InlyAdmin target (INLY_ADMIN).

#if !INLY_ADMIN
#error("InlyAdmin/ code is admin-only: it must be built by the InlyAdmin target with INLY_ADMIN defined.")
#endif

import Foundation
import UIKit
import os

@MainActor
enum AdminDeviceBench {
    static var requested: Bool {
        ProcessInfo.processInfo.environment["INLY_DEVICE_BENCH"] == "1"
            || ProcessInfo.processInfo.arguments.contains("-inlyDeviceBench")
    }

    static func startIfRequested() {
        guard requested else { return }
        Task { @MainActor in await run() }
    }

    static func footprintMB() -> (now: Double, peak: Double) {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let kr = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        guard kr == KERN_SUCCESS else { return (-1, -1) }
        return (Double(info.phys_footprint) / 1_048_576, Double(info.ledger_phys_footprint_peak) / 1_048_576)
    }

    static func availableMB() -> Double {
        #if targetEnvironment(simulator)
        return -1
        #else
        return Double(os_proc_available_memory()) / 1_048_576
        #endif
    }

    static func run() async {
        let fm = FileManager.default
        let docs = fm.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("inly-bench")
        let inDir = docs.appendingPathComponent("in"), outDir = docs.appendingPathComponent("out")
        try? fm.createDirectory(at: outDir, withIntermediateDirectories: true)
        let box = LogBox(file: outDir.appendingPathComponent("bench-log.txt"))
        func say(_ s: String) { box.say(s) }
        func status(_ s: String) { try? s.write(to: outDir.appendingPathComponent("status.txt"), atomically: true, encoding: .utf8) }
        let obs = NotificationCenter.default.addObserver(forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                box.warnings += 1
                box.say("MEMORY WARNING #\(box.warnings) footprint \(Int(AdminDeviceBench.footprintMB().now)) MB available \(Int(AdminDeviceBench.availableMB())) MB")
            }
        }
        defer { NotificationCenter.default.removeObserver(obs) }
        status("started \(Date())")
        // Keep the screen awake while the bench runs (iOS suspends a backgrounded or screen-locked app); restored at the end.
        UIApplication.shared.isIdleTimerDisabled = true
        defer { UIApplication.shared.isIdleTimerDisabled = false }

        var device: [String: Any] = [
            "started": ISO8601DateFormatter().string(from: Date()),
            "model": "no on-device model",
            "available_mb_before_load": availableMB(),
            "footprint_mb_before_load": footprintMB().now,
            "physical_memory_mb": Double(ProcessInfo.processInfo.physicalMemory) / 1_048_576,
        ]
        func writeDevice() {
            if let d = try? JSONSerialization.data(withJSONObject: device, options: [.prettyPrinted, .sortedKeys]) {
                try? d.write(to: outDir.appendingPathComponent("device.json"))
            }
        }
        writeDevice()
        say("no on-device model")
        status("no on-device model")
        _ = inDir
    }
}

@MainActor
final class LogBox {
    let file: URL
    var lines: [String] = []
    var warnings = 0
    init(file: URL) { self.file = file }
    func say(_ s: String) {
        print("INLYBENCH " + s); fflush(stdout); lines.append(s)
        try? lines.joined(separator: "\n").write(to: file, atomically: true, encoding: .utf8)
    }
}
