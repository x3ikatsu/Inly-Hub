// Feed video posts, test copy. Ry, Dec 18 2026, 2:13 AM: "perfect, get it done" for videos posted in the Feed
// playing inside the post with Apple's video player, and a YouTube link in a post playing inside the post with
// YouTube's official embedded player.
// Ry, Dec 18 2026, 2:14 AM: "lets change that, but netflix stlye, 360p-1080p, device based, always on-device,
// 1280p-2180p on wifi". Posted videos stored on the phone play from the phone, and their quality ceiling follows
// the connection and what the device can handle. YouTube links keep YouTube's official embedded player: YouTube's
// policies don't allow downloading, caching or storing its videos, and its embedded player ignores quality requests.
// Public Hub only.

#if !INLY_ADMIN
import SwiftUI
import AVKit
import AVFoundation
import WebKit
import PhotosUI
import Network
import UniformTypeIdentifiers

// MARK: - YouTube links

nonisolated enum InlyYouTubeLink {
    /// The first YouTube video id in the text, from youtube.com/watch?v=, youtu.be/, youtube.com/shorts/ or
    /// youtube.com/embed/ (also m. and www. hosts). Nil when the text has no YouTube link.
    static func videoID(in text: String) -> String? {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        for match in detector.matches(in: text, range: range) {
            if let url = match.url, let id = videoID(from: url) { return id }
        }
        return nil
    }

    static func videoID(from url: URL) -> String? {
        guard let host = url.host?.lowercased() else { return nil }
        let parts = url.path.split(separator: "/").map(String.init)
        var id: String?
        if host == "youtu.be" {
            id = parts.first
        } else if host == "youtube.com" || host.hasSuffix(".youtube.com") || host == "youtube-nocookie.com" || host.hasSuffix(".youtube-nocookie.com") {
            if parts.first == "watch" {
                id = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "v" }?.value
            } else if let first = parts.first, ["shorts", "embed", "live", "v"].contains(first), parts.count >= 2 {
                id = parts[1]
            }
        }
        guard let id, id.count == 11, id.allSatisfy({ ($0.isLetter && $0.isASCII) || ($0.isNumber && $0.isASCII) || $0 == "-" || $0 == "_" }) else { return nil }
        return id
    }
}

// MARK: - Stored posts

struct InlyFeedVideoPost: Codable, Identifiable, Equatable {
    var id = UUID()
    var text: String
    /// File name of a video kept in the app's own Feed video folder on this phone.
    var videoFile: String?
    var date: Date
    /// Ry, Dec 18 2026, 4:07 AM: vertical TikTok-style videos play like TikTok (tall 9:16 framing, looping).
    var vertical: Bool = false

    /// Encrypted capture file IDs (InlyCaptures vault) this post was made from, if any. Deleted with the post.
    var captureFileIDs: [String]? = nil

    enum CodingKeys: String, CodingKey { case id, text, videoFile, date, vertical, captureFileIDs }

    init(id: UUID = UUID(), text: String, videoFile: String?, date: Date, vertical: Bool = false) {
        self.id = id; self.text = text; self.videoFile = videoFile; self.date = date; self.vertical = vertical
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        text = try c.decode(String.self, forKey: .text)
        videoFile = try c.decodeIfPresent(String.self, forKey: .videoFile)
        date = try c.decode(Date.self, forKey: .date)
        vertical = try c.decodeIfPresent(Bool.self, forKey: .vertical) ?? false
        captureFileIDs = try c.decodeIfPresent([String].self, forKey: .captureFileIDs)
    }
}

@MainActor
@Observable
final class InlyFeedVideoPostStore {
    static let shared = InlyFeedVideoPostStore()
    private(set) var posts: [InlyFeedVideoPost] = []
    /// Set by the DEBUG screenshot hook only; those posts are never saved.
    var screenshotOnly = false

