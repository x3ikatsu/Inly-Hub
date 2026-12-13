// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
//
// The flag that says the SQLite scrub after a forget is still owed (so a busy database or a quit app finishes it on the
// next launch). One bool in UserDefaults, same pattern as the backup's pending-delete flags. It holds no memory text and
// is cleared by "Delete all my data" (InlyDataErase.flagKeys). Planned, not live: set only from builds with
// INLY_ADMIN / INLY_ZOEY_CHAT.

import Foundation

nonisolated struct InlyMindMemoryScrubMarker: InlyMindMemoryPendingMarker {
    func isSet() -> Bool { UserDefaults.standard.bool(forKey: InlySettingsKey.mindMemoryPendingScrub.rawValue) }
    func set(_ on: Bool) { UserDefaults.standard.set(on, forKey: InlySettingsKey.mindMemoryPendingScrub.rawValue) }
}
