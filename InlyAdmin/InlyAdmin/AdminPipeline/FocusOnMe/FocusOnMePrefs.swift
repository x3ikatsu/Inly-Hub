// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
#if !INLY_ADMIN
#error("InlyAdmin/ code is admin-only: it must be built by the InlyAdmin target with INLY_ADMIN defined.")
#endif

// Preferences for Focus on me time. Local only. Audio is kept only if this is on.

import Foundation

enum FocusOnMePrefs {
    private static let keepKey = "inly.admin.focusOnMe.keepAudio"
    private static let seenKey = "inly.admin.focusOnMe.seenIntro"

    /// Off by default. When off, the recording is deleted when the session stops.
    static var keepAudio: Bool {
        get { UserDefaults.standard.bool(forKey: keepKey) }
        set { UserDefaults.standard.set(newValue, forKey: keepKey) }
    }

    static var hasSeenIntro: Bool {
        get { UserDefaults.standard.bool(forKey: seenKey) }
        set { UserDefaults.standard.set(newValue, forKey: seenKey) }
    }
}
