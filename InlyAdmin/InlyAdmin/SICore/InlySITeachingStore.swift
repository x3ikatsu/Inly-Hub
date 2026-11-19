// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Holds what the Mac sent for the Inly SI scorecard. In memory only: never saved on
// the phone, never handed to InlySICore, the model, lessons or any prompt.

#if !INLY_ADMIN
#error("InlyAdmin/ code is admin-only: it must be built by the InlyAdmin target with INLY_ADMIN defined.")
#endif

import Foundation
import Observation

@MainActor
@Observable
final class InlySITeachingStore {
    static let shared = InlySITeachingStore()
    static let requestTeaching = Notification.Name("InlySITeaching.requestMac")

    var teaching: TeachingBundle?
    var teachingAt: Date?
    var waitingTeaching = false

    private init() {}

    func askTeaching() { waitingTeaching = true; NotificationCenter.default.post(name: Self.requestTeaching, object: nil) }

    func ingestTeaching(_ d: Data) {
        waitingTeaching = false
        guard let b = TeachingBundle.decode(d) else { return }
        teaching = b; teachingAt = .now
    }
}
