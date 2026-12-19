// Instant post deletion wiring for the Hub Feed (test copy).
// Ry, Dec 18 2026, 8:20 AM: "make sure when a user goes to delete their post it get's updated everywhere that second".
// Connects InlyFeedPostDeleter (InlyFeedDeletion.swift) to every live Feed surface.

#if !INLY_ADMIN
import AVFoundation
import Foundation
import SwiftUI

// MARK: - App surfaces

/// Feed timeline: the user's posted videos / YouTube link posts, plus their stored video files and like/repost/marks.
@MainActor
final class InlyFeedTimelineDeletionSurface: InlyFeedDeletionSurface {
    let surfaceName = "feed"
    func removeDeletedPost(postID: String, postKeys: Set<String>, captureFileIDs: [String]) -> Bool {
        var changed = InlyFeedVideoPostStore.shared.removeDeletedPost(id: postID)
        for key in postKeys {
            changed = InlyFeedPostEngagementStore.shared.removeDeletedPost(key) || changed
            changed = InlyFeedMarkStore.shared.removeDeletedPost(key) || changed
        }
        return changed
    }
    func containsPost(postID: String, postKeys: Set<String>, captureFileIDs: [String]) -> Bool {
        if InlyFeedVideoPostStore.shared.posts.contains(where: { $0.id.uuidString == postID }) { return true }
        return postKeys.contains { InlyFeedMarkStore.shared.marks(for: $0).isEmpty == false }
    }
}

/// Stories: the story posted from the same capture, or a story with the post's id. Its photo file is removed too.
@MainActor
final class InlyFeedStoriesDeletionSurface: InlyFeedDeletionSurface {
    let surfaceName = "stories"
    func removeDeletedPost(postID: String, postKeys: Set<String>, captureFileIDs: [String]) -> Bool {
        InlyFeedStoryStore.shared.removeDeletedPost(postID: postID, captureFileIDs: captureFileIDs)
    }
    func containsPost(postID: String, postKeys: Set<String>, captureFileIDs: [String]) -> Bool {
        InlyFeedStoryStore.shared.stories.contains { s in
            s.id.uuidString == postID || (s.captureFileID.map { captureFileIDs.contains($0) } ?? false)
        }
    }
}

/// Docked half-screen media window and the pinned bottom mini-bar. Playback stops immediately.
@MainActor
final class InlyFeedDockDeletionSurface: InlyFeedDeletionSurface {
    let surfaceName = "docked/pinned"
    private func dockedMatches(_ d: HubV6Docked?, postKeys: Set<String>, captureFileIDs: [String]) -> Bool {
        guard let d else { return false }
        if postKeys.contains(d.postKey) { return true }
        return captureFileIDs.contains { d.postKey == "cam-\($0)" }
    }
    func removeDeletedPost(postID: String, postKeys: Set<String>, captureFileIDs: [String]) -> Bool {
        let feed = HubV6FeedState.shared
        var changed = false
        if dockedMatches(feed.docked, postKeys: postKeys, captureFileIDs: captureFileIDs) {
            // Setting nil pauses and releases the docked player (see HubV6FeedState.docked didSet).
            feed.docked = nil
            feed.dockedPlayer?.pause()
            feed.dockedPlayer = nil
            feed.dockSwipedAway = false
            changed = true
        }
        if let pinned = feed.pinnedBottom, let key = pinned.postKey, postKeys.contains(key) {
            feed.pinnedBottom = nil
            feed.pinnedAudioPlaying = false
            changed = true
        }
        if let ref = feed.lastCapturedRef, captureFileIDs.contains(ref.fileID.uuidString) {
            feed.lastCapturedRef = nil
            changed = true
        }
        if let share = feed.shareItem, postKeys.contains(share.publicID) {
            feed.shareItem = nil
            feed.systemShare = false
            changed = true
        }
        return changed
    }
    func containsPost(postID: String, postKeys: Set<String>, captureFileIDs: [String]) -> Bool {
        let feed = HubV6FeedState.shared
        if dockedMatches(feed.docked, postKeys: postKeys, captureFileIDs: captureFileIDs) { return true }
        if let pinned = feed.pinnedBottom, let key = pinned.postKey, postKeys.contains(key) { return true }
        if let ref = feed.lastCapturedRef, captureFileIDs.contains(ref.fileID.uuidString) { return true }
        return false
    }
}

/// Another user's profile opened from the Feed: drop the deleted post from its list.
@MainActor
final class InlyFeedProfileDeletionSurface: InlyFeedDeletionSurface {
    let surfaceName = "profile"
    func removeDeletedPost(postID: String, postKeys: Set<String>, captureFileIDs: [String]) -> Bool {
        let feed = HubV6FeedState.shared
        guard var profile = feed.activeProfile else { return false }
        let before = profile.posts.count
        profile.posts.removeAll { postKeys.contains($0.id) || $0.id == postID }
        guard profile.posts.count != before else { return false }
        feed.activeProfile = profile
        return true
    }
    func containsPost(postID: String, postKeys: Set<String>, captureFileIDs: [String]) -> Bool {
        HubV6FeedState.shared.activeProfile?.posts.contains { postKeys.contains($0.id) || $0.id == postID } ?? false
    }
}

