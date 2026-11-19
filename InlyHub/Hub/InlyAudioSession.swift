// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).

import AVFoundation

/// Every audio-session change goes through one serial queue, off the main thread.
/// iOS warns that `setActive` on the main thread can freeze the screen; the rigorous test run
/// saw that warning in almost every test. One queue also keeps activate and deactivate in order.
nonisolated enum InlyAudioSession {
    private static let queue = DispatchQueue(label: "com.inly.audiosession", qos: .userInitiated)

    /// Configures and activates the session on the audio queue, then calls back on the main actor.
    static func activate(_ configure: @escaping @Sendable (AVAudioSession) throws -> Void,
                         then done: @escaping @MainActor @Sendable (Bool) -> Void) {
        queue.async {
            let ok = (try? configure(AVAudioSession.sharedInstance())) != nil
            Task { @MainActor in done(ok) }
        }
    }

    /// The same, for async callers.
    static func activate(_ configure: @escaping @Sendable (AVAudioSession) throws -> Void) async -> Bool {
        await withCheckedContinuation { (c: CheckedContinuation<Bool, Never>) in
            queue.async { c.resume(returning: (try? configure(AVAudioSession.sharedInstance())) != nil) }
        }
    }

    /// Deactivates on the audio queue. Nothing waits for it.
    static func deactivate(notifyOthers: Bool = true) {
        queue.async {
            try? AVAudioSession.sharedInstance().setActive(false, options: notifyOthers ? [.notifyOthersOnDeactivation] : [])
        }
    }
}
