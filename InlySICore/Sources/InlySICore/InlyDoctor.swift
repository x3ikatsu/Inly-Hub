// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Inly Doctor: health checks that flag problems before they break a build.
// Pure evaluation lives here so tests cover the thresholds without a simulator or the relay.
// Mac-side facts arrive from the relay (or, until the relay is reinstalled, from Tools/InlyDoctor/collect.py).
// Phone-side facts come from this iPhone (the model bundle, sync, the network ledger, a saved test report).

import Foundation

public enum DoctorStatus: String, Codable, Sendable, Comparable {
    case pass, warn, fail
    public static func < (a: DoctorStatus, b: DoctorStatus) -> Bool {
        let order: [DoctorStatus] = [.pass, .warn, .fail]
        return (order.firstIndex(of: a) ?? 0) < (order.firstIndex(of: b) ?? 0)
    }
}

public enum DoctorSide: String, Codable, Sendable {
    case mac, phone
}

public struct DoctorReclaimable: Codable, Hashable, Sendable {
    public var path: String
    public var bytes: Int64
    public var note: String
    public init(path: String, bytes: Int64, note: String = "") {
        self.path = path; self.bytes = bytes; self.note = note
    }
}

public struct DoctorCheck: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var title: String
    public var status: DoctorStatus
    public var detail: String
    public var fix: String
    public var side: DoctorSide
    public init(id: String, title: String, status: DoctorStatus, detail: String, fix: String = "", side: DoctorSide) {
        self.id = id; self.title = title; self.status = status
        self.detail = DoctorCopy.clean(detail); self.fix = status == .pass ? "" : DoctorCopy.clean(fix)
        self.side = side
    }
}

public struct DoctorReport: Codable, Hashable, Sendable {
    public var at: Date
    public var source: String
    public var checks: [DoctorCheck]
    public init(at: Date = Date(), source: String, checks: [DoctorCheck]) {
        self.at = at; self.source = source
        self.checks = checks.sorted { a, b in
            if a.status != b.status { return a.status > b.status }
            return a.title < b.title
        }
    }

    public var overall: DoctorStatus { checks.map(\.status).max() ?? .pass }
    public var passed: Int { checks.filter { $0.status == .pass }.count }
    public var warned: Int { checks.filter { $0.status == .warn }.count }
    public var failed: Int { checks.filter { $0.status == .fail }.count }

    /// One sentence for the dashboard and the top of the screen. Never says "steady".
    public var headline: String {
        if checks.isEmpty { return "Inly Doctor hasn't checked anything yet. Tap Run checks." }
        if failed > 0 {
            return failed == 1
                ? "1 thing needs a fix before the next build."
                : "\(failed) things need a fix before the next build."
        }
        if warned > 0 {
            return warned == 1
                ? "1 thing could use a look."
                : "\(warned) things could use a look."
        }
        return "Everything I checked looks fine."
    }

    public var tallyLine: String {
        var parts: [String] = []
        parts.append("\(passed) clear")
        if warned > 0 { parts.append("\(warned) need a look") }
        if failed > 0 { parts.append("\(failed) need a fix") }
        return parts.joined(separator: " · ")
    }
}

public enum DoctorCopy {
    static func clean(_ s: String) -> String {
        let one = s.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        return one
    }

    public static func bytes(_ n: Int64) -> String {
        if n < 0 { return "unknown" }
        let gb = Double(n) / 1_073_741_824.0
        if gb >= 10 { return String(format: "%.0f GB", gb) }
        if gb >= 1 { return String(format: "%.1f GB", gb) }
        let mb = Double(n) / 1_048_576.0
        if mb >= 10 { return String(format: "%.0f MB", mb) }
        if mb >= 1 { return String(format: "%.1f MB", mb) }
        return "\(n) bytes"
    }
}

// MARK: - Facts (inputs). Collectors fill these; evaluate() never shells out.

public struct DoctorDiskFacts: Codable, Sendable, Hashable {
    public var freeBytes: Int64
    public var reclaimable: [DoctorReclaimable]
    public var runActive: Bool
    public init(freeBytes: Int64, reclaimable: [DoctorReclaimable] = [], runActive: Bool = false) {
        self.freeBytes = freeBytes; self.reclaimable = reclaimable; self.runActive = runActive
    }
}

