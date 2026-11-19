// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Inly Doctor store: runs phone-side checks here, asks the Mac (via the relay or, until the relay
// is reinstalled, via TESTING/reports/doctor/latest.json written by Tools/InlyDoctor/collect.py).

#if !INLY_ADMIN
#error("InlyAdmin/ code is admin-only: it must be built by the InlyAdmin target with INLY_ADMIN defined.")
#endif

import Foundation
import Observation
import InlySICore

@MainActor
@Observable
final class InlyDoctorStore {
    static let shared = InlyDoctorStore()

    var report: DoctorReport?
    var running = false
    var macAvailable = false
    var note: String = ""

    private init() {
        InlyDoctorCoreAdapter.ensure()
        loadSaved()
        #if DEBUG && targetEnvironment(simulator)
        if UserDefaults.standard.bool(forKey: "inlyDoctorDemo") {
            report = Self.demoReport()
        } else {
            refresh(reason: "launch")
        }
        #endif
    }

    /// Last load stats read from the engine actor; refreshed at the start of each check.
    @ObservationIgnored private var engineLoad: (ms: Double?, error: String?) = (nil, nil)

    func refresh(reason: String = "manual") {
        guard !running else { return }
        running = true
        note = "Checking…"
        Task { @MainActor in
            await self.readEngineLoad()
            self.finishRefresh()
        }
    }

    private func readEngineLoad() async {
        #if !targetEnvironment(simulator)
        let ms = await InlySIEngineCore.shared.loadMs
        let err = await InlySIEngineCore.shared.loadError
        engineLoad = (ms > 0 ? ms : nil, err)
        #endif
    }

    private func finishRefresh() {
        NotificationCenter.default.post(name: Notification.Name("InlyDoctor.requestMac"), object: nil)
        let phone = phoneFacts()
        let mac = loadMacFacts()
        macAvailable = mac != nil
        let source: String
        if mac != nil && !Self.demoRequested {
            source = macSourceName()
        } else if Self.demoRequested {
            source = "demo"
        } else {
            source = "phone"
        }
        let built: DoctorReport
        if Self.demoRequested {
            built = Self.demoReport()
        } else {
            built = InlyDoctor.evaluate(mac: mac, phone: phone, source: source)
        }
        report = built
        persist(built)
        InlyDoctorCoreAdapter.record(built)
        if mac == nil && !Self.demoRequested {
            note = "Mac checks need a fresh collect.py run, or the updated relay in the one big push. Phone checks are current."
        } else {
            note = ""
        }
        running = false
    }

    func ingestMacReport(_ data: Data) {
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        if let r = try? dec.decode(DoctorReport.self, from: data) {
            // Merge with a fresh phone pass so ledger / model / sync stay current.
            let phone = phoneFacts()
            let merged = InlyDoctor.evaluate(mac: macFacts(from: r), phone: phone, source: "relay")
            // If the payload was already a full report (from a future relay), prefer its Mac checks
            // and replace phone checks with the ones we just ran.
            let macChecks = r.checks.filter { $0.side == .mac }
            let phoneChecks = merged.checks.filter { $0.side == .phone }
            let built = DoctorReport(at: Date(), source: "relay", checks: macChecks + phoneChecks)
            report = built
            persist(built)
            InlyDoctorCoreAdapter.record(built)
            macAvailable = true
            note = ""
            return
        }
        if let envelope = try? dec.decode(DoctorMacEnvelope.self, from: data) {
            let built = InlyDoctor.evaluate(mac: envelope.facts, phone: phoneFacts(), source: envelope.source)
            report = built
            persist(built)
            InlyDoctorCoreAdapter.record(built)
            macAvailable = true
            note = ""
        }
    }

    // MARK: phone

    private func phoneFacts() -> DoctorPhoneFacts {
        DoctorPhoneFacts(model: modelFacts(), sync: syncFacts(), ledger: ledgerFacts(), testRun: nil)
    }

