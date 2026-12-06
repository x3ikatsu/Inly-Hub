// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).

import Foundation

/// Structured work the companion is in the middle of, kept in the session, not in the model weights.
enum CompanionTask: Equatable, Sendable {
    case idle
    case offeredBloodbook
    case waitingHealthPermission
    case pendingJournalSave(text: String)
    case pendingStateOfMindConfirm(valence: Double?, note: String)
    case pendingRememberConfirm(text: String)
    case pendingAccessConfirm(tool: CompanionToolName, detail: String)
    case crisis
}

struct ToolCallRecord: Equatable, Sendable {
    var name: String
    var arguments: [String: String]
    var source: ToolCallSource
    var outcome: ToolOutcome
}

enum ToolCallSource: String, Equatable, Sendable {
    case user
    case model
    case untrusted
}

enum ToolOutcome: String, Equatable, Sendable {
    case ran
    case blocked
    case needsConfirmation
    case unavailable
    case denied
}

/// Per-session harness memory: the current task, the tool transcript, and the opt-in health line.
struct CompanionHarnessState: Equatable, Sendable {
    var task: CompanionTask = .idle
    var transcript: [ToolCallRecord] = []
    /// Sanitized last-24h line, only when Health is connected. Treated as untrusted data.
    var healthLine: String = ""

    mutating func record(_ call: ToolCallRecord) {
        transcript.append(call)
        if transcript.count > 40 {
            transcript.removeFirst(transcript.count - 40)
        }
    }
}