    private var folder: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("InlyFeedVideoPosts", isDirectory: true)
    }
    private var indexURL: URL? { folder?.appendingPathComponent("posts.json") }

    init() { load() }

    func videoURL(for post: InlyFeedVideoPost) -> URL? {
        guard let name = post.videoFile, let folder else { return nil }
        let url = folder.appendingPathComponent(name)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    /// A text post from the composer becomes a Feed post only when it carries a YouTube link.
    func addTextPostIfYouTube(_ text: String) {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard InlyYouTubeLink.videoID(in: clean) != nil else { return }
        posts.insert(InlyFeedVideoPost(text: clean, videoFile: nil, date: .now), at: 0)
        save()
    }

    /// Copies a picked video into the app's own folder on this phone and posts it.
    func addVideo(from source: URL, caption: String) {
        guard let folder else { return }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let ext = source.pathExtension.isEmpty ? "mov" : source.pathExtension
            let name = UUID().uuidString + "." + ext
            let dest = folder.appendingPathComponent(name)
            try FileManager.default.copyItem(at: source, to: dest)
            try? FileManager.default.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: dest.path)
            let post = InlyFeedVideoPost(text: caption.trimmingCharacters(in: .whitespacesAndNewlines), videoFile: name, date: .now)
            posts.insert(post, at: 0)
            save()
            // Ry, Dec 18 2026: vertical TikTok-style videos are detected automatically from the video's display size.
            Task { [weak self] in
                let vertical = await InlyFeedVideoPostStore.isVerticalVideo(dest)
                guard let self, vertical, let i = self.posts.firstIndex(where: { $0.id == post.id }) else { return }
                self.posts[i].vertical = true
                self.save()
            }
        } catch {}
    }

    /// True when the video's displayed height (after its rotation transform) is greater than its width.
    static func isVerticalVideo(_ url: URL) async -> Bool {
        let asset = AVURLAsset(url: url)
        guard let track = try? await asset.loadTracks(withMediaType: .video).first,
              let size = try? await track.load(.naturalSize),
              let transform = try? await track.load(.preferredTransform) else { return false }
        let shown = CGRect(origin: .zero, size: size).applying(transform)
        return abs(shown.height) > abs(shown.width)
    }

    /// Instant deletion (Ry, Dec 18 2026, 8:20 AM): drops the post from the Feed list, saves the index, and
    /// securely removes its stored video file. Synchronous. Returns true if the post was present.
    @discardableResult
    func removeDeletedPost(id postID: String) -> Bool {
        guard let i = posts.firstIndex(where: { $0.id.uuidString == postID }) else { return false }
        let removed = posts.remove(at: i)
        save()
        if let name = removed.videoFile, !name.contains("/"), !screenshotOnly {
            for dir in [folder, screenshotSampleFolder].compactMap({ $0 }) {
                let url = dir.appendingPathComponent(name)
                if FileManager.default.fileExists(atPath: url.path) {
                    InlyCaptureVault.secureRemoveTemporaryFile(at: url)
                }
            }
        }
        return true
    }

    private var screenshotSampleFolder: URL? {
        #if DEBUG
        return sampleFolder
        #else
        return nil
        #endif
    }

    private func load() {
        guard let indexURL, let data = try? Data(contentsOf: indexURL),
              let saved = try? JSONDecoder().decode([InlyFeedVideoPost].self, from: data) else { return }
        posts = saved
    }

    private func save() {
        guard !screenshotOnly, let folder, let indexURL, let data = try? JSONEncoder().encode(posts) else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? data.write(to: indexURL, options: [.atomic, .completeFileProtection])
    }

    #if DEBUG
    /// Screenshot hook: a posted video (made on the simulator, kept in its temporary folder) and a YouTube link post.
    func seedForScreenshots() {
        screenshotOnly = true
        let sample = InlyFeedSampleVideo.make()
        posts = [
            InlyFeedVideoPost(text: "Evening walk by the water", videoFile: sample?.lastPathComponent, date: .now),
            InlyFeedVideoPost(text: "Worth a watch https://www.youtube.com/watch?v=aqz-KE-bpKQ", videoFile: nil, date: .now),
        ]
        sampleFolder = sample?.deletingLastPathComponent()
    }
    /// Screenshot hook: a vertical TikTok-style video post, then the landscape and YouTube posts.
    func seedVerticalForScreenshots() {
        screenshotOnly = true
        let portrait = InlyFeedSampleVideo.makePortrait()
        let sample = InlyFeedSampleVideo.make()
        posts = [
            InlyFeedVideoPost(text: "Night drive", videoFile: portrait?.lastPathComponent, date: .now, vertical: true),
            InlyFeedVideoPost(text: "Evening walk by the water", videoFile: sample?.lastPathComponent, date: .now),
        ]
        sampleFolder = (portrait ?? sample)?.deletingLastPathComponent()
    }

    private var sampleFolder: URL?
    func screenshotVideoURL(for post: InlyFeedVideoPost) -> URL? {
        guard let name = post.videoFile, let sampleFolder else { return nil }
        return sampleFolder.appendingPathComponent(name)
    }
    #endif
}

