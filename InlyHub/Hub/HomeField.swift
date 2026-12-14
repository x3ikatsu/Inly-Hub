// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// whole-hub home (Ry, 29 Nov 2026: "Build Home 3, point field" + "mixture of 1" + the LUV mark from 2 and 3): the
// shipping Home, LUV and H3r pages. #000000 with a slow point field; Home leads with direction 1's full-bleed
// colonnade still and "LUV · The first look.", then the InlyLogo master (source-over, never redrawn). LUV: the large LogoLUVv2 on top, then the stair-train hero edge to edge (never cropped). H3r: its real empty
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
}

// MARK: - Home

/// Temporary first-look ad on public Home. Flip `enabled` to false to take the bob
/// and the "scroll past it" hint off. The still itself stays; locked lookbook photos are not edited.
enum InlyFeedAd {
    static var enabled: Bool { HubNavPolicy.feedAdEnabled }
    static var amplitude: CGFloat { CGFloat(HubNavPolicy.feedAdAmplitude) }
    static var period: Double { HubNavPolicy.feedAdPeriod }

    static var isOn: Bool {
        #if DEBUG
        if UserDefaults.standard.object(forKey: "inlyFeedAd") != nil {
            return UserDefaults.standard.bool(forKey: "inlyFeedAd")
        }
        #endif
        return enabled
    }

    static func bobs(enabled: Bool, reduceMotion: Bool, scrolling: Bool) -> Bool {
        HubNavPolicy.feedAdBobs(enabled: enabled, reduceMotion: reduceMotion, scrolling: scrolling)
    }
}

/// Home: the colonnade still at the top under a drifting field, the caption, and the official mark.
/// The LUV / H3r preview rows and their divider are gone (Ry, 1 Dec 2026): the layout closes up under the hero.
/// Pull-to-refresh drives this same field logo (HomeMarkView): flatten, 1.6 s breath, spring back. No redraw, no sparks.
struct InlyHomeFieldPage: View {
    var pull: HomePull
    /// Opens Zoey from the Home logo. Nil in the public build (INLY_ZOEY_CHAT off), so tap refreshes instead.
    var onLogoTap: (() -> Void)? = nil
    private let still = LuvLook.campaignColonnade
    @State private var shown = false
    @State private var adOffset: CGFloat = 0
    @State private var scrolling = false
    /// 0 on the first look, 1 once the user has swiped up past it. Drives the one Inly logo's travel.
    @State private var travel: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var adOn: Bool { InlyFeedAd.isOn }
    private var adBobs: Bool { InlyFeedAd.bobs(enabled: adOn, reduceMotion: reduceMotion, scrolling: scrolling) }