    private func modelFacts() -> DoctorModelFacts {
        #if targetEnvironment(simulator)
        let sim = true
        #else
        let sim = false
        #endif
        let url = Bundle.main.url(forResource: "InlySIModel", withExtension: "bundle")
            ?? projectModelBundle()
        var missing: [String] = []
        var present = false
        var bytes: Int64? = nil
        var fingerprint: String? = nil
        if let url {
            present = true
            for name in InlyDoctor.modelRequired {
                let p = url.appendingPathComponent(name)
                if !FileManager.default.fileExists(atPath: p.path) { missing.append(name); present = false }
            }
            let weights = url.appendingPathComponent("model.safetensors")
            if let a = try? FileManager.default.attributesOfItem(atPath: weights.path),
               let n = a[.size] as? NSNumber { bytes = n.int64Value }
            fingerprint = Self.fingerprint(bundle: url, modelBytes: bytes)
        } else {
            missing = InlyDoctor.modelRequired
        }
        var loadMs: Double? = nil
        var loadError: String? = nil
        #if !targetEnvironment(simulator)
        loadMs = engineLoad.ms
        loadError = engineLoad.error
        #endif
        return DoctorModelFacts(bundlePresent: present && missing.isEmpty, missingFiles: missing,
                                modelBytes: bytes, fingerprint: fingerprint, expectedFingerprint: nil,
                                loadMs: loadMs, loadError: loadError, simulator: sim)
    }

    /// Simulator only: the project tree's bundle, so Doctor can still see the weights when Bundle.main has no copy.
    private func projectModelBundle() -> URL? {
        #if DEBUG && targetEnvironment(simulator)
        if let home = ProcessInfo.processInfo.environment["SIMULATOR_HOST_HOME"] {
            let p = home + "/Downloads/oRhyojwQcUFZbx25-grok-workspace/ios/InlyHub/OnDeviceModel/InlySIModel.bundle"
            if FileManager.default.fileExists(atPath: p) { return URL(fileURLWithPath: p) }
        }
        #endif
        return nil
    }

    private func syncFacts() -> DoctorSyncFacts {
        #if INLY_SYNC_ICLOUD
        let compiled = true
        #else
        let compiled = false
        #endif
        let svc = InlySyncService.shared
        let container = InlySyncCloud.containerId
        let err: String? = nil
        return DoctorSyncFacts(nearbyOn: svc.nearbyOn, icloudOn: svc.icloudOn, icloudCompiledIn: compiled,
                               containerId: container, lastError: err, status: svc.status.isEmpty ? nil : svc.status,
                               peerCount: svc.devices.filter { $0.id != svc.me.id }.count)
    }

    private func ledgerFacts() -> DoctorLedgerFacts {
        InlyDoctor.ledgerFacts(from: InlySICoreRuntime.shared.network)
    }

    // MARK: Mac facts

    private struct DoctorMacEnvelope: Codable {
        var at: Date?
        var source: String
        var facts: DoctorMacFacts
    }

    private func loadMacFacts() -> DoctorMacFacts? {
        #if DEBUG && targetEnvironment(simulator)
        if let url = macFactsURL(), let data = try? Data(contentsOf: url) {
            let dec = JSONDecoder()
            dec.dateDecodingStrategy = .iso8601
            if let env = try? dec.decode(DoctorMacEnvelope.self, from: data) { return env.facts }
            // collect.py writes expiresAt as an ISO string; if decoding fails, try a loose packet.
            if let loose = Self.looseMacFacts(data) { return loose }
        }
        #endif
        return nil
    }

    private func macFacts(from report: DoctorReport) -> DoctorMacFacts? {
        // Only used when a typed DoctorMacFacts wasn't sent. We don't reconstruct facts from checks.
        _ = report
        return loadMacFacts()
    }

    private func macSourceName() -> String {
        #if DEBUG && targetEnvironment(simulator)
        return "collect.py"
        #else
        return "relay"
        #endif
    }

    #if DEBUG && targetEnvironment(simulator)
    private func macFactsURL() -> URL? {
        if let p = UserDefaults.standard.string(forKey: "inlyDoctorFactsPath") { return URL(fileURLWithPath: p) }
        guard let home = ProcessInfo.processInfo.environment["SIMULATOR_HOST_HOME"] else { return nil }
        return URL(fileURLWithPath: home + "/Downloads/oRhyojwQcUFZbx25-grok-workspace/ios/TESTING/reports/doctor/latest.json")
    }
    #endif

