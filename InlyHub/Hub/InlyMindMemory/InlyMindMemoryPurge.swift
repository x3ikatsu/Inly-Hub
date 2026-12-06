// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
//
// What a forget finishes after the sealed file is gone (Security's answers on cursor/hub-mind-memory, 2026-12-06):
//  1. the SQLite store behind chat lines and notes: checkpoint the WAL (TRUNCATE) and vacuum, so the words are not left
//     in the -wal file or in freed pages;
//  2. the optional encrypted iCloud copy: write a fresh copy without the words, delete the previous one at once, and if
//     that cannot happen now, remember only THAT it is owed (a flag, no memory text) and finish on the next launch.
// Planned, not live: only reached from builds with INLY_ADMIN / INLY_ZOEY_CHAT. Pure Foundation so the rules are
// tested on Linux; the live SQLite and CloudKit adapters are in InlyMindMemoryVault.swift and InlyHubBackup.swift.
// Nothing here ever receives, stores or logs memory text. No network of its own.

import Foundation

/// A flag that says a purge is owed. One bool, never any text. Stored as a plain flag in the app (see Backup/InlyMindMemoryMarkers.swift).
nonisolated protocol InlyMindMemoryPendingMarker {
    func isSet() -> Bool
    func set(_ on: Bool)
}

// MARK: - 1. The iCloud copy

/// The iCloud side of a purge. Real calls in InlyHubBackup; a fake in the Linux suite.
protocol InlyMindMemoryBackupCloud {
    /// iCloud backup is on and this build can use it. Off means there is no copy of ours to purge.
    var backupIsOn: Bool { get }
    /// Captures a snapshot now (the forgotten words are already gone from the phone), seals it and saves it over the
    /// previous copy, which replaces it. `.notWritten` (offline, locked, not signed in, an empty snapshot): the caller
    /// deletes the previous copy instead. `.serverHasNewer`: CloudKit holds a newer copy, which may be another
    /// device's backup: it is never deleted from here, the flag stays and nothing else happens.
    func writeFreshCopy() async -> InlyMindMemoryWriteOutcome
    /// Deletes the previous encrypted copy. True once it is gone (or was never there).
    func deletePreviousCopy() async -> Bool
}

nonisolated enum InlyMindMemoryWriteOutcome: Equatable, Sendable {
    case written
    case notWritten
    /// CloudKit reported a newer server copy (KeptServer).
    case serverHasNewer
}

nonisolated enum InlyMindMemoryBackupPurgeResult: Equatable, Sendable {
    case nothingPending
    /// Backup is off, so no iCloud copy of ours exists.
    case notNeeded
    case freshCopyWritten
    /// The fresh write could not happen, so the previous copy was deleted instead. The next backup makes a new one.
    case previousCopyDeleted
    /// Neither worked (offline, signed out): the flag stays, and the next launch tries again.
    case pending
    /// The server holds a newer copy than this phone's: it was left alone (it may be another device's backup) and the
    /// flag stays set. A restore is also held back while the flag is set, so a stale copy is never brought back.
    case serverNewerKept
}

enum InlyMindMemoryBackupPurge {
    /// A copy holding forgotten words never stays: the flag is cleared only after a fresh copy replaced it, or it was
    /// deleted, or there is no copy to purge.
    static func run(marker: InlyMindMemoryPendingMarker, cloud: InlyMindMemoryBackupCloud) async -> InlyMindMemoryBackupPurgeResult {
        guard marker.isSet() else { return .nothingPending }
        guard cloud.backupIsOn else { marker.set(false); return .notNeeded }
        switch await cloud.writeFreshCopy() {
        case .written: marker.set(false); return .freshCopyWritten
        case .serverHasNewer: return .serverNewerKept
        case .notWritten: break
        }
        if await cloud.deletePreviousCopy() { marker.set(false); return .previousCopyDeleted }
        return .pending
    }
}

// MARK: - 1b. Launch order

enum InlyMindMemoryLaunch {
    /// On launch the pending iCloud purge finishes (awaited, not started and forgotten) BEFORE a restore may run, and a
    /// restore is skipped while a purge is still owed, so a first-run restore can never bring the stale copy back.
    /// Returns true when the restore ran.
    @discardableResult
    static func run(purge: () async -> Void, purgeStillOwed: () -> Bool, restore: () async -> Void) async -> Bool {
        await purge()
        if purgeStillOwed() { return false }
        await restore()
        return true
    }
}

