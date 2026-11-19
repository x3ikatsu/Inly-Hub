// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// admin-inly-doctor ↔ InlySICore. Registers the capability and records run receipts:
// pass/warn/fail counts and check ids only. Cache paths and ledger rows stay on the Doctor screen.

#if !INLY_ADMIN
#error("InlyAdmin/ code is admin-only: it must be built by the InlyAdmin target with INLY_ADMIN defined.")
#endif

import Foundation
import InlySICore

@MainActor
enum InlyDoctorCoreAdapter {
    static let feature: CoreFeature = .inlyDoctor

    private static var registered = false
    static func ensure() {
        guard !registered else { return }
        registered = true
        InlySICoreRuntime.shared.registry.register(CoreCapability(
            feature, "Inly Doctor", product: "admin", home: .device,
            produces: [CoreProduce("doctor.run", .device), CoreProduce("doctor.findings", .device)],
            consumes: [.device], wiring: .wired,
            note: "Health-check receipts: pass/warn/fail counts and check ids. Detail stays on the Doctor screen."))
    }

    static func record(_ report: DoctorReport) {
        ensure()
        let failing = report.checks.filter { $0.status != .pass }.map(\.id).joined(separator: ",")
        var values: [String: CoreValue] = [
            "pass": .int(report.passed),
            "warn": .int(report.warned),
            "fail": .int(report.failed),
        ]
        if !failing.isEmpty { values["ids"] = .string(String(failing.prefix(200))) }
        _ = try? InlySICoreRuntime.shared.record(
            feature, "doctor.run",
            summary: "Inly Doctor: \(report.tallyLine)",
            values: values,
            sourceRef: "doctor:\(Int(report.at.timeIntervalSince1970))")
        if report.failed + report.warned > 0 {
            _ = try? InlySICoreRuntime.shared.record(
                feature, "doctor.findings",
                summary: report.headline,
                values: ["ids": .string(String(failing.prefix(200)))],
                sourceRef: "doctor-findings:\(Int(report.at.timeIntervalSince1970))")
        }
    }
}
