// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Bloodbook 30-45 minute (Deeper | Stay | Enough) routine loop, auto-Enough time-cap Stay lock,
// and ISS-gated Zoey personal-context taunt filter (Inly Security Guard Spec §5).
//
// Security guarantees:
//   - Requires InlyISSPermissionGate.authorize(.memoryRead, on: .bloodbook) before reading any personal context.
//   - Strictly on-device reads from MemoryNoteStore (zero network calls, zero cross-user bleed).
//   - Excludes forgotten (30-day forget list), deleted, and stale notes (MemoryNoteRules.isStale).
//   - Blocks Virginia VCDPA sensitive categories (health, religion, mental health, financial, precise location,
//     government IDs, contacts/PII) and Vault secrets/PINs/keys.
//   - Fails closed to generic game-state mockery whenever permission is missing or no safe note passes.

import Foundation
import SwiftData

/// Three-tier Bloodbook feedback choice inside a 30–45 minute focus or creative routine.
public nonisolated enum BBSIRoutineChoice: String, Codable, CaseIterable, Equatable, Sendable {
    case deeper
    case stay
    case enough
}

/// Lifecycle phase of a Bloodbook 30–45 minute routine session.
public nonisolated enum BBSIRoutinePhase: String, Codable, Equatable, Sendable {
    case active
    case autoEnoughPlaying
    case lockedInStay
    case ended
}

/// Local on-device memory candidate evaluated by BBSIZoeyPersonalContextFilter.
public nonisolated struct BBSILocalMemoryCandidate: Equatable, Sendable {
    public let id: UUID
    public let text: String
    public let lastConfirmedAt: Date
    public let forgottenAt: Date?
    public let isDeleted: Bool

    public init(
        id: UUID = UUID(),
        text: String,
        lastConfirmedAt: Date = Date(),
        forgottenAt: Date? = nil,
        isDeleted: Bool = false
    ) {
        self.id = id
        self.text = text
        self.lastConfirmedAt = lastConfirmedAt
        self.forgottenAt = forgottenAt
        self.isDeleted = isDeleted
    }
}

/// Result of a Zoey Stay-lock mockery evaluation.
public nonisolated struct BBSIZoeyTaunt: Equatable, Sendable {
    public let line: String
    public let usedPersonalContext: Bool
    public let sourceNoteID: UUID?

    public init(line: String, usedPersonalContext: Bool, sourceNoteID: UUID? = nil) {
        self.line = line
        self.usedPersonalContext = usedPersonalContext
        self.sourceNoteID = sourceNoteID
    }
}

