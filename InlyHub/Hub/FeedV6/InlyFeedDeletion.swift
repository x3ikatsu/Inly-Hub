// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Instant, atomic post & capture deletion (test copy).
// Ry, Dec 18 2026, 8:20 AM: "get it done, make sure when a user goes to delete their post it get's updated
// everywhere that second". Inly Security: drop the post from Feed state/UI right away, unlink both the encrypted
// media (.inlyphoto/.inlyvideo) and <fileID>.inlyprov receipt, purge cached thumbnails/previews in RAM and disk,
// and propagate an immediate delete/tombstone once sync is live.
//
// Platform-neutral core (Foundation only) so Linux unit tests exercise the exact same deletion path the app uses.

import Foundation

// MARK: - Tombstone

/// Emitted the exact second a post is deleted. Carries no content, only ids and the deletion time.
nonisolated struct InlyPostDeletionTombstone: Codable, Equatable, Sendable {
    var postID: String
    var deletedAtEpochSeconds: Double
    /// Encrypted capture file IDs that belonged to the post (media + .inlyprov removed with it).
    var captureFileIDs: [String]
    /// False when the post was already deleted before this call (idempotent re-delete).
    var wasPresent: Bool
}

extension Notification.Name {
    /// Posted synchronously on the deleting thread (MainActor in the app). userInfo["tombstone"] holds the
    /// JSON-encoded InlyPostDeletionTombstone.
    static let inlyFeedPostDidDelete = Notification.Name("inly.feed.post.didDelete")
}

nonisolated enum InlyPostDeletionNotification {
    static let tombstoneKey = "tombstone"

    static func tombstone(from notification: Notification) -> InlyPostDeletionTombstone? {
        guard let data = notification.userInfo?[tombstoneKey] as? Data else { return nil }
        return try? JSONDecoder().decode(InlyPostDeletionTombstone.self, from: data)
    }
}

// MARK: - Surfaces

/// One place a post can appear (Feed timeline, stories, profile, search, saved, docked/pinned player, caches).
/// Every removal is synchronous and must be idempotent.
@preconcurrency @MainActor
protocol InlyFeedDeletionSurface: AnyObject {
    var surfaceName: String { get }
    /// Removes the post (and anything keyed by its capture file IDs) from this surface. Returns true if it removed something.
    @discardableResult
    func removeDeletedPost(postID: String, postKeys: Set<String>, captureFileIDs: [String]) -> Bool
    /// True when the post is still visible/stored on this surface.
    func containsPost(postID: String, postKeys: Set<String>, captureFileIDs: [String]) -> Bool
}

/// Where a post's encrypted captures live on disk.
nonisolated struct InlyFeedCaptureLocation: Equatable, Sendable {
    var vaultDirectory: URL
    var cacheDirectories: [URL]
}

/// What the app knows about a post at the moment of deletion.
nonisolated struct InlyFeedPostDeletionTarget: Equatable, Sendable {
    var postID: String
    /// Keys other surfaces use for the same post (e.g. "feed-post-<id>", "cam-<fileID>").
    var postKeys: Set<String>
    var captureFileIDs: [String]

    init(postID: String, postKeys: Set<String> = [], captureFileIDs: [String] = []) {
        self.postID = postID
        self.postKeys = postKeys
        self.captureFileIDs = captureFileIDs
    }
}

nonisolated struct InlyFeedPostDeletionResult: Equatable, Sendable {
    var tombstone: InlyPostDeletionTombstone
    var surfacesCleared: [String]
    var surfacesStillHolding: [String]
    var captureReports: [InlyCaptureDeletionReport]
    var captureErrors: [String]

    var isCleanEverywhere: Bool {
        surfacesStillHolding.isEmpty && captureErrors.isEmpty && captureReports.allSatisfy(\.isClean)
    }
}

// MARK: - Coordinator

@preconcurrency @MainActor
final class InlyFeedPostDeleter {
    static let shared = InlyFeedPostDeleter()

    private(set) var surfaces: [InlyFeedDeletionSurface] = []
    /// Resolves what a post is (keys, capture file IDs, whether it is the user's own) before it is removed.
    var resolveTarget: ((String) -> InlyFeedPostDeletionTarget)?
    /// Where captures are stored. Nil disables disk deletion (tests set their own temp vault).
    var captureLocation: (() -> InlyFeedCaptureLocation?)?
    /// Optional sync hook: called synchronously right after the tombstone is posted, so remote sync can
    /// propagate the delete immediately once sync is live.
    var onTombstoneEmitted: ((InlyPostDeletionTombstone) -> Void)?
    /// Persisted tombstones, newest last.
    private(set) var tombstones: [InlyPostDeletionTombstone] = []
    private(set) var deletedPostIDs: Set<String> = []
    var tombstoneFileURL: URL?
    private let notificationCenter: NotificationCenter
    private let now: () -> Date

    init(notificationCenter: NotificationCenter = .default, now: @escaping () -> Date = { Date() }) {
        self.notificationCenter = notificationCenter
        self.now = now
    }

    func register(_ surface: InlyFeedDeletionSurface) {
        guard !surfaces.contains(where: { $0 === surface }) else { return }
        surfaces.append(surface)
    }

