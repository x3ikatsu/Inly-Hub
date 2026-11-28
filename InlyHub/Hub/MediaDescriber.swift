// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).

import AVFoundation
import CoreGraphics
import CoreTransferable
import FoundationModels
import ImageIO
import UniformTypeIdentifiers
import Vision

/// Photos and videos shared in the companion chat become text. Only the text is ever saved:
/// no image data, thumbnails or frames touch the disk, and each frame is released as soon as it is read.

/// What Vision saw in one picture.
nonisolated struct VisionFacts: Sendable {
    var labels: [String] = []
    var text: [String] = []
    var faces = 0
    var people = 0
    var colors: [String] = []

    /// Compact notes, used as grounding for the model and as the fallback description.
    var line: String {
        var parts: [String] = []
        if !labels.isEmpty { parts.append(labels.prefix(6).joined(separator: ", ")) }
        let humans = max(faces, people)
        if humans > 0 { parts.append(humans == 1 ? "1 person" : "\(humans) people") }
        if !text.isEmpty { parts.append("text: " + text.prefix(4).map { "\"\($0)\"" }.joined(separator: " ")) }
        if !colors.isEmpty { parts.append("colors " + colors.joined(separator: ", ")) }
        return parts.isEmpty ? "nothing clear" : parts.joined(separator: "; ")
    }

    /// Plain sentence when no language model is available.
    var sentence: String {
        var s = labels.isEmpty ? "A picture" : "A picture of " + labels.prefix(4).joined(separator: ", ")
        let humans = max(faces, people)
        if humans > 0 { s += humans == 1 ? " with one person" : " with \(humans) people" }
        if !colors.isEmpty { s += ", mostly " + colors.joined(separator: " and ") }
        s += "."
        if !text.isEmpty { s += " Text in it reads " + text.prefix(3).map { "\"\($0)\"" }.joined(separator: ", ") + "." }
        return s
    }

    /// Near-identical frames: same people count, same text, mostly the same labels.
    func similar(to other: VisionFacts) -> Bool {
        guard max(faces, people) == max(other.faces, other.people), text == other.text else { return false }
        let a = Set(labels.prefix(6)), b = Set(other.labels.prefix(6))
        if a.isEmpty && b.isEmpty { return colors == other.colors }
        return Double(a.intersection(b).count) / Double(max(1, a.union(b).count)) >= 0.6
    }
}

