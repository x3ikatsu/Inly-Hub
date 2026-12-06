// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Holds what the Mac sent for the Inly SI scorecard and the private behaviour check. In memory only: never saved on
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
    static let requestWellbeing = Notification.Name("InlySIWellbeing.requestMac")

    var teaching: TeachingBundle?
    var teachingAt: Date?
    var wellbeing: [String: Any]? { wellbeingBox?.value }
    var wellbeingAt: Date?
    var waitingTeaching = false
    var waitingWellbeing = false
    private var wellbeingBox: Box?
    final class Box: @unchecked Sendable { let value: [String: Any]; init(_ v: [String: Any]) { value = v } }

    private init() {}

    func askTeaching() { waitingTeaching = true; NotificationCenter.default.post(name: Self.requestTeaching, object: nil) }
    func askWellbeing() { waitingWellbeing = true; NotificationCenter.default.post(name: Self.requestWellbeing, object: nil) }

    func ingestTeaching(_ d: Data) {
        waitingTeaching = false
        guard let b = TeachingBundle.decode(d) else { return }
        teaching = b; teachingAt = .now
    }

    func ingestWellbeing(_ d: Data) {
        waitingWellbeing = false
        guard let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return }
        wellbeingBox = Box((o["report"] as? [String: Any]) ?? [:]); wellbeingAt = .now
    }
}
