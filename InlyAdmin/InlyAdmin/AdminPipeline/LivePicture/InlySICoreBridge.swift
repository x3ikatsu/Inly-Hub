// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Adapter to InlySICore (ios/InlySICore, the shared on-device Inly SI core, built by another worker).
// The core did not exist in the tree when the live picture, living worlds and source tags were built,
// so these features publish their events here with no compile-time dependency on it.
//
// ADAPTER NOTES for the InlySICore worker:
//   - Subscribe to `InlySICoreBridge.name` on NotificationCenter.default. userInfo keys:
//       "event"  : InlySICoreBridge.Event.rawValue (String)
//       "fields" : [String: String] (already reduced: no raw health samples, no chat text, no coordinates)
//       "at"     : Date
//   - Events: livePictureSnapshot, livePictureObservation, livePictureFocus, answerSource,
//             livingWorldVisit, livingWorldChoice, livingWorldBelief.
//   - Consent: every event already respects the per-source switches on the Live picture board.
//     Story events (livingWorld*) are fiction and must stay out of health insights unless Ry links them.
//   - To pull context the other way, set `InlySICoreBridge.contextProvider`; the live picture's
//     "Summarize" asks it for extra lines (it falls back to its own rules when nil).
//   - Once InlySICore exists, replace `post` with a direct call into the core and keep this file as a shim.

#if !INLY_ADMIN
#error("InlyAdmin/ code is admin-only: it must be built by the InlyAdmin target with INLY_ADMIN defined.")
#endif

import Foundation

enum InlySICoreBridge {
    static let name = Notification.Name("InlySICore.event")

    enum Event: String {
        case livePictureSnapshot, livePictureObservation, livePictureFocus, answerSource
        case livingWorldVisit, livingWorldChoice, livingWorldBelief
    }

    /// Optional: the core can hand the live picture a few extra context lines (already consent-filtered).
    @MainActor static var contextProvider: (() -> [String])?

    @MainActor
    static func post(_ event: Event, _ fields: [String: String]) {
        NotificationCenter.default.post(name: name, object: nil, userInfo: ["event": event.rawValue, "fields": fields, "at": Date()])
    }
}
