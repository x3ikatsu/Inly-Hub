// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// home-black (Ry, 29 Nov 2026): "it should be Inly's X pfp black, the home screen background". The @InlySI profile
// picture's base is pure #000000 (sampled away from the mark; the only non-zero pixels are the mark's red glow and
// JPEG noise). One token, exact sRGB 0/0/0, no gradient. Home and the nav draw nothing lighter than this: separation
// comes only from 0.5 pt white hairlines (Inly.Color.hairline) or the mark's own light.

import SwiftUI

enum Inly {
    enum Color {
        /// #000000, sRGB (0, 0, 0). The @InlySI X profile picture's black.
        static let pfpBlack = SwiftUI.Color(.sRGB, red: 0, green: 0, blue: 0, opacity: 1)
        /// Hairline edge on #000000 surfaces (cards, the nav pill): white at low opacity, always 0.5 pt.
        static let hairline = SwiftUI.Color.white.opacity(0.12)
        /// The nav A active bubble's edge: a touch brighter so the #000000 bubble reads on the #000000 pill.
        static let bubbleHairline = SwiftUI.Color.white.opacity(0.26)
        static let hairlineWidth: CGFloat = 0.5
    }
}
