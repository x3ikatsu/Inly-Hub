// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).

import UIKit

/// Shared profile-photo prep: normalize orientation, cap the longest pixel side
/// at 1024, and re-encode as JPEG so EXIF/GPS never lands on disk.
enum InlyProfilePhotoScaling {
    static let maxPixelSide: CGFloat = 1024
    static let jpegQuality: CGFloat = 0.9

    /// Normalize orientation and cap the longest pixel side at `maxPixelSide`,
    /// preserving aspect ratio. Uses a 1.0-scale opaque renderer so a 48 MP
    /// photo doesn't bloat disk or RAM, while staying crisp on @3x Retina.
    static func prepared(_ image: UIImage) -> UIImage {
        let pixelWidth = max(image.size.width * image.scale, 1)
        let pixelHeight = max(image.size.height * image.scale, 1)
        let longest = max(pixelWidth, pixelHeight)
        let needsDownscale = longest > maxPixelSide
        let needsOrientation = image.imageOrientation != .up
        if !needsDownscale && !needsOrientation {
            return image
        }
        let factor = needsDownscale ? (maxPixelSide / longest) : 1
        let newSize = CGSize(
            width: max((pixelWidth * factor).rounded(.towardZero), 1),
            height: max((pixelHeight * factor).rounded(.towardZero), 1)
        )
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true
        return UIGraphicsImageRenderer(size: newSize, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: newSize))
        }
    }

    /// JPEG bytes for a photo that has already been through `prepared(_:)`.
    /// UIKit's `jpegData` writes a tiny technical EXIF segment (dimensions /
    /// color space); this strips APP1 (EXIF/XMP), APP13 (IPTC), and COM so
    /// camera EXIF, GPS, and comments cannot survive the re-encode.
    static func jpegData(fromPrepared image: UIImage) -> Data? {
        guard let data = image.jpegData(compressionQuality: jpegQuality) else { return nil }
        return strippingMetadata(from: data)
    }

    static func strippingMetadata(from jpeg: Data) -> Data {
        let bytes = [UInt8](jpeg)
        guard bytes.count > 4, bytes[0] == 0xFF, bytes[1] == 0xD8 else { return jpeg }
        var out: [UInt8] = [0xFF, 0xD8]
        var i = 2
        while i + 1 < bytes.count {
            if bytes[i] != 0xFF {
                out.append(contentsOf: bytes[i...])
                break
            }
            while i + 1 < bytes.count, bytes[i] == 0xFF, bytes[i + 1] == 0xFF {
                i += 1
            }
            guard i + 1 < bytes.count else { break }
            let marker = bytes[i + 1]
            if marker == 0xDA || marker == 0xD9 {
                // Start of scan or end of image: remainder is image data.
                out.append(contentsOf: bytes[i...])
                break
            }
            if (marker >= 0xD0 && marker <= 0xD7) || marker == 0x01 {
                out.append(contentsOf: [0xFF, marker])
                i += 2
                continue
            }
            guard i + 3 < bytes.count else { break }
            let length = Int(bytes[i + 2]) << 8 | Int(bytes[i + 3])
            let end = i + 2 + length
            guard length >= 2, end <= bytes.count else { break }
            let strip = marker == 0xE1 || marker == 0xED || marker == 0xFE
            if !strip {
                out.append(contentsOf: bytes[i..<end])
            }
            i = end
        }
        return Data(out)
    }
}

/// Holds a pending profile-photo change so disk and the parent binding stay
/// untouched until the user taps Save. Cancel just discards this value.
enum ProfilePhotoDraft {
    case unchanged
    case image(UIImage)
    case removed

    static func picking(_ image: UIImage) -> ProfilePhotoDraft {
        .image(InlyProfilePhotoScaling.prepared(image))
    }

    func displayed(current: UIImage?) -> UIImage? {
        switch self {
        case .unchanged: return current
        case .image(let img): return img
        case .removed: return nil
        }
    }

    /// Result of tapping Save. `leaveUnchanged` means the parent photo and
    /// the file on disk must not be touched.
    enum Commit {
        case leaveUnchanged
        case set(UIImage?)
    }

    func commit(save: (UIImage) -> UIImage?, clear: () -> Void) -> Commit {
        switch self {
        case .unchanged:
            return .leaveUnchanged
        case .image(let img):
            return .set(save(img) ?? img)
        case .removed:
            clear()
            return .set(nil)
        }
    }
}
