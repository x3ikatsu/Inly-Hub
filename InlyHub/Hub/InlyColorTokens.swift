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

// whole-hub (Ry, 29 Nov 2026: "thats the black we use every where"): every public Hub surface is #000000. Files that
// the Admin target also compiles go through these two helpers, so Admin keeps its own look until Ry says
// "push to admin".
extension Inly.Color {
    /// true in the public app (every surface #000000), false in Admin.
    static var allBlack: Bool {
        #if INLY_ADMIN
        false
        #else
        true
        #endif
    }

    /// #000000 in the public app; `admin` in Admin.
    static func surface(admin: SwiftUI.Color) -> SwiftUI.Color {
        #if INLY_ADMIN
        admin
        #else
        pfpBlack
        #endif
    }
}

extension View {
    /// Public: a #000000 surface in `shape` with a 0.5 pt white hairline edge (no glass, no material, no grey).
    func inlyBlackSurface<S: InsettableShape>(in shape: S, edge: SwiftUI.Color = Inly.Color.hairline) -> some View {
        background(Inly.Color.pfpBlack, in: shape)
            .overlay { shape.strokeBorder(edge, lineWidth: Inly.Color.hairlineWidth) }
    }

    /// Public: `inlyBlackSurface`. Admin: whatever `admin` draws (its existing glass), unchanged.
    @ViewBuilder
    func inlyBlackSurface<S: InsettableShape, V: View>(in shape: S, admin: (Self) -> V) -> some View {
        #if INLY_ADMIN
        admin(self)
        #else
        inlyBlackSurface(in: shape)
        #endif
    }
}

// whole-hub: helpers for screens the Admin target also compiles (ProfileView and friends), so the public app gets
// Inter Tight and #000000 rows while Admin keeps its frozen look.
extension Font {
    /// Public: Inter Tight (Font.inly). Admin: `admin`, unchanged.
    static func inlyText(_ size: CGFloat, weight: Font.Weight = .regular, admin: Font) -> Font {
        #if INLY_ADMIN
        admin
        #else
        .inly(size, weight: weight)
        #endif
    }
}

extension View {
    /// Public: List/Form rows on #000000 (the system grouped row is #1C1C1E). Admin: untouched.
    @ViewBuilder
    func inlyBlackRows() -> some View {
        #if INLY_ADMIN
        self
        #else
        self.listRowBackground(Inly.Color.pfpBlack)
        #endif
    }

    /// Public: Inter Tight as the default text face below this view (Texts with no font of their own). Admin: untouched.
    @ViewBuilder
    func inlyDefaultFont(_ size: CGFloat = 17) -> some View {
        #if INLY_ADMIN
        self
        #else
        self.font(.inly(size))
        #endif
    }
}
