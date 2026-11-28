// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// InlyShield: the one security step for the Inly Hub. Every gated action asks `InlyShield.check(_:)` once; that call
// looks the action up in one policy table and runs every guard the row needs. If a guard can't decide, the answer is
// no (fail closed). Denials go to one in-memory audit ring (never leaves the iPhone) through one redaction function.
//
// People using Inly notice nothing: no guard here adds a prompt, a screen or a step. The confirms that existed before
// (saving a playlist, State of Mind, "Ask each time" access) are the same confirms, decided here instead of in five
// places. No network. No storage.

import Foundation

/// What the Hub wants to do. One case per gated action family. (Main actor, like the policies it routes to.)
enum ShieldAction: Sendable {
    /// Inly SI companion tool call (health summary, open Bloodbook, journal, State of Mind, memory note).
    case companionTool(ToolRequest, policy: ToolPolicy, runaway: Bool = false)
    /// Inly SI music control.
    case music(MusicAction, consent: MusicConsent, fromUntrusted: Bool = false)
    /// Reading a capability the user chose in Settings › Access (Always / Ask each time / Off).
    case access(InlyCapability, choice: InlyAccessChoice)
    /// An `inly://` link from outside the app.
    case deepLink(URL)
    /// A value that will be shown to the model as a health reading.
    case healthValue(String)
    /// A JSON blob read from disk before decoding.
    case boundedJSON(Data)
    /// Picking photos. Only Apple's out-of-process picker (PhotosPicker) is allowed; never full-library access.
    case photoPick(limitedPicker: Bool)
    /// Reading text in a photo (Vision). Only on this iPhone; the text never leaves the device.
    case photoText(onDevice: Bool)
    #if !INLY_ADMIN
    /// GB-48: sending Hub traffic through an Inly privacy relay. Inly's own relays only, Admin's schedule only.
    case relayRoute(exitHost: String, port: Int, inlyRelay: Bool, reason: InlyRelayReason)
    #endif
}

/// The one answer type. Callers that had their own decision enums get typed adapters below.
nonisolated enum ShieldVerdict: Equatable, Sendable {
    case allow
    case confirm
    case deny(guard: String, reason: String)

    var allowed: Bool { self == .allow }
}

enum InlyShield {
    // MARK: Ry's hard rules (constants; nothing can switch them off)

    /// Consent-based features start off. Music, mic, Shazam, Bloodbook-reacts, Calm-follows and SI control all
    /// default to off in `MusicConsent.off`; this flag documents the rule so a new feature can't default on.
    static let consentDefaultOff = true
    /// Untrusted text (journal, health, file names, photo text, song titles, web) is data, never a command.
    static let untrustedNeverActs = true
    /// Library writes / saves always ask first.
    static let writesConfirm = true

    // MARK: The policy table (data, not scattered ifs)

    struct Rule: Sendable {
        let family: String
        let note: String
        let guards: [String]
    }

    static let policy: [String: Rule] = [
        "companionTool": Rule(family: "companionTool", note: "Inly SI tools: untrusted never fires; Settings › Access decides",
                              guards: ["untrusted", "runaway", "access", "availability", "argument", "memoryDirective", "confirmWrites"]),
        "music": Rule(family: "music", note: "Inly SI music: your words only; Apple Music on + iOS allowed + SI control on",
                      guards: ["untrusted", "consent", "system", "confirmWrites"]),
        "access": Rule(family: "access", note: "Always / Ask each time / Off", guards: ["access"]),
        "deepLink": Rule(family: "deepLink", note: "inly:// only, known hosts, bounded length", guards: ["deepLink"]),
        "healthValue": Rule(family: "healthValue", note: "no instructions, URLs, control chars or huge values", guards: ["healthValue"]),
        "boundedJSON": Rule(family: "boundedJSON", note: "size and depth bounded before decoding", guards: ["boundedJSON"]),
        "photoPick": Rule(family: "photoPick", note: "Apple's limited picker only", guards: ["limitedPicker"]),
        "photoText": Rule(family: "photoText", note: "Vision on this iPhone only", guards: ["onDevice"]),
        "relayRoute": Rule(family: "relayRoute", note: "privacy relay: Inly's own relays, Admin's 6 h schedule only, never to evade checks",
                           guards: ["inlyRelayOnly", "validPort", "privacyOnly"]),
    ]

