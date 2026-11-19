// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
#if !INLY_ADMIN
#error("InlyAdmin/ code is admin-only: it must be built by the InlyAdmin target with INLY_ADMIN defined.")
#endif

// Publishes a finished Focus on me time into memory, the live picture, and InlySICore.
// This file never creates a second memory, picture, or core store.
//
// Official core entry: InlySICoreHooks.focusOnMeNotes — notes only, never audio,
// source focus:<session>, already declared as CoreFeature.focusOnMe.
// Notifications use the same name as InlySICoreBridge so other features can merge.
// Live picture can also set FocusOnMeCoreAdapter.livePicture instead of a second board.

import Foundation
import SwiftData

struct FocusOnMeContribution: Sendable {
    var sessionID: UUID
    var startedAt: Date
    var endedAt: Date
    var notes: [FocusOnMeDraftNote]
    var crisis: Bool
    var keptAudio: Bool
    var nextStep: String?
}

enum FocusOnMeCoreAdapter {
    /// Optional hook for pub-inlysi-live-picture. Set this instead of creating a second board.
    @MainActor static var livePicture: ((FocusOnMeContribution) -> Void)?

    /// Optional hook if a test or a future wrapper wants the contribution directly.
    @MainActor static var ingest: ((FocusOnMeContribution) -> Void)?

    @MainActor
    static func publish(sessionID: UUID, startedAt: Date, endedAt: Date,
                        extraction: FocusOnMeExtraction, keptAudio: Bool,
                        modelContext: ModelContext?) {
        let contribution = FocusOnMeContribution(
            sessionID: sessionID,
            startedAt: startedAt,
            endedAt: endedAt,
            notes: extraction.notes,
            crisis: extraction.crisis != nil,
            keptAudio: keptAudio,
            nextStep: extraction.step.label
        )

        if let modelContext {
            for note in extraction.notes {
                _ = MemoryNoteStore.save(text: note.text, sourceRef: note.sourceRef, in: modelContext)
            }
        }

        let minutes = max(1, Int(endedAt.timeIntervalSince(startedAt) / 60))
        postCore("focusOnMeSession", [
            "session": sessionID.uuidString,
            "minutes": String(minutes),
            "notes": String(extraction.notes.count),
            "crisis": contribution.crisis ? "true" : "false",
            "keptAudio": keptAudio ? "true" : "false"
        ])
        for note in extraction.notes {
            postCore("focusOnMeNote", [
                "session": sessionID.uuidString,
                "sourceRef": note.sourceRef,
                "confidence": String(format: "%.2f", note.confidence),
                "text": note.text,
                "excerpt": note.excerpt
            ])
        }

        InlySICoreHooks.focusOnMeNotes(extraction.notes.map(\.text), session: sessionID, minutes: minutes, at: endedAt)

        livePicture?(contribution)
        ingest?(contribution)
    }

    /// Same notification name as InlySICoreBridge, so one subscriber can see every feature.
    private static func postCore(_ event: String, _ fields: [String: String]) {
        NotificationCenter.default.post(
            name: Notification.Name("InlySICore.event"),
            object: nil,
            userInfo: ["event": event, "fields": fields, "at": Date()]
        )
    }
}
