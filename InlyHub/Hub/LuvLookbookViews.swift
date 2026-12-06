// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// hub-restore-nav-luv: LUV's pages with Marketing's v2 concept images (LuvLookbookCatalog.swift says which image goes
// where). Every frame is shown whole (aspect fit, never cropped, never recoloured: the photograph carries the
// #690008) and carries the CONCEPT chip. No price, no buy, no dates. Public only; Admin keeps its own LUV pages.

#if !INLY_ADMIN
import SwiftUI

/// The CONCEPT chip on every LUV image. White on black glass, so #690008 stays the only red on screen.
struct LuvConceptChip: View {
    var body: some View {
        Text(LuvLookbook.label)
            .font(.inly(10, weight: .semibold))
            .tracking(1.6)
            .foregroundStyle(HubTheme.fg)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Capsule().fill(Color.black.opacity(0.55)))
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.22), lineWidth: 0.5))
            .accessibilityHidden(true)   // the image's own label starts with "LUV concept."
    }
}

/// One concept image, whole, with its chip. `boxAspect` (width / height) letterboxes it on black inside a fixed box
/// so pages of different shapes line up; nil sizes the box to the image itself.
struct LuvConceptFrame: View {
    var look: LuvLook
    var boxAspect: Double? = nil

    var body: some View {
        ZStack {
            HubTheme.bg
            Image(look.asset)
                .resizable()
                .interpolation(.high)
                .aspectRatio(CGFloat(look.aspect), contentMode: .fit)
        }
        .aspectRatio(CGFloat(boxAspect ?? look.aspect), contentMode: .fit)
        .frame(maxWidth: .infinity)
        .overlay(alignment: .topLeading) {
            LuvConceptChip().padding(12)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(look.spokenDescription)
        .accessibilityAddTraits(.isImage)
    }
}

/// LUV's own page: one piece at a time, the stair train final.
struct LuvHeroPage: View {
    var body: some View {
        LuvConceptFrame(look: LuvLookbook.hero)
            .padding(.top, 8)
    }
}

/// Lookbook: the first look, page by page, swiped sideways. Page ticks below show where you are.
struct LuvLookbookPage: View {
    @State private var current: LuvLook? = LuvLookbook.pages.first
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Every page shares one 3:4 box (the gowns' own shape); wider and taller frames letterbox on black, uncropped.
    private static let box: Double = 3.0 / 4.0

    var body: some View {
        VStack(spacing: 14) {
            ScrollView(.horizontal) {
                LazyHStack(spacing: 0) {
                    ForEach(LuvLookbook.pages, id: \.self) { look in
                        LuvConceptFrame(look: look, boxAspect: Self.box)
                            .containerRelativeFrame(.horizontal)
                            .id(look)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging)
            .scrollIndicators(.hidden)
            .scrollPosition(id: $current)
            .aspectRatio(CGFloat(Self.box), contentMode: .fit)

            ticks
            Text(LuvLookbook.lookbookLine)
                .font(.inly(11, weight: .semibold))
                .tracking(1.8)
                .textCase(.uppercase)
                .foregroundStyle(HubTheme.fg.opacity(0.55))
        }
        .padding(.top, 8)
    }

    /// Layout only. Padded inside its own frame so the growing tick never touches the edge of its box (the dot that
    /// clipped in Ry's video).
    private var ticks: some View {
        HStack(spacing: 6) {
            ForEach(LuvLookbook.pages, id: \.self) { look in
                Capsule()
                    .fill(HubTheme.fg.opacity(look == current ? 0.9 : 0.3))
                    .frame(width: look == current ? 16 : 5, height: 5)
            }
        }
        .animation(reduceMotion ? nil : HubTheme.ease, value: current)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Page \((LuvLookbook.pages.firstIndex(where: { $0 == current }) ?? 0) + 1) of \(LuvLookbook.pages.count)")
    }
}

/// Drops: one concept piece and a plain line that nothing is out.
struct LuvDropsPage: View {
    var body: some View {
        VStack(spacing: 18) {
            LuvConceptFrame(look: LuvLookbook.dropsConcept)
            Text(LuvLookbook.dropsLine)
                .font(.inly(13))
                .foregroundStyle(HubTheme.fg.opacity(0.6))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20)
        }
        .padding(.top, 8)
    }
}
#endif