/// Feed Search: hide results of posts deleted this session right away.
@MainActor
@Observable
final class InlyFeedDeletedPostIndex {
    static let shared = InlyFeedDeletedPostIndex()
    private(set) var deletedPostIDs: Set<String> = []
    /// Search result titles of Feed posts deleted this session.
    private(set) var deletedTitles: Set<String> = []
    func note(_ id: String, titles: [String]) {
        deletedPostIDs.insert(id)
        deletedTitles.formUnion(titles.filter { !$0.isEmpty })
    }
    func hides(title: String) -> Bool { deletedTitles.contains(title) }
}

@MainActor
final class InlyFeedSearchDeletionSurface: InlyFeedDeletionSurface {
    let surfaceName = "search"
    private var titlesByPost: [String: [String]] = [:]
    func remember(postID: String, titles: [String]) { titlesByPost[postID] = titles }
    func removeDeletedPost(postID: String, postKeys: Set<String>, captureFileIDs: [String]) -> Bool {
        let titles = titlesByPost[postID] ?? []
        let already = InlyFeedDeletedPostIndex.shared.deletedPostIDs.contains(postID)
        InlyFeedDeletedPostIndex.shared.note(postID, titles: titles)
        return !already
    }
    func containsPost(postID: String, postKeys: Set<String>, captureFileIDs: [String]) -> Bool { false }
}

/// The user's own Profile posts (journal-backed profile list keeps no Feed post copies today; kept as a
/// registered surface so profile state is checked on every delete).
@MainActor
final class InlyFeedOwnProfileDeletionSurface: InlyFeedDeletionSurface {
    let surfaceName = "ownProfile"
    private(set) var hiddenPostIDs: Set<String> = []
    func removeDeletedPost(postID: String, postKeys: Set<String>, captureFileIDs: [String]) -> Bool {
        let had = hiddenPostIDs.contains(postID)
        hiddenPostIDs.insert(postID)
        return !had
    }
    func containsPost(postID: String, postKeys: Set<String>, captureFileIDs: [String]) -> Bool { false }
}

// MARK: - Install

@MainActor
enum InlyFeedDeletionInstaller {
    private static var installed = false
    static let searchSurface = InlyFeedSearchDeletionSurface()

    static func installIfNeeded() {
        guard !installed else { return }
        installed = true
        let deleter = InlyFeedPostDeleter.shared
        deleter.register(InlyFeedTimelineDeletionSurface())
        deleter.register(InlyFeedStoriesDeletionSurface())
        deleter.register(InlyFeedDockDeletionSurface())
        deleter.register(InlyFeedProfileDeletionSurface())
        deleter.register(searchSurface)
        deleter.register(InlyFeedOwnProfileDeletionSurface())
        deleter.resolveTarget = { postID in resolve(postID) }
        deleter.captureLocation = {
            let vault = InlyCaptureVault.defaultDirectory
            let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)
            return InlyFeedCaptureLocation(vaultDirectory: vault, cacheDirectories: caches)
        }
        if let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
            deleter.tombstoneFileURL = support.appendingPathComponent("inly-feed-deletion-tombstones.json")
            deleter.loadTombstones()
        }
    }

    /// Finds the post among Feed posts, docked captures and stories.
    static func resolve(_ postID: String) -> InlyFeedPostDeletionTarget {
        var keys: Set<String> = [postID]
        var captures: [String] = []
        var titles: [String] = []
        if let post = InlyFeedVideoPostStore.shared.posts.first(where: { $0.id.uuidString == postID }) {
            keys.insert("feed-post-\(post.id.uuidString)")
            let parts = InlyFeedPostTextParts.split(post.text)
            titles.append(post.text)
            titles.append(parts.caption)
            captures.append(contentsOf: post.captureFileIDs ?? [])
        }
        if postID.hasPrefix("cam-") {
            let fid = String(postID.dropFirst(4))
            keys.insert(postID)
            if !captures.contains(fid) { captures.append(fid) }
        } else if let ref = HubV6FeedState.shared.lastCapturedRef, ref.fileID.uuidString == postID {
            captures.append(postID)
            keys.insert("cam-\(postID)")
        }
        for s in InlyFeedStoryStore.shared.stories where s.id.uuidString == postID {
            if let c = s.captureFileID, !captures.contains(c) { captures.append(c) }
        }
        searchSurface.remember(postID: postID, titles: titles)
        return InlyFeedPostDeletionTarget(postID: postID, postKeys: keys, captureFileIDs: captures)
    }

    /// True when the post belongs to this user (all locally created Feed posts and captures do).
    static func isOwnPost(_ post: InlyFeedVideoPost) -> Bool { true }

    /// The one entry point for the "Delete Post" menu action.
    @discardableResult
    static func deleteOwnPost(_ postID: String) -> InlyFeedPostDeletionResult {
        installIfNeeded()
        return InlyFeedPostDeleter.shared.deletePost(postID)
    }
}
#endif