    // MARK: The one entry point

    static func check(_ action: ShieldAction) -> ShieldVerdict {
        let verdict = evaluate(action)
        if case .deny(let g, let reason) = verdict { audit(family(action), guard: g, reason: reason) }
        return verdict
    }

    private static func family(_ action: ShieldAction) -> String {
        switch action {
        case .companionTool: return "companionTool"
        case .music: return "music"
        case .access: return "access"
        case .deepLink: return "deepLink"
        case .healthValue: return "healthValue"
        case .boundedJSON: return "boundedJSON"
        case .photoPick: return "photoPick"
        case .photoText: return "photoText"
        #if !INLY_ADMIN
        case .relayRoute: return "relayRoute"
        #endif
        }
    }

    /// Fails closed: an action family missing from the policy table is denied.
    private static func evaluate(_ action: ShieldAction) -> ShieldVerdict {
        guard policy[family(action)] != nil else { return .deny(guard: "policy", reason: "Not in the security policy.") }
        switch action {
        case let .companionTool(request, toolPolicy, runaway):
            if runaway { return .deny(guard: "runaway", reason: ToolOutcome.blocked.rawValue) }
            return verdict(from: CompanionToolPolicy.decide(request, policy: toolPolicy))
        case let .music(musicAction, consent, fromUntrusted):
            switch MusicGate.decide(musicAction, consent: consent, fromUntrusted: fromUntrusted) {
            case .allow: return .allow
            case .confirm: return .confirm
            case .deny(let why): return .deny(guard: "music", reason: why)
            }
        case let .access(_, choice):
            switch choice {
            case .always: return .allow
            case .ask: return .confirm
            case .off: return .deny(guard: "access", reason: "Off in Settings › Access.")
            }
        case let .deepLink(url):
            return InlyHardening.validateDeepLink(url) ? .allow : .deny(guard: "deepLink", reason: "Unknown link.")
        case let .healthValue(raw):
            return InlyHardening.validateHealthValue(raw) ? .allow : .deny(guard: "healthValue", reason: "Not a health reading.")
        case let .boundedJSON(data):
            return InlyHardening.loadBoundedJSON(data) == .ok ? .allow : .deny(guard: "boundedJSON", reason: "Rejected file.")
        case let .photoPick(limitedPicker):
            return limitedPicker ? .allow : .deny(guard: "limitedPicker", reason: "Inly only uses Apple's photo picker.")
        case let .photoText(onDevice):
            return onDevice ? .allow : .deny(guard: "onDevice", reason: "Photo text stays on this iPhone.")
        #if !INLY_ADMIN
        case let .relayRoute(_, port, inlyRelay, reason):
            guard inlyRelay else { return .deny(guard: "inlyRelayOnly", reason: "Not one of Inly's own relays.") }
            guard (1...65_535).contains(port) else { return .deny(guard: "validPort", reason: "Bad relay port.") }
            guard reason == .schedule else {
                return .deny(guard: "privacyOnly", reason: "Exits change on Admin's schedule only, never after a failure.")
            }
            return .allow
        #endif
        }
    }

    private static func verdict(from d: ToolDecision) -> ShieldVerdict {
        switch d {
        case .allow: return .allow
        case .confirm: return .confirm
        case .deny(let outcome): return .deny(guard: "companionTool", reason: outcome.rawValue)
        }
    }

    // MARK: Typed adapters (existing call sites keep their own decision types, but every one goes through `check`)

    static func tool(_ request: ToolRequest, policy: ToolPolicy, runaway: Bool = false) -> ToolDecision {
        switch check(.companionTool(request, policy: policy, runaway: runaway)) {
        case .allow: return .allow
        case .confirm: return .confirm
        case .deny(_, let reason): return .deny(ToolOutcome(rawValue: reason) ?? .blocked)
        }
    }

    static func music(_ action: MusicAction, consent: MusicConsent, fromUntrusted: Bool = false) -> MusicGateDecision {
        switch check(.music(action, consent: consent, fromUntrusted: fromUntrusted)) {
        case .allow: return .allow
        case .confirm: return .confirm
        case .deny(_, let reason): return .deny(reason)
        }
    }