/// ISS-gated, fail-closed personal-context filter for Zoey's post-cap Bloodbook Stay-lock taunts.
public nonisolated enum BBSIZoeyPersonalContextFilter {
    /// Generic game-state taunts used whenever `.memoryRead` is not granted on `.bloodbook`
    /// or when no non-sensitive, fresh, unforgotten local note passes the blocklist.
    public static let genericGameStateTaunts: [String] = [
        "Time's up. You hit the cap and you're still tapping Stay like you can outlast the clock.",
        "Bloodbook already called Enough for you. Stay right where you are.",
        "Locked in Stay. You couldn't push longer when the timer was running — tapping Deeper now won't save you.",
        "Still trying to play past the cap? Cute. Stay locked until you earn another round."
    ]

    /// Virginia VCDPA sensitive categories + Inly Vault secret/credential keywords (lowercase word/substring checks).
    private static let sensitiveTerms: [String] = [
        // Health, medical & mental health
        "diagnosis", "prescription", "medication", "doctor", "hospital", "clinic", "symptom", "surgery",
        "cancer", "diabetes", "asthma", "allergy", "blood pressure", "heart rate", "medical", "health",
        "therapist", "therapy", "psychiatrist", "depression", "anxiety", "bipolar", "ptsd", "adhd",
        "suicide", "self-harm", "self harm", "overdose", "panic attack", "mental health",
        // Religion & faith
        "religion", "church", "mosque", "synagogue", "temple", "bible", "quran", "torah", "prayer",
        "pray", "pastor", "priest", "imam", "rabbi", "christian", "muslim", "jewish", "hindu",
        "buddhist", "catholic", "atheist", "faith", "baptism", "sermon",
        // Financial & payment
        "bank", "routing number", "account number", "iban", "swift", "credit card", "debit card",
        "cvv", "cvc", "amex", "visa", "mastercard", "venmo", "zelle", "robinhood", "brokerage",
        "salary", "income", "debt", "mortgage", "tax return", "irs", "w-2", "1099", "wallet seed",
        // Government IDs & precise location
        "ssn", "social security", "passport", "driver's license", "drivers license", "license plate",
        "home address", "street address", "apt ", "suite ", "zip code", "latitude", "longitude", "gps",
        // Vault secrets, credentials & keys
        "password", "passcode", "passkey", "pin ", "pin:", "chat pin", "recovery code", "backup code",
        "api key", "secret key", "private key", "token", "bearer ", "ghp_", "sk-", "xai-", "vault"
    ]

    /// Pre-compiled regexes blocking PII, card numbers, SSNs, GPS coords, emails, phone numbers, and secrets.
    private static let sensitiveRegexes: [NSRegularExpression] = [
        #"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}"#,                 // email
        #"\b\d{3}[-.\s]?\d{2}[-.\s]?\d{4}\b"#,                              // SSN
        #"\b(?:\d[ -]*?){13,19}\b"#,                                        // payment card digits
        #"\b(?:\+?1[-.\s]?)?\(?\d{3}\)?[-.\s]?\d{3}[-.\s]?\d{4}\b"#,        // phone number
        #"-?\d{1,3}\.\d{4,}\s*,\s*-?\d{1,3}\.\d{4,}"#,                      // GPS lat, lon
        #"\b\d{1,5}\s+[A-Za-z0-9.\s]{2,30}\s+(?:st|street|ave|avenue|rd|road|blvd|ln|lane|dr|drive|ct|court|way)\b"# // street address
    ].compactMap { try? NSRegularExpression(pattern: $0, options: [.caseInsensitive]) }

    /// Returns true if the text contains any Virginia-sensitive category, PII, or Vault secret pattern.
    public static func isSensitiveOrBlocked(_ rawText: String) -> Bool {
        let cleaned = InlyWebPipeTextChecks.stripInvisibleUnicode(rawText, maxUTF8Bytes: 2048)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return true }
        let lowered = cleaned.lowercased()
        for term in sensitiveTerms where lowered.contains(term) {
            return true
        }
        let range = NSRange(location: 0, length: (cleaned as NSString).length)
        for regex in sensitiveRegexes {
            if regex.firstMatch(in: cleaned, options: [], range: range) != nil {
                return true
            }
        }
        return false
    }

    /// Evaluates local candidates behind `InlyISSPermissionGate.authorize(.memoryRead, on: .bloodbook)`.
    /// Always fails closed to a generic game-state taunt if unauthorized or no safe note survives.
    public static func makeTaunt(
        attemptedChoice: BBSIRoutineChoice,
        candidates: [BBSILocalMemoryCandidate],
        permissionStore: InlyHubPermissionStore = .shared,
        now: Date = Date(),
        attemptIndex: Int = 0
    ) -> BBSIZoeyTaunt {
        // 1. Mandatory ISS permission gate: (.bloodbook, .memoryRead).
        guard (try? InlyISSPermissionGate.authorize(.memoryRead, on: .bloodbook, using: permissionStore)) != nil else {
            return genericTaunt(attemptIndex: attemptIndex)
        }

        // 2. Filter strictly on-device candidates: unforgotten, undeleted, fresh (not stale), non-sensitive.
        let safeCandidates = candidates.filter { candidate in
            guard candidate.forgottenAt == nil,
                  !candidate.isDeleted,
                  !MemoryNoteRules.isStale(lastConfirmedAt: candidate.lastConfirmedAt, now: now) else {
                return false
            }
            let sanitized = InlyWebPipeTextChecks.stripInvisibleUnicode(candidate.text, maxUTF8Bytes: 512)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard sanitized.count >= 4, sanitized.count <= 140, !MemoryNoteRules.isDirective(sanitized) else { return false }
            return !isSensitiveOrBlocked(sanitized)
        }

        guard !safeCandidates.isEmpty else {
            return genericTaunt(attemptIndex: attemptIndex)
        }

        let pick = safeCandidates[abs(attemptIndex) % safeCandidates.count]
        let snippet = InlyWebPipeTextChecks.stripInvisibleUnicode(pick.text, maxUTF8Bytes: 140)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let actionName = attemptedChoice.rawValue.capitalized
        let line = "Locked in Stay. You tapped \(actionName), but you couldn't even outlast the clock — go back to \"\(snippet)\" and try again when you can actually hang."
        return BBSIZoeyTaunt(line: line, usedPersonalContext: true, sourceNoteID: pick.id)
    }

    /// MainActor helper that pulls strictly from this device's local MemoryNoteStore.
    @MainActor
    public static func makeTaunt(
        attemptedChoice: BBSIRoutineChoice,
        in modelContext: ModelContext,
        permissionStore: InlyHubPermissionStore = .shared,
        now: Date = Date(),
        attemptIndex: Int = 0
    ) -> BBSIZoeyTaunt {
        // Check ISS gate before touching SwiftData at all.
        guard (try? InlyISSPermissionGate.authorize(.memoryRead, on: .bloodbook, using: permissionStore)) != nil else {
            return genericTaunt(attemptIndex: attemptIndex)
        }
        let notes = MemoryNoteStore.all(in: modelContext)
        let candidates = notes.map {
            BBSILocalMemoryCandidate(
                id: $0.id,
                text: $0.text,
                lastConfirmedAt: $0.lastConfirmedAt,
                forgottenAt: $0.forgottenAt,
                isDeleted: false
            )
        }
        return makeTaunt(
            attemptedChoice: attemptedChoice,
            candidates: candidates,
            permissionStore: permissionStore,
            now: now,
            attemptIndex: attemptIndex
        )
    }

    public static func genericTaunt(attemptIndex: Int) -> BBSIZoeyTaunt {
        let line = genericGameStateTaunts[abs(attemptIndex) % genericGameStateTaunts.count]
        return BBSIZoeyTaunt(line: line, usedPersonalContext: false, sourceNoteID: nil)
    }
}

