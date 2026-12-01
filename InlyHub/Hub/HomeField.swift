// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// whole-hub home (Ry, 29 Nov 2026: "Build Home 3, point field" + "mixture of 1" + the LUV mark from 2 and 3): the
// shipping Home, LUV and H3r pages. #000000 with a slow point field; Home leads with direction 1's full-bleed
// colonnade still and "LUV · The first look.", then the InlyLogo master (additive, never redrawn) and the LUV / H3r
// rows. LUV: the large LogoLUVv2 on top, then the stair-train hero edge to edge (never cropped). H3r: its real empty
// state over the field. Content only: no buttons, every action lives in the nav. Real content only: LUV's own copy
// and concept images (each keeps LUV's CONCEPT chip, LuvLookbook.label), H3r has no live title so it says so.
// Public only; Admin keeps its own pages.

#if !INLY_ADMIN
import SwiftUI
import Combine

// MARK: - Point field

/// A slow drifting field of points. Cheap by design: ≤ 30 fps, 420 dots in one Canvas pass, and it stops drawing
/// frames (a static field) when the app isn't active, the page is offscreen, Low Power Mode is on, or Reduce Motion
/// is on.
struct InlyPointField: View {
    var count = 420
    /// Overall strength; Home lowers it over the photograph.
    var strength: Double = 1
    /// Fixed seed so the field is the same constellation every launch.
    var seed: UInt64 = 0x1A7E
    static let maxFPS: Double = HubNavPolicy.pointFieldMaxFPS

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var onScreen = false
    @State private var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled

    private var animating: Bool {
        HubNavPolicy.pointFieldAnimates(onScreen: onScreen, active: scenePhase == .active, lowPower: lowPower, reduceMotion: reduceMotion)
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / Self.maxFPS, paused: !animating)) { tl in
            let t = animating ? tl.date.timeIntervalSinceReferenceDate : 0
            Canvas(rendersAsynchronously: true) { ctx, size in
                var s = seed
                func rnd() -> Double {
                    s = s &* 6364136223846793005 &+ 1442695040888963407
                    return Double(s >> 33) / Double(1 << 31)
                }
                for _ in 0..<count {
                    let x = rnd(), y = rnd(), z = rnd(), ph = rnd() * 6.283
                    let dx = sin(t * 0.05 + ph) * 6 * z
                    let dy = cos(t * 0.04 + ph) * 4 * z
                    let r = 0.5 + z * 1.1
                    let p = CGPoint(x: x * size.width + dx, y: y * size.height + dy)
                    ctx.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r)),
                             with: .color(.white.opacity((0.12 + z * 0.4) * strength)))
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear { onScreen = true }
        .onDisappear { onScreen = false }
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)) { _ in
            lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        }
    }
}

// MARK: - Shared bits

/// LUV's own honest lines (no price, no date, no "buy").
enum InlyHomeCopy {
    static let heroCaption = "LUV · \(LuvLookbook.lookbookLine)"   // "LUV · The first look."
    static let luvLine = "Looks, page by page"                      // TabHoldMenu.luvDetail(.b)
    static var herLine: String { H3rCopy.emptyA11y }                // "Nothing on H3r yet."
}

private struct HomeRow: View {
    var name: String
    var line: String
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(name).font(.inly(22, weight: .semibold)).foregroundStyle(HubTheme.fg)
            Text(line).font(.inly(15)).foregroundStyle(HubTheme.fg.opacity(0.6))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 14)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Home

/// Home: the colonnade still full-bleed at the top under a drifting field, the caption, the master mark, the rows.
struct InlyHomeFieldPage: View {
    private let still = LuvLook.campaignColonnade
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            let heroH = geo.size.height * 0.62 + geo.safeAreaInsets.top
            ZStack(alignment: .top) {
                Inly.Color.pfpBlack
                // Full width, top-anchored; the 9:16 frame is only faded at its foot into #000000, never re-coloured.
                Image(still.asset)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(CGFloat(still.aspect), contentMode: .fill)
                    .frame(width: geo.size.width, height: heroH, alignment: .top)
                    .clipped()
                    .overlay {
                        LinearGradient(stops: [.init(color: .clear, location: 0.55),
                                               .init(color: Inly.Color.pfpBlack.opacity(0.85), location: 0.86),
                                               .init(color: Inly.Color.pfpBlack, location: 1)],
                                       startPoint: .top, endPoint: .bottom)
                    }
                    .overlay(alignment: .topLeading) {
                        LuvConceptChip().padding(.leading, 16).padding(.top, geo.safeAreaInsets.top + 10)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(still.spokenDescription)
                    .accessibilityAddTraits(.isImage)
                InlyPointField(strength: 0.85)

                VStack(spacing: 0) {
                    Spacer(minLength: 0)
                    Text(InlyHomeCopy.heroCaption)
                        .font(.inly(15))
                        .foregroundStyle(HubTheme.fg.opacity(0.82))
                    InlyAppLogo()
                        .blendMode(.plusLighter)
                        .frame(width: 88, height: 88)
                        .padding(.top, 22)
                        .accessibilityLabel("Inly")
                    VStack(spacing: 0) {
                        HomeRow(name: "LUV", line: InlyHomeCopy.luvLine)
                        Rectangle().fill(Inly.Color.hairline).frame(height: Inly.Color.hairlineWidth)
                        HomeRow(name: "H3r", line: InlyHomeCopy.herLine)
                    }
                    .padding(.horizontal, 28)
                    .padding(.top, 18)
                    Color.clear.frame(height: HubTheme.dockClearance + 12)
                }
                .padding(.bottom, geo.safeAreaInsets.bottom)
                .opacity(shown ? 1 : 0)
            }
            .ignoresSafeArea()
        }
        .onAppear { withAnimation(reduceMotion ? nil : HubTheme.ease) { shown = true } }
    }
}

// MARK: - LUV

/// LUV (no room picked): the large LogoLUVv2 on top, the stair-train hero edge to edge and whole, the line.
struct InlyLuvFieldPage: View {
    private let hero = LuvLookbook.hero
    var body: some View {
        ZStack {
            Inly.Color.pfpBlack.ignoresSafeArea()
            InlyPointField().ignoresSafeArea()
            VStack(spacing: 0) {
                Image("LogoLUVv2")
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .frame(width: 150)
                    .padding(.top, 36)
                    .accessibilityLabel("LUV")
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 24)
                // Full-bleed width, never cropped (the photograph carries the #690008).
                LuvConceptFrame(look: hero)
                Text(LuvLookbook.lookbookLine)
                    .font(.inly(15))
                    .foregroundStyle(HubTheme.fg.opacity(0.75))
                    .padding(.top, 16)
                Spacer(minLength: 0)
                Color.clear.frame(height: HubTheme.dockClearance)
            }
        }
    }
}

// MARK: - H3r

/// The field behind H3r's own pages (title screen or its calm empty state).
struct InlyHerFieldBackdrop: View {
    var body: some View {
        ZStack {
            Inly.Color.pfpBlack
            InlyPointField()
        }
        .ignoresSafeArea()
    }
}

#if DEBUG
#Preview("Home · point field + still", traits: .fixedLayout(width: 402, height: 874)) { InlyHomeFieldPage() }
#Preview("LUV · point field", traits: .fixedLayout(width: 402, height: 874)) { InlyLuvFieldPage() }
#Preview("H3r · point field", traits: .fixedLayout(width: 402, height: 874)) {
    ZStack { InlyHerFieldBackdrop(); H3rEmptyState() }
}
#endif
#endif