#if DEBUG
import AVFoundation
/// A short 1920 x 1080 sample clip written on the simulator for screenshots only.
enum InlyFeedSampleVideo {
    static func make() -> URL? {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("inly-feed-sample.mov")
        if FileManager.default.fileExists(atPath: url.path) { return url }
        let w = 1920, h = 1080, fps: Int32 = 30, frames = 90
        guard let writer = try? AVAssetWriter(outputURL: url, fileType: .mov) else { return nil }
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: w, AVVideoHeightKey: h])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: w, kCVPixelBufferHeightKey as String: h])
        writer.add(input)
        guard writer.startWriting() else { return nil }
        writer.startSession(atSourceTime: .zero)
        for i in 0..<frames {
            while !input.isReadyForMoreMediaData { Thread.sleep(forTimeInterval: 0.01) }
            guard let pool = adaptor.pixelBufferPool else { return nil }
            var pb: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, pool, &pb)
            guard let pb else { return nil }
            CVPixelBufferLockBaseAddress(pb, [])
            if let ctx = CGContext(data: CVPixelBufferGetBaseAddress(pb), width: w, height: h, bitsPerComponent: 8,
                                   bytesPerRow: CVPixelBufferGetBytesPerRow(pb), space: CGColorSpaceCreateDeviceRGB(),
                                   bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) {
                let t = CGFloat(i) / CGFloat(frames)
                let colors = [CGColor(red: 0.05, green: 0.06, blue: 0.10, alpha: 1), CGColor(red: 0.30, green: 0.22, blue: 0.28, alpha: 1)] as CFArray
                if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) {
                    ctx.drawLinearGradient(g, start: .zero, end: CGPoint(x: w, y: h), options: [])
                }
                ctx.setFillColor(CGColor(red: 0.85, green: 0.80, blue: 0.72, alpha: 1))
                ctx.fillEllipse(in: CGRect(x: 1300, y: 640, width: 220, height: 220))
                ctx.setFillColor(CGColor(red: 0.02, green: 0.02, blue: 0.03, alpha: 1))
                ctx.fill(CGRect(x: 0, y: 0, width: w, height: 300))
                ctx.setFillColor(CGColor(red: 0.10, green: 0.11, blue: 0.14, alpha: 1))
                ctx.fillEllipse(in: CGRect(x: -300 + t * 400, y: 180, width: 1800, height: 300))
            }
            CVPixelBufferUnlockBaseAddress(pb, [])
            adaptor.append(pb, withPresentationTime: CMTime(value: CMTimeValue(i), timescale: fps))
        }
        input.markAsFinished()
        let sem = DispatchSemaphore(value: 0)
        writer.finishWriting { sem.signal() }
        sem.wait()
        return writer.status == .completed ? url : nil
    }

    /// A short 1080 x 1920 vertical sample clip written on the simulator for screenshots only.
    static func makePortrait() -> URL? {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("inly-feed-sample-vertical.mov")
        if FileManager.default.fileExists(atPath: url.path) { return url }
        let w = 1080, h = 1920, fps: Int32 = 30, frames = 90
        guard let writer = try? AVAssetWriter(outputURL: url, fileType: .mov) else { return nil }
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: w, AVVideoHeightKey: h])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: w, kCVPixelBufferHeightKey as String: h])
        writer.add(input)
        guard writer.startWriting() else { return nil }
        writer.startSession(atSourceTime: .zero)
        for i in 0..<frames {
            while !input.isReadyForMoreMediaData { Thread.sleep(forTimeInterval: 0.01) }
            guard let pool = adaptor.pixelBufferPool else { return nil }
            var pb: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, pool, &pb)
            guard let pb else { return nil }
            CVPixelBufferLockBaseAddress(pb, [])
            if let ctx = CGContext(data: CVPixelBufferGetBaseAddress(pb), width: w, height: h, bitsPerComponent: 8,
                                   bytesPerRow: CVPixelBufferGetBytesPerRow(pb), space: CGColorSpaceCreateDeviceRGB(),
                                   bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) {
                let t = CGFloat(i) / CGFloat(frames)
                let colors = [CGColor(red: 0.10, green: 0.08, blue: 0.16, alpha: 1), CGColor(red: 0.02, green: 0.02, blue: 0.04, alpha: 1)] as CFArray
                if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) {
                    ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: h), end: .zero, options: [])
                }
                ctx.setFillColor(CGColor(red: 0.86, green: 0.82, blue: 0.74, alpha: 1))
                ctx.fillEllipse(in: CGRect(x: 640, y: 1300, width: 200, height: 200))
                ctx.setFillColor(CGColor(red: 0.16, green: 0.15, blue: 0.20, alpha: 1))
                ctx.fill(CGRect(x: 0, y: 0, width: w, height: 520))
                ctx.setFillColor(CGColor(red: 0.24, green: 0.20, blue: 0.26, alpha: 1))
                ctx.fill(CGRect(x: 120 + t * 200, y: 520, width: 90, height: 700))
                ctx.fill(CGRect(x: 860 - t * 200, y: 520, width: 90, height: 700))
            }
            CVPixelBufferUnlockBaseAddress(pb, [])
            adaptor.append(pb, withPresentationTime: CMTime(value: CMTimeValue(i), timescale: fps))
        }
        input.markAsFinished()
        let sem = DispatchSemaphore(value: 0)
        writer.finishWriting { sem.signal() }
        sem.wait()
        return writer.status == .completed ? url : nil
    }

}
#endif

// MARK: - Netflix-style quality for videos Hub plays itself

/// Ry, Dec 18 2026: 360p-1080p, device based, on the normal connection; 1280p-2180p on Wi-Fi. The numbers are Ry's.
nonisolated enum InlyFeedVideoQuality {
    struct Ceiling: Equatable {
        var height: Int
        var label: String { "\(height)p" }
    }

    /// Height ceiling for the current connection and device state.
    static func ceiling(wifi: Bool, lowPower: Bool, thermal: ProcessInfo.ThermalState, constrained: Bool) -> Ceiling {
        let strained = lowPower || constrained || thermal == .serious || thermal == .critical
        if wifi {
            return Ceiling(height: strained ? 1280 : 2180)
        }
        if strained { return Ceiling(height: 360) }
        if thermal == .fair { return Ceiling(height: 720) }
        return Ceiling(height: 1080)
    }

    /// Peak bit rate that goes with a height ceiling (0 = no cap).
    static func peakBitRate(height: Int) -> Double {
        switch height {
        case ...360: 800_000
        case ...720: 2_500_000
        case ...1080: 5_000_000
        case ...1280: 8_000_000
        default: 0
        }
    }

    @MainActor static func apply(_ ceiling: Ceiling, to item: AVPlayerItem) {
        let h = CGFloat(ceiling.height)
        item.preferredMaximumResolution = CGSize(width: (h * 16 / 9).rounded(), height: h)
        item.preferredPeakBitRate = peakBitRate(height: ceiling.height)
    }
}

@MainActor
@Observable
final class InlyFeedVideoQualityMonitor {
    static let shared = InlyFeedVideoQualityMonitor()
    private(set) var wifi = false
    private(set) var constrained = false
    private let monitor = NWPathMonitor()

    init() {
        monitor.pathUpdateHandler = { [weak self] path in
            let wifi = path.usesInterfaceType(.wifi)
            let constrained = path.isConstrained
            Task { @MainActor in self?.wifi = wifi; self?.constrained = constrained }
        }
        monitor.start(queue: DispatchQueue(label: "inly.feed.video.quality"))
    }

    var ceiling: InlyFeedVideoQuality.Ceiling {
        InlyFeedVideoQuality.ceiling(wifi: wifi, lowPower: ProcessInfo.processInfo.isLowPowerModeEnabled,
                                     thermal: ProcessInfo.processInfo.thermalState, constrained: constrained)
    }
}

