// Unit tests for instant, atomic post & capture deletion (Ry, Dec 18 2026, 8:20 AM).

import Foundation
import Crypto
import XCTest
@testable import InlyInstantDeleteCore

/// Minimal stand-in for an app surface (Feed, profile, search, docked player...).
final class FakeSurface: InlyFeedDeletionSurface {
    let surfaceName: String
    var postIDs: Set<String>
    var keys: Set<String>
    /// Set by the docked-player stand-in: true while "playing".
    var playing = false

    init(_ name: String, postIDs: Set<String> = [], keys: Set<String> = []) {
        surfaceName = name
        self.postIDs = postIDs
        self.keys = keys
    }

    func removeDeletedPost(postID: String, postKeys: Set<String>, captureFileIDs: [String]) -> Bool {
        var all = postKeys
        for f in captureFileIDs { all.insert(f); all.insert("cam-\(f)") }
        let hit = postIDs.contains(postID) || !keys.isDisjoint(with: all)
        postIDs.remove(postID)
        keys.subtract(all)
        if hit { playing = false }
        return hit
    }

    func containsPost(postID: String, postKeys: Set<String>, captureFileIDs: [String]) -> Bool {
        postIDs.contains(postID) || !keys.isDisjoint(with: postKeys)
    }
}

final class InlyInstantDeleteTests: XCTestCase {
    private let testVaultKey = Data((0..<32).map { UInt8(($0 &* 7 &+ 13) & 0xFF) })

    private func makeTempDir(_ label: String) throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("inly-instant-delete-\(label)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func names(in dir: URL) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []).sorted()
    }

    private func makeJPEG() -> Data {
        var b: [UInt8] = [0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10]
        b += Array("JFIF\0".utf8) + [0x01, 0x01, 0x00, 0x00, 0x01, 0x00, 0x01, 0x00, 0x00]
        b += [0xFF, 0xDA, 0x00, 0x08, 0x01, 0x01, 0x00, 0x00, 0x3F, 0x00]
        b += [0x11, 0x22, 0x33, 0x44, 0x55]
        b += [0xFF, 0xD9]
        return Data(b)
    }

    // 1a. Sealed photo: media + .inlyprov + cached previews all gone, zero orphans, other captures untouched.
    func testDeletingSealedPhotoRemovesMediaReceiptAndCachedPreviewsWithZeroOrphans() throws {
        let vault = try makeTempDir("photo-vault")
        let cache = try makeTempDir("photo-cache")
        defer { try? FileManager.default.removeItem(at: vault); try? FileManager.default.removeItem(at: cache) }

        let record = try InlyCaptureVault.sealCapturedPhotoRecord(makeJPEG(), kind: .photo, captureMode: .photo,
                                                                  vaultKey: testVaultKey, directory: vault)
        let other = try InlyCaptureVault.sealCapturedPhotoRecord(makeJPEG(), kind: .photo, captureMode: .photo,
                                                                 vaultKey: testVaultKey, directory: vault)
        let id = record.encryptedRef.fileID.uuidString
        XCTAssertTrue(FileManager.default.fileExists(atPath: vault.appendingPathComponent("\(id).inlyphoto").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: vault.appendingPathComponent("\(id).inlyprov").path))
        try Data([1, 2, 3]).write(to: vault.appendingPathComponent("\(id).thumb.jpg"))
        try Data([4, 5, 6]).write(to: cache.appendingPathComponent("\(id)-preview.png"))
        try Data([7]).write(to: cache.appendingPathComponent("\(id).preview"))

        let report = try InlyCapturePrivacy.deleteCapturedMedia(record, cacheDirectories: [cache])
        XCTAssertTrue(report.deletedMediaFile)
        XCTAssertTrue(report.deletedProvenanceReceipt)
        XCTAssertEqual(report.deletedCacheFilesCount, 3)
        XCTAssertEqual(report.remainingOrphans, [])
        XCTAssertTrue(report.isClean)
        XCTAssertFalse(names(in: vault).contains { $0.hasPrefix(id) })
        XCTAssertFalse(names(in: cache).contains { $0.hasPrefix(id) })
        XCTAssertEqual(InlyCapturePrivacy.remainingFiles(forFileID: id, in: [vault, cache]), [])

        let otherID = other.encryptedRef.fileID.uuidString
        XCTAssertTrue(FileManager.default.fileExists(atPath: vault.appendingPathComponent("\(otherID).inlyphoto").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: vault.appendingPathComponent("\(otherID).inlyprov").path))

        let again = try InlyCapturePrivacy.deleteCapturedMedia(record.encryptedRef, cacheDirectories: [cache])
        XCTAssertFalse(again.deletedMediaFile)
        XCTAssertFalse(again.deletedProvenanceReceipt)
        XCTAssertEqual(again.remainingOrphans, [])
    }