public struct DoctorRelayFacts: Codable, Sendable, Hashable {
    public var label: String
    public var loaded: Bool
    public var running: Bool
    public var pid: Int?
    public var version: String?
    public var listening8737: Bool
    public var listening8738: Bool
    public var binaryOlderThanSource: Bool
    public init(label: String = InlyDoctor.relayLabel, loaded: Bool, running: Bool, pid: Int? = nil,
                version: String? = nil, listening8737: Bool, listening8738: Bool, binaryOlderThanSource: Bool = false) {
        self.label = label; self.loaded = loaded; self.running = running; self.pid = pid
        self.version = version; self.listening8737 = listening8737; self.listening8738 = listening8738
        self.binaryOlderThanSource = binaryOlderThanSource
    }
}

public struct DoctorSigningFacts: Codable, Sendable, Hashable {
    public var teamId: String?
    public var profileName: String?
    public var expiresAt: Date?
    public var appId: String?
    public var containerPresent: Bool
    public var entitlementsMatch: Bool
    public var missingEntitlements: [String]
    public var now: Date
    public init(teamId: String?, profileName: String? = nil, expiresAt: Date?, appId: String? = "com.inly.hub.admin",
                containerPresent: Bool, entitlementsMatch: Bool, missingEntitlements: [String] = [], now: Date = Date()) {
        self.teamId = teamId; self.profileName = profileName; self.expiresAt = expiresAt; self.appId = appId
        self.containerPresent = containerPresent; self.entitlementsMatch = entitlementsMatch
        self.missingEntitlements = missingEntitlements; self.now = now
    }
}

public struct DoctorModelFacts: Codable, Sendable, Hashable {
    public var bundlePresent: Bool
    public var missingFiles: [String]
    public var modelBytes: Int64?
    public var fingerprint: String?
    public var expectedFingerprint: String?
    public var loadMs: Double?
    public var loadError: String?
    public var simulator: Bool
    public init(bundlePresent: Bool, missingFiles: [String] = [], modelBytes: Int64? = nil,
                fingerprint: String? = nil, expectedFingerprint: String? = nil,
                loadMs: Double? = nil, loadError: String? = nil, simulator: Bool = false) {
        self.bundlePresent = bundlePresent; self.missingFiles = missingFiles; self.modelBytes = modelBytes
        self.fingerprint = fingerprint; self.expectedFingerprint = expectedFingerprint
        self.loadMs = loadMs; self.loadError = loadError; self.simulator = simulator
    }
}

public struct DoctorSyncFacts: Codable, Sendable, Hashable {
    public var nearbyOn: Bool
    public var icloudOn: Bool
    public var icloudCompiledIn: Bool
    public var containerId: String?
    public var lastError: String?
    public var status: String?
    public var peerCount: Int
    public init(nearbyOn: Bool, icloudOn: Bool, icloudCompiledIn: Bool, containerId: String? = nil,
                lastError: String? = nil, status: String? = nil, peerCount: Int = 0) {
        self.nearbyOn = nearbyOn; self.icloudOn = icloudOn; self.icloudCompiledIn = icloudCompiledIn
        self.containerId = containerId; self.lastError = lastError; self.status = status; self.peerCount = peerCount
    }
}

public struct DoctorLedgerFacts: Codable, Sendable, Hashable {
    public var entryCount: Int
    public var failedCount: Int
    public var inFlightCount: Int
    public var slips: [String]
    public init(entryCount: Int, failedCount: Int = 0, inFlightCount: Int = 0, slips: [String] = []) {
        self.entryCount = entryCount; self.failedCount = failedCount
        self.inFlightCount = inFlightCount; self.slips = slips
    }
}

public struct DoctorBBSIFacts: Codable, Sendable, Hashable {
    public var inSync: Bool
    public var detail: String?
    public init(inSync: Bool, detail: String? = nil) { self.inSync = inSync; self.detail = detail }
}

public struct DoctorTestRunFacts: Codable, Sendable, Hashable {
    public var runId: String?
    public var running: Bool
    public var pass: Int
    public var fail: Int
    public var pending: Int
    public var endedAt: Date?
    public init(runId: String? = nil, running: Bool = false, pass: Int = 0, fail: Int = 0, pending: Int = 0, endedAt: Date? = nil) {
        self.runId = runId; self.running = running; self.pass = pass; self.fail = fail
        self.pending = pending; self.endedAt = endedAt
    }
}