// MARK: - Views

/// Posted videos in the Feed, newest first, above today's Daily cards.
struct InlyFeedVideoPostsSection: View {
    var store = InlyFeedVideoPostStore.shared

    var body: some View {
        if !store.posts.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(Array(store.posts.enumerated()), id: \.element.id) { index, post in
                    InlyFeedVideoPostCard(post: post, nextScrollID: index + 1 < store.posts.count ? "feedpost-\(store.posts[index + 1].id.uuidString)" : nil)
                        .id("feedpost-\(post.id.uuidString)")
                }
            }
            .padding(.horizontal, 28)
            .padding(.top, 18)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

// MARK: - Post engagement (local on-device, real counts starting at 0)

/// Local likes and reposts for Feed posts, stored on this phone under complete file protection.
/// Ry, Dec 18 2026: real counts always start at 0 ("we dont fake numbers").
@MainActor
@Observable
final class InlyFeedPostEngagementStore {
    static let shared = InlyFeedPostEngagementStore()
    private(set) var likedPostIDs: Set<String> = []
    private(set) var repostedPostIDs: Set<String> = []
    var screenshotOnly = false

    private var fileURL: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("inly-feed-engagement.json")
    }

    init() { load() }

    func isLiked(_ postKey: String) -> Bool { likedPostIDs.contains(postKey) }
    func isReposted(_ postKey: String) -> Bool { repostedPostIDs.contains(postKey) }
    func likeCount(for postKey: String) -> Int { likedPostIDs.contains(postKey) ? 1 : 0 }
    func repostCount(for postKey: String) -> Int { repostedPostIDs.contains(postKey) ? 1 : 0 }

    func toggleLike(_ postKey: String) {
        if likedPostIDs.contains(postKey) { likedPostIDs.remove(postKey) } else { likedPostIDs.insert(postKey) }
        save()
    }

    /// Instant deletion: forgets likes/reposts of a deleted post.
    @discardableResult
    func removeDeletedPost(_ postKey: String) -> Bool {
        let had = likedPostIDs.contains(postKey) || repostedPostIDs.contains(postKey)
        likedPostIDs.remove(postKey)
        repostedPostIDs.remove(postKey)
        if had { save() }
        return had
    }

    func toggleRepost(_ postKey: String) {
        if repostedPostIDs.contains(postKey) { repostedPostIDs.remove(postKey) } else { repostedPostIDs.insert(postKey) }
        save()
    }

    private struct Saved: Codable {
        var liked: [String]
        var reposted: [String]
    }

    private func load() {
        guard let fileURL, let data = try? Data(contentsOf: fileURL),
              let saved = try? JSONDecoder().decode(Saved.self, from: data) else { return }
        likedPostIDs = Set(saved.liked)
        repostedPostIDs = Set(saved.reposted)
    }

    private func save() {
        guard !screenshotOnly, let fileURL,
              let data = try? JSONEncoder().encode(Saved(liked: Array(likedPostIDs), reposted: Array(repostedPostIDs))) else { return }
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: fileURL, options: [.atomic, .completeFileProtection])
        InlyFileProtection.apply(to: fileURL, untilFirstAuth: false)
        InlyFileProtection.excludeFromBackup(fileURL)
    }
}

/// Shared monochrome action row under Feed post media: Heart (Like), Bubble (Marks), Repost on the left,
/// Share on the far right, with real counts starting at 0 (Ry, Dec 18 2026).
struct InlyFeedPostActionRow: View {
    let postKey: String
    let shareItem: InlyShareItem
    var engagement = InlyFeedPostEngagementStore.shared
    var marksStore = InlyFeedMarkStore.shared

    var body: some View {
        let liked = engagement.isLiked(postKey)
        let reposted = engagement.isReposted(postKey)
        let likeCount = engagement.likeCount(for: postKey)
        let markCount = marksStore.marks(for: postKey).count
        let repostCount = engagement.repostCount(for: postKey)

        HStack(spacing: 18) {
            Button {
                withAnimation(.easeOut(duration: 0.15)) { engagement.toggleLike(postKey) }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: liked ? "heart.fill" : "heart")
                        .font(.system(size: 16, weight: .regular))
                        .foregroundStyle(liked ? Color.hubInlyRed : Color.white.opacity(0.75))
                    Text("\(likeCount)")
                        .font(.inly(13, weight: .medium).monospacedDigit())
                        .foregroundStyle(liked ? Color.hubInlyRed : Color.white.opacity(0.72))
                }
                .frame(minHeight: 34)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(liked ? "Unlike, \(likeCount)" : "Like, \(likeCount)")
            .accessibilityIdentifier("feed.post.action.like")

            Button {
                withAnimation(.easeOut(duration: 0.18)) {
                    marksStore.openFromPost(postKey)
                }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "bubble.left")
                        .font(.system(size: 15.5, weight: .regular))
                        .foregroundStyle(marksStore.selectedPost == postKey ? Color.white : Color.white.opacity(0.75))
                    Text("\(markCount)")
                        .font(.inly(13, weight: .medium).monospacedDigit())
                        .foregroundStyle(marksStore.selectedPost == postKey ? Color.white : Color.white.opacity(0.72))
                }
                .frame(minHeight: 34)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Marks, \(markCount)")
            .accessibilityIdentifier("feed.post.action.marks")

