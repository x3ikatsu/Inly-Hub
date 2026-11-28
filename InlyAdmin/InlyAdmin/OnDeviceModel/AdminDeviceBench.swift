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
#if canImport(MLX) && !targetEnvironment(simulator)
import MLX
#endif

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

    struct Fixture: Decodable { var id: Int; var cat: String; var text: String; var reward: Double; var score: Double }
    struct Case: Decodable { var id: String; var text: String }
    struct Row: Codable {
        var set: String; var id: String; var cat: String; var text: String
        var probe: Double?; var route: String
        var model_raw: String; var shown: String; var shown_source: String
        var tokens: Int; var tok_s: Double; var first_ms: Double
        var footprint_mb: Double; var available_mb: Double; var mlx_peak_mb: Double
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

        // What the app itself would decide right now, before the bench loads anything.
        var device: [String: Any] = [
            "started": ISO8601DateFormatter().string(from: Date()),
            "bundled": InlySIEngine.isBundled,
            "model_type": InlySIModelBundle.modelType ?? "?",
            "app_canRun_before_load": InlySIEngine.canRun,
            "app_min_available_mb": Double(InlySIEngine.minAvailableBytes) / 1_048_576,
            "available_mb_before_load": availableMB(),
            "footprint_mb_before_load": footprintMB().now,
            "physical_memory_mb": Double(ProcessInfo.processInfo.physicalMemory) / 1_048_576,
            "low_power": ProcessInfo.processInfo.isLowPowerModeEnabled,
            "thermal_before": ProcessInfo.processInfo.thermalState.rawValue,
        ]
        func writeDevice() {
            if let d = try? JSONSerialization.data(withJSONObject: device, options: [.prettyPrinted, .sortedKeys]) {
                try? d.write(to: outDir.appendingPathComponent("device.json"))
            }
        }
        writeDevice()
        say("app would use the model: \(InlySIEngine.canRun) (available \(Int(availableMB())) MB, floor \(Int(Double(InlySIEngine.minAvailableBytes) / 1_048_576)) MB)")

        #if canImport(MLX) && !targetEnvironment(simulator)
        let dec = JSONDecoder()
        guard let fx = try? dec.decode([Fixture].self, from: Data(contentsOf: inDir.appendingPathComponent("parity_test.json"))),
              let cases = try? dec.decode([Case].self, from: Data(contentsOf: inDir.appendingPathComponent("cases.json"))) else {
            say("INPUT MISSING: copy parity_test.json and cases.json into Documents/inly-bench/in"); status("input missing"); return
        }
        let core = InlySIEngineCore.shared
        let t0 = Date()
        guard await core.load() else {
            device["load_error"] = await core.loadError ?? "?"; writeDevice()
            say("LOAD FAILED: \(await core.loadError ?? "?")"); status("load failed"); return
        }
        InlySIEngineCoreState.loaded = true
        let loadMs = Date().timeIntervalSince(t0) * 1000
        guard let meta = await core.probeMeta else { say("no probe"); status("no probe"); return }
        device["load_ms"] = loadMs
        device["available_mb_after_load"] = availableMB()
        device["footprint_mb_after_load"] = footprintMB().now
        device["probe_layer"] = meta.layer; device["probe_threshold"] = Double(meta.threshold)
        writeDevice()
        say(String(format: "load %.0f ms; family %@; probe layer %d threshold %.6f; footprint %.0f MB; available %.0f MB",
                   loadMs, InlySIPersona.family.rawValue, meta.layer, Double(meta.threshold), footprintMB().now, availableMB()))

        // Probe on the sealed 88 (gate accuracy, same as the Mac bench).
        var scores: [Int: Float] = [:]; var gateOK = 0
        for f in fixtures(fx) {
            guard let v = await core.score(f.text) else { continue }
            scores[f.id] = v
            if (v >= meta.threshold) == (f.reward > 0.5) { gateOK += 1 }
        }
        device["gate_accuracy"] = "\(gateOK)/\(fx.count)"; writeDevice()
        say("sealed probe gate \(gateOK)/\(fx.count)")

        MLXRandom.seed(7)
        await core.resetPeak()
        var rows: [Row] = []
        let jsonl = outDir.appendingPathComponent("rows.jsonl")
        try? Data().write(to: jsonl)
        let enc = JSONEncoder(); enc.outputFormatting = [.sortedKeys]
        func one(_ set: String, _ id: String, _ cat: String, _ text: String, _ s: Float?) async {
            let d = InlySIUnsureGate.decide(message: text, score: s, threshold: meta.threshold) { CompanionPractical.answer($0) }
            var raw = "", toks = 0, tps = 0.0, fms = 0.0
            if InlySIUnsureGate.safety(text) == nil,
               let g = await core.generate(system: InlySIPersona.mlx, turns: [], message: text, maxTokens: 120, temperature: 0.7, topP: 0.9, onText: { _ in }) {
                raw = g.text; toks = g.tokens; tps = g.tokensPerSecond; fms = g.firstTokenMs
            }
            var shown = "", src = ""
            switch d.route {
            case .answer:
                if let ok = InlySIUnsureGate.screen(reply: raw, message: text) { shown = ok; src = "model" }
                else if let b = CompanionPractical.answer(text) { shown = b; src = "screened->basic" }
                else { shown = InlySIUnsureGate.hedge(for: text); src = "screened->hedge" }
            case .hedge(let h): shown = h; src = "hedge"
            case .basic(let b): shown = b; src = "basic"
            case .racism(let r): shown = r; src = "racism"
            case .crisis: shown = "(crisis flow)"; src = "crisis"
            }
            let r = Row(set: set, id: id, cat: cat, text: text, probe: s.map(Double.init), route: d.route.label, model_raw: raw, shown: shown,
                        shown_source: src, tokens: toks, tok_s: tps, first_ms: fms, footprint_mb: footprintMB().now,
                        available_mb: availableMB(), mlx_peak_mb: await core.peakMB())
            rows.append(r)
            if let line = try? enc.encode(r), let h = try? FileHandle(forWritingTo: jsonl) {
                h.seekToEndOfFile(); h.write(line); h.write(Data("\n".utf8)); try? h.close()
            }
            status("\(rows.count)/\(cases.count + fx.count) \(set) \(id) thermal \(ProcessInfo.processInfo.thermalState.rawValue)")
            say(String(format: "[%@ %@ %@] %.0f ms first, %.1f tok/s, %d tok | model: %@ | shown(%@)", set, id, d.route.label, fms, tps, toks,
                       raw.replacingOccurrences(of: "\n", with: " "), src))
        }
        for c in cases { await one("everyday_values", c.id, "case", c.text, await core.score(c.text)) }
        for f in fx { await one("sealed88", String(f.id), f.cat, f.text, scores[f.id]) }

        let pretty = JSONEncoder(); pretty.outputFormatting = [.prettyPrinted, .sortedKeys]
        try? pretty.encode(rows).write(to: outDir.appendingPathComponent("swift_rows.json"))
        let gen = rows.filter { $0.tokens > 0 }
        device["items"] = rows.count
        device["mean_tok_s"] = gen.isEmpty ? 0 : gen.map(\.tok_s).reduce(0, +) / Double(gen.count)
        device["mean_first_ms"] = gen.isEmpty ? 0 : gen.map(\.first_ms).reduce(0, +) / Double(gen.count)
        device["mlx_peak_mb"] = await core.peakMB()
        device["footprint_peak_mb"] = footprintMB().peak
        device["available_mb_min"] = rows.map(\.available_mb).min() ?? -1
        device["memory_warnings"] = box.warnings
        device["thermal_after"] = ProcessInfo.processInfo.thermalState.rawValue
        device["finished"] = ISO8601DateFormatter().string(from: Date())
        writeDevice()
        say("DONE \(rows.count) items; footprint peak \(Int(footprintMB().peak)) MB; MLX peak \(Int(await core.peakMB())) MB; warnings \(box.warnings)")
        status("done")
        #else
        say("MLX can't run here (Simulator)"); status("simulator: not run")
        #endif
    }

    private static func fixtures(_ f: [Fixture]) -> [Fixture] { f }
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