public struct DoctorMacFacts: Codable, Sendable, Hashable {
    public var disk: DoctorDiskFacts
    public var relay: DoctorRelayFacts
    public var signing: DoctorSigningFacts
    public var bbsi: DoctorBBSIFacts
    public var testRun: DoctorTestRunFacts
    public var sourceBundle: DoctorModelFacts?
    public init(disk: DoctorDiskFacts, relay: DoctorRelayFacts, signing: DoctorSigningFacts,
                bbsi: DoctorBBSIFacts, testRun: DoctorTestRunFacts, sourceBundle: DoctorModelFacts? = nil) {
        self.disk = disk; self.relay = relay; self.signing = signing
        self.bbsi = bbsi; self.testRun = testRun; self.sourceBundle = sourceBundle
    }
}

public struct DoctorPhoneFacts: Codable, Sendable, Hashable {
    public var model: DoctorModelFacts
    public var sync: DoctorSyncFacts
    public var ledger: DoctorLedgerFacts
    public var testRun: DoctorTestRunFacts?
    public init(model: DoctorModelFacts, sync: DoctorSyncFacts, ledger: DoctorLedgerFacts, testRun: DoctorTestRunFacts? = nil) {
        self.model = model; self.sync = sync; self.ledger = ledger; self.testRun = testRun
    }
}

// MARK: - Evaluate

public enum InlyDoctor {
    public static let feature: CoreFeature = .inlyDoctor
    public static let diskWarnBytes: Int64 = 6 * 1_073_741_824
    public static let diskFailBytes: Int64 = 4 * 1_073_741_824
    public static let expectedTeam = "PSX3PDT778"
    public static let expectedContainer = "iCloud.com.inly.hub.admin"
    public static let expectedAppId = "com.inly.hub.admin"
    public static let relayLabel = "com.inly.adminrelay"
    public static let webPort = 8737
    public static let webTLSPort = 8738
    public static let profileWarnDays: Double = 14
    public static let modelLoadWarnMs: Double = 20_000
    public static let modelRequired = ["model.safetensors", "config.json", "tokenizer.json", "value_probe.f16", "value_probe.json"]
    /// Byte size recorded 17 Nov 2026 for the weights then in the bundle. Not a name for the public model.
    /// Public Inly SI is IBM Granite 4.0 Micro on device, then rule-based Basic. The title string below is Admin code and is unchanged here.
    public static let expectedModelBytes: Int64 = 968_080_210
    public static let modelTitle = "Qwen3-1.7B (4-bit MLX)"

    public static func evaluate(mac: DoctorMacFacts?, phone: DoctorPhoneFacts?, at: Date = Date(), source: String) -> DoctorReport {
        var checks: [DoctorCheck] = []
        if let mac {
            checks.append(disk(mac.disk))
            checks.append(relay(mac.relay))
            checks.append(signing(mac.signing))
            checks.append(bbsi(mac.bbsi))
            checks.append(testRun(mac.testRun, side: .mac))
            if let src = mac.sourceBundle { checks.append(model(src, id: "model-source", title: "On-device model in the project")) }
        }
        if let phone {
            checks.append(model(phone.model, id: "model", title: "On-device model on this iPhone"))
            checks.append(sync(phone.sync))
            checks.append(ledger(phone.ledger))
            if let t = phone.testRun, mac == nil { checks.append(testRun(t, side: .phone)) }
        }
        return DoctorReport(at: at, source: source, checks: checks)
    }