    private static func looseMacFacts(_ data: Data) -> DoctorMacFacts? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let facts = obj["facts"] as? [String: Any] else { return nil }
        func num(_ d: [String: Any]?, _ k: String) -> Int64 { (d?[k] as? NSNumber)?.int64Value ?? 0 }
        func bool(_ d: [String: Any]?, _ k: String) -> Bool { (d?[k] as? Bool) ?? false }
        func str(_ d: [String: Any]?, _ k: String) -> String? { d?[k] as? String }
        let disk = facts["disk"] as? [String: Any]
        var reclaim: [DoctorReclaimable] = []
        if let arr = disk?["reclaimable"] as? [[String: Any]] {
            for r in arr {
                reclaim.append(DoctorReclaimable(path: r["path"] as? String ?? "", bytes: (r["bytes"] as? NSNumber)?.int64Value ?? 0, note: r["note"] as? String ?? ""))
            }
        }
        let diskF = DoctorDiskFacts(freeBytes: num(disk, "freeBytes"), reclaimable: reclaim, runActive: bool(disk, "runActive"))
        let rel = facts["relay"] as? [String: Any]
        let relayF = DoctorRelayFacts(label: str(rel, "label") ?? InlyDoctor.relayLabel,
                                      loaded: bool(rel, "loaded"), running: bool(rel, "running"),
                                      pid: (rel?["pid"] as? NSNumber)?.intValue,
                                      version: str(rel, "version"),
                                      listening8737: bool(rel, "listening8737"),
                                      listening8738: bool(rel, "listening8738"),
                                      binaryOlderThanSource: bool(rel, "binaryOlderThanSource"))
        let sig = facts["signing"] as? [String: Any]
        var exp: Date? = nil
        if let s = str(sig, "expiresAt") {
            let f = ISO8601DateFormatter()
            f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            exp = f.date(from: s) ?? ISO8601DateFormatter().date(from: s)
        }
        let signingF = DoctorSigningFacts(teamId: str(sig, "teamId"), profileName: str(sig, "profileName"),
                                          expiresAt: exp, appId: str(sig, "appId"),
                                          containerPresent: bool(sig, "containerPresent"),
                                          entitlementsMatch: bool(sig, "entitlementsMatch"),
                                          missingEntitlements: sig?["missingEntitlements"] as? [String] ?? [])
        let b = facts["bbsi"] as? [String: Any]
        let bbsiF = DoctorBBSIFacts(inSync: bool(b, "inSync"), detail: str(b, "detail"))
        let t = facts["testRun"] as? [String: Any]
        let testF = DoctorTestRunFacts(runId: str(t, "runId"), running: bool(t, "running"),
                                       pass: Int(num(t, "pass")), fail: Int(num(t, "fail")),
                                       pending: Int(num(t, "pending")))
        var src: DoctorModelFacts? = nil
        if let m = facts["sourceBundle"] as? [String: Any] {
            src = DoctorModelFacts(bundlePresent: bool(m, "bundlePresent"),
                                   missingFiles: m["missingFiles"] as? [String] ?? [],
                                   modelBytes: (m["modelBytes"] as? NSNumber)?.int64Value,
                                   fingerprint: str(m, "fingerprint"),
                                   expectedFingerprint: str(m, "expectedFingerprint"),
                                   simulator: false)
        }
        return DoctorMacFacts(disk: diskF, relay: relayF, signing: signingF, bbsi: bbsiF, testRun: testF, sourceBundle: src)
    }

    private static func fingerprint(bundle: URL, modelBytes: Int64?) -> String? {
        _ = bundle; _ = modelBytes
        return nil
    }

    // MARK: persist

    private var dir: URL {
        let u = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("InlyDoctor", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        var values = URLResourceValues(); values.isExcludedFromBackup = true
        var mu = u; try? mu.setResourceValues(values)
        return u
    }

    private func loadSaved() {
        let url = dir.appendingPathComponent("latest.json")
        let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
        if let d = try? Data(contentsOf: url), let r = try? dec.decode(DoctorReport.self, from: d) {
            report = r
        }
    }

    private func persist(_ r: DoctorReport) {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        enc.outputFormatting = [.sortedKeys]
        if let d = try? enc.encode(r) {
            try? d.write(to: dir.appendingPathComponent("latest.json"), options: [.atomic, .completeFileProtection])
        }
    }

    // MARK: demo (DEBUG)

    private static var demoRequested: Bool {
        #if DEBUG && targetEnvironment(simulator)
        return UserDefaults.standard.bool(forKey: "inlyDoctorDemo")
        #else
        return false
        #endif
    }

    static func demoReport() -> DoctorReport {
        #if DEBUG
        let kind = UserDefaults.standard.string(forKey: "inlyDoctorDemoKind") ?? "mixed"
        #else
        let kind = "mixed"
        #endif
        if kind == "allpass" {
            return InlyDoctor.evaluate(
                mac: DoctorMacFacts(
                    disk: DoctorDiskFacts(freeBytes: 8 * 1_073_741_824),
                    relay: DoctorRelayFacts(loaded: true, running: true, pid: 2947, version: "demo",
                                            listening8737: true, listening8738: true),
                    signing: DoctorSigningFacts(teamId: InlyDoctor.expectedTeam, profileName: "Inly Admin",
                                                expiresAt: Date().addingTimeInterval(90 * 86_400),
                                                containerPresent: true, entitlementsMatch: true),
                    bbsi: DoctorBBSIFacts(inSync: true, detail: "BBSI app copy in sync"),
                    testRun: DoctorTestRunFacts(runId: "20261117-demo", pass: 12, fail: 0, pending: 0),
                    sourceBundle: DoctorModelFacts(bundlePresent: true, modelBytes: InlyDoctor.expectedModelBytes, simulator: true)),
                phone: DoctorPhoneFacts(
                    model: DoctorModelFacts(bundlePresent: true, modelBytes: InlyDoctor.expectedModelBytes, simulator: true),
                    sync: DoctorSyncFacts(nearbyOn: true, icloudOn: true, icloudCompiledIn: true,
                                          containerId: InlyDoctor.expectedContainer),
                    ledger: DoctorLedgerFacts(entryCount: 0)),
                source: "demo")
        }
        // mixed: a disk fail (under 4 GB, run active), a relay port warn, everything else clear — matches tonight's Mac.
        return InlyDoctor.evaluate(
            mac: DoctorMacFacts(
                disk: DoctorDiskFacts(freeBytes: 3 * 1_073_741_824 + 400_000_000,
                                      reclaimable: [
                                        DoctorReclaimable(path: "/tmp/inly-living-art-dd", bytes: 3 * 1_073_741_824,
                                                          note: "in use by a test run"),
                                        DoctorReclaimable(path: "/tmp/inly-screensearch-preview-dd", bytes: 62 * 1_048_576,
                                                          note: "Preview DerivedData"),
                                      ],
                                      runActive: true),
                relay: DoctorRelayFacts(loaded: true, running: true, pid: 2947, version: "6:05 PM ET, 17 Nov 2026",
                                        listening8737: false, listening8738: false, binaryOlderThanSource: true),
                signing: DoctorSigningFacts(teamId: InlyDoctor.expectedTeam, profileName: "Inly Admin",
                                            expiresAt: Date().addingTimeInterval(90 * 86_400),
                                            containerPresent: true, entitlementsMatch: true),
                bbsi: DoctorBBSIFacts(inSync: true, detail: "BBSI app copy in sync"),
                testRun: DoctorTestRunFacts(runId: "20261117-193123", running: true, pass: 10, fail: 0, pending: 2),
                sourceBundle: DoctorModelFacts(bundlePresent: true, modelBytes: InlyDoctor.expectedModelBytes, simulator: true)),
            phone: DoctorPhoneFacts(
                model: DoctorModelFacts(bundlePresent: true, modelBytes: InlyDoctor.expectedModelBytes, simulator: true),
                sync: DoctorSyncFacts(nearbyOn: true, icloudOn: true, icloudCompiledIn: true,
                                      containerId: InlyDoctor.expectedContainer, peerCount: 0),
                ledger: DoctorLedgerFacts(entryCount: 0)),
            source: "demo")
    }
}
