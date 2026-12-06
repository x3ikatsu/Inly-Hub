// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).

import AVFoundation
import UIKit

/// What a shared photo or video looks like in the chat, for this moment only.
/// Held in memory on `CompanionSession`; never saved. A video keeps its temporary copy
/// only while the preview lives, and `discard()` deletes it.
struct MediaPreview {
    enum Kind {
        case photo
        case video(URL)
    }

    var kind: Kind
    /// The photo itself, or the video's poster frame. At most 1200 px on the long side.
    var image: UIImage?
    /// True when the video file is our own temp copy (the picker path) and must be deleted.
    var ownsFile: Bool

    var aspect: CGFloat {
        guard let size = image?.size, size.height > 0 else { return 16 / 9 }
        return size.width / size.height
    }

    static let maxPixel = 1200

    /// Builds the preview from what was picked. Nil if nothing could be shown.
    static func make(from source: CompanionSession.MediaSource) async -> MediaPreview? {
        switch source {
        case .photo(let data):
            guard let cg = MediaDescriber.downsample(data, maxPixel: maxPixel) else { return nil }
            return MediaPreview(kind: .photo, image: UIImage(cgImage: cg), ownsFile: false)
        case .video(let url, let temporary):
            let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: maxPixel, height: maxPixel)
            let poster = try? await generator.image(at: CMTime(seconds: 0.1, preferredTimescale: 600)).image
            return MediaPreview(kind: .video(url), image: poster.map { UIImage(cgImage: $0) }, ownsFile: temporary)
        }
    }

    /// Frees the preview. Deletes the temp video copy if this preview owns it.
    func discard() {
        if case .video(let url) = kind, ownsFile {
            try? FileManager.default.removeItem(at: url)
        }
    }

    /// Launch cleanup: temp video copies left behind if the app was killed while a preview was on screen.
    static func sweepLeftovers() {
        let tmp = FileManager.default.temporaryDirectory
        let files = (try? FileManager.default.contentsOfDirectory(at: tmp, includingPropertiesForKeys: nil)) ?? []
        for file in files where file.lastPathComponent.hasPrefix("inly-media-") && file.pathExtension != "log" {
            try? FileManager.default.removeItem(at: file)
        }
    }
}