    public static func disk(_ f: DoctorDiskFacts) -> DoctorCheck {
        let listed = f.reclaimable.sorted { $0.bytes > $1.bytes }.prefix(5)
        let list = listed.isEmpty
            ? "I didn't find any large caches I can name."
            : "Largest things you can reclaim: " + listed.map { item in
                let note = item.note.isEmpty ? "" : " (\(item.note))"
                return "\(item.path) · \(DoctorCopy.bytes(item.bytes))\(note)"
            }.joined(separator: "; ") + "."
        let runNote = f.runActive ? " A test run is going, so leave /tmp/inly-living-art-dd alone until it finishes." : ""
        if f.freeBytes < diskFailBytes {
            return DoctorCheck(
                id: "disk", title: "Free space on this Mac", status: .fail,
                detail: "This Mac has \(DoctorCopy.bytes(f.freeBytes)) free, which is under the 4 GB floor a build needs. \(list)\(runNote)",
                fix: "Free at least enough space to get above 4 GB, ideally 6 GB, then re-run Inly Doctor. Start with the caches listed above. Don't delete a cache a test run is using.",
                side: .mac)
        }
        if f.freeBytes < diskWarnBytes {
            return DoctorCheck(
                id: "disk", title: "Free space on this Mac", status: .warn,
                detail: "This Mac has \(DoctorCopy.bytes(f.freeBytes)) free. Builds need a 4 GB floor and 6 GB is the comfortable mark. \(list)\(runNote)",
                fix: "Free a couple of gigabytes from the caches listed above so the next build stays above 4 GB.",
                side: .mac)
        }
        return DoctorCheck(
            id: "disk", title: "Free space on this Mac", status: .pass,
            detail: "This Mac has \(DoctorCopy.bytes(f.freeBytes)) free, above the 6 GB comfortable mark. \(list)\(runNote)",
            side: .mac)
    }

    public static func relay(_ f: DoctorRelayFacts) -> DoctorCheck {
        let ver = f.version.map { "Version: \($0)." } ?? "I couldn't read a version string from the installed relay."
        let ports: String
        switch (f.listening8737, f.listening8738) {
        case (true, true): ports = "Ports 8737 and 8738 are listening."
        case (true, false): ports = "Port 8737 is listening; 8738 is not."
        case (false, true): ports = "Port 8738 is listening; 8737 is not."
        default: ports = "Ports 8737 and 8738 are not listening."
        }
        let pid = f.pid.map { " Process id \($0)." } ?? ""
        if !f.loaded && !f.running {
            return DoctorCheck(
                id: "relay", title: "Admin relay", status: .fail,
                detail: "The LaunchAgent \(f.label) is not loaded and the process is not running. \(ver) \(ports)",
                fix: "The relay ships with the one big push. Don't start or reinstall it before then. Inly Doctor can still read this Mac directly after you run Tools/InlyDoctor/collect.py.",
                side: .mac)
        }
        if !f.running {
            return DoctorCheck(
                id: "relay", title: "Admin relay", status: .fail,
                detail: "\(f.label) is loaded but not running.\(pid) \(ver) \(ports)",
                fix: "Don't restart the relay until the one big push. Note this for the push, and use Tools/InlyDoctor/collect.py for Mac checks until then.",
                side: .mac)
        }
        if !f.listening8737 || !f.listening8738 {
            return DoctorCheck(
                id: "relay", title: "Admin relay", status: .warn,
                detail: "\(f.label) is running.\(pid) \(ver) \(ports)",
                fix: "The web ports should be 8737 (this Mac) and 8738 (your network). They come back when the relay is reinstalled with the one big push. Don't restart it now.",
                side: .mac)
        }
        if f.binaryOlderThanSource {
            return DoctorCheck(
                id: "relay", title: "Admin relay", status: .warn,
                detail: "\(f.label) is running and both web ports are listening.\(pid) \(ver) The installed binary is older than the source, so new relay features (including this check) are not live yet.",
                fix: "The updated relay ships with the one big push. Don't reinstall it now. Mac checks still run through collect.py or the simulator's direct reader.",
                side: .mac)
        }
        return DoctorCheck(
            id: "relay", title: "Admin relay", status: .pass,
            detail: "\(f.label) is running and ports 8737 and 8738 are listening.\(pid) \(ver)",
            side: .mac)
    }