            Button {
                withAnimation(.easeOut(duration: 0.15)) { engagement.toggleRepost(postKey) }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "arrow.2.squarepath")
                        .font(.system(size: 16, weight: .regular))
                        .foregroundStyle(reposted ? Color.hubInlyRed : Color.white.opacity(0.75))
                    Text("\(repostCount)")
                        .font(.inly(13, weight: .medium).monospacedDigit())
                        .foregroundStyle(reposted ? Color.hubInlyRed : Color.white.opacity(0.72))
                }
                .frame(minHeight: 34)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(reposted ? "Undo repost, \(repostCount)" : "Repost, \(repostCount)")
            .accessibilityIdentifier("feed.post.action.repost")

            Spacer(minLength: 4)

            Button {
                HubV6FeedState.shared.shareItem = shareItem
            } label: {
                Image(systemName: "square.and.arrow.up")
                    .font(.system(size: 16, weight: .regular))
                    .foregroundStyle(Color.white.opacity(0.75))
                    .frame(minWidth: 34, minHeight: 34, alignment: .trailing)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Share")
            .accessibilityIdentifier("feed.post.action.share")
        }
        .padding(.top, 2)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("feed.post.actionRow")
    }
}

/// Fades and collapses a post's action row as the Feed window scales small, and brings it back as it grows.
struct InlyFeedActionRevealModifier: ViewModifier {
    @Environment(\.inlyFeedActionReveal) private var reveal

    func body(content: Content) -> some View {
        content
            .opacity(Double(reveal))
            .frame(height: reveal < 0.999 ? 36 * reveal : nil, alignment: .top)
            .clipped()
            .allowsHitTesting(reveal > 0.5)
            .accessibilityHidden(reveal < 0.5)
    }
}

struct InlyFeedVideoPostCard: View {
    let post: InlyFeedVideoPost
    var nextScrollID: String? = nil
    var store = InlyFeedVideoPostStore.shared
    @Bindable var autoSkip = InlyFeedAutoSkipStore.shared
    @State private var appearedAt = Date.now

    private var videoURL: URL? {
        #if DEBUG
        if store.screenshotOnly { return store.screenshotVideoURL(for: post) }
        #endif
        return store.videoURL(for: post)
    }

    private var postKey: String { "feed-post-\(post.id.uuidString)" }

    private var parts: (caption: String, links: [String]) {
        InlyFeedPostTextParts.split(post.text)
    }

    private var primaryLinkURL: URL? {
        guard let raw = parts.links.first else { return nil }
        if let u = URL(string: raw), u.scheme != nil { return u }
        return URL(string: "https://\(raw)")
    }

