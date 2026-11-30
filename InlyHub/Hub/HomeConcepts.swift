// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// whole-hub home-concepts (Ry, 29 Nov 2026): three CONCEPT directions for Home, each carried through to LUV and H3r,
// so Ry picks a system rather than one screen. DEBUG previews only: nothing here is wired into the shipping app and the
// default Home is unchanged until Ry picks. Real content only: LUV's shipped lookbook (every image labelled CONCEPT)
// and its real copy; H3r has no live title (H3rCatalog.current is nil), so H3r shows its real empty state. Zoey's chat
// is hidden in public until her model is live, so it is left out. No daily cards (the lists are being replaced).
// Assets: InlyLogo (768 px master, as-is, additive), LuvMark, HerMark, LuvTab, HerTab, LuvLook07/08/09 only.
#if DEBUG && !INLY_ADMIN
import SwiftUI

enum HomeConceptDirection: String, CaseIterable, Identifiable {
    case cinematic = "1 · Cinematic still"
    case index = "2 · Quiet index"
    case field = "3 · Point field"
    var id: String { rawValue }
}

enum HomeConceptPage { case home, luv, her }

/// The A nav drawn statically for the boards (rest state): #000000 pill, 0.5 pt hairline, solid #000000 bubble with a
/// hairline behind the active item. Same metrics as InlyMiniTabBar.NavGlass; the shipping bar is the real one.
struct HomeConceptNav: View {
    var page: HomeConceptPage
    private let pitch: CGFloat = 56
    var body: some View {
        HStack(spacing: 0) {
            slot(.luv) { Image("LuvTab").renderingMode(.template).resizable().scaledToFit() }
            slot(.home) { InlyAppLogo().blendMode(.plusLighter) }
            slot(.her) { Image("HerTab").renderingMode(.template).resizable().scaledToFit() }
        }
        .padding(.horizontal, 5)
        .frame(height: 54)
        .background(Capsule().fill(Inly.Color.pfpBlack))
        .overlay(Capsule().strokeBorder(Inly.Color.hairline, lineWidth: Inly.Color.hairlineWidth))
    }
    private func slot<V: View>(_ p: HomeConceptPage, @ViewBuilder _ icon: () -> V) -> some View {
        ZStack {
            if p == page {
                Capsule().fill(Inly.Color.pfpBlack).frame(width: 50, height: 44)
                    .overlay(Capsule().strokeBorder(Inly.Color.bubbleHairline, lineWidth: Inly.Color.hairlineWidth))
            }
            icon().frame(width: 30, height: 24)
                .foregroundStyle(Color.white.opacity(p == page ? 1 : 0.55))
                .opacity(p == page ? 1 : 0.55)
        }
        .frame(width: pitch, height: 44)
    }
}

/// Small CONCEPT tag carried by every LUV image (LuvLookbook.label).
private struct ConceptTag: View {
    var body: some View {
        Text(LuvLookbook.label).font(.inly(10, weight: .medium)).tracking(1.6)
            .foregroundStyle(.white.opacity(0.7))
    }
}

/// Slow drifting points (direction 3). Deterministic positions, one slow sine drift, honours Reduce Motion.
struct ConceptPointField: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var count = 420
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion)) { tl in
            let t = reduceMotion ? 0 : tl.date.timeIntervalSinceReferenceDate
            Canvas { ctx, size in
                var seed: UInt64 = 0x1A7E
                func rnd() -> Double { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Double(seed >> 33) / Double(1 << 31) }
                for _ in 0..<count {
                    let x = rnd(), y = rnd(), z = rnd(), ph = rnd() * 6.283
                    let dx = sin(t * 0.05 + ph) * 6 * z, dy = cos(t * 0.04 + ph) * 4 * z
                    let r = 0.5 + z * 1.1
                    let p = CGPoint(x: x * size.width + dx, y: y * size.height + dy)
                    ctx.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r)),
                             with: .color(.white.opacity(0.12 + z * 0.4)))
                }
            }
        }
        .accessibilityHidden(true)
    }
}

struct HomeConceptScreen: View {
    var direction: HomeConceptDirection
    var page: HomeConceptPage

    var body: some View {
        ZStack(alignment: .bottom) {
            Inly.Color.pfpBlack.ignoresSafeArea()
            background
            content
            HomeConceptNav(page: page).padding(.bottom, 16)
        }
        .preferredColorScheme(.dark)
    }

    @ViewBuilder private var background: some View {
        switch (direction, page) {
        case (.cinematic, .home): still(LuvLook.campaignColonnade.asset)
        case (.field, _): ConceptPointField().ignoresSafeArea()
        default: EmptyView()
        }
    }

    private func still(_ name: String) -> some View {
        Image(name).resizable().scaledToFill().ignoresSafeArea()  // 9:16 frame on a 402x874 screen: about 18% trimmed at the sides, never re-coloured
            .overlay(LinearGradient(stops: [.init(color: .clear, location: 0.45), .init(color: Inly.Color.pfpBlack.opacity(0.85), location: 0.72), .init(color: Inly.Color.pfpBlack, location: 0.84)], startPoint: .top, endPoint: .bottom).ignoresSafeArea())
            .overlay(alignment: .topTrailing) { ConceptTag().padding(.top, 62).padding(.trailing, 20) }
    }