    public static func signing(_ f: DoctorSigningFacts) -> DoctorCheck {
        var bits: [String] = []
        if let t = f.teamId { bits.append("Team \(t).") }
        if let n = f.profileName, !n.isEmpty { bits.append("Profile “\(n)”.") }
        if let app = f.appId { bits.append("App ID \(app).") }
        bits.append(f.containerPresent
            ? "The iCloud container \(expectedContainer) is on the profile."
            : "The iCloud container \(expectedContainer) is missing from the profile.")
        if f.entitlementsMatch {
            bits.append("Entitlements match the Admin entitlements file.")
        } else if f.missingEntitlements.isEmpty {
            bits.append("Entitlements do not match the Admin entitlements file.")
        } else {
            bits.append("Missing entitlements: \(f.missingEntitlements.joined(separator: ", ")).")
        }
        if let exp = f.expiresAt {
            let days = exp.timeIntervalSince(f.now) / 86_400
            let fmt = DateFormatter()
            fmt.locale = Locale(identifier: "en_US")
            fmt.timeZone = TimeZone(identifier: "America/New_York")
            fmt.dateFormat = "d MMM yyyy"
            bits.append("Expires \(fmt.string(from: exp)) (America/New_York).")
            if days < 0 {
                return DoctorCheck(
                    id: "signing", title: "Signing and provisioning", status: .fail,
                    detail: bits.joined(separator: " "),
                    fix: "Renew the provisioning profile for \(expectedAppId) on the Apple developer site, then download it onto this Mac. Don't install the app until the one big push.",
                    side: .mac)
            }
            if !teamOK(f.teamId) || !f.containerPresent {
                return signingFail(bits.joined(separator: " "), f)
            }
            if !f.entitlementsMatch {
                return DoctorCheck(
                    id: "signing", title: "Signing and provisioning", status: .warn,
                    detail: bits.joined(separator: " "),
                    fix: "Open the App ID \(expectedAppId) on the Apple developer site, click Configure next to each capability, and make sure the entitlements file and the profile match. Then Save.",
                    side: .mac)
            }
            if days <= profileWarnDays {
                return DoctorCheck(
                    id: "signing", title: "Signing and provisioning", status: .warn,
                    detail: bits.joined(separator: " ") + " That's within \(Int(profileWarnDays)) days.",
                    fix: "Renew the provisioning profile for \(expectedAppId) before it expires, then download it onto this Mac.",
                    side: .mac)
            }
            return DoctorCheck(id: "signing", title: "Signing and provisioning", status: .pass, detail: bits.joined(separator: " "), side: .mac)
        }
        if !teamOK(f.teamId) || !f.containerPresent {
            return signingFail(bits.joined(separator: " "), f)
        }
        if !f.entitlementsMatch {
            return DoctorCheck(
                id: "signing", title: "Signing and provisioning", status: .warn,
                detail: bits.joined(separator: " "),
                fix: "Open the App ID \(expectedAppId), click Configure next to iCloud, tick \(expectedContainer), click Continue, then click Save at the top right.",
                side: .mac)
        }
        return DoctorCheck(
            id: "signing", title: "Signing and provisioning", status: .warn,
            detail: bits.joined(separator: " ") + " I couldn't read an expiry date.",
            fix: "Open the profiles list in Xcode or on the Apple developer site and confirm the profile for \(expectedAppId) is current.",
            side: .mac)
    }

    private static func teamOK(_ team: String?) -> Bool {
        team == expectedTeam
    }

    private static func signingFail(_ detail: String, _ f: DoctorSigningFacts) -> DoctorCheck {
        let fix: String
        if !teamOK(f.teamId) {
            fix = "The signing team should be \(expectedTeam). Open the project in Xcode, choose that team for the Inly Admin target, and refresh the profile. Don't install anything until the one big push."
        } else {
            fix = "Open the App ID \(expectedAppId) on the Apple developer site, click Configure next to iCloud, tick \(expectedContainer), click Continue, then click Save at the top right."
        }
        return DoctorCheck(id: "signing", title: "Signing and provisioning", status: .fail, detail: detail, fix: fix, side: .mac)
    }