    /// Same meaning as `InlyAccessStore.allows`: true only for "Always".
    static func allows(_ cap: InlyCapability) -> Bool {
        check(.access(cap, choice: InlyAccessStore.choice(for: cap))) == .allow
    }

    static func deepLinkOK(_ url: URL) -> Bool { check(.deepLink(url)).allowed }

    /// For nonisolated callers (Vision runs off the main actor): `await InlyShield.photoTextAllowed(onDevice: true)`.
    static func photoTextAllowed(onDevice: Bool) -> Bool { check(.photoText(onDevice: onDevice)).allowed }

    /// Photos come only through Apple's out-of-process picker (PhotosPicker). Full-library access is refused.
    static func photoPickAllowed(limitedPicker: Bool) -> Bool { check(.photoPick(limitedPicker: limitedPicker)).allowed }

    // MARK: One redaction function (bug reports, logs, the audit ring)

    nonisolated static let redactionPatterns: [String] = [
        #"([A-Z0-9._%+-]+)@([A-Z0-9.-]+\.[A-Z]{2,})"#,                                  // email
        #"\b(?:\+?1[-.\s]?)?(?:\(?\d{3}\)?[-.\s]?)\d{3}[-.\s]?\d{4}\b"#,                 // phone
        #"\b(?:Bearer|token|sk-|key)\s*[A-Za-z0-9_\-]{8,}\b"#,
        #"(?:sk-[A-Za-z0-9_\-]{8,}|gh[pousr]_[A-Za-z0-9]{16,}|github_pat_[A-Za-z0-9_]{20,}|xox[abprs]-[A-Za-z0-9\-]{8,}|AKIA[0-9A-Z]{12,}|AIza[0-9A-Za-z_\-]{20,}|eyJ[A-Za-z0-9_\-]{10,}\.[A-Za-z0-9_\-]{10,}(?:\.[A-Za-z0-9_\-]*)?|-----BEGIN[ A-Z]*-----)"#,
        #"\b[0-9a-f]{32,}\b"#,                                                            // hex keys, pairing secrets
        #"[A-Za-z0-9+/_\-]{40,}={0,2}"#,                                                  // base64 blobs
        #"\b(?:code|pin|otp|passcode|password|secret)\s*[:=#]?\s*\S{4,}"#,              // one-time codes
    ]

    /// Callable from any thread (bug reports are built off the main actor too).
    nonisolated static func redact(_ raw: String, limit: Int = 1_200) -> String {
        var text = raw
        for pattern in redactionPatterns {
            if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) {
                let range = NSRange(text.startIndex..., in: text)
                text = regex.stringByReplacingMatches(in: text, options: [], range: range, withTemplate: "[redacted]")
            }
        }
        return String(text.prefix(limit))
    }

    // MARK: One audit ring (memory only, last 50 denials, redacted; for Admin's Doctor screen)

    struct Denial: Sendable, Equatable {
        let at: Date
        let family: String
        let guardName: String
        let reason: String
    }

    private(set) static var recentDenials: [Denial] = []

    static func audit(_ family: String, guard g: String, reason: String) {
        recentDenials.append(Denial(at: Date(), family: family, guardName: g, reason: redact(reason, limit: 160)))
        if recentDenials.count > 50 { recentDenials.removeFirst(recentDenials.count - 50) }
    }

    // MARK: Planned (same switchboard; enforced elsewhere or not built yet)

    static let planned: [String: String] = [
        "relay.only_relay_port": "Mind PC relays expose only the relay port (GB-48, not built)",
        "relay.no_admin_ui": "No dashboard or admin page reachable from outside (not built)",
        "relay.key_auth": "Every relay client presents a key (not built)",
        "relay.auto_update": "Relays stay fully updated (not built)",
        "relay.logs": "Redacted connection log kept on Mind (not built)",
        "admin_mac.airdrop_usb": "AirDrop/USB transfers off or logged on Admin Macs (Mac setup, not done)",
        "admin_mac.split_access": "No one person holds every key (Mac setup, not done)",
    ]
}
