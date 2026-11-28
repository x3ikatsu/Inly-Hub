// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Public only (GB-27): the off-main sealed write behind InlyProtectedPrefs.setDataDeferred, and the flush when the
// app leaves the foreground. Same encryption, file name, file protection and legacy clean-up as
// InlySealedStore.write(.prefs, ...); it only runs on a background queue instead of the main thread.

#if !INLY_ADMIN
import Foundation
import UIKit

nonisolated enum InlySealedBackgroundWriter {
    /// Returns false (and writes nothing) when the key can't be used; the caller keeps its copy and retries.
    static func writePrefs(_ data: Data) -> Bool {
        let name = "prefs"
        guard data.count <= 1_000_000 else { return false }   // InlyHardening.maxJSONBytes
        guard case .success(let key) = InlyVault.hmacKey() else { return false }
        guard let box = InlySealedCrypto.encrypt(data, name: name, vaultKey: key) else { return false }
        let fm = FileManager.default
        let dir = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("InlySealed", isDirectory: true)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        try? fm.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: dir.path)
        let url = dir.appendingPathComponent(name + ".sealed")
        do { try box.write(to: url, options: [.atomic, .completeFileProtection]) } catch { return false }
        try? fm.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: url.path)
        for ext in ["bin", "hmac"] {
            try? fm.removeItem(at: dir.appendingPathComponent("\(name).\(ext)"))
        }
        return true
    }
}

/// Makes sure a deferred prefs write is on disk before iOS can suspend the app.
enum InlyPrefsLifecycle {
    private static var installed = false
    private static var tokens: [NSObjectProtocol] = []

    static func installOnce() {
        guard !installed else { return }
        installed = true
        let nc = NotificationCenter.default
        for name in [UIApplication.willResignActiveNotification, UIApplication.didEnterBackgroundNotification,
                     UIApplication.willTerminateNotification] {
            tokens.append(nc.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { _ = InlyProtectedPrefs.flush() }
            })
        }
    }
}
#endif