/// Deterministic state machine for Bloodbook's 30–45 minute routine loop (every 2 hours) and post-cap Stay lock.
public nonisolated struct BBSIStayLockEngine: Equatable, Sendable {
    public static let minCapSeconds: TimeInterval = 30 * 60
    public static let maxCapSeconds: TimeInterval = 45 * 60
    /// 30–45 minute sessions are gated on a 2-hour cadence (7,200 seconds).
    public static let cooldownIntervalSeconds: TimeInterval = 2 * 60 * 60

    public let timeCapSeconds: TimeInterval
    public var hasUnlockedStayFeature: Bool
    public private(set) var elapsedSeconds: TimeInterval = 0
    public private(set) var phase: BBSIRoutinePhase = .active
    public private(set) var currentChoice: BBSIRoutineChoice = .stay
    public private(set) var lockedRetryCount: Int = 0
    public private(set) var nextSessionUnlocksAt: Date? = nil

    public init(timeCapSeconds: TimeInterval = 30 * 60, hasUnlockedStayFeature: Bool = false) {
        self.timeCapSeconds = min(max(timeCapSeconds, Self.minCapSeconds), Self.maxCapSeconds)
        self.hasUnlockedStayFeature = hasUnlockedStayFeature
    }

    /// Remaining seconds until the next 30–45 min session opens (0 when unlocked).
    public func remainingCooldownSeconds(now: Date = Date()) -> TimeInterval {
        guard let nextSessionUnlocksAt else { return 0 }
        return max(0, nextSessionUnlocksAt.timeIntervalSince(now))
    }

    /// Advances the routine clock. At the time cap, Bloodbook selects "Enough" itself automatically.
    public mutating func advance(by deltaSeconds: TimeInterval) {
        guard deltaSeconds > 0, phase == .active else { return }
        elapsedSeconds += deltaSeconds
        if elapsedSeconds >= timeCapSeconds {
            elapsedSeconds = timeCapSeconds
            currentChoice = .enough
            phase = .autoEnoughPlaying
        }
    }

    /// Called once the auto-chosen "Enough" phase finishes (whether the user let it play out or not).
    /// Locks the player into "Stay" for the 2-hour cadence window once the Stay feature is unlocked.
    public mutating func finishEnoughPhase(now: Date = Date()) {
        guard phase == .autoEnoughPlaying else { return }
        nextSessionUnlocksAt = now.addingTimeInterval(Self.cooldownIntervalSeconds)
        if hasUnlockedStayFeature {
            currentChoice = .stay
            phase = .lockedInStay
        } else {
            phase = .ended
        }
    }

    /// Unlocks a fresh 30–45 min session once the 2-hour cooldown window has elapsed.
    @discardableResult
    public mutating func tryUnlockNextSession(now: Date = Date()) -> Bool {
        guard phase == .lockedInStay || phase == .ended else { return false }
        guard remainingCooldownSeconds(now: now) <= 0 else { return false }
        elapsedSeconds = 0
        lockedRetryCount = 0
        nextSessionUnlocksAt = nil
        currentChoice = .stay
        phase = .active
        return true
    }

    /// Handles user attempts to choose Deeper | Stay | Enough.
    /// When locked in Stay (during the 2-hour cooldown), rejects the choice and returns Zoey's ISS-gated taunt.
    public mutating func select(
        _ choice: BBSIRoutineChoice,
        candidates: [BBSILocalMemoryCandidate] = [],
        permissionStore: InlyHubPermissionStore = .shared,
        now: Date = Date()
    ) -> BBSIZoeyTaunt? {
        if phase == .lockedInStay, remainingCooldownSeconds(now: now) <= 0 {
            _ = tryUnlockNextSession(now: now)
        }
        switch phase {
        case .active:
            currentChoice = choice
            if choice == .enough {
                phase = .autoEnoughPlaying
            }
            return nil
        case .autoEnoughPlaying:
            // Same rule applies whether the user lets Enough play out or tries to skip/change it.
            finishEnoughPhase(now: now)
            guard phase == .lockedInStay else { return nil }
            let taunt = BBSIZoeyPersonalContextFilter.makeTaunt(
                attemptedChoice: choice,
                candidates: candidates,
                permissionStore: permissionStore,
                now: now,
                attemptIndex: lockedRetryCount
            )
            lockedRetryCount += 1
            return taunt
        case .lockedInStay:
            let taunt = BBSIZoeyPersonalContextFilter.makeTaunt(
                attemptedChoice: choice,
                candidates: candidates,
                permissionStore: permissionStore,
                now: now,
                attemptIndex: lockedRetryCount
            )
            lockedRetryCount += 1
            return taunt
        case .ended:
            return nil
        }
    }
}