    @ViewBuilder private var content: some View {
        switch page {
        case .home: home
        case .luv: luv
        case .her: her
        }
    }

    private var home: some View {
        VStack(spacing: 0) {
            Spacer()
            // Cinematic: the mark sits low, in the dark of the still, so its additive light reads.
            InlyAppLogo().blendMode(.plusLighter).frame(width: direction == .index ? 120 : 88, height: direction == .index ? 120 : 88)
            if direction == .cinematic {
                Text("LUV · \(LuvLookbook.lookbookLine)").font(.inly(15)).foregroundStyle(.white.opacity(0.82)).padding(.top, 16)
            } else {
                Spacer()
                VStack(alignment: .leading, spacing: 0) {
                    entry("LUV", LuvLookbook.lookbookLine, big: direction == .index)
                    Rectangle().fill(Inly.Color.hairline).frame(height: Inly.Color.hairlineWidth)
                    entry("H3r", H3rCopy.emptyA11y, big: direction == .index)
                }
                .padding(.horizontal, 28)
            }
            Color.clear.frame(height: HubTheme.dockClearance + 24)
        }
    }

    private func entry(_ name: String, _ line: String, big: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(name).font(.inly(big ? 44 : 22, weight: .semibold)).foregroundStyle(.white)
            Text(line).font(.inly(15)).foregroundStyle(.white.opacity(0.6))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, big ? 22 : 14)
    }

    private var luv: some View {
        VStack(spacing: 0) {
            if direction == .cinematic {
                // Letterboxed full width, never cropped (LuvLook.aspect): the photograph carries the #690008.
                Spacer()
                Image(LuvLookbook.hero.asset).resizable().scaledToFit()
                    .overlay(alignment: .topTrailing) { ConceptTag().padding(10) }
                Text(LuvLookbook.lookbookLine).font(.inly(15)).foregroundStyle(.white.opacity(0.82)).padding(.top, 18)
                Spacer()
            } else {
                Image("LuvMark").resizable().scaledToFit().frame(width: direction == .index ? 150 : 110).padding(.top, 84)
                Spacer(minLength: 24)
                Image(LuvLookbook.hero.asset).resizable().scaledToFit()
                    .overlay(alignment: .topTrailing) { ConceptTag().padding(10) }
                    .overlay(Rectangle().strokeBorder(Inly.Color.hairline, lineWidth: Inly.Color.hairlineWidth))
                    .padding(.horizontal, direction == .index ? 0 : 28)
                Text(LuvLookbook.lookbookLine).font(.inly(15)).foregroundStyle(.white.opacity(0.7)).padding(.top, 14)
                Spacer(minLength: 0)
            }
            Color.clear.frame(height: HubTheme.dockClearance + 24)
        }
    }

    /// H3r has no live title, so every direction shows the real empty state: the mark, and no fake title.
    private var her: some View {
        VStack(spacing: 0) {
            Spacer()
            Image("HerMark").resizable().scaledToFit().frame(width: direction == .index ? 120 : 72)
            if direction == .index {
                Text(H3rCopy.emptyA11y).font(.inly(15)).foregroundStyle(.white.opacity(0.6)).padding(.top, 18)
            }
            Spacer()
            Color.clear.frame(height: HubTheme.dockClearance)
        }
    }
}

#Preview("Concept 1 · Home", traits: .fixedLayout(width: 402, height: 874)) { HomeConceptScreen(direction: .cinematic, page: .home) }
#Preview("Concept 1 · LUV", traits: .fixedLayout(width: 402, height: 874)) { HomeConceptScreen(direction: .cinematic, page: .luv) }
#Preview("Concept 1 · H3r", traits: .fixedLayout(width: 402, height: 874)) { HomeConceptScreen(direction: .cinematic, page: .her) }
#Preview("Concept 2 · Home", traits: .fixedLayout(width: 402, height: 874)) { HomeConceptScreen(direction: .index, page: .home) }
#Preview("Concept 2 · LUV", traits: .fixedLayout(width: 402, height: 874)) { HomeConceptScreen(direction: .index, page: .luv) }
#Preview("Concept 2 · H3r", traits: .fixedLayout(width: 402, height: 874)) { HomeConceptScreen(direction: .index, page: .her) }
#Preview("Concept 3 · Home", traits: .fixedLayout(width: 402, height: 874)) { HomeConceptScreen(direction: .field, page: .home) }
#Preview("Concept 3 · LUV", traits: .fixedLayout(width: 402, height: 874)) { HomeConceptScreen(direction: .field, page: .luv) }
#Preview("Concept 3 · H3r", traits: .fixedLayout(width: 402, height: 874)) { HomeConceptScreen(direction: .field, page: .her) }
#endif