    private var shareItem: InlyShareItem {
        let title = parts.caption.isEmpty ? "Inly · Feed Post" : "Inly · \(parts.caption)"
        return InlyShareItem(
            kind: .wordOfTheDay,
            publicID: postKey,
            title: title,
            caption: post.text,
            existingURL: primaryLinkURL
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 8) {
                if !post.text.isEmpty {
                    // Ry, Dec 18 2026, 2:51 AM: "make the links smaller, under the caption, and in Inly Red".
                    InlyFeedPostText(text: post.text, captionSize: 15, captionColor: HubTheme.fg, lineSpacing: 3)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    Spacer(minLength: 0)
                }
                Menu {
                    Button {
                        if let url = videoURL {
                            HubV6FeedState.shared.docked = HubV6Docked(
                                media: .video(url),
                                title: "@inly",
                                subtitle: parts.caption.isEmpty ? "Video · Pinned to Feed" : parts.caption,
                                authorInitials: "IN",
                                postKey: postKey,
                                shareURL: primaryLinkURL
                            )
                        } else {
                            let label = parts.caption.isEmpty ? (parts.links.first ?? "Feed post") : parts.caption
                            HubV6FeedState.shared.pinnedBottom = HubV6PinnedItem(
                                title: label,
                                subtitle: primaryLinkURL != nil ? "Link · Pinned to Feed" : "Text post · Pinned to Feed",
                                kind: .text,
                                postKey: postKey
                            )
                        }
                    } label: {
                        Label("Pin to Feed", systemImage: "pin")
                    }
                    if let rawLink = parts.links.first {
                        Button {
                            UIPasteboard.general.string = rawLink
                        } label: {
                            Label("Copy link", systemImage: "link")
                        }
                    } else if !post.text.isEmpty {
                        Button {
                            UIPasteboard.general.string = post.text
                        } label: {
                            Label("Copy text", systemImage: "doc.on.doc")
                        }
                    }
                    Button {
                        HubV6FeedState.shared.shareItem = shareItem
                    } label: {
                        Label("Share", systemImage: "square.and.arrow.up")
                    }
                    // Ry, Dec 18 2026, 4:07 AM: Auto-Skip lives in the post's three-dots menu.
                    InlyFeedAutoSkipMenu()
                    // Ry, Dec 18 2026, 8:20 AM: deleting your own post updates everywhere that second.
                    if InlyFeedDeletionInstaller.isOwnPost(post) {
                        Divider()
                        Button(role: .destructive) {
                            InlyFeedDeletionInstaller.deleteOwnPost(post.id.uuidString)
                        } label: {
                            Label("Delete Post", systemImage: "trash")
                        }
                        .tint(Color.hubInlyRed)
                        .accessibilityIdentifier("feed.post.delete")
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.65))
                        .frame(width: 30, height: 26, alignment: .topTrailing)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Post options")
                .accessibilityIdentifier("feed.post.more")
            }

            if let url = videoURL {
                InlyFeedInlineVideo(url: url, vertical: post.vertical, postID: post.id.uuidString) {
                    advanceIfAutoSkip()
                }
            } else if post.videoFile == nil, let id = InlyYouTubeLink.videoID(in: post.text) {
                // Only loaded when the post contains a YouTube link.
                InlyFeedYouTubeEmbed(videoID: id)
            }

            InlyFeedPostActionRow(postKey: postKey, shareItem: shareItem)
                .modifier(InlyFeedActionRevealModifier())

            InlyFeedMarkSection(post: postKey)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        // Same soft glass as the other Feed cards, no outline (Ry, Dec 18 2026: "fix all harsh borders").
        .glassEffect(.regular.tint(Color.black.opacity(0.35)), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityIdentifier(videoURL != nil ? (post.vertical ? "feed.post.verticalVideo" : "feed.post.inlineVideo") : "feed.post.youtube")
        .onAppear { appearedAt = .now }
        .task(id: autoSkip.enabled) {
            // Text-only posts (no video, no YouTube link): skip after the set or adaptive time.
            let isTextOnly = videoURL == nil && !(post.videoFile == nil && InlyYouTubeLink.videoID(in: post.text) != nil)
            guard autoSkip.enabled, isTextOnly, let nextScrollID else { return }
            let words = post.text.split(whereSeparator: { $0.isWhitespace }).count
            let delay = autoSkip.textDelay(words: words)
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            let feed = HubV6FeedState.shared
            guard feed.detent != .hidden, !feed.typing else { return }
            feed.autoSkipTarget = nextScrollID
        }
        .onDisappear {
            let words = post.text.split(whereSeparator: { $0.isWhitespace }).count
            autoSkip.recordReading(words: words, seconds: Date.now.timeIntervalSince(appearedAt))
        }
    }

    private func advanceIfAutoSkip() {
        // Screenshot samples are left in place so the vertical post stays on screen.
        guard !store.screenshotOnly else { return }
        guard autoSkip.enabled, let nextScrollID else { return }
        let feed = HubV6FeedState.shared
        guard feed.detent != .hidden, !feed.typing else { return }
        feed.autoSkipTarget = nextScrollID
    }
}

// MARK: - Links in Feed post text

/// Splits a post's text into its caption and the web links it contains, in the order they appear.
nonisolated enum InlyFeedPostTextParts {
    static func split(_ text: String) -> (caption: String, links: [String]) {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else {
            return (text, [])
        }
        let ns = text as NSString
        var links: [String] = []
        var ranges: [NSRange] = []
        for match in detector.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            // Web links only (http, https, or a bare www. address); email addresses and phone numbers stay in the caption.
            let written = ns.substring(with: match.range)
            let scheme = match.url?.scheme?.lowercased() ?? ""
            guard scheme == "http" || scheme == "https" || written.lowercased().hasPrefix("www.") else { continue }
            links.append(written)
            ranges.append(match.range)
        }
        guard !ranges.isEmpty else { return (text, []) }
        var caption = ""
        var cursor = 0
        for r in ranges {
            if r.location > cursor { caption += ns.substring(with: NSRange(location: cursor, length: r.location - cursor)) }
            cursor = NSMaxRange(r)
        }
        if cursor < ns.length { caption += ns.substring(from: cursor) }
        caption = caption.replacingOccurrences(of: "[ \\t]+", with: " ", options: .regularExpression)
        caption = caption.replacingOccurrences(of: " *\\n *", with: "\n", options: .regularExpression)
        caption = caption.trimmingCharacters(in: .whitespacesAndNewlines)
        return (caption, links)
    }
}

/// Feed post text with its links shown smaller, under the caption, in Inly Red #690008
/// (Ry, Dec 18 2026, 2:51 AM). A post that is only a link shows the link in that smaller red style.
/// Links stay plain text, as they were before.
struct InlyFeedPostText: View {
    let text: String
    var captionSize: CGFloat = 15
    var captionColor: Color = HubTheme.fg
    var lineSpacing: CGFloat = 3

