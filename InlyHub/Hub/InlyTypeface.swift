// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// home-fix (Ry, 29 Nov 2026): Inter Tight is Inly's one typeface outside H3r. Until now Font.inly drew SF (the system
// font) everywhere and the Daily card titles drew the system serif. The variable Inter Tight (wght 100-900, SIL Open
// Font License 1.1, InlyHub/Fonts/OFL-InterTight.txt) ships as base64 text like Aboreto and is registered with Core
// Text for this process only, once, at launch. If the file is missing, Font.custom falls back to SF and nothing breaks.

import CoreText
import Foundation

#if !INLY_ADMIN
enum InlyTypeface {
    /// Family name used with Font.custom. The variable font's weights come from `.weight(_:)` (the wght axis).
    nonisolated static let family = "Inter Tight"
    nonisolated static let file = "InterTight-VariableFont_wght"
    nonisolated(unsafe) private static var done = false

    /// Call once from InlyHubApp.init, before the first view draws.
    static func registerOnce() {
        guard !done else { return }
        done = true
        if let url = Bundle.main.url(forResource: file, withExtension: "ttf") {
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
            return
        }
        guard let url = Bundle.main.url(forResource: file + ".ttf", withExtension: "base64"),
              let text = try? Data(contentsOf: url),
              let bytes = Data(base64Encoded: text, options: .ignoreUnknownCharacters),
              let descriptors = CTFontManagerCreateFontDescriptorsFromData(bytes as CFData) as? [CTFontDescriptor],
              !descriptors.isEmpty else { return }
        CTFontManagerRegisterFontDescriptors(descriptors as CFArray, .process, true, nil)
    }
}
#endif