    var body: some View {
        GeometryReader { geo in
            let safeTop = geo.safeAreaInsets.top
            let safeBottom = geo.safeAreaInsets.bottom
            let pageH = geo.size.height + safeTop + safeBottom
            let heroH = pageH * 0.62 + safeTop
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 0) {
                    firstLook(pageWidth: geo.size.width, pageHeight: pageH, heroH: heroH, safeTop: safeTop, safeBottom: safeBottom)
                        .accessibilityIdentifier("home.feedAd")
                    if adOn {
                        quieterHome(pageWidth: geo.size.width, pageHeight: pageH, safeTop: safeTop, safeBottom: safeBottom)
                            .frame(width: geo.size.width, height: pageH)
                            .accessibilityIdentifier("home.field")
                    }
                }
            }
            .ignoresSafeArea()
            .scrollBounceBehavior(.always)
            .scrollClipDisabled()
            // One page per swipe: the ad, then Home. The logo below follows the scroll continuously.
            .scrollTargetBehavior(.paging)
            .onScrollGeometryChange(for: CGFloat.self) { g in
                pageH > 0 ? min(max((g.contentOffset.y + g.contentInsets.top) / pageH, 0), 1) : 0
            } action: { _, t in travel = t }
            // The Inly logo is one view that travels from its low spot under the ad's caption to its place at the
            // top of Home as you swipe up: it is never faded out and in, and Zoey's voice animation lives on it.
            .overlay(alignment: .topLeading) {
                travellingMark(pageWidth: geo.size.width, pageHeight: pageH, safeTop: safeTop, safeBottom: safeBottom)
            }
            .onScrollGeometryChange(for: CGFloat.self) { geo in
                -(geo.contentOffset.y + geo.contentInsets.top)
            } action: { _, over in
                pull.track(overscroll: over, enabled: true)
            }
            .onScrollPhaseChange { _, phase in
                pull.phase(interacting: phase == .interacting)
                if phase != .idle { scrolling = true }
            }
        }
        .background {
            Inly.Color.pfpBlack.ignoresSafeArea()
            InlyPointField(strength: 0.85)
        }
        .toolbar(.hidden, for: .navigationBar)
        // Keep the GeometryReader in the safe area so safeAreaInsets.top is real
        // (otherwise the CONCEPT chip sits under the status bar). The still and
        // field still bleed to the edges inside firstLook.
        .onAppear {
            LaunchClock.mark("home field appeared")
            withAnimation(reduceMotion ? nil : HubTheme.ease) { shown = true }
            syncBob()
            #if DEBUG
            ZoeyLogoDemo.startIfNeeded()
            #endif
        }
        .onChange(of: adBobs) { _, _ in syncBob() }
        .onDisappear {
            scrolling = false
            adOffset = 0
        }
    }

    /// Hero still, CONCEPT chip, caption and official mark. No LUV / H3r rows.
    private func firstLook(pageWidth: CGFloat, pageHeight: CGFloat, heroH: CGFloat, safeTop: CGFloat, safeBottom: CGFloat) -> some View {
        ZStack(alignment: .top) {
            Inly.Color.pfpBlack
            Image(still.asset)
                .resizable()
                .interpolation(.high)
                .aspectRatio(CGFloat(still.aspect), contentMode: .fill)
                // Taller than the hero by the bob amplitude and shifted up, so the bob (0...amplitude)
                // never uncovers an edge; the clip and the gradient belong to the hero frame, not to
                // the moving photo (the old order left a 7 pt ungraded strip: the gray line).
                .frame(width: pageWidth, height: heroH + InlyFeedAd.amplitude, alignment: .top)
                .offset(y: adOffset - InlyFeedAd.amplitude)
                .frame(width: pageWidth, height: heroH, alignment: .top)
                .clipped()
                .overlay {
                    LinearGradient(stops: [.init(color: .clear, location: 0.55),
                                           .init(color: Inly.Color.pfpBlack.opacity(0.85), location: 0.86),
                                           .init(color: Inly.Color.pfpBlack, location: 1)],
                                   startPoint: .top, endPoint: .bottom)
                }
                .overlay(alignment: .topLeading) {
                    LuvConceptChip().padding(.leading, 16).padding(.top, safeTop + 10)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(still.spokenDescription)
                .accessibilityAddTraits(.isImage)
            homeMarkAndCaption(safeBottom: safeBottom)
        }
        .frame(width: pageWidth, height: pageHeight)
        .clipped()
    }

    /// After you scroll past the ad: Home, no photograph. The logo arrives here from the ad (see travellingMark).
    private func quieterHome(pageWidth: CGFloat, pageHeight: CGFloat, safeTop: CGFloat, safeBottom: CGFloat) -> some View {
        // Mind's Inly Red point-dot cloud sits below the travelling logo, above the nav (Ry, 14 Dec 2026).
        let top = markTopY(safeTop: safeTop) + InlyLogoTrace.restSize / 2 + 8
        let bottom = pageHeight - safeBottom - HubTheme.dockClearance
        return ZStack(alignment: .top) {
            Inly.Color.pfpBlack
            InlyMindCloudView(visible: travel > 0.02)
                .frame(width: pageWidth, height: max(bottom - top, 0))
                .offset(y: top)
        }
    }

    /// The ad's caption, and an empty slot where the logo rests while the ad is showing.
    private func homeMarkAndCaption(safeBottom: CGFloat) -> some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            InlyBrandText(InlyHomeCopy.heroCaption, size: 15, color: HubTheme.fg.opacity(0.82))
            Color.clear.frame(height: InlyLogoTrace.restSize).padding(.top, 22)
                .overlay {
                    if onLogoTap == nil, !pull.active {
                        Color.clear
                            .frame(width: 88, height: InlyLogoTrace.restSize)
                            .contentShape(Rectangle())
                            .onTapGesture { pull.tapRefresh() }
                            .accessibilityElement()
                            .accessibilityLabel("Refresh feed")
                            .accessibilityAddTraits(.isButton)
                            .accessibilityIdentifier("home-logo-refresh")
                    }
                }
            Color.clear.frame(height: HubTheme.dockClearance + 12)
        }
        .padding(.bottom, safeBottom)
        .opacity(shown ? 1 : 0)
    }

    /// Where the logo rests under the ad's caption (screen y of its centre), and where it sits at the top of Home.
    private func markRestY(pageHeight: CGFloat, safeBottom: CGFloat) -> CGFloat {
        pageHeight - safeBottom - (HubTheme.dockClearance + 12) - InlyLogoTrace.restSize / 2
    }
    private func markTopY(safeTop: CGFloat) -> CGFloat { safeTop + InlyHeaderLayout.centerLine + 18 }  // screen y of the logo's centre

    /// The one Inly logo (official #690008 file, source-over via HomeMarkView, never redrawn). Its y follows the swipe
    /// from the ad's low spot to the top of Home, so it glides with your finger instead of fading out and in. Pull
    /// flatten / breathe and Zoey's speaking animation sit on this same view, so they keep playing through the move.
    private func travellingMark(pageWidth: CGFloat, pageHeight: CGFloat, safeTop: CGFloat, safeBottom: CGFloat) -> some View {
        let lowY = markRestY(pageHeight: pageHeight, safeBottom: safeBottom)
        // The overlay's origin is the safe-area top, so screen y becomes y - safeTop.
        let y = (adOn ? lowY + (markTopY(safeTop: safeTop) - lowY) * travel : lowY) - safeTop
        return HomeMarkView(flat: pull.flat, lift: 0, live: pull.live, pulse: pull.pulse, hidden: false, entering: false)
            .frame(width: pageWidth, height: InlyLogoTrace.restSize)
            .zoeyLogoVoice(size: InlyLogoTrace.restSize, pullActive: pull.active, onTap: onLogoTap)
            // Touches pass through so a swipe that starts on the logo still scrolls (the refresh tap sits in the ad page's slot).
            .allowsHitTesting(onLogoTap != nil)
            .accessibilityLabel("Inly")
            .opacity(shown ? 1 : 0)
            .position(x: pageWidth / 2, y: y)
    }

    private func syncBob() {
        if adBobs {
            withAnimation(.easeInOut(duration: InlyFeedAd.period / 2).repeatForever(autoreverses: true)) {
                adOffset = InlyFeedAd.amplitude
            }
        } else {
            withAnimation(.easeOut(duration: 0.25)) { adOffset = 0 }
        }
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
#Preview("Home · point field + still", traits: .fixedLayout(width: 402, height: 874)) { InlyHomeFieldPage(pull: HomePull()) }
#Preview("LUV · point field", traits: .fixedLayout(width: 402, height: 874)) { InlyLuvFieldPage() }
#Preview("H3r · point field", traits: .fixedLayout(width: 402, height: 874)) {
    ZStack { InlyHerFieldBackdrop(); H3rEmptyState() }
}
#endif
#endif