    public static func model(_ f: DoctorModelFacts, id: String = "model", title: String = "On-device model") -> DoctorCheck {
        let side: DoctorSide = id == "model-source" ? .mac : .phone
        if !f.bundlePresent || !f.missingFiles.isEmpty {
            let miss = f.missingFiles.isEmpty ? "the Qwen3 MLX bundle" : f.missingFiles.joined(separator: ", ")
            return DoctorCheck(
                id: id, title: title, status: .fail,
                detail: "The \(modelTitle) bundle is missing \(miss).",
                fix: "Make sure InlySIModel.bundle (with model.safetensors, config.json, tokenizer.json, and the value probe) is in the Admin and public app targets. It is never downloaded.",
                side: side)
        }
        var bits: [String] = ["The \(modelTitle) bundle is present."]
        if let b = f.modelBytes {
            bits.append("Weights are \(DoctorCopy.bytes(b)).")
            if b != expectedModelBytes && abs(b - expectedModelBytes) > 1024 {
                bits.append("That's different from the expected \(DoctorCopy.bytes(expectedModelBytes)).")
                return DoctorCheck(
                    id: id, title: title, status: .warn,
                    detail: bits.joined(separator: " "),
                    fix: "Compare InlySIModel.bundle with the copy in the project. The weights should be the Qwen3-1.7B 4-bit file, about \(DoctorCopy.bytes(expectedModelBytes)).",
                    side: side)
            }
        }
        if let fp = f.fingerprint, let exp = f.expectedFingerprint, fp != exp {
            bits.append("The bundle fingerprint does not match the recorded one.")
            return DoctorCheck(
                id: id, title: title, status: .fail,
                detail: bits.joined(separator: " "),
                fix: "The model files may have been changed or truncated. Restore InlySIModel.bundle from the project or a safety copy.",
                side: side)
        }
        if let fp = f.fingerprint { bits.append("Fingerprint \(fp).") }
        if let err = f.loadError, !err.isEmpty {
            return DoctorCheck(
                id: id, title: title, status: .fail,
                detail: bits.joined(separator: " ") + " Loading failed: \(err)",
                fix: "On an iPhone with enough free memory, quit other apps and open Inly SI again so the model can load from the bundle.",
                side: side)
        }
        if f.simulator {
            bits.append("This simulator can't load MLX (it has no Metal GPU), which is expected. Load time is measured on an iPhone.")
            return DoctorCheck(id: id, title: title, status: .pass, detail: bits.joined(separator: " "), side: side)
        }
        if let ms = f.loadMs {
            let sec = ms / 1000
            bits.append(String(format: "Last load took %.1f seconds.", sec))
            if ms > modelLoadWarnMs {
                return DoctorCheck(
                    id: id, title: title, status: .warn,
                    detail: bits.joined(separator: " "),
                    fix: "A load over 20 seconds usually means memory pressure. Close other apps and try again on the iPhone.",
                    side: side)
            }
        } else {
            bits.append("It hasn't been loaded this launch, which is fine.")
        }
        return DoctorCheck(id: id, title: title, status: .pass, detail: bits.joined(separator: " "), side: side)
    }

    public static func sync(_ f: DoctorSyncFacts) -> DoctorCheck {
        var bits: [String] = []
        bits.append(f.nearbyOn ? "Nearby is on." : "Nearby is off.")
        if !f.icloudCompiledIn {
            bits.append("This build was not compiled with iCloud sync.")
            return DoctorCheck(
                id: "sync", title: "Sync", status: .warn,
                detail: bits.joined(separator: " "),
                fix: "The Admin Debug and Release builds should set INLY_SYNC_ICLOUD. Confirm the flag in the Xcode target, then keep this for the one big push.",
                side: .phone)
        }
        bits.append(f.icloudOn ? "iCloud is on, which is the default. Entries are end-to-end encrypted before upload." : "iCloud is off because it was turned off in Devices. It is on by default.")
        if let id = f.containerId, id != expectedContainer {
            bits.append("The container is \(id), not \(expectedContainer).")
            return DoctorCheck(
                id: "sync", title: "Sync", status: .fail,
                detail: bits.joined(separator: " "),
                fix: "The Admin container must be \(expectedContainer). Check InlySyncCloud and the entitlements file.",
                side: .phone)
        }
        if let id = f.containerId { bits.append("Container \(id).") }
        if let err = f.lastError, !err.isEmpty {
            return DoctorCheck(
                id: "sync", title: "Sync", status: .fail,
                detail: bits.joined(separator: " ") + " Last error: \(err)",
                fix: "Open Devices in Inly Admin and check the last sync error. If iCloud is on, confirm the container is attached to the App ID and you are signed into iCloud on this iPhone.",
                side: .phone)
        }
        if let s = f.status, !s.isEmpty { bits.append(s) }
        bits.append(f.peerCount == 0 ? "No paired peers yet." : "\(f.peerCount) paired peer\(f.peerCount == 1 ? "" : "s").")
        return DoctorCheck(id: "sync", title: "Sync", status: .pass, detail: bits.joined(separator: " "), side: .phone)
    }

