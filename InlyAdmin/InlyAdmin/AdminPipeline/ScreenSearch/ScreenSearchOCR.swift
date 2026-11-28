// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// 271079: read text SwiftUI drew but did not expose to UIKit. Vision, accurate, on device, off the main thread.
// Admin only. Nothing leaves this iPhone.

#if !INLY_ADMIN
#error("InlyAdmin/ code is admin-only: it must be built by the InlyAdmin target with INLY_ADMIN defined.")
#endif

import UIKit
import Vision

/// One snapshot of what is on screen, plus the scroll view it was taken from.
final class ScreenSearchFrame: @unchecked Sendable {
    let image: CGImage
    let origin: CGPoint
    let scale: CGFloat
    let scrollOffsetY: CGFloat?
    weak var scroll: UIScrollView?

    init(image: CGImage, origin: CGPoint, scale: CGFloat, scrollOffsetY: CGFloat?, scroll: UIScrollView?) {
        self.image = image
        self.origin = origin
        self.scale = scale
        self.scrollOffsetY = scrollOffsetY
        self.scroll = scroll
    }
}

struct ScreenSearchOCRLine: Sendable {
    var text: String
    var rect: CGRect
    var scrollOffsetY: CGFloat?
}

enum ScreenSearchOCR {
    /// Snapshot the current screen on the main thread. Returns nothing when there is no window.
    @MainActor
    static func capture() -> [ScreenSearchFrame] {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first else { return [] }
        var frames: [ScreenSearchFrame] = []
        for window in scene.windows where !window.isHidden && window.alpha > 0.01 && !isChrome(window) {
            let bounds = window.bounds
            guard bounds.width > 1, bounds.height > 1 else { continue }
            let format = UIGraphicsImageRendererFormat()
            format.scale = window.screen.scale
            format.opaque = false
            let image = UIGraphicsImageRenderer(bounds: bounds, format: format).image { _ in
                window.drawHierarchy(in: bounds, afterScreenUpdates: false)
            }
            guard let cg = image.cgImage else { continue }
            let scroll = foremostScroll(in: window)
            frames.append(ScreenSearchFrame(
                image: cg,
                origin: .zero,
                scale: window.screen.scale,
                scrollOffsetY: scroll?.contentOffset.y,
                scroll: scroll
            ))
        }
        return frames
    }

    /// Accurate on-device recognition. Does not touch UIKit.
    static func recognize(_ frames: [ScreenSearchFrame]) async -> [ScreenSearchOCRLine] {
        let shots = frames.map { (image: $0.image, origin: $0.origin, scale: $0.scale, offset: $0.scrollOffsetY) }
        return await Task.detached(priority: .userInitiated) {
            var lines: [ScreenSearchOCRLine] = []
            for shot in shots {
                let request = VNRecognizeTextRequest()
                request.recognitionLevel = .accurate
                request.usesLanguageCorrection = false
                let handler = VNImageRequestHandler(cgImage: shot.image, options: [:])
                guard (try? handler.perform([request])) != nil else { continue }
                let width = CGFloat(shot.image.width)
                let height = CGFloat(shot.image.height)
                let scale = max(shot.scale, 1)
                for observation in request.results ?? [] {
                    guard let text = observation.topCandidates(1).first?.string else { continue }
                    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard trimmed.count >= 2 else { continue }
                    let box = observation.boundingBox
                    let pixel = CGRect(
                        x: box.minX * width,
                        y: (1 - box.maxY) * height,
                        width: box.width * width,
                        height: box.height * height
                    )
                    let rect = CGRect(
                        x: shot.origin.x + pixel.minX / scale,
                        y: shot.origin.y + pixel.minY / scale,
                        width: pixel.width / scale,
                        height: pixel.height / scale
                    )
                    lines.append(ScreenSearchOCRLine(text: trimmed, rect: rect, scrollOffsetY: shot.offset))
                }
            }
            return lines
        }.value
    }

    @MainActor
    private static func isChrome(_ window: UIWindow) -> Bool {
        if window is ScreenSearchPassthroughWindow { return true }
        let name = NSStringFromClass(type(of: window))
        return name.contains("Keyboard") || name.contains("TextEffects") || name.contains("RemoteKeyboard")
    }

    @MainActor
    private static func foremostScroll(in root: UIView) -> UIScrollView? {
        var best: UIScrollView?
        func walk(_ view: UIView) {
            if let scroll = view as? UIScrollView, !scroll.isHidden, scroll.alpha > 0.4,
               scroll.contentSize.height > scroll.bounds.height + 40 {
                best = scroll
            }
            for sub in view.subviews { walk(sub) }
        }
        walk(root)
        return best
    }
}
