// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Mind flags in Inly Admin (CONCEPT, Ry 13 Dec 2026: "it then pushes it to admin").
//
// Mind watches the Admin Macs' logs read-only with Inly's own code, scrubs secrets first, and flags only
// real security events. Each flag reaches Admin sealed end to end on Inly's hybrid X25519 + ML-KEM-768
// channel and is opened only inside Admin. Any Apple push carries only a content-free wake.
// Admin-only. This file is sample data and rules only: no networking, no push registration, nothing installed.

#if !INLY_ADMIN
#error("InlyAdmin/ code is admin-only: it must be built by the InlyAdmin target with INLY_ADMIN defined.")
#endif

import Foundation
import Observation

/// The only kinds of event Mind flags (Security's plan, mindlogs.md). Anything else is noise and never arrives.
enum MindFlagKind: String, Codable, CaseIterable, Sendable {
    case newLoginItem
    case privacyGrant
    case gatekeeperBlock
    case fileVaultOff
    case diskLow

    var label: String {
        switch self {
        case .newLoginItem: return "New login item"
        case .privacyGrant: return "Privacy permission"
        case .gatekeeperBlock: return "Gatekeeper block"
        case .fileVaultOff: return "FileVault turned off"
        case .diskLow: return "Disk space low"
        }
    }

    var symbol: String {
        switch self {
        case .newLoginItem: return "person.badge.key"
        case .privacyGrant: return "hand.raised"
        case .gatekeeperBlock: return "shield.slash"
        case .fileVaultOff: return "lock.open"
        case .diskLow: return "internaldrive"
        }
    }
}

enum MindFlagConfidence: String, Codable, Sendable {
    case high, medium, low
    var label: String { rawValue.capitalized }
}

/// One flag as Admin shows it. Text is already scrubbed on the Mac before Mind reads it.
struct MindFlag: Identifiable, Codable, Hashable, Sendable {
    var id: String
    var kind: MindFlagKind
    /// What happened, one plain sentence.
    var what: String
    /// When it happened on the Mac.
    var when: Date
    /// Which Admin Mac.
    var mac: String
    /// The file or app involved.
    var subject: String
    var confidence: MindFlagConfidence
    /// True once Ry has opened it.
    var seen: Bool = false
    /// True once Ry marked it reviewed.
    var reviewed: Bool = false
}

enum MindFlagRules {
    /// Flags wait on the watcher, encrypted, for at most 7 days if Admin can't be reached; Admin keeps the same window.
    static let keepDays = 7
    /// Disk warning threshold from the plan (before the 6 GB floor).
    static let diskWarnGB = 8.0

    /// Newest first. Reviewed flags sink below the ones still open.
    static func ordered(_ flags: [MindFlag]) -> [MindFlag] {
        flags.sorted {
            if $0.reviewed != $1.reviewed { return !$0.reviewed }
            return $0.when > $1.when
        }
    }

    /// Only flags Mind is allowed to raise, inside the 7-day window.
    static func visible(_ flags: [MindFlag], now: Date = Date()) -> [MindFlag] {
        let cutoff = now.addingTimeInterval(-Double(keepDays) * 86_400)
        return ordered(flags.filter { $0.when >= cutoff && MindFlagKind.allCases.contains($0.kind) })
    }

    /// The Apple push for flags is a silent wake only: content-available, no alert, no sound, no badge,
    /// no flag text. Admin fetches and opens the sealed flags itself when it wakes.
    static let wakePayloadKeys: Set<String> = ["aps"]
    static func isContentFreeWake(_ payload: [String: Any]) -> Bool {
        guard Set(payload.keys).isSubset(of: wakePayloadKeys),
              let aps = payload["aps"] as? [String: Any] else { return false }
        let allowed: Set<String> = ["content-available"]
        return Set(aps.keys).isSubset(of: allowed) && (aps["content-available"] as? Int) == 1
    }
}

/// Times are shown in Eastern Time, as the plan asks ("when (ET)").
enum MindFlagTime {
    static let eastern = TimeZone(identifier: "America/New_York") ?? .current

    static func short(_ d: Date, now: Date = Date()) -> String {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = eastern
        let f = DateFormatter(); f.timeZone = eastern; f.locale = Locale(identifier: "en_US")
        f.dateFormat = cal.isDate(d, inSameDayAs: now) ? "'Today,' h:mm a" : "MMM d, h:mm a"
        return f.string(from: d) + " ET"
    }

    static func full(_ d: Date) -> String {
        let f = DateFormatter(); f.timeZone = eastern; f.locale = Locale(identifier: "en_US")
        f.dateFormat = "EEEE, MMMM d, yyyy 'at' h:mm a"
        return f.string(from: d) + " ET"
    }
}

/// Holds the flags Admin has opened. CONCEPT: sample data only. The sealed post-quantum receive path
/// is not wired here; when it is, opened flags are saved with complete file protection, kept out of
/// backups, and wiped when Admin's pairing is forgotten.
@MainActor
@Observable
final class MindFlagStore {
    static let shared = MindFlagStore()

    private(set) var flags: [MindFlag] = []
    /// When Admin last checked for sealed flags.
    private(set) var lastChecked: Date?

    var open: [MindFlag] { MindFlagRules.visible(flags).filter { !$0.reviewed } }
    var unseenCount: Int { open.filter { !$0.seen }.count }

    func loadSample(now: Date = Date()) {
        flags = MindFlagSample.flags(now: now)
        lastChecked = now
    }

    func markSeen(_ id: String) {
        if let i = flags.firstIndex(where: { $0.id == id }) { flags[i].seen = true }
    }

    func markReviewed(_ id: String) {
        if let i = flags.firstIndex(where: { $0.id == id }) { flags[i].reviewed = true; flags[i].seen = true }
    }
}

/// Sample flags for the concept frames. Made-up app and file names, no real Mac data.
enum MindFlagSample {
    static func flags(now: Date = Date()) -> [MindFlag] {
        func at(_ minutesAgo: Double) -> Date { now.addingTimeInterval(-minutesAgo * 60) }
        return [
            MindFlag(id: "mf-1", kind: .newLoginItem,
                     what: "A login item Mind hasn't seen before was added.",
                     when: at(18), mac: "Admin Mac", subject: "~/Library/LaunchAgents/com.example.updater.plist",
                     confidence: .high),
            MindFlag(id: "mf-2", kind: .gatekeeperBlock,
                     what: "Gatekeeper blocked an app that isn't signed or notarized.",
                     when: at(74), mac: "Admin Mac", subject: "~/Downloads/SampleTool.app",
                     confidence: .high, seen: true),
            MindFlag(id: "mf-3", kind: .privacyGrant,
                     what: "Screen Recording was allowed for an app Mind doesn't recognize.",
                     when: at(190), mac: "Admin Mac", subject: "SampleCapture (unsigned)",
                     confidence: .medium, seen: true),
            MindFlag(id: "mf-4", kind: .diskLow,
                     what: "Free disk space dropped under 8 GB.",
                     when: at(1_510), mac: "Admin Mac", subject: "Macintosh HD · 7.2 GB free",
                     confidence: .high, seen: true, reviewed: true),
        ]
    }
}
