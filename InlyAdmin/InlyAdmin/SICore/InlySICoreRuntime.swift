// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Inly Admin's one shared InlySICore, the harvest schedule, the nightly core tidy, and the chat's context read.
// Admin-only. The public app does not link InlySICore. Nothing leaves this iPhone.

#if !INLY_ADMIN
#error("InlyAdmin/ code is admin-only: it must be built by the InlyAdmin target with INLY_ADMIN defined.")
#endif

import Foundation
import InlySICore

@MainActor
enum InlySICoreRuntime {
    /// Nonisolated so the thread-safe network ledger can be reached from any thread (InlyNetwork).
    nonisolated static let shared: InlySICore = {
        #if DEBUG && targetEnvironment(simulator)
        // Simulator screenshots only: a throwaway core in tmp, seeded with sample records. Never on a device.
        if UserDefaults.standard.bool(forKey: "inlyCoreDemo") {
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent("InlySICore-demo", isDirectory: true)
            try? FileManager.default.removeItem(at: dir)
            let c = InlySICore(directory: dir, device: "admin-sim")
            InlySICoreDemo.seed(c)
            return c
        }
        #endif
        return InlySICore(device: deviceId)
    }()

    /// Who's asking: one gate for every part of the app (tokens, Brain B's requester check, encrypted decision log).
    /// Simulator demo core uses a throwaway log in tmp and the test Keychain service.
    nonisolated static let requests: InlyRequestGate = {
        #if DEBUG && targetEnvironment(simulator)
        if UserDefaults.standard.bool(forKey: "inlyCoreDemo") {
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("InlySICore-demo/requests.v1.sealed")
            return InlyRequestGate(keys: InlyKeychainRequesterKey(service: "com.inly.hub.requesters.demo"), logURL: url)
        }
        #endif
        return InlyRequestGate()
    }()

    nonisolated static var isDemo: Bool {
        #if DEBUG && targetEnvironment(simulator)
        return UserDefaults.standard.bool(forKey: "inlyCoreDemo")
        #else
        return false
        #endif
    }

    /// A random per-install id for stamps, never tied to the person or the hardware.
    nonisolated static var deviceId: String {
        let k = "inly.core.deviceId"
        if let d = UserDefaults.standard.string(forKey: k) { return d }
        let d = "iphone-" + UUID().uuidString.prefix(8).lowercased()
        UserDefaults.standard.set(d, forKey: k)
        return d
    }

    private static var installed = false

    /// Connects features that were built before the core existed: the InlySICore.event bus (live picture, living
    /// worlds, source tags), the live picture's context provider, and Focus on me's core handle. Safe to call often.
    static func install() {
        guard !installed else { return }
        installed = true
        NotificationCenter.default.addObserver(forName: Notification.Name("InlySICore.event"), object: nil, queue: .main) { note in
            let info = note.userInfo ?? [:]
            let event = info["event"] as? String ?? ""
            let fields = info["fields"] as? [String: String] ?? [:]
            let at = info["at"] as? Date ?? Date()
            MainActor.assumeIsolated { InlySICoreBus.ingest(event: event, fields: fields, at: at, into: shared) }
        }
        InlySICoreBridge.contextProvider = {
            InlySICoreRuntime.shared.context(CoreContextRequest(feature: .livePicture, maxLines: 6, maxChars: 600)).lines
                .filter { $0.source != .livePicture }
                .map { "\($0.text) (from \(InlySICoreText.sourceName($0.source)))" }
        }
        // Focus on me writes through InlySICoreHooks.focusOnMeNotes, so it needs no core handle here.
    }

    private static var lastHarvest: Date?
    private static let tidyKey = "inly.core.lastTidy"
    static var goals: [Goal] = []
    static var queue: [QueueEntry] = []

    /// Pulls what finished features already keep into the core. Cheap and idempotent (source refs).
    static func harvest(force: Bool = false) {
        install()
        if isDemo { return }
        if !force, let t = lastHarvest, Date().timeIntervalSince(t) < 60 { return }
        lastHarvest = Date()
        InlySICoreAdapters.harvestAll(into: shared, goals: goals, queue: queue)
        tidyIfDue()
    }

    /// The core tidies its own facts once a day, alongside the nightly memory-note tidy.
    static func tidyIfDue(now: Date = Date()) {
        let last = UserDefaults.standard.object(forKey: tidyKey) as? Date ?? .distantPast
        guard now.timeIntervalSince(last) > 20 * 3600 else { return }
        if (try? shared.tidy(now: now)) != nil { UserDefaults.standard.set(now, forKey: tidyKey) }
    }

    /// Chat consumer: what the other features know, added to the notes the chat already sends.
    /// Only domains the chat declared and the person shares; crisis records never; each line keeps its source.
    static func chatKnown(base: [String], query: String) -> [String] {
        harvest()
        let ctx = shared.context(CoreContextRequest(feature: .chat, query: query, maxLines: 5, maxChars: 480))
        let have = base.map { $0.lowercased() }
        let extra = ctx.lines
            .filter { l in !have.contains { $0.contains(l.text.lowercased()) } }
            .map { l -> String in
                let sure = l.confidence >= 0.8 ? "sure" : l.confidence >= 0.55 ? "fairly sure" : "unsure"
                return "\(l.text) (from \(InlySICoreText.sourceName(l.source)), \(sure))"
            }
        return base + extra
    }
}

enum InlySICoreText {
    static func sourceName(_ f: CoreFeature) -> String {
        guard let t = CapabilityRegistry.standard.first(where: { $0.feature == f })?.title else { return f.rawValue }
        return t.components(separatedBy: " (").first ?? t
    }
}

/// Maps the reduced events other features post on the InlySICore.event bus into typed core records.
/// Fields arrive already reduced (no raw Health samples, no chat text, no coordinates). Focus on me events are skipped
/// here because Focus on me also calls InlySICoreHooks directly.
@MainActor
enum InlySICoreBus {
    static func ingest(event: String, fields: [String: String], at: Date, into core: InlySICore) {
        var values: [String: CoreValue] = [:]
        for (k, v) in fields.prefix(12) where k != "text" && k != "excerpt" { values[k] = .string(v) }
        switch event {
        case "livePictureSnapshot":
            _ = try? core.record(.livePicture, "picture.snapshot", summary: "Live picture updated", values: values, at: at)
        case "livePictureObservation":
            _ = try? core.record(.livePicture, "picture.observation", values: values, at: at)
        case "livePictureFocus":
            _ = try? core.record(.livePicture, "picture.focus", summary: "Live picture focus: \(fields["focus"] ?? "none")", values: values, at: at)
        case "answerSource":
            _ = try? core.record(.sourceConfidence, "claim.shown", values: values, at: at)
        case "livingWorldVisit":
            _ = try? core.record(.livingWorlds, "world.visit", summary: "Returned to \(fields["world"] ?? "a world")", values: values, at: at)
        case "livingWorldChoice":
            _ = try? core.record(.livingWorlds, "world.choice", summary: "Chose \(fields["act"] ?? "") in \(fields["world"] ?? "a world")", values: values, at: at)
        case "livingWorldBelief":
            _ = try? core.record(.livingWorlds, "world.belief", values: values, at: at)
        default:
            break
        }
    }
}