    var body: some View {
        let parts = InlyFeedPostTextParts.split(text)
        VStack(alignment: .leading, spacing: 4) {
            if !parts.caption.isEmpty {
                Text(parts.caption)
                    .font(.inly(captionSize))
                    .foregroundStyle(captionColor)
                    .lineSpacing(lineSpacing)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(Array(parts.links.enumerated()), id: \.offset) { _, link in
                Text(link)
                    .font(.inly(12))
                    .foregroundStyle(Color.hubInlyRed)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("feed.post.link")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A posted video playing inside its post with Apple's VideoPlayer, the same player as the docked window.
/// Standard controls, like video in posts on X. Plays from the phone.
struct InlyFeedInlineVideo: View {
    let url: URL
    var vertical: Bool = false
    var postID: String = ""
    var onEnded: (() -> Void)? = nil
    @State private var player: AVPlayer?
    @State private var ceiling: InlyFeedVideoQuality.Ceiling?
    @State private var endObserver: NSObjectProtocol?
    private let quality = InlyFeedVideoQualityMonitor.shared
    var skip = InlyFeedAutoSkipStore.shared
    @Bindable private var feed = HubV6FeedState.shared

    var body: some View {
        VideoPlayer(player: player)
            .aspectRatio(vertical ? 9 / 16 : 16 / 9, contentMode: .fit)
            .frame(maxWidth: vertical ? 300 : .infinity)
            .frame(maxWidth: .infinity, alignment: .center)
            .clipShape(RoundedRectangle(cornerRadius: vertical ? 18 : 14, style: .continuous))
            .overlay {
                InlyFeedEdgeHoldSpeed(player: { player })
            }
            .overlay(alignment: .top) {
                if let rate = feed.holdSpeed {
                    InlyFeedSpeedPill(rate: rate).padding(.top, 10)
                }
            }
            .onAppear {
                if player == nil {
                    let item = AVPlayerItem(url: url)
                    let c = quality.ceiling
                    InlyFeedVideoQuality.apply(c, to: item)
                    ceiling = c
                    let p = AVPlayer(playerItem: item)
                    player = p
                    if vertical { p.play() }
                }
                if endObserver == nil {
                    endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: nil, queue: .main) { note in
                        guard let item = note.object as? AVPlayerItem, item === player?.currentItem else { return }
                        if vertical, let p = player {
                            p.seek(to: .zero)
                            p.play()
                        }
                        onEnded?()
                    }
                }
            }
            .onChange(of: quality.wifi) { _, _ in refresh() }
            .onChange(of: quality.constrained) { _, _ in refresh() }
            .onDisappear {
                player?.pause()
                if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
                endObserver = nil
            }
    }

    private func refresh() {
        guard let item = player?.currentItem else { return }
        let c = quality.ceiling
        InlyFeedVideoQuality.apply(c, to: item)
        ceiling = c
    }
}

/// Ry, Dec 18 2026, 4:07-4:10 AM: holding either side edge of the playing media speeds the video up based on
/// where the finger sits, from 1.0x up to 2.0x max. Release snaps back to 1.0x.
/// The two edge strips leave the middle free for Apple's own player controls.
struct InlyFeedEdgeHoldSpeed: View {
    var player: () -> AVPlayer?
    @State private var holding = false

    var body: some View {
        GeometryReader { geo in
            HStack(spacing: 0) {
                edge(width: geo.size.width * 0.22)
                Spacer(minLength: 0)
                edge(width: geo.size.width * 0.22)
            }
        }
    }

    private func edge(width: CGFloat) -> some View {
        Color.clear
            .frame(width: width)
            .contentShape(Rectangle())
            .onLongPressGesture(minimumDuration: 0.3, maximumDistance: 40, perform: {}, onPressingChanged: { pressing in
                if !pressing, holding { end() }
            })
            .simultaneousGesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .global)
                    .onChanged { v in
                        guard let p = player(), p.timeControlStatus == .playing || holding else { return }
                        holding = true
                        let screenH = max(1, HubV6Screen.size.height)
                        // Finger higher on the screen = faster; clamped to 1.0x...2.0x.
                        let t = 1 - min(1, max(0, Double(v.location.y / screenH)))
                        let rate = min(2.0, max(1.0, 1.0 + t * 1.0))
                        p.rate = Float(rate)
                        HubV6FeedState.shared.holdSpeed = rate
                    }
                    .onEnded { _ in if holding { end() } }
            )
    }

    private func end() {
        holding = false
        if let p = player(), p.timeControlStatus != .paused { p.rate = 1.0 }
        HubV6FeedState.shared.holdSpeed = nil
    }
}

/// Minimal liquid glass speed pill, shown only while an edge is held.
struct InlyFeedSpeedPill: View {
    var rate: Double
    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "forward.fill")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Color.hubInlyRed)
            Text(String(format: "%.1f×", rate))
                .font(.inly(13, weight: .semibold).monospacedDigit())
                .foregroundStyle(Color.white)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .glassEffect(.regular, in: Capsule())
        .overlay { Capsule().strokeBorder(Color.white.opacity(0.22), lineWidth: 0.75) }
        .allowsHitTesting(false)
        .accessibilityIdentifier("feed.video.speedPill")
    }
}

// MARK: - Auto-Skip

/// Ry, Dec 18 2026, 4:07 AM: Auto-Skip in each post's top-right three-dots menu. Off by default.
/// Video posts skip when the video ends; text-only posts skip after a set time. The adaptive reading-pace
/// mode is strictly opt-in and keeps reading data on this phone only.
@MainActor
@Observable
final class InlyFeedAutoSkipStore {
    static let shared = InlyFeedAutoSkipStore()
    var enabled = false { didSet { save() } }
    var textSkipSeconds: Double = 8 { didSet { save() } }
    var adaptiveReadingPaceOptIn = false { didSet { save() } }
    /// On-device measured reading speed (words per minute); 0 until measured.
    private(set) var measuredWPM: Double = 0
    private(set) var samples = 0
    var screenshotOnly = false
    private var loading = true

    static let presets: [Double] = [5, 8, 12]

    private var fileURL: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("inly-feed-autoskip.json")
    }

    init() { load(); loading = false }

    /// Seconds before a text-only post auto-skips.
    func textDelay(words: Int) -> Double {
        guard adaptiveReadingPaceOptIn, measuredWPM > 0 else { return textSkipSeconds }
        // Reading time from word count and measured speed, plus a small retention buffer.
        let seconds = Double(max(1, words)) / measuredWPM * 60 * 1.15
        return min(30, max(3, seconds))
    }

    /// Records on-device reading of a text post (only while the user opted in).
    func recordReading(words: Int, seconds: Double) {
        guard adaptiveReadingPaceOptIn, words >= 3, seconds >= 1, seconds < 120 else { return }
        let wpm = min(800, max(60, Double(words) / seconds * 60))
        measuredWPM = samples == 0 ? wpm : measuredWPM * 0.8 + wpm * 0.2
        samples += 1
        save()
    }

    private struct Saved: Codable {
        var enabled: Bool
        var textSkipSeconds: Double
        var adaptive: Bool
        var wpm: Double
        var samples: Int
    }

    private func load() {
        guard let fileURL, let data = try? Data(contentsOf: fileURL), let s = try? JSONDecoder().decode(Saved.self, from: data) else { return }
        enabled = s.enabled
        textSkipSeconds = s.textSkipSeconds
        adaptiveReadingPaceOptIn = s.adaptive
        measuredWPM = s.wpm
        samples = s.samples
    }

    private func save() {
        guard !loading, !screenshotOnly, let fileURL else { return }
        let s = Saved(enabled: enabled, textSkipSeconds: textSkipSeconds, adaptive: adaptiveReadingPaceOptIn, wpm: measuredWPM, samples: samples)
        guard let data = try? JSONEncoder().encode(s) else { return }
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: fileURL, options: [.atomic, .completeFileProtection])
        InlyFileProtection.apply(to: fileURL, untilFirstAuth: false)
        InlyFileProtection.excludeFromBackup(fileURL)
    }

    #if DEBUG
    func seedForScreenshots() {
        screenshotOnly = true
        enabled = true
    }
    #endif
}