    public static func ledger(_ f: DoctorLedgerFacts) -> DoctorCheck {
        if !f.slips.isEmpty {
            return DoctorCheck(
                id: "ledger", title: "What left your phone", status: .fail,
                detail: "The network ledger has \(f.slips.count) row\(f.slips.count == 1 ? "" : "s") that look like they held a payload or a raw URL.",
                fix: "That's a bug in a logging path. Every request must go through InlyNetwork or InlySICore.network and store only the host, purpose, bytes and opt-in — never a payload or a full URL.",
                side: .phone)
        }
        if f.entryCount == 0 {
            return DoctorCheck(
                id: "ledger", title: "What left your phone", status: .pass,
                detail: "Nothing has left your phone.",
                side: .phone)
        }
        var bits = ["\(f.entryCount) connection\(f.entryCount == 1 ? "" : "s") recorded on this iPhone."]
        if f.inFlightCount > 0 { bits.append("\(f.inFlightCount) in flight.") }
        if f.failedCount > 0 {
            bits.append("\(f.failedCount) failed.")
            return DoctorCheck(
                id: "ledger", title: "What left your phone", status: .warn,
                detail: bits.joined(separator: " "),
                fix: "Open Settings › What left your phone to see which request failed. A failed request is already over; this is just the record.",
                side: .phone)
        }
        return DoctorCheck(id: "ledger", title: "What left your phone", status: .pass, detail: bits.joined(separator: " "), side: .phone)
    }

    /// Builds ledger facts from the public NetworkLedger interface. Does not edit the ledger.
    public static func ledgerFacts(from ledger: NetworkLedger) -> DoctorLedgerFacts {
        let entries = ledger.entries()
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        var slips: [String] = []
        for e in entries {
            if let data = try? enc.encode(e), let slip = NetworkLedger.payloadSlip(e, encoded: data) {
                slips.append(slip)
            }
        }
        return DoctorLedgerFacts(
            entryCount: entries.count,
            failedCount: entries.filter { $0.status == .failed }.count,
            inFlightCount: entries.filter { $0.status == .inFlight }.count,
            slips: slips)
    }

    public static func bbsi(_ f: DoctorBBSIFacts) -> DoctorCheck {
        if f.inSync {
            return DoctorCheck(
                id: "bbsi", title: "Bloodbook engine copies", status: .pass,
                detail: f.detail ?? "The Bloodbook engine package and the app copy match.",
                side: .mac)
        }
        return DoctorCheck(
            id: "bbsi", title: "Bloodbook engine copies", status: .fail,
            detail: f.detail ?? "The Bloodbook engine package and the app copy differ.",
            fix: "From the ios folder, run Tools/sync-bbsi.sh, then Tools/sync-bbsi.sh --check. The check must report that the copies match.",
            side: .mac)
    }

    public static func testRun(_ f: DoctorTestRunFacts, side: DoctorSide) -> DoctorCheck {
        if f.running {
            let id = f.runId.map { "Run \($0) is going now." } ?? "A rigorous run is going now."
            return DoctorCheck(
                id: "testrun", title: "Rigorous test run", status: .warn,
                detail: "\(id) So far \(f.pass) passed, \(f.fail) failed, \(f.pending) pending.",
                fix: "Let the current run finish and watch it on the Tests screen. Don't start another simulator build until it ends and this Mac is back above 4 GB free. If something fails, fix it and queue a full run after it ends.",
                side: side)
        }
        guard let id = f.runId else {
            return DoctorCheck(
                id: "testrun", title: "Rigorous test run", status: .warn,
                detail: "No rigorous run is saved yet.",
                fix: "When this Mac is above 4 GB free and no other run is going, start TESTING/run-rigorous.sh. The Tests screen shows every step.",
                side: side)
        }
        var bits = ["The last run is \(id). \(f.pass) passed, \(f.fail) failed, \(f.pending) pending."]
        if f.fail > 0 {
            return DoctorCheck(
                id: "testrun", title: "Rigorous test run", status: .fail,
                detail: bits.joined(separator: " "),
                fix: "Open Tests in Inly Admin, read the failing steps, fix them, and run TESTING/run-rigorous.sh again (the full run, not only one item).",
                side: side)
        }
        if f.pending > 0 {
            bits.append("Pending items are queued, not failed.")
            return DoctorCheck(
                id: "testrun", title: "Rigorous test run", status: .warn,
                detail: bits.joined(separator: " "),
                fix: "When those items land, take them off pending-items.txt and run the full TESTING/run-rigorous.sh again.",
                side: side)
        }
        return DoctorCheck(id: "testrun", title: "Rigorous test run", status: .pass, detail: bits.joined(separator: " "), side: side)
    }
}