nonisolated enum VisionLook {
    @concurrent
    static func facts(_ image: CGImage) async -> VisionFacts {
        var f = VisionFacts()
        do {
            let obs = try await ClassifyImageRequest().perform(on: image)
            f.labels = obs.filter { $0.confidence >= 0.3 }
                .sorted { $0.confidence > $1.confidence }
                .prefix(8)
                .map { $0.identifier.replacingOccurrences(of: "_", with: " ") }
        } catch {
            MediaLog.write("Vision classify unavailable: \(error)")
        }
        var reader = RecognizeTextRequest()
        reader.recognitionLevel = .accurate
        // Vision runs on this iPhone; the shield refuses any photo-text read that isn't on-device.
        let onDevice = await InlyShield.photoTextAllowed(onDevice: true)
        if onDevice, let obs = try? await reader.perform(on: image) {
            f.text = obs.compactMap { $0.topCandidates(1).first?.string }
                .map { String($0.trimmingCharacters(in: .whitespacesAndNewlines).prefix(60)) }
                .filter { !$0.isEmpty }
                .prefix(6).map { $0 }
        }
        f.faces = (try? await DetectFaceRectanglesRequest().perform(on: image).count) ?? 0
        f.people = (try? await DetectHumanRectanglesRequest().perform(on: image).count) ?? 0
        f.colors = dominantColors(image)
        return f
    }

    /// Top named colors from a 16×16 shrink of the picture.
    static func dominantColors(_ image: CGImage) -> [String] {
        let side = 16
        var px = [UInt8](repeating: 0, count: side * side * 4)
        let drawn: Bool = px.withUnsafeMutableBytes { buf in
            guard let ctx = CGContext(data: buf.baseAddress, width: side, height: side, bitsPerComponent: 8,
                                      bytesPerRow: side * 4, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.interpolationQuality = .low
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn else { return [] }
        var counts: [String: Int] = [:]
        for i in stride(from: 0, to: px.count, by: 4) {
            counts[name(Double(px[i]) / 255, Double(px[i + 1]) / 255, Double(px[i + 2]) / 255), default: 0] += 1
        }
        let total = side * side
        return counts.filter { Double($0.value) / Double(total) >= 0.12 }
            .sorted { $0.value > $1.value }
            .prefix(3).map(\.key)
    }

    private static func name(_ r: Double, _ g: Double, _ b: Double) -> String {
        let mx = max(r, g, b), mn = min(r, g, b), d = mx - mn
        let sat = mx == 0 ? 0 : d / mx
        if mx < 0.18 { return "black" }
        if sat < 0.16 { return mx > 0.85 ? "white" : "grey" }
        var h: Double
        if mx == r { h = (g - b) / d } else if mx == g { h = (b - r) / d + 2 } else { h = (r - g) / d + 4 }
        h *= 60
        if h < 0 { h += 360 }
        switch h {
        case ..<15, 345...: return "red"
        case ..<45: return mx < 0.6 ? "brown" : "orange"
        case ..<70: return "yellow"
        case ..<170: return "green"
        case ..<200: return "teal"
        case ..<255: return "blue"
        case ..<290: return "purple"
        default: return "pink"
        }
    }
}

/// A picked video, copied to a temporary file so AVFoundation can read it. Deleted right after.
nonisolated struct PickedMovie: Transferable {
    let url: URL
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { SentTransferredFile($0.url) } importing: { received in
            let ext = received.file.pathExtension.isEmpty ? "mov" : received.file.pathExtension
            let dest = FileManager.default.temporaryDirectory.appending(path: "inly-media-\(UUID().uuidString).\(ext)")
            try FileManager.default.copyItem(at: received.file, to: dest)
            return PickedMovie(url: dest)
        }
    }
}

nonisolated enum MediaPath: String, Sendable {
    case modelImage = "Foundation Models image input (with Vision notes)"
    case visionText = "Vision notes, written up by Foundation Models"
    case visionOnly = "Vision notes only (model unavailable)"
}

nonisolated struct MediaResult: Sendable {
    var marker: String
    var description: String
    var path: MediaPath
    var isVideo: Bool
}

nonisolated enum MediaError: LocalizedError {
    case tooLong(TimeInterval)
    case unreadable
    case noFrames

    var errorDescription: String? {
        switch self {
        case .tooLong(let s):
            return "That video runs \(MediaDescriber.clock(s)). Inly can look at videos up to 120 minutes, so try a shorter clip."
        case .unreadable:
            return "Inly couldn't open that file. Try another photo or video."
        case .noFrames:
            return "Inly couldn't read any frames from that video. Try another clip."
        }
    }
}

enum MediaDescriber {
    /// Longest video Inly will watch.
    static let maxVideoSeconds: TimeInterval = 120 * 60
    /// Frames are spread over the whole video and capped here.
    static let maxFrames = 90
    /// Frames that also get a model-written caption (scene changes only).
    static let maxCaptionedFrames = 12

    private static var model: SystemLanguageModel { .default }

    private static var modelReady: Bool {
        if case .available = model.availability { return true }
        return false
    }

    /// True when Apple's on-device model can take the picture itself.
    static var canSee: Bool { modelReady && model.capabilities.contains(.vision) }

    private static let describer = """
    You describe pictures for a private companion app. Be concrete and efficient: the main subject, the setting, \
    any people and what they are doing, readable text, colors and mood. Plain sentences, no lists, no emoji. \
    Never guess who a person is. Do not invent details you cannot see.
    """

    // MARK: Photo

    /// Decodes and shrinks to at most 1024 px. The original data is not kept.
    nonisolated static func downsample(_ data: Data, maxPixel: Int = 1024) -> CGImage? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        return CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary)
    }

    static func describePhoto(_ image: CGImage) async throws -> MediaResult {
        let facts = await VisionLook.facts(image)
        try Task.checkCancellation()
        MediaLog.write("photo vision notes: \(facts.line)")
        let (text, path) = await caption(image, facts: facts, ask: "Describe this picture in one to three sentences.", tokens: 170)
        return MediaResult(marker: "📷 Photo", description: text, path: path, isVideo: false)
    }

    /// Model with the image when it can see; otherwise the model writes from Vision's notes; otherwise the notes.
    private static func caption(_ image: CGImage, facts: VisionFacts, ask: String, tokens: Int) async -> (String, MediaPath) {
        let options = GenerationOptions(temperature: 0.2, maximumResponseTokens: tokens)
        if canSee {
            do {
                let session = LanguageModelSession(model: model, instructions: describer)
                let notes = facts.line
                let response = try await session.respond(options: options) {
                    "\(ask) Notes from an image scanner, which may help: \(notes)."
                    Attachment(image)
                }
                let out = response.content.trimmingCharacters(in: .whitespacesAndNewlines)
                if !out.isEmpty { return (out, .modelImage) }
            } catch {
                MediaLog.write("image input failed, falling back to Vision: \(error)")
            }
        }
        if modelReady, !Task.isCancelled {
            do {
                let session = LanguageModelSession(model: model, instructions: describer)
                let prompt = "\(ask) You cannot see it, so write only from these scanner notes, and say nothing the notes do not support: \(facts.line)."
                let out = try await session.respond(to: prompt, options: options).content.trimmingCharacters(in: .whitespacesAndNewlines)
                if !out.isEmpty { return (out, .visionText) }
            } catch {
                MediaLog.write("text write-up failed: \(error)")
            }
        }
        return (facts.sentence, .visionOnly)
    }

    // MARK: Video

    /// Evenly spaced sample times over the whole video: about one every 2 s for short clips,
    /// wider for long ones so the total stays at or under `maxFrames`.
    nonisolated static func sampleTimes(duration: TimeInterval, maxFrames: Int = 90) -> [TimeInterval] {
        guard duration > 0 else { return [] }
        if duration < 2 { return [duration / 2] }
        let interval = max(2, duration / Double(maxFrames))
        let count = min(maxFrames, Int((duration / interval).rounded(.up)))
        return (0..<count).map { min(duration - 0.05, (Double($0) + 0.5) * interval) }
    }

    static func describeVideo(_ url: URL, progress: @escaping (Double, String) -> Void) async throws -> MediaResult {
        let asset = AVURLAsset(url: url)
        let duration = try await asset.load(.duration).seconds
        guard duration.isFinite, duration > 0 else { throw MediaError.unreadable }
        guard duration <= maxVideoSeconds else { throw MediaError.tooLong(duration) }

        let times = sampleTimes(duration: duration, maxFrames: maxFrames)
        let interval = times.count > 1 ? times[1] - times[0] : duration
        MediaLog.write("video \(clock(duration)), \(times.count) frames, every \(String(format: "%.1f", interval)) s")
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 640, height: 640)
        let tolerance = CMTime(seconds: interval / 2, preferredTimescale: 600)
        generator.requestedTimeToleranceBefore = tolerance
        generator.requestedTimeToleranceAfter = tolerance

        var timeline: [String] = []
        var last: VisionFacts?
        var done = 0
        var captioned = 0
        var path: MediaPath = .visionOnly
        let requested = times.map { CMTime(seconds: $0, preferredTimescale: 600) }
        for await result in generator.images(for: requested) {
            try Task.checkCancellation()
            done += 1
            progress(0.88 * Double(done) / Double(times.count), "Watching your video… \(done) of \(times.count)")
            // Each frame lives only inside this iteration.
            guard let image = try? result.image else { continue }
            let at = ((try? result.actualTime) ?? result.requestedTime).seconds
            let facts = await VisionLook.facts(image)
            if let last, facts.similar(to: last) { continue }
            last = facts
            var note = facts.line
            if captioned < maxCaptionedFrames, modelReady {
                let (line, used) = await caption(image, facts: facts, ask: "Describe this video frame in one short sentence.", tokens: 60)
                if used != .visionOnly {
                    note = line
                    path = used
                    captioned += 1
                }
            }
            timeline.append("\(clock(at)) \(note)")
        }
        try Task.checkCancellation()
        guard !timeline.isEmpty else { throw MediaError.noFrames }
        MediaLog.write("video timeline after dedupe (\(timeline.count) of \(done) frames):\n" + timeline.joined(separator: "\n"))

        progress(0.92, "Putting it together…")
        let summary = await condense(timeline, duration: duration)
        if summary.1 { path = path == .visionOnly ? .visionText : path }
        return MediaResult(marker: "🎞 Video, \(clock(duration))", description: summary.0, path: path, isVideo: true)
    }

    /// One timeline-style summary of the whole video.
    private static func condense(_ timeline: [String], duration: TimeInterval) async -> (String, Bool) {
        var lines = timeline
        // Keep the prompt small: thin the notes evenly if there are many.
        while lines.joined(separator: "\n").count > 3500, lines.count > 8 {
            lines = lines.enumerated().filter { $0.offset % 2 == 0 }.map(\.element)
        }
        if modelReady {
            do {
                let session = LanguageModelSession(
                    model: model,
                    instructions: "You turn timestamped notes about the frames of one video into a short timeline summary. Write 2 to 6 lines, each starting with a timestamp like 0:12 and then what happens. End with one plain sentence about the whole video. No emoji, no headings. Use only what the notes say."
                )
                let prompt = "The video is \(clock(duration)) long. Frame notes:\n" + lines.joined(separator: "\n") + "\n\nWrite the timeline summary."
                let out = try await session.respond(to: prompt, options: GenerationOptions(temperature: 0.2, maximumResponseTokens: 260))
                    .content.trimmingCharacters(in: .whitespacesAndNewlines)
                let tidy = out.components(separatedBy: .newlines)
                    .map { $0.trimmingCharacters(in: .whitespaces) }
                    .filter { !$0.isEmpty }
                    .joined(separator: "\n")
                if !tidy.isEmpty { return (tidy, true) }
            } catch {
                MediaLog.write("condense failed: \(error)")
            }
        }
        let step = max(1, lines.count / 6)
        return (lines.enumerated().filter { $0.offset % step == 0 }.prefix(6).map(\.element).joined(separator: "\n"), false)
    }

    nonisolated static func clock(_ seconds: TimeInterval) -> String {
        let s = Int(seconds.rounded())
        let h = s / 3600, m = (s % 3600) / 60, sec = s % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%d:%02d", m, sec)
    }
}

/// Debug builds only: text log of what the describer produced (no image data).
nonisolated enum MediaLog {
    static var url: URL { FileManager.default.temporaryDirectory.appending(path: "inly-media-debug.log") }

    static func write(_ line: String) {
        #if DEBUG
        print("[InlyMedia] " + line)
        let entry = "[\(Date.now.formatted(.iso8601))] \(line)\n"
        if let handle = try? FileHandle(forWritingTo: url) {
            handle.seekToEndOfFile()
            handle.write(Data(entry.utf8))
            try? handle.close()
        } else {
            try? Data(entry.utf8).write(to: url)
        }
        #endif
    }
}