    // 1b. Sealed video: media + .inlyprov gone, zero orphans. Also: receipt-only orphan gets cleaned.
    func testDeletingSealedVideoRemovesMediaReceiptAndLeavesZeroOrphans() async throws {
        let vault = try makeTempDir("video-vault")
        defer { try? FileManager.default.removeItem(at: vault) }
        let source = vault.appendingPathComponent("source.mov")
        try Data((0..<600_000).map { UInt8($0 % 251) }).write(to: source)
        let record = try await InlyCaptureVault.sealCapturedVideoRecord(at: source, captureMode: .video,
                                                                        vaultKey: testVaultKey, directory: vault)
        try? FileManager.default.removeItem(at: source)
        let id = record.encryptedRef.fileID.uuidString
        XCTAssertTrue(FileManager.default.fileExists(atPath: vault.appendingPathComponent("\(id).inlyvideo").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: vault.appendingPathComponent("\(id).inlyprov").path))

        let report = try InlyCapturePrivacy.deleteCapturedMedia(fileID: id, mediaKind: .video, vaultDirectory: vault)
        XCTAssertTrue(report.deletedMediaFile)
        XCTAssertTrue(report.deletedProvenanceReceipt)
        XCTAssertEqual(report.remainingOrphans, [])
        XCTAssertEqual(names(in: vault), [])

        let orphanID = UUID().uuidString
        try Data("INLYPR01orphan".utf8).write(to: vault.appendingPathComponent("\(orphanID).inlyprov"))
        let orphanReport = try InlyCapturePrivacy.deleteCapturedMedia(fileID: orphanID, vaultDirectory: vault)
        XCTAssertFalse(orphanReport.deletedMediaFile)
        XCTAssertTrue(orphanReport.deletedProvenanceReceipt)
        XCTAssertEqual(orphanReport.remainingOrphans, [])
        XCTAssertEqual(names(in: vault), [])

        XCTAssertThrowsError(try InlyCapturePrivacy.deleteCapturedMedia(fileID: "../x", vaultDirectory: vault))
    }

    // 2. Deleting a post clears every surface synchronously in the same call, stops docked playback,
    //    and removes the capture's media, receipt and RAM/disk previews.
    func testDeletingPostClearsEverySurfaceAndCachesSynchronously() throws {
        let vault = try makeTempDir("post-vault")
        let cache = try makeTempDir("post-cache")
        defer { try? FileManager.default.removeItem(at: vault); try? FileManager.default.removeItem(at: cache) }
        let record = try InlyCaptureVault.sealCapturedPhotoRecord(makeJPEG(), kind: .photo, captureMode: .photo,
                                                                  vaultKey: testVaultKey, directory: vault)
        let fileID = record.encryptedRef.fileID.uuidString
        try Data([9]).write(to: cache.appendingPathComponent("\(fileID).thumb"))

        let postID = UUID().uuidString
        let postKey = "feed-post-\(postID)"
        let feed = FakeSurface("feed", postIDs: [postID, "keep"])
        let stories = FakeSurface("stories", postIDs: [postID])
        let profile = FakeSurface("profile", postIDs: [postID])
        let search = FakeSurface("search", postIDs: [postID])
        let saved = FakeSurface("saved", keys: [postKey])
        let dock = FakeSurface("docked/pinned", keys: [postKey, "cam-\(fileID)"])
        dock.playing = true

        let deleter = InlyFeedPostDeleter(notificationCenter: NotificationCenter())
        for s in [feed, stories, profile, search, saved, dock] { deleter.register(s) }
        deleter.captureLocation = { InlyFeedCaptureLocation(vaultDirectory: vault, cacheDirectories: [cache]) }
        InlyFeedThumbnailMemoryCache.shared.store(Data([1]), forKey: postID)
        InlyFeedThumbnailMemoryCache.shared.store(Data([2]), forKey: "\(fileID).thumb")
        InlyFeedThumbnailMemoryCache.shared.store(Data([3]), forKey: "keep")

        let result = deleter.deletePost(InlyFeedPostDeletionTarget(postID: postID, postKeys: [postKey], captureFileIDs: [fileID]))

        XCTAssertEqual(feed.postIDs, ["keep"])
        XCTAssertTrue(stories.postIDs.isEmpty)
        XCTAssertTrue(profile.postIDs.isEmpty)
        XCTAssertTrue(search.postIDs.isEmpty)
        XCTAssertTrue(saved.keys.isEmpty)
        XCTAssertTrue(dock.keys.isEmpty)
        XCTAssertFalse(dock.playing, "docked playback stops immediately")
        XCTAssertEqual(Set(result.surfacesCleared), ["feed", "stories", "profile", "search", "saved", "docked/pinned"])
        XCTAssertEqual(result.surfacesStillHolding, [])
        XCTAssertEqual(result.captureReports.count, 1)
        XCTAssertTrue(result.captureReports[0].deletedMediaFile)
        XCTAssertTrue(result.captureReports[0].deletedProvenanceReceipt)
        XCTAssertEqual(result.captureReports[0].deletedCacheFilesCount, 1)
        XCTAssertEqual(result.captureErrors, [])
        XCTAssertTrue(result.isCleanEverywhere)
        XCTAssertFalse(FileManager.default.fileExists(atPath: vault.appendingPathComponent("\(fileID).inlyphoto").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: vault.appendingPathComponent("\(fileID).inlyprov").path))
        XCTAssertFalse(InlyFeedThumbnailMemoryCache.shared.containsAnything(matching: postID))
        XCTAssertFalse(InlyFeedThumbnailMemoryCache.shared.containsAnything(matching: fileID))
        XCTAssertNotNil(InlyFeedThumbnailMemoryCache.shared.data(forKey: "keep"))
        XCTAssertTrue(deleter.isDeleted(postID))
    }

