// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// admin-inlysi-test-runner ↔ InlySICore. Registers the test runner as a capability (device domain) and records
// run receipts: counts and review-item ids only, never steps, screenshots, prompts or answers.

#if !INLY_ADMIN
#error("InlyAdmin/ code is admin-only: it must be built by the InlyAdmin target with INLY_ADMIN defined.")
#endif

import Foundation
import InlySICore

@MainActor
enum TestRunnerCoreAdapter {
    static let feature: CoreFeature = "admin.test-runner"

    private static var registered = false
    private static func ensure() {
        guard !registered else { return }
        registered = true
        InlySICoreRuntime.shared.registry.register(CoreCapability(feature, "Inly SI test runner and live feed", product: "admin", home: .device,
            produces: [CoreProduce("test.run", .device), CoreProduce("test.failure", .device), CoreProduce("test.live", .device)],
            consumes: [], wiring: .wired,
            note: "Run receipts only: pass/fail/pending counts and failing review-item ids. Steps, screenshots and Inly SI answers stay in the Tests screen."))
    }

    static func record(_ event: String, _ fields: [String: String]) {
        ensure()
        let kind: String
        switch event {
        case "testRunSaved": kind = "test.run"
        case "testFailure": kind = "test.failure"
        default: kind = "test.live"
        }
        var values: [String: CoreValue] = [:]
        for (k, v) in fields { values[k] = Int(v).map { .int($0) } ?? .string(String(v.prefix(200))) }
        let summary: String
        switch kind {
        case "test.run": summary = "Rigorous run \(fields["run"] ?? ""): \(fields["pass"] ?? "0") passed, \(fields["fail"] ?? "0") failed, \(fields["pending"] ?? "0") pending"
        case "test.failure": summary = "A rigorous test failed during run \(fields["run"] ?? "")"
        default: summary = "Rigorous run \(fields["run"] ?? "") \(fields["state"] ?? "")"
        }
        _ = try? InlySICoreRuntime.shared.record(feature, kind, summary: summary, values: values,
                                                 sourceRef: "rigorous:\(fields["run"] ?? "")\(kind == "test.run" ? "" : ":\(kind):\(fields["test"] ?? fields["state"] ?? "")")")
    }
}