/// The Auto-Skip items inside a post's native three-dots menu.
struct InlyFeedAutoSkipMenu: View {
    @Bindable var store = InlyFeedAutoSkipStore.shared

    var body: some View {
        Menu {
            Toggle(isOn: $store.enabled) {
                Label("Auto-Skip", systemImage: "forward.end")
            }
            Picker("Text post time", selection: $store.textSkipSeconds) {
                ForEach(InlyFeedAutoSkipStore.presets, id: \.self) { s in
                    Text("\(Int(s)) seconds").tag(s)
                }
            }
            Toggle(isOn: $store.adaptiveReadingPaceOptIn) {
                Label("Adaptive reading pace (opt-in)", systemImage: "text.book.closed")
            }
        } label: {
            Label(store.enabled ? "Auto-Skip: On" : "Auto-Skip", systemImage: store.enabled ? "checkmark" : "forward.end")
        }
    }
}

/// YouTube's official embedded player in a web view. The page is loaded with an https base URL built from the
/// bundle identifier, so the embed request carries a Referer that identifies the app (otherwise YouTube shows
/// Error 153). If the owner turned embedding off, YouTube's own message is shown; nothing here works around it.
struct InlyFeedYouTubeEmbed: View {
    let videoID: String

    var body: some View {
        InlyFeedYouTubeWebView(videoID: videoID)
            .aspectRatio(16 / 9, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .accessibilityLabel("YouTube video")
    }
}

struct InlyFeedYouTubeWebView: UIViewRepresentable {
    let videoID: String

    static var refererBase: URL {
        let bundle = (Bundle.main.bundleIdentifier ?? "com.inly.hub").lowercased()
        return URL(string: "https://\(bundle)")!
    }

    func makeUIView(context: Context) -> WKWebView {
        // WebPipe everywhere (Dec 18 2026): non-persistent store (no cookies/cache kept) and a Firewall
        // navigation policy that cancels any load the egress policy refuses (http://, file:, javascript:, SSRF).
        let config = WKWebViewConfiguration.inlyFirewallGated()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = .all
        let web = WKWebView(frame: .zero, configuration: config)
        web.navigationDelegate = InlyHubWebViewFirewallDelegate.shared
        web.isOpaque = false
        web.backgroundColor = .black
        web.scrollView.isScrollEnabled = false
        web.scrollView.bounces = false
        guard Self.embedAllowed(videoID: videoID) else { return web }
        web.loadHTMLString(Self.html(videoID: videoID), baseURL: Self.refererBase)
        return web
    }

    func updateUIView(_ web: WKWebView, context: Context) {}

    /// The embed is loaded only when the referer base and the YouTube embed URL both pass the Firewall policy,
    /// and the video id contains only YouTube id characters (so it can't inject another URL or markup).
    static func embedAllowed(videoID: String) -> Bool {
        let idOK = !videoID.isEmpty && videoID.count <= 64
            && videoID.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }
        guard idOK, InlyHubWebPipeGate.isAllowedOutbound(refererBase),
              let embed = URL(string: "https://www.youtube.com/embed/\(videoID)") else { return false }
        return InlyHubWebPipeGate.isAllowedOutbound(embed)
    }

    static func html(videoID: String) -> String {
        """
        <!DOCTYPE html><html><head>
        <meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=1">
        <meta name="referrer" content="strict-origin-when-cross-origin">
        <style>html,body{margin:0;padding:0;background:#000;height:100%;overflow:hidden}
        iframe{position:absolute;top:0;left:0;width:100%;height:100%;border:0}</style>
        </head><body>
        <iframe src="https://www.youtube.com/embed/\(videoID)?playsinline=1&rel=0"
          referrerpolicy="strict-origin-when-cross-origin"
          allow="accelerometer; encrypted-media; gyroscope; picture-in-picture; fullscreen"
          allowfullscreen></iframe>
        </body></html>
        """
    }
}

// MARK: - Picking a video to post

extension View {
    /// Apple's out-of-process video picker for the Feed's "Videos" attach item.
    func inlyFeedVideoPicker(feed: HubV6FeedState) -> some View {
        modifier(InlyFeedVideoPickerModifier(feed: feed))
    }
}

struct InlyFeedVideoPickerModifier: ViewModifier {
    @Bindable var feed: HubV6FeedState
    @State private var picked: PhotosPickerItem?

    func body(content: Content) -> some View {
        content
            .photosPicker(isPresented: $feed.pickingVideo, selection: $picked, matching: .videos)
            .onChange(of: picked) { _, item in
                guard let item else { return }
                let caption = feed.draft
                Task {
                    if let movie = try? await item.loadTransferable(type: PickedMovie.self) {
                        InlyFeedVideoPostStore.shared.addVideo(from: movie.url, caption: caption)
                        feed.draft = ""
                    }
                    picked = nil
                }
            }
    }
}
#endif