    // 3. Tombstone emitted immediately with exact postID + timestamp; re-delete is idempotent and safe.
    func testTombstoneEmittedImmediatelyAndRedeleteIsIdempotent() throws {
        let vault = try makeTempDir("tomb-vault")
        defer { try? FileManager.default.removeItem(at: vault) }
        let center = NotificationCenter()
        let fixed = Date(timeIntervalSince1970: 1_797_600_000)
        let deleter = InlyFeedPostDeleter(notificationCenter: center, now: { fixed })
        deleter.captureLocation = { InlyFeedCaptureLocation(vaultDirectory: vault, cacheDirectories: []) }
        let feed = FakeSurface("feed", postIDs: ["post-A"])
        deleter.register(feed)

        let box = TombstoneBox()
        let token = center.addObserver(forName: .inlyFeedPostDidDelete, object: nil, queue: nil) { note in
            if let t = InlyPostDeletionNotification.tombstone(from: note) { box.append(t) }
        }
        _ = box
        defer { center.removeObserver(token) }
        var hooked: [InlyPostDeletionTombstone] = []
        deleter.onTombstoneEmitted = { hooked.append($0) }

        let first = deleter.deletePost(InlyFeedPostDeletionTarget(postID: "post-A", captureFileIDs: ["CAP-1"]))
        XCTAssertEqual(box.items.count, 1)
        XCTAssertEqual(hooked.count, 1)
        XCTAssertEqual(first.tombstone.postID, "post-A")
        XCTAssertEqual(first.tombstone.deletedAtEpochSeconds, 1_797_600_000)
        XCTAssertEqual(first.tombstone.captureFileIDs, ["CAP-1"])
        XCTAssertTrue(first.tombstone.wasPresent)
        XCTAssertEqual(box.items.first, first.tombstone)

        let second = deleter.deletePost("post-A")
        XCTAssertFalse(second.tombstone.wasPresent)
        XCTAssertEqual(second.tombstone.postID, "post-A")
        XCTAssertEqual(second.surfacesCleared, [])
        XCTAssertEqual(second.surfacesStillHolding, [])
        XCTAssertTrue(second.isCleanEverywhere)
        XCTAssertEqual(box.items.count, 2)
        XCTAssertEqual(deleter.tombstones.count, 2)
        XCTAssertTrue(feed.postIDs.isEmpty)
    }
}

final class TombstoneBox: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [InlyPostDeletionTombstone] = []
    func append(_ t: InlyPostDeletionTombstone) { lock.lock(); storage.append(t); lock.unlock() }
    var items: [InlyPostDeletionTombstone] { lock.lock(); defer { lock.unlock() }; return storage }
}