/// Recovery Key restore (`restore(display:)`): the same hold, even when the phone is online. A typo in the key never
/// reaches this; once a key is accepted, a stale copy is never applied while a purge is still owed.
enum InlyMindMemoryRecoveryRestore {
    /// Finish any owed iCloud purge first. False means the restore must not run (the flag stayed set).
    static func prepare(purge: () async -> Void, stillOwed: () -> Bool) async -> Bool {
        await purge()
        return !stillOwed()
    }
}

// MARK: - 2. The SQLite store

/// One connection to the chat / notes SQLite file. Real (sqlite3) in the app; a fake or a python3 shim on Linux.
nonisolated protocol InlyMindMemorySQLiteConnection {
    /// First row of a statement as integers (for PRAGMAs), nil when it failed.
    func query(_ sql: String) -> [Int]?
    func exec(_ sql: String) -> Bool
}

nonisolated enum InlyMindMemorySQLiteScrubResult: Equatable, Sendable {
    /// WAL truncated and the file rewritten (VACUUM), so no copy of the words is left in freed pages or page residue.
    case vacuumed
    /// WAL truncated and freed pages released (incremental_vacuum), file too large for a cheap full rewrite.
    case incrementalOnly
    /// WAL truncated only: the file is too large to rewrite invisibly and auto_vacuum is off. Not retried.
    case checkpointOnly
    /// The WAL could not be truncated or the vacuum failed (a reader held it). Retry on the next launch.
    case busy
    case failed

    /// True when there is nothing left to retry.
    var isDone: Bool { self == .vacuumed || self == .incrementalOnly || self == .checkpointOnly }
}

nonisolated enum InlyMindMemorySQLiteScrub {
    /// Under this size a full VACUUM takes a few milliseconds and also turns on incremental auto-vacuum. Chat and note
    /// text is tiny, so a normal phone is always under it. Above it, no stall is ever risked.
    static let maxVacuumBytes = 8 * 1024 * 1024

    static func truncateWAL(_ c: InlyMindMemorySQLiteConnection) -> Bool {
        // wal_checkpoint returns (busy, log frames, checkpointed frames). busy == 0 means it finished and truncated.
        guard let row = c.query("PRAGMA wal_checkpoint(TRUNCATE)"), let busy = row.first else { return false }
        return busy == 0
    }

    /// Run after the SwiftData delete was saved. Off the main thread by the caller. Every step is bounded.
    static func run(_ c: InlyMindMemorySQLiteConnection, maxVacuumBytes: Int = InlyMindMemorySQLiteScrub.maxVacuumBytes) -> InlyMindMemorySQLiteScrubResult {
        // Flush the deleted rows out of the -wal file into the main file first, so the vacuum sees them.
        guard truncateWAL(c) else { return .busy }
        guard let pages = c.query("PRAGMA page_count")?.first, let size = c.query("PRAGMA page_size")?.first,
              let av = c.query("PRAGMA auto_vacuum")?.first else { return .failed }
        let result: InlyMindMemorySQLiteScrubResult
        if pages * size <= maxVacuumBytes {
            // Cheap enough: INCREMENTAL for next time, and a full rewrite now (also clears residue inside kept pages).
            if av != 2 { guard c.exec("PRAGMA auto_vacuum = INCREMENTAL") else { return .failed } }
            guard c.exec("VACUUM") else { return .busy }
            result = .vacuumed
        } else if av == 2 {
            guard c.exec("PRAGMA incremental_vacuum") else { return .busy }
            result = .incrementalOnly
        } else {
            result = .checkpointOnly
        }
        // The vacuum itself goes through the WAL: truncate again so its frames do not hold the old pages.
        return truncateWAL(c) ? result : .busy
    }
}

// MARK: - The sink that finishes both after every forget

/// Registered LAST on the store, so it runs after the SwiftData hard delete was saved. It receives the items only to
/// satisfy the protocol and never reads, keeps or forwards their text.
final class InlyMindMemoryAfterForget: InlyMindMemoryDerivedCopy {
    private let markers: [InlyMindMemoryPendingMarker]
    private let schedule: () -> Void

    init(markers: [InlyMindMemoryPendingMarker], schedule: @escaping () -> Void) {
        self.markers = markers
        self.schedule = schedule
    }

    var surfaceName: String { "SQLite store and iCloud copy (pending purge)" }

    func purge(_ items: [InlyMindMemoryItem]) { owe() }
    func purgeAll() { owe() }
    /// One scrub and one fresh copy for a whole forget-all, not two.
    func purgeEverything(_ items: [InlyMindMemoryItem]) { owe() }
    /// A flag holds no words, so it can never retain one.
    func retains(_ item: InlyMindMemoryItem) -> Bool { false }

    /// Flags first (so a crash or an offline phone still owes the work), then the work, off the main thread.
    func owe() {
        for m in markers { m.set(true) }
        schedule()
    }
}
