// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Ry, 1 Dec 2026: "anywhere there's plain-text for LUV, H3r, not in settings or privacy policy, it gets replaced with
// the new logos." Public InlyHub only (Admin never compiles the SwiftUI half). Settings and the privacy policy keep
// the words as text; iOS-drawn pop-ups (Face ID, passkey, permissions, Siri) can only show text and keep it too.
//
// The logos are the shipped imagesets LogoLUVv2 and LogoH3rv2 (2048 px RGBA, pure #690008). They are only scaled
// (and, inside a sentence, trimmed of their empty margin): never redrawn, recoloured, tinted or given white.
// The word stays as the VoiceOver label, so a screen reader still says "LUV" and "H3r".

import Foundation

/// A brand word that has a logo.
nonisolated enum InlyBrandWord: String, Sendable, Equatable, CaseIterable {
    case luv = "LUV"
    case h3r = "H3r"

    var asset: String {
        switch self {
        case .luv: "LogoLUVv2"
        case .h3r: "LogoH3rv2"
        }
    }

    /// The visible mark's box inside the 2048 px square canvas (measured from the shipped PNGs: alpha bounding box).
    /// x, y, width, height in pixels.
    var visibleBox: (x: Double, y: Double, w: Double, h: Double) {
        switch self {
        case .luv: (158, 493, 1730, 1063)
        case .h3r: (156, 241, 1735, 1562)
        }
    }
    static let canvas: Double = 2048

    /// Visible width / height.
    var aspect: Double { visibleBox.w / visibleBox.h }
    /// Share of the square canvas the visible mark's height takes.
    var heightFraction: Double { visibleBox.h / Self.canvas }
    var widthFraction: Double { visibleBox.w / Self.canvas }

    /// The mark's height beside text: the font's cap height (Inter Tight's is 0.72 em), so the logo stands where the
    /// capital letters stood.
    static func markHeight(forFontSize size: Double) -> Double { size * 0.72 }
}

nonisolated enum InlyBrandSegment: Sendable, Equatable {
    case text(String)
    case word(InlyBrandWord)
}

nonisolated enum InlyBrandWords {
    /// Splits a sentence into plain runs and whole-word LUV / H3r (so "LUV's" is LUV + "'s", "Luvable" is untouched).
    static func split(_ s: String) -> [InlyBrandSegment] {
        let chars = Array(s)
        var out: [InlyBrandSegment] = []
        var run = ""
        var i = 0
        func isWordChar(_ c: Character) -> Bool { c.isLetter || c.isNumber || c == "_" }
        while i < chars.count {
            var matched: InlyBrandWord?
            for w in InlyBrandWord.allCases {
                let n = Array(w.rawValue)
                guard i + n.count <= chars.count, Array(chars[i..<(i + n.count)]) == n else { continue }
                let before = i > 0 ? chars[i - 1] : nil
                let after = i + n.count < chars.count ? chars[i + n.count] : nil
                if let b = before, isWordChar(b) { continue }
                if let a = after, isWordChar(a) { continue }
                matched = w
                break
            }
            if let w = matched {
                if !run.isEmpty { out.append(.text(run)); run = "" }
                out.append(.word(w))
                i += w.rawValue.count
            } else {
                run.append(chars[i])
                i += 1
            }
        }
        if !run.isEmpty { out.append(.text(run)) }
        return out
    }

    static func containsBrand(_ s: String) -> Bool {
        split(s).contains { if case .word = $0 { return true } else { return false } }
    }

    /// The word when the whole string is exactly one brand word (a title or a row name).
    static func solo(_ s: String) -> InlyBrandWord? {
        let parts = split(s.trimmingCharacters(in: .whitespaces))
        if parts.count == 1, case .word(let w) = parts[0] { return w }
        return nil
    }
}

#if !INLY_ADMIN && canImport(SwiftUI) && canImport(UIKit)
import SwiftUI
import UIKit

/// A brand logo standing alone, sized so its visible height is `capHeight`. The shipped asset, `.resizable().scaledToFit()`,
/// in a square the size that makes the mark that tall; the layout box is then trimmed to the mark itself.
struct InlyBrandMark: View {
    var word: InlyBrandWord
    /// Visible height of the mark, in points.
    var capHeight: CGFloat

    var body: some View {
        let side = capHeight / word.heightFraction
        Image(word.asset)
            .resizable()
            .interpolation(.high)
            .scaledToFit()
            .frame(width: side, height: side)
            .frame(width: side * word.widthFraction, height: capHeight)
            .accessibilityLabel(word.rawValue)
    }
}

/// The logo as an inline picture for a sentence: the shipped asset scaled to the cap height and trimmed of its empty
/// margin (pixels are untouched, only resampled). Cached per word and size.
@MainActor
enum InlyBrandInline {
    private static var cache: [String: UIImage] = [:]

    static func image(_ word: InlyBrandWord, height: CGFloat) -> UIImage? {
        let key = "\(word.rawValue)@\(Int((height * 100).rounded()))"
        if let hit = cache[key] { return hit }
        guard let src = UIImage(named: word.asset) else { return nil }
        let box = word.visibleBox
        let k = Double(height) / box.h
        let size = CGSize(width: box.w * k, height: Double(height))
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 3
        fmt.opaque = false
        let img = UIGraphicsImageRenderer(size: size, format: fmt).image { ctx in
            ctx.cgContext.interpolationQuality = .high
            let full = InlyBrandWord.canvas * k
            src.draw(in: CGRect(x: -box.x * k, y: -box.y * k, width: full, height: full))
        }
        cache[key] = img
        return img
    }
}

enum InlyBrand {
    /// A `Text` that carries the logos inline where the words LUV / H3r stood. Modifiers chain as on any Text; the
    /// caller sets the font and colour (the logos ignore colour). Falls back to the plain words if an asset is missing.
    @MainActor
    static func text(_ s: String, size: CGFloat) -> Text {
        var acc = Text(verbatim: "")
        for seg in InlyBrandWords.split(s) {
            switch seg {
            case .text(let t):
                acc = Text("\(acc)\(Text(verbatim: t))")
            case .word(let w):
                if let ui = InlyBrandInline.image(w, height: CGFloat(InlyBrandWord.markHeight(forFontSize: Double(size)))) {
                    acc = Text("\(acc)\(Text(Image(uiImage: ui).renderingMode(.original)))")
                } else {
                    acc = Text("\(acc)\(Text(verbatim: w.rawValue))")
                }
            }
        }
        return acc
    }
}

/// Sentence or title with the brand words as logos. A lone brand word becomes the standalone mark. VoiceOver reads
/// the original words.
struct InlyBrandText: View {
    var text: String
    var size: CGFloat
    var weight: Font.Weight = .regular
    var color: Color = .white

    init(_ text: String, size: CGFloat, weight: Font.Weight = .regular, color: Color = .white) {
        self.text = text; self.size = size; self.weight = weight; self.color = color
    }

    var body: some View {
        if let word = InlyBrandWords.solo(text) {
            InlyBrandMark(word: word, capHeight: CGFloat(InlyBrandWord.markHeight(forFontSize: Double(size))))
        } else {
            InlyBrand.text(text, size: size)
                .font(.inly(size, weight: weight))
                .foregroundStyle(color)
                .accessibilityLabel(text)
        }
    }
}
#endif
