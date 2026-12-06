// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).

import Foundation
import SwiftData

/// Result from a ToolHost run. Navigation and confirmations are signaled to the session, not performed here blindly.
struct ToolHostResult: Equatable, Sendable {
    var outcome: ToolOutcome
    var message: String
    var healthLine: String? = nil
    var openBloodbook: Bool = false
    var savedJournal: Bool = false
}

/// On-device tools any CompanionModel can use. Nothing here talks to a network.
@MainActor
final class CompanionToolHost {
    var onOpenBloodbook: (() -> Void)?
    var onConnectHealth: (() -> Void)?

    func currentPolicy() -> ToolPolicy {
        #if INLY_DEVICE_TEST
        return .closed
        #else
        let available = HealthBridge.isAvailable
        // A non-empty summary, or an explicit write grant, is the opt-in signal we can actually observe.
        // Read authorization cannot be queried.
        var policy = ToolPolicy(
            healthAvailable: available,
            healthConnected: available && InlyAccessStore.choice(for: .health) != .off,
            canWriteStateOfMind: HealthBridge.canWriteStateOfMind && InlyAccessStore.choice(for: .health) != .off
        )
        InlyAccessStore.apply(to: &policy)
        return policy
        #endif
    }

    func healthLine() async -> String {
        #if INLY_DEVICE_TEST
        return ""
        #else
        guard HealthBridge.isAvailable, InlyShield.allows(.health) else { return "" }
        return await HealthBridge.recentSummary()
        #endif
    }

    func recentJournal(in context: ModelContext, limit: Int = 5) -> [String] {
        var descriptor = FetchDescriptor<JournalEntry>(sortBy: [SortDescriptor(\.date, order: .reverse)])
        descriptor.fetchLimit = limit
        let rows = (try? context.fetch(descriptor)) ?? []
        return rows.map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }

    func run(_ request: ToolRequest, policy: ToolPolicy, in context: ModelContext) async -> ToolHostResult {
        let decision = InlyShield.tool(request, policy: policy)
        switch decision {
        case .deny(let reason):
            if request.name == .healthSummary {
                return ToolHostResult(outcome: reason, message: "Health is not connected on this iPhone.")
            }
            if request.name == .saveStateOfMind {
                return ToolHostResult(outcome: reason, message: "State of Mind is not available to write on this iPhone.")
            }
            if request.name == .rememberNote {
                return ToolHostResult(outcome: reason, message: "Nothing to remember.")
            }
            return ToolHostResult(outcome: reason, message: "That action is not available.")
        case .confirm:
            if request.name == .rememberNote {
                return ToolHostResult(outcome: .needsConfirmation, message: "Confirm before saving a memory note.")
            }
            return ToolHostResult(outcome: .needsConfirmation, message: "Confirm before saving a State of Mind entry to Apple Health.")
        case .allow:
            switch request.name {
            case .healthSummary:
                let line = await healthLine()
                if line.isEmpty {
                    return ToolHostResult(outcome: .unavailable, message: "No Health summary is available.", healthLine: "")
                }
                return ToolHostResult(outcome: .ran, message: "Health summary ready.", healthLine: line)
            case .openBloodbook:
                onOpenBloodbook?()
                return ToolHostResult(outcome: .ran, message: "Opening Bloodbook.", openBloodbook: true)
            case .saveJournal:
                let text = (request.arguments["text"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else {
                    return ToolHostResult(outcome: .denied, message: "Nothing to save.")
                }
                let entry = JournalEntry(text: text, source: .chat)
                entry.omitsBackup = InlyBackupCrypto.quotesHealth(text)
                context.insert(entry)
                try? context.save()
                return ToolHostResult(outcome: .ran, message: "Saved to your journal.", savedJournal: true)
            case .saveStateOfMind:
                return ToolHostResult(outcome: .needsConfirmation, message: "Confirm before saving a State of Mind entry to Apple Health.")
            case .rememberNote:
                return ToolHostResult(outcome: .needsConfirmation, message: "Confirm before saving a memory note.")
            }
        }
    }

    /// Writes State of Mind only after the user confirms a valence. Never guessed from chat.
    func confirmStateOfMind(valence: Double) async -> ToolHostResult {
        #if INLY_DEVICE_TEST
        return ToolHostResult(outcome: .unavailable, message: "State of Mind is not available in this build.")
        #else
        let ok = await HealthBridge.saveStateOfMind(valence: valence, labels: [])
        if ok {
            return ToolHostResult(outcome: .ran, message: "Saved a State of Mind entry to Apple Health.")
        }
        return ToolHostResult(outcome: .denied, message: "Apple Health did not accept the State of Mind entry.")
        #endif
    }

    func confirmRemember(text: String, sourceRef: String, in context: ModelContext) -> ToolHostResult {
        let cleaned = MemoryNoteRules.cleanText(text)
        guard !cleaned.isEmpty, !MemoryNoteRules.isDirective(cleaned) else {
            return ToolHostResult(outcome: .denied, message: "Nothing to remember.")
        }
        _ = MemoryNoteStore.save(text: cleaned, sourceRef: sourceRef, in: context)
        return ToolHostResult(outcome: .ran, message: "Saved to " + MemoryName.pick("What I remember") + ".")
    }
}
