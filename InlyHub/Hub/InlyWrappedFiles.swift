// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
//
// Hub Wrapped, files. Everything Wrapped puts on disk is Complete-protected (unreadable while the phone is locked), kept
// out of every backup, and never leaves the phone. Two kinds of file:
//  - the counters (sealed, InlyWrappedStore.swift), hardened here after every write;
//  - the rendered share pictures, which live only in one temp folder and are deleted after the share or the save.
// Pure Foundation, so the rules are tested on Linux and iOS alike. Nothing here is visible to the user.

import Foundation

nonisolated enum InlyWrappedFiles {
    /// The one folder a rendered Wrapped picture may live in.
    static let tempFolderName = "InlyWrapped"

    static func tempDirectory(base: URL = FileManager.default.temporaryDirectory) -> URL {
        base.appendingPathComponent(tempFolderName, isDirectory: true)
    }

    /// Complete protection and no backup, for a file or a folder. Best effort and silent.
    static func protect(_ url: URL) {
        #if canImport(Darwin)
        try? FileManager.default.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: url.path)
        #endif
        var u = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? u.setResourceValues(values)
    }

    /// What a file's protection reads as right now (nil where the platform has no data protection).
    static func isCompleteProtected(_ url: URL) -> Bool? {
        #if canImport(Darwin)
        let level = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.protectionKey] as? FileProtectionType
        return level.map { $0 == .complete }
        #else
        return nil
        #endif
    }

    static func isExcludedFromBackup(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup) ?? false
    }

    /// Writes a rendered picture into the temp folder (made on demand), protected, and returns where it went.
    static func writeTemp(_ data: Data, name: String, base: URL = FileManager.default.temporaryDirectory) throws -> URL {
        let dir = tempDirectory(base: base)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        protect(dir)
        // Only a plain file name: nothing can climb out of the folder.
        let safe = (name as NSString).lastPathComponent
        let url = dir.appendingPathComponent(safe)
        #if canImport(Darwin)
        try data.write(to: url, options: [.atomic, .completeFileProtection])
        #else
        try data.write(to: url, options: .atomic)
        #endif
        protect(url)
        return url
    }

    /// Deletes every rendered picture. Called after a share or a save, when the screen closes, and at launch.
    @discardableResult
    static func clearTemp(base: URL = FileManager.default.temporaryDirectory) -> Bool {
        let dir = tempDirectory(base: base)
        guard FileManager.default.fileExists(atPath: dir.path) else { return true }
        do { try FileManager.default.removeItem(at: dir) } catch { return false }
        return true
    }

    static func tempFiles(base: URL = FileManager.default.temporaryDirectory) -> [URL] {
        (try? FileManager.default.contentsOfDirectory(at: tempDirectory(base: base), includingPropertiesForKeys: nil)) ?? []
    }
}