    func isDeleted(_ postID: String) -> Bool { deletedPostIDs.contains(postID) }

    /// Deletes a post everywhere in one synchronous call, then emits its tombstone.
    @discardableResult
    func deletePost(_ postID: String) -> InlyFeedPostDeletionResult {
        let target = resolveTarget?(postID) ?? InlyFeedPostDeletionTarget(postID: postID)
        return deletePost(target)
    }

    @discardableResult
    func deletePost(_ target: InlyFeedPostDeletionTarget) -> InlyFeedPostDeletionResult {
        let postID = target.postID
        var keys = target.postKeys
        keys.insert(postID)
        let wasPresent = !deletedPostIDs.contains(postID)

        // 1. Remove from every surface synchronously (Feed, stories, profile, search, saved, docked/pinned player).
        var cleared: [String] = []
        for surface in surfaces {
            if surface.removeDeletedPost(postID: postID, postKeys: keys, captureFileIDs: target.captureFileIDs) {
                cleared.append(surface.surfaceName)
            }
        }

        // 2 + 3. Unlink encrypted media + .inlyprov receipt and purge RAM/disk thumbnails & previews.
        var reports: [InlyCaptureDeletionReport] = []
        var errors: [String] = []
        if let location = captureLocation?() ?? nil {
            for fileID in target.captureFileIDs {
                InlyFeedThumbnailMemoryCache.shared.removeAll(matching: fileID)
                do {
                    reports.append(try InlyCapturePrivacy.deleteCapturedMedia(
                        fileID: fileID,
                        vaultDirectory: location.vaultDirectory,
                        cacheDirectories: location.cacheDirectories
                    ))
                } catch {
                    errors.append("\(fileID): \(error)")
                }
            }
        }
        InlyFeedThumbnailMemoryCache.shared.removeAll(matching: postID)
        for k in keys { InlyFeedThumbnailMemoryCache.shared.removeAll(matching: k) }

        deletedPostIDs.insert(postID)

        let holding = surfaces
            .filter { $0.containsPost(postID: postID, postKeys: keys, captureFileIDs: target.captureFileIDs) }
            .map(\.surfaceName)

        // 4. Emit the tombstone immediately.
        let tombstone = InlyPostDeletionTombstone(
            postID: postID,
            deletedAtEpochSeconds: now().timeIntervalSince1970,
            captureFileIDs: target.captureFileIDs,
            wasPresent: wasPresent
        )
        tombstones.append(tombstone)
        persistTombstones()
        var info: [AnyHashable: Any] = [:]
        if let data = try? JSONEncoder().encode(tombstone) { info[InlyPostDeletionNotification.tombstoneKey] = data }
        notificationCenter.post(name: .inlyFeedPostDidDelete, object: nil, userInfo: info)
        onTombstoneEmitted?(tombstone)

        return InlyFeedPostDeletionResult(
            tombstone: tombstone,
            surfacesCleared: cleared,
            surfacesStillHolding: holding,
            captureReports: reports,
            captureErrors: errors
        )
    }

    func loadTombstones() {
        guard let url = tombstoneFileURL, let data = try? Data(contentsOf: url),
              let saved = try? JSONDecoder().decode([InlyPostDeletionTombstone].self, from: data) else { return }
        tombstones = saved
        deletedPostIDs.formUnion(saved.map(\.postID))
    }

    private func persistTombstones() {
        guard let url = tombstoneFileURL, let data = try? JSONEncoder().encode(tombstones) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        #if os(iOS) || os(tvOS) || os(watchOS)
        try? data.write(to: url, options: [.atomic, .completeFileProtection])
        #else
        try? data.write(to: url, options: [.atomic])
        #endif
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var mutable = url
        try? mutable.setResourceValues(values)
    }
}

// MARK: - In-memory thumbnail / preview cache

/// RAM cache for decoded post thumbnails/previews, keyed by post ID, post key or capture file ID.
final class InlyFeedThumbnailMemoryCache: @unchecked Sendable {
    static let shared = InlyFeedThumbnailMemoryCache()
    private let lock = NSLock()
    private var entries: [String: Data] = [:]

    func store(_ data: Data, forKey key: String) {
        lock.lock(); defer { lock.unlock() }
        entries[key] = data
    }

    func data(forKey key: String) -> Data? {
        lock.lock(); defer { lock.unlock() }
        return entries[key]
    }

    /// Drops every entry whose key is the id or starts with "<id>" followed by ".", "-", "_" or ":".
    @discardableResult
    func removeAll(matching id: String) -> Int {
        guard !id.isEmpty else { return 0 }
        lock.lock(); defer { lock.unlock() }
        let doomed = entries.keys.filter { Self.matches($0, id) }
        for k in doomed { entries[k] = nil }
        return doomed.count
    }

    func containsAnything(matching id: String) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return entries.keys.contains { Self.matches($0, id) }
    }

    var count: Int {
        lock.lock(); defer { lock.unlock() }
        return entries.count
    }

    static func matches(_ key: String, _ id: String) -> Bool {
        if key == id { return true }
        for sep in [".", "-", "_", ":"] where key.hasPrefix(id + sep) { return true }
        return false
    }
}
