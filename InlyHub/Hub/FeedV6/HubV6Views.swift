// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
//
// Hub v6 (Ry, 13 Dec 2026, Feed v6 frames 01-24): the main nav, the Messages-style hold menus, the Feed pop-up, the
// composer and its long-press send menu. Numbers and rules live in HubV6Policy.swift (HubSuite checks them on Linux).
// Public Hub only. Admin keeps its own nav and never compiles this file's views.

#if !INLY_ADMIN
import SwiftUI
import UIKit
import AVKit

extension Color {
    nonisolated init(hubHex hex: UInt32) {
        let c = HubV6Color.components(hex)
        self.init(red: c.r, green: c.g, blue: c.b)
    }
    /// #690008, the only red.
    nonisolated static var hubInlyRed: Color { Color(hubHex: HubV6Color.inlyRed) }
    /// White blended toward Inly Red by amount (0 white, 1 #690008). Only those two colours, never pink at the ends.
    nonisolated static func hubWhiteToRed(_ amount: Double) -> Color {
        let r = HubV6Color.components(HubV6Color.inlyRed)
        let a = max(0, min(1, amount))
        return Color(red: 1 + (r.r - 1) * a, green: 1 + (r.g - 1) * a, blue: 1 + (r.b - 1) * a)
    }
}

@MainActor
enum HubV6Screen {
    static var window: UIWindow? {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first?.keyWindow
    }
    static var safeTop: CGFloat { window?.safeAreaInsets.top ?? 0 }
    static var hasHomeIndicator: Bool { (window?.safeAreaInsets.bottom ?? 0) > 0 }
    static var size: CGSize { window?.bounds.size ?? UIScreen.main.bounds.size }
    static var navTop: CGFloat {
        CGFloat(HubV6Nav.top(screenHeight: Double(size.height), hasHomeIndicator: hasHomeIndicator))
    }
}

// MARK: - Feed state (one per app)

@MainActor
@Observable
final class HubV6FeedState {
    static let shared = HubV6FeedState()
    /// The Feed never opens with the app.
    var detent: HubFeedDetent = HubV6Feed.launchDetent
    var typing = false
    var draft = ""
    /// A playing video, live stream, or pinned photo docks in a liquid glass window.
    var docked: HubV6Docked? {
        didSet {
            // Ry, Dec 18 2026, 3:25 AM: pinned media stays and keeps playing when the Feed is minimized or closed.
            // The player is only paused and released when the docked media is closed or swapped for something else.
            let oldURL: URL? = { if case .video(let u)? = oldValue?.media { return u } else { return nil } }()
            let newURL: URL? = { if case .video(let u)? = docked?.media { return u } else { return nil } }()
            if oldURL != newURL {
                dockedPlayer?.pause()
                dockedPlayer = nil
                dockedPlayerURL = nil
            }
            // A newly pinned item always shows its tab again.
            if docked != nil, oldValue != docked { dockSwipedAway = false }
        }
    }
    /// Ry, Dec 18 2026, 3:57 AM: "the pinned half window scales aswel, one system".
    var dockDetent: HubV6DockDetent = .standard
    /// Live finger movement while dragging the docked window's top pill (negative = up = bigger).
    var dockLiveDrag: CGFloat = 0
    /// Live finger movement while swiping the docked tab sideways to tuck it away.
    var dockSwipeX: CGFloat = 0
    /// Ry, Dec 18 2026, 3:58 AM: swiping the tab away hides it, but the media keeps playing normally.
    /// Only the x close button ends playback.
    var dockSwipedAway = false
    /// How open the Feed sheet is right now: 0 at half screen, 1 at full screen or closed (floating above the nav).
    var feedOpenBlend: CGFloat = 1
    /// Auto-Skip: the post the Feed list should glide to next.
    var autoSkipTarget: String?
    /// Side-edge hold speed control: current hold rate (nil when not holding).
    var holdSpeed: Double?
    /// The one player for the docked video, kept here (not in the view) so closing or minimizing the Feed never
    /// pauses or restarts it.
    var dockedPlayer: AVPlayer?
    private var dockedPlayerURL: URL?
    /// Pinned audio play/pause, kept here so it survives minimizing or closing the Feed.
    var pinnedAudioPlaying = true
    /// True when Mind is actively listening — turns the docked window's top pill #690008 Inly Red.
    var mindListening = false
    /// True while the user is still on the daily "The first look." ad screen; docked/pinned UI never shows over it.
    var onDailyAd = InlyFeedAd.isOn
    /// Ry, Dec 18 2026: "Pin to Feed" keeps audio media or a text post at the bottom of the Feed,
    /// like Apple Music's mini player, above the Inly Hub nav. Nil when nothing is pinned there.
    var pinnedBottom: HubV6PinnedItem?
    /// Another user's profile opened from a post in the Feed.
    var activeProfile: InlyFeedAuthorProfile?
    var sendMenu = false
    #if DEBUG
    /// Simulator screenshot hook (DEBUG only; release never reads it): -inlyFeedV6 full|half|typing|send|dock|dockMind|dockClosed|pinned|pinnedAudio|pinnedClosed|authorProfile|videoPosts|feedActions|stories|storiesViewer.
    init() {
        switch UserDefaults.standard.string(forKey: "inlyFeedV6") {
        case "full": detent = .full
        case "half": detent = .half
        case "typing": detent = .full; typing = true
        case "send": detent = .full; typing = true; sendMenu = true
        case "dock":
            detent = .half
            onDailyAd = false
            InlyFeedVideoPostStore.shared.seedForScreenshots()
            InlyFeedStoryStore.shared.seedForScreenshots(openViewer: false)
            if let sample = InlyFeedSampleVideo.make() {
                docked = HubV6Docked(media: .video(sample), title: "@inly", subtitle: "Evening walk by the water", authorInitials: "IN", postKey: "dock-sample")
            }
        case "dockMind":
            detent = .half
            mindListening = true
            onDailyAd = false
            InlyFeedPostEngagementStore.shared.screenshotOnly = true
            InlyFeedVideoPostStore.shared.seedForScreenshots()
            InlyFeedStoryStore.shared.seedForScreenshots(openViewer: false)
            if let sample = InlyFeedSampleVideo.make() {
                docked = HubV6Docked(media: .video(sample), title: "@inly", subtitle: "Evening walk by the water", authorInitials: "IN", postKey: "dock-sample")
            }
        case "dockClosed":
            detent = .hidden
            mindListening = true
            onDailyAd = false
            InlyFeedPostEngagementStore.shared.screenshotOnly = true
            if let sample = InlyFeedSampleVideo.make() {
                docked = HubV6Docked(media: .video(sample), title: "@inly", subtitle: "Evening walk by the water", authorInitials: "IN", postKey: "dock-sample")
            }
        case "dockHalfScaled":
            detent = .half
            mindListening = true
            onDailyAd = false
            InlyFeedPostEngagementStore.shared.screenshotOnly = true
            InlyFeedVideoPostStore.shared.seedForScreenshots()
            InlyFeedStoryStore.shared.seedForScreenshots(openViewer: false)
            if let sample = InlyFeedSampleVideo.make() {
                docked = HubV6Docked(media: .video(sample), title: "@inly", subtitle: "Evening walk by the water", authorInitials: "IN", postKey: "dock-sample")
            }
        case "dockExpanded":
            detent = .full
            dockDetent = .expanded
            mindListening = true
            onDailyAd = false
            InlyFeedPostEngagementStore.shared.screenshotOnly = true
            InlyFeedVideoPostStore.shared.seedForScreenshots()
            InlyFeedStoryStore.shared.seedForScreenshots(openViewer: false)
            if let sample = InlyFeedSampleVideo.make() {
                docked = HubV6Docked(media: .video(sample), title: "@inly", subtitle: "Evening walk by the water", authorInitials: "IN", postKey: "dock-sample")
            }
        case "dockFull":
            detent = .full
            mindListening = true
            onDailyAd = false
            InlyFeedPostEngagementStore.shared.screenshotOnly = true
            InlyFeedVideoPostStore.shared.seedForScreenshots()
            InlyFeedStoryStore.shared.seedForScreenshots(openViewer: false)
            if let sample = InlyFeedSampleVideo.make() {
                docked = HubV6Docked(media: .video(sample), title: "@inly", subtitle: "Evening walk by the water", authorInitials: "IN", postKey: "dock-sample")
            }
        case "dockTucked":
            detent = .hidden
            mindListening = true
            onDailyAd = false
            InlyFeedPostEngagementStore.shared.screenshotOnly = true
            if let sample = InlyFeedSampleVideo.make() {
                docked = HubV6Docked(media: .video(sample), title: "@inly", subtitle: "Evening walk by the water", authorInitials: "IN", postKey: "dock-sample")
            }
            dockSwipedAway = true
        case "verticalAutoSkip":
            detent = .full
            onDailyAd = false
            InlyFeedPostEngagementStore.shared.screenshotOnly = true
            InlyFeedVideoPostStore.shared.seedVerticalForScreenshots()
            InlyFeedStoryStore.shared.seedForScreenshots(openViewer: false)
            InlyFeedAutoSkipStore.shared.seedForScreenshots()
        case "pinned":
            detent = .full
            pinnedBottom = HubV6PinnedItem(title: "Sunset walk notes", subtitle: "Text post · Pinned to Feed", kind: .text)
        case "pinnedAudio":
            detent = .full
            pinnedBottom = HubV6PinnedItem(title: "Midnight Study Session", subtitle: "Audio · Pinned to Feed", kind: .audio)
        case "pinnedClosed":
            detent = .hidden
            onDailyAd = false
            pinnedBottom = HubV6PinnedItem(title: "Midnight Study Session", subtitle: "Audio · Pinned to Feed", kind: .audio)
        case "authorProfile":
            detent = .full
            activeProfile = InlyFeedAuthorProfile.sampleInlyEditor
        case "videoPosts", "feedActions":
            detent = .full
            InlyFeedPostEngagementStore.shared.screenshotOnly = true
            InlyFeedVideoPostStore.shared.seedForScreenshots()
            InlyFeedStoryStore.shared.seedForScreenshots(openViewer: false)
        case "stories":
            detent = .full
            InlyFeedVideoPostStore.shared.seedForScreenshots()
            InlyFeedStoryStore.shared.seedForScreenshots(openViewer: false)
        case "storiesViewer":
            detent = .full
            InlyFeedVideoPostStore.shared.seedForScreenshots()
            InlyFeedStoryStore.shared.seedForScreenshots(openViewer: true)
        default: break
        }
    }
    #endif
    /// Returns the existing docked player when it is already playing this URL (playback keeps running),
    /// or starts a new one when the docked video changed.
    func activeDockedPlayer(for url: URL) -> AVPlayer {
        if let p = dockedPlayer, dockedPlayerURL == url { return p }
        dockedPlayer?.pause()
        let p = AVPlayer(url: url)
        dockedPlayer = p
        dockedPlayerURL = url
        p.play()
        return p
    }

    /// A Feed post being shared (the share sheet), and whether the system share sheet is up over it.
    var shareItem: InlyShareItem?
    /// Ry, Dec 18 2026: the "Videos" attach item opens Apple's video picker to post a video in the Feed.
    var pickingVideo = false
    /// Unified Feed Camera sheet state (Photo, Video, Bloodbook Drone POV, Vision/CardSeal Scan).
    var showingCamera = false
    var cameraInitialMode: InlyFeedCameraMode = .photo
    var lastCapturedRef: InlyEncryptedCaptureRef?
    var systemShare = false
    var sendAnchor: CGRect = .zero
    /// Height of the keyboard over the bottom of the screen (0 when hidden).
    var keyboardHeight: CGFloat = 0
    var lastOffset: CGFloat = 0
}

/// Ry, Dec 18 2026, 3:57 AM: the docked window's own sizes, one system with the Feed sheet.
enum HubV6DockDetent: String, Equatable, CaseIterable {
    case compact, standard, expanded

    /// Media height at full screen and when floating above the nav with the Feed closed.
    var fullMediaHeight: CGFloat {
        switch self {
        case .compact: 118
        case .standard: 182
        case .expanded: 280
        }
    }
    /// Media height at half screen (the window scales down with the sheet).
    var halfMediaHeight: CGFloat {
        switch self {
        case .compact: 104
        case .standard: 124
        case .expanded: 186
        }
    }
}

enum HubV6DockScale {
    static let minMedia: CGFloat = 104
    static let maxMedia: CGFloat = 310
    /// Chrome around the media: paddings, top pill, spacing and the footer row (footer collapses as it fades).
    static func chromeHeight(footerReveal: CGFloat) -> CGFloat {
        // Below half-screen mini size the action row is omitted entirely, with no reserved spacing.
        10 + 6 + 8 + (footerReveal <= 0.05 ? 0 : (8 + 34) * footerReveal) + 10
    }

    /// Ry, Dec 18 2026, 4:32 AM: "why did it get bigger? (normal pinned post view)". The normal docked player
    /// (Feed full or closed) keeps the 16:9 proportions of "8 Docked + Feed at half".
    static func wideMediaHeight(cardWidth: CGFloat, detent: HubV6DockDetent, drag: CGFloat) -> CGFloat {
        let base = max(1, cardWidth - 20) * 9 / 16
        let scaled = detent == .compact ? base * 0.68 : base
        return min(base + 10, max(90, scaled - drag))
    }

    /// 0 at half screen, 1 at full screen or closed.
    static func blend(sheetTop y: CGFloat, fullTop: CGFloat, halfTop: CGFloat, screenHeight H: CGFloat) -> CGFloat {
        if y <= halfTop {
            return min(1, max(0, (halfTop - y) / max(1, halfTop - fullTop)))
        }
        return min(1, max(0, (y - halfTop) / max(1, H - halfTop)))
    }

    /// 0 while the sheet is at half screen or higher, 1 when the sheet is fully closed.
    static func closeProgress(sheetTop y: CGFloat, halfTop: CGFloat, screenHeight H: CGFloat) -> CGFloat {
        guard y > halfTop else { return 0 }
        return min(1, max(0, (y - halfTop) / max(1, H - halfTop)))
    }

    static func mediaHeight(detent: HubV6DockDetent, blend: CGFloat, drag: CGFloat) -> CGFloat {
        let base = detent.halfMediaHeight + (detent.fullMediaHeight - detent.halfMediaHeight) * blend
        return min(maxMedia, max(minMedia, base - drag))
    }

    /// Ry, Dec 18 2026, 3:59 AM: "action buttons will disapper based on the feed window size".
    static func actionReveal(mediaHeight: CGFloat) -> CGFloat {
        // Ry, Dec 18 2026, 4:26 AM: full action row at half-screen dock scale (standard media 124) and larger;
        // fades only as the window is dragged smaller, toward the compact mini size (104).
        min(1, max(0, (mediaHeight - 106) / 16))
    }

    /// Reveal for the Feed post action rows, from how open the sheet is.
    static func postActionReveal(blend: CGFloat) -> CGFloat {
        min(1, max(0, (blend - 0.15) / 0.5))
    }

    static func nearestDetent(mediaHeight: CGFloat, blend: CGFloat) -> HubV6DockDetent {
        HubV6DockDetent.allCases.min { a, b in
            let ha = a.halfMediaHeight + (a.fullMediaHeight - a.halfMediaHeight) * blend
            let hb = b.halfMediaHeight + (b.fullMediaHeight - b.halfMediaHeight) * blend
            return abs(ha - mediaHeight) < abs(hb - mediaHeight)
        } ?? .standard
    }
}

enum HubV6DockedMedia: Equatable {
    case video(URL)
    case photo(Data)
}

struct HubV6Docked: Equatable {
    var media: HubV6DockedMedia
    var title: String
    var subtitle: String
    var authorInitials: String = "IN"
    var postKey: String = "docked"
    var shareURL: URL? = nil

    init(media: HubV6DockedMedia, title: String, subtitle: String, authorInitials: String = "IN", postKey: String = "docked", shareURL: URL? = nil) {
        self.media = media
        self.title = title
        self.subtitle = subtitle
        self.authorInitials = authorInitials
        self.postKey = postKey
        self.shareURL = shareURL
    }

    init(url: URL, title: String, subtitle: String) {
        self.media = .video(url)
        self.title = title
        self.subtitle = subtitle
    }
}

enum HubV6PinnedKind: Equatable {
    case audio
    case text
}

struct HubV6PinnedItem: Equatable {
    var title: String
    var subtitle: String
    var kind: HubV6PinnedKind
    /// The Feed post this mini-bar shows, so deleting that post clears the bar that second.
    var postKey: String? = nil
}

// MARK: - Main nav

struct HubNavV6: View {
    @Bindable var model: HubModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The bubble while a finger slides it along the bar (nav-local x).
    @State private var slideX: CGFloat?
    @State private var frames: [HubV6Slot: CGRect] = [:]

    static func slot(_ t: HubTab) -> HubV6Slot {
        switch t {
        case .luv: .luv
        case .home: .inly
        case .her: .h3r
        }
    }
    static func tab(_ s: HubV6Slot) -> HubTab {
        switch s {
        case .luv: .luv
        case .inly: .home
        case .h3r: .her
        }
    }

    private var spring: Animation { reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.34, dampingFraction: 0.78) }

    var body: some View {
        let w = CGFloat(HubV6Nav.width), h = CGFloat(HubV6Nav.height)
        let selectedX = CGFloat(HubV6Nav.centre(Self.slot(model.tab)))
        let bubbleX = slideX ?? selectedX
        ZStack(alignment: .leading) {
            // The liquid glass bubble: slides inside the bar.
            Capsule()
                .fill(Color.white.opacity(0.10))
                .frame(width: CGFloat(HubV6Nav.bubbleWidth), height: CGFloat(HubV6Nav.bubbleHeight))
                .glassEffect(.regular.interactive(), in: Capsule())
                .offset(x: bubbleX - CGFloat(HubV6Nav.bubbleWidth) / 2)
                .animation(slideX == nil ? spring : nil, value: bubbleX)
                .allowsHitTesting(false)
            HStack(spacing: 0) {
                ForEach(HubV6Slot.allCases, id: \.self) { s in
                    slotView(s, red: HubV6Nav.redAmount(icon: s, bubbleX: Double(bubbleX)))
                }
            }
            .padding(.horizontal, CGFloat(HubV6Nav.sidePad))
        }
        .frame(width: w, height: h)
        .background {
            Capsule().fill(Color.black.opacity(0.25))
                .glassEffect(.regular.tint(Color.black.opacity(0.35)), in: Capsule())
        }
        .contentShape(Capsule())
        .simultaneousGesture(slide)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Tabs")
    }

    private func slotView(_ s: HubV6Slot, red: Double) -> some View {
        icon(s, red: red)
            .frame(width: CGFloat(HubV6Nav.pitch), height: CGFloat(max(HubV6Nav.height, HubV6Nav.minTouch)))
            .contentShape(Rectangle())
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frames[s] = $0 }
            .onTapGesture { tap(s) }
            // Ry, 14 Dec 2026: Home, LUV and H3r hold menus are all the native iOS context menu.
            .modifier(HubV6SlotHold(slot: s, model: model))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(s.spokenName)
            .accessibilityAddTraits(Self.slot(model.tab) == s ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction(named: "Open menu") { hold(s) }
    }

    @ViewBuilder
    private func icon(_ s: HubV6Slot, red: Double) -> some View {
        let size = CGFloat(HubV6Nav.iconSize)
        switch s {
        case .luv:
            Image("LogoLUVv2").renderingMode(.template).resizable().interpolation(.high).scaledToFit()
                .frame(width: size, height: size)
                .foregroundStyle(Color.hubWhiteToRed(red))
        case .inly:
            // Same rule as every nav icon (Ry, 13 Dec 2026): white when not selected, Inly Red #690008 when active, the
            // bubble recolours it as it passes. The logo file is untouched; only how it is drawn here changes.
            Image("InlyLogo").renderingMode(.template).resizable().interpolation(.high).scaledToFit()
                .frame(width: size, height: size)
                .foregroundStyle(Color.hubWhiteToRed(red))
        case .h3r:
            Image("LogoH3rv2").renderingMode(.template).resizable().interpolation(.high).scaledToFit()
                .frame(width: size, height: size)
                .foregroundStyle(Color.hubWhiteToRed(red))
        }
    }

    private var slide: some Gesture {
        DragGesture(minimumDistance: 12, coordinateSpace: .local)
            .onChanged { v in
                guard model.holdMenu == nil else { return }
                slideX = min(CGFloat(HubV6Nav.width - HubV6Nav.sidePad - HubV6Nav.bubbleWidth / 2),
                             max(CGFloat(HubV6Nav.sidePad + HubV6Nav.bubbleWidth / 2), v.location.x))
            }
            .onEnded { v in
                defer { withAnimation(spring) { slideX = nil } }
                guard model.holdMenu == nil else { return }
                let s = HubV6Nav.slot(atX: Double(v.location.x))
                if Self.tab(s) != model.tab { HubHaptics.select(); model.select(Self.tab(s)) }
            }
    }

    private func tap(_ s: HubV6Slot) {
        // A hold that just opened a menu must not also count as a tap.
        if model.holdMenu != nil { return }
        switch HubV6Nav.tap(current: Self.slot(model.tab), tapped: s) {
        case .select(let next):
            HubHaptics.select()
            withAnimation(spring) { model.select(Self.tab(next)) }
        case .popToRoot:
            model.retapCurrentTab()
            if s == .inly { HubV6FeedState.shared.detent = .hidden }
        }
    }

    private func hold(_ s: HubV6Slot) {
        HubHaptics.open()
        model.openHoldMenu(Self.tab(s), anchor: frames[s] ?? .zero)
    }
}

// MARK: - Hold menus (Messages "+" style)

struct HubV6HoldPanel: View {
    @Bindable var model: HubModel
    @AppStorage(HubHoldLabelMode.settingsKey) private var modeRaw = HubHoldLabelMode.defaultMode.rawValue
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    private var slot: HubV6Slot { HubNavV6.slot(model.holdMenu ?? .home) }
    private var mode: HubHoldLabelMode { HubHoldLabelMode.from(modeRaw) }

    var body: some View {
        GeometryReader { geo in
            let items = HubV6Hold.items(slot)
            let w = CGFloat(HubV6Hold.panelWidth(mode))
            let ph = CGFloat(HubV6Hold.panelHeight(slot, mode))
            let anchor = model.holdMenuAnchor
            let navTop = HubV6Screen.navTop
            let x = CGFloat(HubV6Hold.panelX(iconCentreX: Double(anchor.midX), mode: mode, screenWidth: Double(geo.size.width)))
            let y = navTop - CGFloat(HubV6Hold.gap) - ph
            ZStack(alignment: .topLeading) {
                // The page behind dims and blurs heavily, edge to edge through the bottom safe area and under the nav.
                ZStack {
                    Rectangle().fill(.ultraThinMaterial)
                    Color.black.opacity(0.45)
                }
                .environment(\.colorScheme, .dark)
                .frame(width: geo.size.width, height: geo.size.height)
                .ignoresSafeArea(edges: .bottom)
                .opacity(shown ? 1 : 0)
                .contentShape(Rectangle())
                .onTapGesture { close() }
                .accessibilityLabel("Dismiss")
                .accessibilityAddTraits(.isButton)

                VStack(spacing: 0) {
                    ForEach(items, id: \.id) { item in row(item) }
                }
                .padding(.vertical, CGFloat(HubV6Hold.padding))
                .frame(width: w, height: ph)
                .background {
                    RoundedRectangle(cornerRadius: CGFloat(HubV6Hold.corner), style: .continuous)
                        .fill(.ultraThinMaterial)
                        .overlay(RoundedRectangle(cornerRadius: CGFloat(HubV6Hold.corner), style: .continuous).fill(Color.black.opacity(0.35)))
                        .overlay(RoundedRectangle(cornerRadius: CGFloat(HubV6Hold.corner), style: .continuous).strokeBorder(Color.white.opacity(0.10), lineWidth: 0.5))
                        .environment(\.colorScheme, .dark)
                }
                // Springs up from the held icon and shrinks back into it.
                .scaleEffect(shown ? 1 : 0.12, anchor: UnitPoint(x: (anchor.midX - x) / max(w, 1), y: 1))
                .opacity(shown ? 1 : 0)
                .offset(x: x, y: y)
            }
        }
        .ignoresSafeArea()
        .onAppear {
            withAnimation(reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.32, dampingFraction: 0.8)) { shown = true }
        }
        .onChange(of: model.holdMenu) { _, now in if now == nil { shown = false } }
    }

    private func row(_ item: HubHoldItem) -> some View {
        VStack(spacing: 6) {
            ZStack {
                Circle().fill(Color.white.opacity(0.14))
                glyph(item)
            }
            .frame(width: CGFloat(HubV6Hold.iconSize(mode)), height: CGFloat(HubV6Hold.iconSize(mode)))
            if mode.showsLabels {
                Text(item.title)
                    .font(.inly(15, weight: .medium))
                    .foregroundStyle(Color.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: CGFloat(HubV6Hold.rowHeight(mode)))
        .contentShape(Rectangle())
        .onTapGesture { pick(item) }
        // VoiceOver keeps every name, even with the labels hidden.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.title)
        .accessibilityAddTraits(.isButton)
    }

    @ViewBuilder
    private func glyph(_ item: HubHoldItem) -> some View {
        let s = CGFloat(HubV6Hold.iconSize(mode)) * 0.5
        switch item.id {
        case "luv.collections": LuvWorldMark(world: .collections, size: s)
        case "luv.lookbook": LuvWorldMark(world: .lookbook, size: s)
        case "luv.drops": LuvWorldMark(world: .drops, size: s)
        case "her.bloodbook": WorldMark(world: .bloodbook).frame(width: s * 1.2, height: s * 1.2)
        case "her.redroom": WorldMark(world: .redroom).frame(width: s * 1.2, height: s * 1.2)
        default:
            Image(systemName: item.symbol ?? "circle").font(.inly(s * 0.9, weight: .semibold)).foregroundStyle(Color.white)
        }
    }

    /// The same routes as the old hold card (TabHoldMenu.swift): H3r's worlds go through HubModel.switchWorld exactly
    /// as before; LUV through switchLuvWorld; Home's rows through the same HubModel calls.
    private func pick(_ item: HubHoldItem) {
        HubHaptics.play(.pickCommit)
        let action: () -> Void
        switch item.id {
        case "home.profile": action = { [model] in model.showProfile() }
        case "home.sessions": action = { [model] in model.showSessions() }
        case "home.memory": action = { [model] in model.memoriesToken += 1 }
        case "home.settings": action = { [model] in model.showSettings() }
        case "luv.collections": action = { [model] in model.switchLuvWorld(.collections) }
        case "luv.lookbook": action = { [model] in model.switchLuvWorld(.lookbook) }
        case "luv.drops": action = { [model] in model.switchLuvWorld(.drops) }
        case "her.bloodbook": action = { [model] in model.switchWorld(.bloodbook) }
        case "her.redroom": action = { [model] in model.switchWorld(.redroom) }
        default: action = {}
        }
        close(then: action)
    }

    private func close(then action: (() -> Void)? = nil) {
        withAnimation(reduceMotion ? .easeOut(duration: 0.12) : .spring(response: 0.26, dampingFraction: 0.9)) {
            shown = false
        } completion: {
            model.holdMenu = nil
            action?()
        }
    }
}

// MARK: - Feed pop-up

struct HubV6FeedLayer<FeedContent: View>: View {
    @Bindable var model: HubModel
    @Bindable var feed = HubV6FeedState.shared
    @ViewBuilder var content: () -> FeedContent
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @GestureState private var drag: CGFloat = 0
    /// True for a moment after a release, while the sheet springs to its resting place: a new drag waits, so it
    /// always starts from where the window actually is, never from where it is heading.
    @State private var settling = false
    @State private var keyboardTop: CGFloat = .greatestFiniteMagnitude
    /// Ry, Dec 18 2026, 4:39 AM: height of the Feed's floating bottom chrome (pinned bar, Search, Make a Mark and
    /// the room for the nav), measured so the Feed content can rest above it while scrolling underneath it.
    @State private var bottomChromeHeight: CGFloat = 0
    /// Ry, Dec 18 2026: Inly logo pull-to-refresh & tap-to-refresh with haptics inside the Feed sheet.
    @State private var feedPull = HomePull()
    @State private var feedUpdatedVisible = false
    @State private var feedUpdatedTask: Task<Void, Never>?

    private var spring: Animation { reduceMotion ? .easeOut(duration: 0.18) : .spring(response: 0.42, dampingFraction: 0.86) }

    var body: some View {
        GeometryReader { geo in
            let H = geo.size.height
            let W = geo.size.width
            let safeTop = HubV6Screen.safeTop
            let top = CGFloat(HubV6Feed.top(feed.detent, screenHeight: Double(H), safeTop: Double(safeTop)))
            let navTop = HubV6Screen.navTop
            let fullTop = CGFloat(HubV6Feed.top(.full, screenHeight: Double(H), safeTop: Double(safeTop)))
            // The Feed is never dragged above the bottom of the Inly logo.
            // ...and never below the screen's bottom edge, so a fling down can't strand it off screen.
            let y = CGFloat(HubV6Feed.clampedTop(Double(top + drag), screenHeight: Double(H), safeTop: Double(safeTop)))
            // Keyboard: the layer ignores the container safe area, so lift the sheet by hand so the composer
            // rides directly on top of the keyboard while typing.
            let kb = max(0, H - keyboardTop + geo.frame(in: .global).minY)
            ZStack(alignment: .topLeading) {
                if feed.detent == .hidden {
                    let hasDockedCard = !feed.onDailyAd && feed.docked != nil && !feed.dockSwipedAway
                    let hasPinnedBar = !feed.onDailyAd && feed.pinnedBottom != nil
                    let pinnedExtra: CGFloat = hasPinnedBar ? 66 : 0
                    let closedBottom = navTop - 10 - pinnedExtra
                    // Ry, Dec 18 2026, 7:11 AM: when Feed is closed and a pinned post is present, the white Feed
                    // pill stays dead-center horizontally (same center X as the card & red pill) and hovers tightly
                    // ~8 pt directly above the top rounded edge of the pinned card (capsule bottom at offset + 24.5).
                    let pillY: CGFloat = if hasDockedCard {
                        (closedBottom - closedDockReserve) - 32.5
                    } else if hasPinnedBar {
                        closedBottom - 32.5
                    } else {
                        navTop - 12 - 22
                    }
                    if hasPinnedBar, let pinned = feed.pinnedBottom {
                        InlyFeedPinnedBottomBar(item: pinned) {
                            withAnimation(spring) { feed.pinnedBottom = nil }
                        }
                        .padding(.horizontal, 10)
                        .frame(width: W, height: max(0, navTop - 10), alignment: .bottom)
                        .opacity(drag == 0 ? 1 : 0)
                    }
                    pill
                        .opacity(drag == 0 ? 1 : 0)
                        // Placed with offset, not .position: a positioned pill fills the whole layer, and its tap and drag
                        // then covered the nav, so tapping a nav button opened the Feed (Ry, 14 Dec 2026, 4:41 PM).
                        .offset(x: (W - 88) / 2, y: pillY)
                }
                if feed.detent != .hidden || drag != 0 {
                    sheet(width: max(0, W - 2 * CGFloat(HubV6Feed.sideEdge)), height: max(0, H - y - CGFloat(HubV6Feed.sideEdge) - kb), navTop: navTop - y,
                          blend: HubV6DockScale.blend(sheetTop: y, fullTop: fullTop, halfTop: H * CGFloat(HubV6Feed.halfFraction), screenHeight: H))
                        .offset(x: CGFloat(HubV6Feed.sideEdge), y: y)
                        .transition(.move(edge: .bottom))
                }
                dockOverlay(W: W, H: H, y: y, kb: kb, navTop: navTop, fullTop: fullTop)
                // Ry, Dec 18 2026, 4:39 AM: "the bottom morphs from the feed pill". Closed (and not being dragged),
                // Search / Make a Mark are gone; as the sheet opens they grow up out of the Feed pill's spot, anchored
                // to the fixed bottom behind the nav. Drawn above the docked window, so the docked glass can run down
                // behind them and the nav while they stay visible and tappable.
                if !feed.typing {
                    let shown = feed.detent != .hidden || drag != 0
                    let pillSpot = navTop - 12 - 22
                    let sheetBottom = H - CGFloat(HubV6Feed.sideEdge) - kb
                    let side = CGFloat(HubV6Feed.sideEdge)
                    bottomChrome(navRoom: max(0, sheetBottom - navTop + side - CGFloat(HubV6Composer.closerToNav)))
                        .frame(width: max(0, W - 2 * side))
                        .scaleEffect(x: shown ? 1 : 88 / max(1, W - 2 * side), y: 1, anchor: .bottom)
                        .opacity(shown ? 1 : 0)
                        .allowsHitTesting(shown)
                        .offset(x: side, y: shown ? 0 : max(0, pillSpot + 44 - sheetBottom))
                        .frame(width: W, height: max(0, sheetBottom), alignment: .bottomLeading)
                        .animation(spring, value: shown)
                }
            }
            .animation(spring, value: feed.detent)
        .animation(.spring(response: 0.35, dampingFraction: 0.9), value: feed.typing)
        }
        .ignoresSafeArea(.container)
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)) { n in
            if let f = (n.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue)?.cgRectValue {
                withAnimation(.easeOut(duration: 0.25)) { keyboardTop = f.minY >= HubV6Screen.size.height ? .greatestFiniteMagnitude : f.minY }
                feed.keyboardHeight = f.minY >= HubV6Screen.size.height ? 0 : max(0, HubV6Screen.size.height - f.minY)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            withAnimation(.easeOut(duration: 0.25)) { keyboardTop = .greatestFiniteMagnitude }
            feed.keyboardHeight = 0
        }
        // The custom send panel is retired: the send / + menu is the native iOS menu (Ry, 14 Dec 2026).
        .overlay {
            if let item = feed.shareItem { HubV6ShareSheet(feed: feed, item: item) }
        }
        .sheet(item: $feed.activeProfile) { profile in
            InlyFeedProfileView(profile: profile) { feed.activeProfile = nil }
                .hubSheetChrome()
        }
        // Typing: the Feed keeps its top under the logo and shrinks above the composer on the keyboard.
        // Closed means closed: the nav comes back, whatever hid it while the Feed list was scrolled.
        .onChange(of: feed.detent) { _, now in
            if now == .hidden {
                feed.lastOffset = 0
                feedPull.reset()
                if model.barHidden { withAnimation(spring) { model.barHidden = false } }
            }
        }
        .onChange(of: feedPull.refreshedAt) { _, _ in
            feedUpdatedTask?.cancel()
            feedUpdatedTask = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(170))
                guard !Task.isCancelled else { return }
                withAnimation(.easeOut(duration: 0.28)) { feedUpdatedVisible = true }
                try? await Task.sleep(for: .seconds(2.4))
                guard !Task.isCancelled else { return }
                withAnimation(.easeOut(duration: 0.5)) { feedUpdatedVisible = false }
            }
        }
        .onChange(of: feed.typing) { _, now in
            if now, feed.detent != .full { withAnimation(spring) { feed.detent = .full } }
        }
    }

    /// The Feed pill (frame 01): tap or drag it up and the Feed pops out of it.
    private var pill: some View {
        Capsule().fill(Color.white.opacity(0.9))
            .frame(width: 36, height: 5)
            .frame(width: 88, height: 44)
            .contentShape(Rectangle())
            .onTapGesture {
                withAnimation(spring) {
                    feed.detent = HubV6Feed.tap(.hidden)
                    if feed.docked != nil, feed.dockSwipedAway { feed.dockSwipedAway = false }
                }
            }
            .overlay(alignment: .topTrailing) {
                // Subtle now-playing dot while the docked tab is swiped away and still playing. Tap brings it back.
                if feed.docked != nil, feed.dockSwipedAway {
                    Button {
                        withAnimation(spring) { feed.dockSwipedAway = false }
                    } label: {
                        Circle().fill(Color.hubInlyRed)
                            .frame(width: 8, height: 8)
                            .overlay { Circle().strokeBorder(Color.white.opacity(0.85), lineWidth: 1) }
                            .frame(width: 28, height: 28)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .offset(x: 8, y: -2)
                    .accessibilityLabel("Show pinned media")
                    .accessibilityIdentifier("feed.dock.nowPlayingDot")
                }
            }
            .gesture(dragDown, including: settling ? .subviews : .all)   // follows the finger and settles like the sheet itself (the same gesture)
            // Ry, Dec 17 2026: a long press on the Feed pill opens the native iOS menu: "Ask Mind", "Ask Zoey", "Pin to Feed".
            .contextMenu {
                Button {
                    HubV6SendRouter.share(to: "mind", text: feed.draft)
                } label: {
                    Label { Text("Ask Mind") } icon: { Image(uiImage: HubV6MenuIcon.mind) }
                }
                Button {
                    HubV6SendRouter.share(to: "zoey", text: feed.draft)
                } label: {
                    Label { Text("Ask Zoey") } icon: { Image("InlyLogo").renderingMode(.original) }
                }
                Button {
                    // Ry, Dec 18 2026: Pin to Feed puts video or picture media on half of the screen,
                    // as it already does. Audio media and text posts sit at the bottom like Apple Music,
                    // above the Inly Hub nav.
                    let audioTypes: Set<String> = ["mp3", "m4a", "wav", "aac", "aiff", "aif", "caf", "flac"]
                    let text = feed.draft.trimmingCharacters(in: .whitespacesAndNewlines)
                    withAnimation(spring) {
                        let dockedVideoExt: String = { if case .video(let u)? = feed.docked?.media { return u.pathExtension.lowercased() } else { return "" } }()
                    if feed.docked != nil, audioTypes.contains(dockedVideoExt), let d = feed.docked {
                            feed.pinnedBottom = HubV6PinnedItem(
                                title: d.title,
                                subtitle: d.subtitle.isEmpty ? "Audio · Pinned to Feed" : d.subtitle,
                                kind: .audio
                            )
                            if feed.detent == .hidden { feed.detent = .full }
                        } else if feed.docked == nil, !text.isEmpty {
                            feed.pinnedBottom = HubV6PinnedItem(
                                title: text,
                                subtitle: "Text post · Pinned to Feed",
                                kind: .text
                            )
                            if feed.detent == .hidden { feed.detent = .full }
                        } else {
                            feed.pinnedBottom = nil
                            feed.detent = .half
                        }
                    }
                } label: {
                    Label("Pin to Feed", systemImage: "pin")
                }
            }
            .accessibilityLabel("Feed")
            .accessibilityHint("Opens the Feed")
            .accessibilityAddTraits(.isButton)
    }

    private func sheet(width: CGFloat, height: CGFloat, navTop: CGFloat, blend: CGFloat = 1) -> some View {
        let bottomRadius = max(22, CGFloat(ConcentricNav.geometry.displayRadius) - CGFloat(HubV6Feed.sideEdge))
        let shape = UnevenRoundedRectangle(topLeadingRadius: CGFloat(HubV6Feed.topCorner), bottomLeadingRadius: bottomRadius,
                                           bottomTrailingRadius: bottomRadius, topTrailingRadius: CGFloat(HubV6Feed.topCorner), style: .continuous)
        return VStack(spacing: 0) {
            grabber
            ScrollViewReader { proxy in
            // Ry, Dec 18 2026: Inly logo mark in the Feed header — morphs 1:1 with pull-to-refresh and
            // taps from any scroll depth to smoothly return to top and trigger refresh + Inly haptics.
            feedRefreshHeader {
                withAnimation(spring) { proxy.scrollTo("feed-scroll-top", anchor: .top) }
                feedPull.tapRefresh()
            }
            ScrollView {
                VStack(spacing: 0) {
                    Color.clear.frame(height: 0).id("feed-scroll-top")
                    // Ry, Dec 18 2026, 2:57 AM: the stories row sits at the top of this content, below the header.
                    content()
                        .environment(\.inlyInsideFeedSheet, true)
                        .environment(\.inlyFeedActionReveal, HubV6DockScale.postActionReveal(blend: blend))
                        .padding(.bottom, 12)
                }
            }
            // Ry, Dec 18 2026, 1:10 AM: "fix all harsh borders". Content scrolling under the Search pill and the
            // Make a Mark bar fades out softly instead of being cut by a hard edge.
            // Ry, Dec 18 2026, 4:39 AM: "post under the feed nav get blurred". The content now runs all the way down
            // behind Search, Make a Mark and the nav (blurred by the scrim below), so no hard fade here.
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y } action: { _, new in
                let delta = new - feed.lastOffset
                feed.lastOffset = new
                let hide = HubV6Nav.hidden(wasHidden: model.barHidden, offset: Double(new), delta: Double(delta))
                if hide != model.barHidden { withAnimation(spring) { model.barHidden = hide } }
            }
            // Pull-to-refresh rides the native rubber band: overscroll past the top drives HomePull + HomeMarkView
            // 1:1 at 60 fps, with Inly's threshold/fire/done haptics and Reduce Motion support.
            .onScrollGeometryChange(for: CGFloat.self) { geo in
                -(geo.contentOffset.y + geo.contentInsets.top)
            } action: { _, over in
                feedPull.track(overscroll: over, enabled: feed.detent != .hidden && !feed.typing)
            }
            .onScrollPhaseChange { _, phase in
                feedPull.phase(interacting: phase == .interacting)
            }
            .onChange(of: feed.autoSkipTarget) { _, target in
                guard let target else { return }
                withAnimation(spring) { proxy.scrollTo(target, anchor: .top) }
                feed.autoSkipTarget = nil
            }
            }
            .layoutPriority(1)
            // Typing keeps the composer inside the sheet, riding on the keyboard (unchanged).
            if feed.typing {
                // Ry, Dec 17 2026: iOS search above the "Make a Mark" bar.
                InlyFeedSearch()
                HubV6ComposerBar(feed: feed)
                    .inlyFeedVideoPicker(feed: feed)
                    .inlyFeedCameraSheet(feed: feed)
                    .padding(.vertical, CGFloat(HubV6Composer.gap))
                Color.clear.frame(height: 0)
            }
        }
        // Not typing: the pinned bar, Search and Make a Mark float over the bottom of the sheet (drawn above the
        // docked window in the layer), and the content keeps room to rest above them and the docked window.
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !feed.typing {
                Color.clear
                    .frame(height: bottomChromeHeight
                           + ((feed.docked != nil && !feed.dockSwipedAway) ? sheetDockReserve(blend: blend) + 6 : 0))
                    .allowsHitTesting(false)
            }
        }
        // Ry, Dec 18 2026, 4:39 AM: posts blur softly as they scroll underneath the Feed nav.
        .overlay(alignment: .bottom) {
            if !feed.typing {
                feedNavBlurScrim(height: bottomChromeHeight + 28)
            }
        }
        .frame(width: width, height: height)
        .background {
            // Ry, 13 Dec 2026, 10:36 PM: no backing tray behind the composer while typing. The +, caption and
            // red send button float on the dimmed page, which runs to the bottom edge.
            if !feed.typing {
                shape.fill(Color(hubHex: HubV6Color.black).opacity(0.55))
                    .glassEffect(.regular.tint(Color.black.opacity(0.4)), in: shape)
            }
        }
        .clipShape(shape)
        // Ry, Dec 18 2026, 4:39 AM: "feed's bottom screen should never move this spot". The sheet's bottom edge is
        // fixed at the screen bottom (behind the nav) at every detent; only its top moves.
        // The nav floats over the bottom of the sheet: the sheet takes no touches from the nav's top down, so every
        // nav tap reaches the nav even if the sheet is drawn above it.
        .contentShape(FeedAboveNav(cut: feed.typing ? 0 : max(0, height - navTop + CGFloat(HubV6Feed.sideEdge))), eoFill: false)
    }


    /// The Feed's floating bottom chrome: pinned bar, Search, Make a Mark, and the room for the main nav.
    private func bottomChrome(navRoom: CGFloat) -> some View {
        VStack(spacing: 0) {
            if let pinned = feed.pinnedBottom {
                InlyFeedPinnedBottomBar(item: pinned) { withAnimation(spring) { feed.pinnedBottom = nil } }
                    .padding(.horizontal, 10)
                    .padding(.top, 6)
                    .padding(.bottom, 4)
            }
            // Ry, Dec 17 2026: iOS search above the "Make a Mark" bar.
            InlyFeedSearch()
            HubV6ComposerBar(feed: feed)
                .inlyFeedVideoPicker(feed: feed)
                    .inlyFeedCameraSheet(feed: feed)
                .padding(.vertical, CGFloat(HubV6Composer.gap))
            // Room for the nav, which floats over the bottom of the sheet.
            Color.clear.frame(height: navRoom)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { bottomChromeHeight = $0 }
    }

    /// Progressive liquid-glass blur scrim under Search, Make a Mark and the main nav: clear at its top, fully
    /// blurred toward the bottom of the screen, so posts soften as they slide underneath. Never takes touches.
    private func feedNavBlurScrim(height: CGFloat) -> some View {
        Rectangle()
            .fill(.ultraThinMaterial)
            .mask(
                LinearGradient(stops: [
                    .init(color: .clear, location: 0),
                    .init(color: .black.opacity(0.45), location: 0.4),
                    .init(color: .black, location: 0.8),
                    .init(color: .black, location: 1),
                ], startPoint: .top, endPoint: .bottom)
            )
            .frame(height: max(0, height))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    /// Height of the docked window at the current sheet position and dock size.
    private func dockWindowHeight(blend: CGFloat) -> CGFloat {
        // Half-screen side-by-side card keeps its own scale; the normal pinned player is a tight 16:9.
        if blend < 0.5 {
            let media = HubV6DockScale.mediaHeight(detent: feed.dockDetent, blend: blend, drag: feed.dockLiveDrag)
            return media + HubV6DockScale.chromeHeight(footerReveal: HubV6DockScale.actionReveal(mediaHeight: media))
        }
        let media = HubV6DockScale.wideMediaHeight(cardWidth: wideCardWidth, detent: feed.dockDetent, drag: feed.dockLiveDrag)
        return media + HubV6DockScale.chromeHeight(footerReveal: 1)
    }

    /// Card width of the normal docked player: closed inset 10 on each side.
    private var wideCardWidth: CGFloat { UIScreen.main.bounds.width - 20 }
    private func sheetDockReserve(blend: CGFloat) -> CGFloat { dockWindowHeight(blend: blend) }
    private var closedDockReserve: CGFloat { dockWindowHeight(blend: 1) }

    /// The one persistent docked window. It scales with the Feed sheet and glides into its floating place above
    /// the nav as the sheet closes, without remounting, so playback never pauses or restarts.
    @ViewBuilder
    private func dockOverlay(W: CGFloat, H: CGFloat, y: CGFloat, kb: CGFloat, navTop: CGFloat, fullTop: CGFloat) -> some View {
        // Inside the open Feed sheet the user is in the Feed, not on the daily ad, so the docked window shows.
        // Closed, it still never shows over the daily ad.
        if let d = feed.docked, !feed.onDailyAd || feed.detent != .hidden {
            let halfTop = H * CGFloat(HubV6Feed.halfFraction)
            let blend = HubV6DockScale.blend(sheetTop: y, fullTop: fullTop, halfTop: halfTop, screenHeight: H)
            let closeT = HubV6DockScale.closeProgress(sheetTop: y, halfTop: halfTop, screenHeight: H)
            let side = CGFloat(HubV6Feed.sideEdge)
            let pinnedExtra: CGFloat = feed.pinnedBottom != nil ? 66 : 0
            // Inside the open sheet the window sits above Search, Make a Mark and the nav.
            // Extra breathing room (~12 pt) so the docked glass never meets the Search pill.
            let openBottom = navTop + CGFloat(HubV6Composer.closerToNav) - side - 74 - 12 - pinnedExtra
            // Closed, it floats above the nav (below the Feed pill), like Apple Music's video player.
            let closedBottom = navTop - 10 - pinnedExtra
            let sheetShown = feed.detent != .hidden || drag != 0
            let bottom = sheetShown ? openBottom + (closedBottom - openBottom) * closeT : closedBottom
            let inset: CGFloat = sheetShown ? (side + 8) + (10 - side - 8) * closeT : 10
            let h = dockWindowHeight(blend: blend)
            let away = feed.dockSwipedAway
            // Ry, Dec 18 2026, 4:39 AM: the docked glass container continues down behind the nav to the same fixed
            // bottom as the Feed sheet (screen bottom minus the side edge), open or closed. Its content and footer
            // stay where they are; only the glass grows down, with internal bottom padding.
            let anchorBottom = H - side - kb
            let extend = max(0, anchorBottom - bottom)
            HubV6DockWindow(docked: d, mindListening: feed.mindListening, blend: blend, cardWidth: W - 2 * inset,
                            bottomExtension: extend) {
                withAnimation(spring) { feed.docked = nil }
            }
            .frame(width: max(0, W - 2 * inset), height: h + extend)
            .offset(x: inset + feed.dockSwipeX + (away ? W : 0), y: bottom - h + (away ? 40 : 0))
            .opacity(away ? 0 : 1)
            .allowsHitTesting(!away)
            .animation(spring, value: feed.dockSwipedAway)
            .animation(spring, value: feed.dockDetent)
        }
    }

    private var grabber: some View {
        Capsule().fill(Color.white.opacity(0.88))
            .frame(width: 36, height: 5)
            .frame(maxWidth: .infinity)
            .frame(height: 22)
            .contentShape(Rectangle())
            .onTapGesture { withAnimation(spring) { feed.detent = HubV6Feed.tap(feed.detent) } }
            // Drag down from the top of the Feed: half screen or hidden (the list itself keeps its own scroll).
            .highPriorityGesture(dragDown, including: settling ? .subviews : .all)
            .accessibilityLabel(feed.detent == .full ? "Half screen" : "Hide Feed")
            .accessibilityAddTraits(.isButton)
    }

    /// Feed header Inly logo mark: reuses HomeMarkView + InlyLogoMorph (never redrawn) for 1:1 pull-to-refresh
    /// and tap-to-refresh from any scroll position.
    private func feedRefreshHeader(onTap: @escaping () -> Void) -> some View {
        ZStack {
            HomeMarkView(
                flat: feedPull.flat,
                lift: 0,
                live: feedPull.live,
                pulse: feedPull.pulse,
                hidden: false,
                entering: false
            )
            .modifier(HomePullMark(pull: feedPull))
            .scaleEffect(0.55)
            .frame(height: 44)
            .overlay {
                Color.clear
                    .frame(width: 88, height: 44)
                    .contentShape(Rectangle())
                    .onTapGesture(perform: onTap)
                    .accessibilityElement()
                    .accessibilityLabel("Refresh feed")
                    .accessibilityAddTraits(.isButton)
                    .accessibilityIdentifier("feed.header.refreshLogo")
            }
            if feedUpdatedVisible {
                HStack {
                    Spacer(minLength: 0)
                    Text("Updated just now")
                        .font(.inly(11, weight: .medium))
                        .tracking(0.3)
                        .foregroundStyle(Color.white.opacity(0.55))
                        .padding(.trailing, 18)
                }
                .allowsHitTesting(false)
                .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 44)
    }

    private var dragDown: some Gesture {
        // Global space: the grabber moves with the sheet, so a local translation shrinks as the sheet follows
        // the finger and a fling all the way down can settle back at half.
        DragGesture(minimumDistance: 10, coordinateSpace: .global)
            .updating($drag) { v, s, _ in s = v.translation.height }
            .onEnded { v in
                let H = Double(HubV6Screen.size.height)
                var next = HubV6Feed.settle(from: feed.detent, translation: Double(v.translation.height),
                                            velocity: Double(v.velocity.height), screenHeight: H, safeTop: Double(HubV6Screen.safeTop))
                // A drag that ends at the bottom of the screen closes the Feed.
                if v.location.y >= CGFloat(H) - 24, v.translation.height > 0 { next = .hidden }
                // Both ends resolve here (a cancelled drag resets the @GestureState and the detent simply stays put).
                settling = true
                withAnimation(spring) { feed.detent = next }
                if next == .hidden, model.barHidden { withAnimation(spring) { model.barHidden = false } }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { settling = false }
            }
    }
}

/// The Feed sheet's touch area: the whole sheet except the bottom strip where the nav floats over it.
nonisolated struct FeedAboveNav: Shape {
    var cut: CGFloat
    func path(in rect: CGRect) -> Path {
        Path(CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: max(0, rect.height - cut)))
    }
}

/// Ry, Dec 18 2026: Apple Music-style mini player for a pinned audio item or text post inside the Feed,
/// sitting above the Inly Hub nav. Never shown over the daily ad screen.
struct InlyFeedPinnedBottomBar: View {
    var item: HubV6PinnedItem
    var onClose: () -> Void
    @Bindable private var feed = HubV6FeedState.shared

    var body: some View {
        HStack(spacing: 12) {
            // Apple Music-style rounded square artwork tile with #690008 Inly Red accent.
            ZStack {
                LinearGradient(
                    colors: [Color.hubInlyRed, Color.black.opacity(0.92)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                Image(systemName: item.kind == .audio ? "waveform" : "text.quote")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Color.white)
            }
            .frame(width: 40, height: 40)
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))

            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                    .font(.inly(14, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .lineLimit(1)
                Text(item.subtitle)
                    .font(.inly(12))
                    .foregroundStyle(Color.white.opacity(0.62))
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            if item.kind == .audio {
                Button {
                    withAnimation(.easeOut(duration: 0.15)) { feed.pinnedAudioPlaying.toggle() }
                } label: {
                    Image(systemName: feed.pinnedAudioPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Color.white)
                        .frame(width: 34, height: 34)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(feed.pinnedAudioPlaying ? "Pause" : "Play")
            } else {
                Image(systemName: "pin.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.hubInlyRed)
                    .frame(width: 26, height: 34)
                    .accessibilityHidden(true)
            }

            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.75))
                    .frame(width: 32, height: 34)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Unpin")
        }
        .padding(.leading, 8)
        .padding(.trailing, 8)
        .frame(height: 56)
        .glassEffect(.regular.tint(Color.black.opacity(0.45)), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("feed.pinnedMiniPlayer")
        .accessibilityLabel("Pinned to Feed: \(item.title)")
    }
}

/// Docked liquid glass window for video, live stream, or photo/picture media (Ry, Dec 18 2026).
/// Top pill turns #690008 Inly Red when Mind is listening; includes expand, close, avatar, Heart, and Share.
/// Ry, Dec 18 2026, 3:57-3:59 AM: one scaling system with the Feed sheet; drag the top pill to resize; swipe the
/// tab away and it keeps playing; Heart and Share fade out as the window gets small.
struct HubV6DockWindow: View {
    var docked: HubV6Docked
    var mindListening: Bool = false
    /// 0 at half screen, 1 at full screen or closed.
    var blend: CGFloat = 1
    var cardWidth: CGFloat = 370
    /// Ry, Dec 18 2026, 4:39 AM: extra glass below the footer, running down behind the nav to the fixed bottom.
    var bottomExtension: CGFloat = 0
    var onClose: () -> Void
    @Bindable private var feed = HubV6FeedState.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var engagement = InlyFeedPostEngagementStore.shared

    /// Half-screen Feed: video on the left with the details beside it. Otherwise the normal full-width pinned player.
    private var split: Bool { blend < 0.5 }

    private var spring: Animation { reduceMotion ? .easeOut(duration: 0.18) : .spring(response: 0.42, dampingFraction: 0.86) }

    private var mediaHeight: CGFloat {
        if split {
            return HubV6DockScale.mediaHeight(detent: feed.dockDetent, blend: blend, drag: feed.dockLiveDrag)
        }
        return HubV6DockScale.wideMediaHeight(cardWidth: cardWidth, detent: feed.dockDetent, drag: feed.dockLiveDrag)
    }

    private var reveal: CGFloat { split ? HubV6DockScale.actionReveal(mediaHeight: mediaHeight) : 1 }

    private var shareItem: InlyShareItem {
        InlyShareItem(
            kind: .wordOfTheDay,
            publicID: docked.postKey,
            title: "Inly · \(docked.title)",
            caption: docked.subtitle,
            existingURL: docked.shareURL
        )
    }

    var body: some View {
        let h = mediaHeight
        let r = reveal
        let liked = engagement.isLiked(docked.postKey)
        VStack(alignment: .leading, spacing: 8) {
            // Top centered Mind-listening pill: subtle white normally, #690008 Inly Red when Mind is listening.
            // Drag it up or down to scale the window; swipe it sideways to tuck the tab away (still playing).
            Capsule()
                .fill(mindListening ? Color.hubInlyRed : Color.white.opacity(0.45))
                .frame(width: 36, height: 4)
                .frame(maxWidth: .infinity)
                .padding(.top, 2)
                .frame(height: 14)
                .contentShape(Rectangle())
                .gesture(pillDrag)
                .accessibilityIdentifier("feed.dock.mindPill")
                .accessibilityLabel(mindListening ? "Mind is listening" : "Docked media")

            if split {
            // Ry, Dec 18 2026, 4:26 AM: the video sits on the LEFT, filling its side with no black side bars,
            // and the post details with expand/close sit beside it on the RIGHT.
            GeometryReader { geo in
                let leftW = (geo.size.width * 0.56).rounded()
                HStack(alignment: .top, spacing: 10) {
                    Group {
                        switch docked.media {
                        case .video(let url):
                            // Same AVPlayer instance across full, half and hidden, so playback continues.
                            HubV6DockFillPlayer(player: HubV6FeedState.shared.dockedPlayer)
                                .onAppear { _ = HubV6FeedState.shared.activeDockedPlayer(for: url) }
                                .onChange(of: url) { _, newURL in _ = HubV6FeedState.shared.activeDockedPlayer(for: newURL) }
                        case .photo(let data):
                            if let img = UIImage(data: data) {
                                Image(uiImage: img)
                                    .resizable()
                                    .scaledToFill()
                            } else {
                                Color.white.opacity(0.08)
                            }
                        }
                    }
                    .frame(width: leftW, height: h)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay {
                        if case .video = docked.media {
                            InlyFeedEdgeHoldSpeed(player: { HubV6FeedState.shared.dockedPlayer })
                        }
                    }
                    .overlay(alignment: .top) {
                        if let rate = feed.holdSpeed {
                            InlyFeedSpeedPill(rate: rate).padding(.top, 10)
                        }
                    }
                    .accessibilityIdentifier("feed.dock.media")

                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) {
                            Spacer(minLength: 0)
                            Button {
                                withAnimation(spring) {
                                    feed.dockDetent = feed.dockDetent == .expanded ? .standard : .expanded
                                }
                            } label: {
                                Image(systemName: feed.dockDetent == .expanded ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(Color.white)
                                    .frame(width: 30, height: 30)
                            }
                            .buttonStyle(.plain)
                            .glassEffect(.regular.interactive(), in: Circle())
                            .accessibilityLabel(feed.dockDetent == .expanded ? "Shrink docked media" : "Expand docked media")
                            .accessibilityIdentifier("feed.dock.expand")

                            // Only x ends playback.
                            Button(action: onClose) {
                                Image(systemName: "xmark")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(Color.white)
                                    .frame(width: 30, height: 30)
                            }
                            .buttonStyle(.plain)
                            .glassEffect(.regular.interactive(), in: Circle())
                            .accessibilityLabel("Close docked media")
                            .accessibilityIdentifier("feed.dock.close")
                        }

                        Spacer(minLength: 0)

                        HStack(spacing: 8) {
                            Circle()
                                .fill(
                                    LinearGradient(
                                        colors: [Color.hubInlyRed.opacity(0.85), Color.white.opacity(0.14)],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                )
                                .frame(width: 28, height: 28)
                                .overlay {
                                    Text(docked.authorInitials)
                                        .font(.inly(10, weight: .semibold))
                                        .foregroundStyle(Color.white)
                                }
                                .accessibilityHidden(true)
                            Text(docked.title)
                                .font(.inly(14, weight: .semibold))
                                .foregroundStyle(Color.white)
                                .lineLimit(1)
                        }
                        Text(docked.subtitle)
                            .font(.inly(12))
                            .foregroundStyle(Color.white.opacity(0.66))
                            .lineLimit(3)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.bottom, 2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .frame(height: h, alignment: .top)
                    .accessibilityIdentifier("feed.dock.details")
                }
            }
            .frame(height: h)

            // Ry, Dec 18 2026, 4:26 AM: the full action row (Heart, Marks, Repost, Share) still fits at the bottom
            // of the half-screen docked card; it only fades out when the window is dragged smaller than that.
            if r > 0.05 {
                InlyFeedPostActionRow(postKey: docked.postKey, shareItem: shareItem)
                    .padding(.horizontal, 4)
                    .frame(height: 34 * r)
                    .opacity(Double(r))
                    .clipped()
                    .allowsHitTesting(r > 0.5)
                    .accessibilityHidden(r < 0.5)
                    .accessibilityIdentifier("feed.dock.actions")
            }
            } else {
                wideMedia(height: h)
                wideFooter(liked: liked)
            }
        }
        .padding(10)
        .padding(.bottom, max(0, bottomExtension))
        // Cleaner, more translucent liquid glass for the docked window.
        .glassEffect(.regular.tint(Color.black.opacity(0.18)), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("feed.dockWindow")
    }

    /// Normal pinned player: full-width 16:9 video, filled edge to edge, expand/close tucked top-right.
    private func wideMedia(height h: CGFloat) -> some View {
        ZStack(alignment: .topTrailing) {
            Group {
                switch docked.media {
                case .video(let url):
                    HubV6DockFillPlayer(player: HubV6FeedState.shared.dockedPlayer)
                        .onAppear { _ = HubV6FeedState.shared.activeDockedPlayer(for: url) }
                        .onChange(of: url) { _, newURL in _ = HubV6FeedState.shared.activeDockedPlayer(for: newURL) }
                case .photo(let data):
                    if let img = UIImage(data: data) {
                        Image(uiImage: img).resizable().scaledToFill()
                    } else {
                        Color.white.opacity(0.08)
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: h)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay {
                if case .video = docked.media {
                    InlyFeedEdgeHoldSpeed(player: { HubV6FeedState.shared.dockedPlayer })
                }
            }
            .overlay(alignment: .top) {
                if let rate = feed.holdSpeed {
                    InlyFeedSpeedPill(rate: rate).padding(.top, 10)
                }
            }

            HStack(spacing: 8) {
                Button {
                    withAnimation(spring) {
                        feed.dockDetent = feed.dockDetent == .expanded ? .standard : .expanded
                    }
                } label: {
                    Image(systemName: feed.dockDetent == .expanded ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.white)
                        .frame(width: 32, height: 32)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: Circle())
                .accessibilityLabel(feed.dockDetent == .expanded ? "Shrink docked media" : "Expand docked media")
                .accessibilityIdentifier("feed.dock.expand")

                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.white)
                        .frame(width: 32, height: 32)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: Circle())
                .accessibilityLabel("Close docked media")
                .accessibilityIdentifier("feed.dock.close")
            }
            .padding(8)
        }
    }

    /// Normal pinned player footer: avatar, @handle, caption, Heart and Share.
    private func wideFooter(liked: Bool) -> some View {
        HStack(spacing: 10) {
            Circle()
                .fill(
                    LinearGradient(
                        colors: [Color.hubInlyRed.opacity(0.85), Color.white.opacity(0.14)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .frame(width: 32, height: 32)
                .overlay {
                    Text(docked.authorInitials)
                        .font(.inly(11, weight: .semibold))
                        .foregroundStyle(Color.white)
                }
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(docked.title)
                    .font(.inly(14, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .lineLimit(1)
                Text(docked.subtitle)
                    .font(.inly(12))
                    .foregroundStyle(Color.white.opacity(0.62))
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            Button {
                withAnimation(.easeOut(duration: 0.15)) { engagement.toggleLike(docked.postKey) }
            } label: {
                Image(systemName: liked ? "heart.fill" : "heart")
                    .font(.system(size: 16, weight: .regular))
                    .foregroundStyle(liked ? Color.hubInlyRed : Color.white.opacity(0.8))
                    .frame(width: 34, height: 34)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(liked ? "Unlike" : "Like")
            .accessibilityIdentifier("feed.dock.like")
            Button {
                HubV6FeedState.shared.shareItem = shareItem
            } label: {
                Image(systemName: "square.and.arrow.up")
                    .font(.system(size: 15.5, weight: .regular))
                    .foregroundStyle(Color.white.opacity(0.8))
                    .frame(width: 34, height: 34)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Share")
            .accessibilityIdentifier("feed.dock.share")
        }
        .padding(.horizontal, 4)
        .frame(height: 34)
        .accessibilityIdentifier("feed.dock.footer")
    }

    private var pillDrag: some Gesture {
        DragGesture(minimumDistance: 6, coordinateSpace: .global)
            .onChanged { v in
                if abs(v.translation.width) > abs(v.translation.height) * 1.3 {
                    feed.dockSwipeX = v.translation.width
                    feed.dockLiveDrag = 0
                } else {
                    feed.dockLiveDrag = v.translation.height
                    feed.dockSwipeX = 0
                }
            }
            .onEnded { v in
                let horizontal = abs(v.translation.width) > abs(v.translation.height) * 1.3
                if horizontal {
                    let flung = abs(v.translation.width) > 80 || abs(v.predictedEndTranslation.width) > 180
                    withAnimation(spring) {
                        feed.dockSwipeX = 0
                        if flung { feed.dockSwipedAway = true }
                    }
                    return
                }
                let current = HubV6DockScale.mediaHeight(detent: feed.dockDetent, blend: blend, drag: v.translation.height)
                let projected = current - v.predictedEndTranslation.height * 0.15 + v.translation.height * 0.15
                // Dragging down past compact tucks the tab away; the media keeps playing.
                let tuck = v.translation.height > 0 && (current <= HubV6DockScale.minMedia + 1 && v.translation.height > 40
                                                        || v.predictedEndTranslation.height > 220)
                withAnimation(spring) {
                    feed.dockLiveDrag = 0
                    if tuck {
                        feed.dockSwipedAway = true
                    } else {
                        feed.dockDetent = HubV6DockScale.nearestDetent(mediaHeight: projected, blend: blend)
                    }
                }
            }
    }
}

/// Docked media on the left side of the docked card, filled edge to edge (no black side bars).
/// Uses the one shared AVPlayer from HubV6FeedState, so playback continues across Feed sizes.
private struct HubV6DockFillPlayer: UIViewRepresentable {
    let player: AVPlayer?

    func makeUIView(context: Context) -> FillView {
        let v = FillView()
        v.backgroundColor = .clear
        v.playerLayer.videoGravity = .resizeAspectFill
        v.playerLayer.player = player
        v.clipsToBounds = true
        return v
    }

    func updateUIView(_ v: FillView, context: Context) {
        if v.playerLayer.player !== player { v.playerLayer.player = player }
    }

    final class FillView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }
}

// MARK: - Composer and the long-press send menu

struct HubV6ComposerBar: View {
    @Bindable var feed: HubV6FeedState
    @FocusState private var focused: Bool

    private var trimmedDraft: String {
        feed.draft.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    private var canSend: Bool { !trimmedDraft.isEmpty }

    var body: some View {
        HStack(spacing: 8) {
            if feed.typing {
                Menu {
                    HubV6NativeSendItems(feed: feed)
                } label: {
                    Image(systemName: "plus")
                        .font(.inly(15, weight: .medium))
                        .foregroundStyle(Color.white)
                        .frame(width: CGFloat(HubV6Composer.captionHeight), height: CGFloat(HubV6Composer.captionHeight))
                }
                .glassEffect(.regular.interactive(), in: Circle())
                .accessibilityLabel("Attach")

                HStack(spacing: 6) {
                    TextField("Make a Mark", text: $feed.draft)
                        .focused($focused)
                        .font(.inly(15))
                        .foregroundStyle(Color.white)
                        .submitLabel(.return)   // no system-blue send key
                        .tint(Color(hubHex: HubV6Composer.sendHex))   // caret in Inly Red, never blue
                        .onSubmit { send(to: nil) }
                    Button {
                        HubHaptics.select()
                        feed.cameraInitialMode = .photo
                        feed.showingCamera = true
                    } label: {
                        Image(systemName: "camera")
                            .font(.inly(13, weight: .medium))
                            .foregroundStyle(Color.white.opacity(0.85))
                            .frame(width: 28, height: 28)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Open camera")
                    Button {
                        HubHaptics.select()
                        feed.pickingVideo = true
                    } label: {
                        Image(systemName: "photo")
                            .font(.inly(13, weight: .medium))
                            .foregroundStyle(Color.white.opacity(0.75))
                            .frame(width: 28, height: 28)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Attach media")
                }
                .padding(.leading, 14)
                .padding(.trailing, 8)
                .frame(height: CGFloat(HubV6Composer.captionHeight))
                .glassEffect(.regular, in: Capsule())

                sendButton
            } else {
                // Compact liquid-glass Make a Mark pill (183 x 42 pt; smaller icons per Ry Dec 18 4:37 AM).
                Button {
                    HubHaptics.select()
                    feed.typing = true
                    focused = true
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "plus").font(.inly(11.5, weight: .medium))
                        Text("Make a Mark").font(.inly(13, weight: .medium))
                        Spacer(minLength: 0)
                        Image(systemName: "photo").font(.inly(10.5))
                    }
                    .foregroundStyle(Color.white.opacity(0.88))
                    .padding(.horizontal, 12)
                    .frame(width: CGFloat(HubV6Composer.captionWidth), height: CGFloat(HubV6Composer.captionHeight))
                }
                .glassEffect(.regular.interactive(), in: Capsule())
                // Only the visible field takes the tap (and starts typing).
                .contentShape(Capsule())
                .accessibilityLabel("Make a Mark")
            }
        }
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity)
        .onChange(of: focused) { _, now in
            // Back to the Feed when the keyboard goes away.
            if !now { withAnimation(.spring(response: 0.35, dampingFraction: 0.9)) { feed.typing = false } }
        }
        .onChange(of: feed.typing) { _, now in if now { focused = true } }
        // The screenshot hook sets typing before this view exists, so onChange never fires: focus on appear too.
        .task {
            // The screenshot hook sets typing before this view exists; focus once the field is on screen.
            guard feed.typing else { return }
            try? await Task.sleep(for: .milliseconds(600))
            focused = true
        }
    }

    /// Solid Inly Red (#690008). Tap sends; long-press opens "Send to".
    private var sendButton: some View {
        Image(systemName: "arrow.up")
            .font(.inly(15, weight: .bold))
            .foregroundStyle(Color.white.opacity(canSend ? 1 : 0.65))
            .frame(width: CGFloat(HubV6Composer.sendDiameter), height: CGFloat(HubV6Composer.sendDiameter))
            .background(Circle().fill(Color(hubHex: HubV6Composer.sendHex).opacity(canSend ? 1 : 0.55)))
            .contentShape(Circle())
            .animation(.easeOut(duration: 0.16), value: canSend)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { feed.sendAnchor = $0 }
            .onTapGesture { send(to: nil) }
            .contextMenu { HubV6NativeSendItems(feed: feed) }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Send")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction(named: "Send to") { openMenu() }
    }

    private func openMenu() {
        HubHaptics.open()
        withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) { feed.sendMenu = true }
    }

    private func send(to target: String?) {
        let text = trimmedDraft
        guard !text.isEmpty else { return }
        HubHaptics.select()
        HubV6SendRouter.send(itemID: target ?? "text", text: text)
        #if !INLY_ADMIN
        // A mark sent from the Feed composer goes under the post whose comments were opened, or under Word of the Day.
        if target == nil {
            InlyFeedMarkStore.shared.add(text: text, to: InlyFeedMarkStore.shared.selectedPost ?? "word")
            // Ry, Dec 18 2026: a post that carries a YouTube link shows in the Feed with YouTube's embedded player.
            InlyFeedVideoPostStore.shared.addTextPostIfYouTube(text)
        }
        #endif
        feed.draft = ""
    }
}

/// Where a send goes. Ry's own share feature was not found in this tree, so every row posts one notification
/// (.inlyHubSend) that his share code can observe. Nothing leaves the phone from here.
enum HubV6SendRouter {
    @MainActor static func send(itemID: String, text: String) {
        NotificationCenter.default.post(name: .inlyHubSend, object: nil, userInfo: ["item": itemID, "text": text])
    }
}

extension HubV6SendRouter {
    /// A post shared to Mind or Zoey: the same notification as the send menu, marked as a share. Stays on the phone.
    @MainActor static func share(to target: String, text: String) {
        NotificationCenter.default.post(name: .inlyHubSend, object: nil, userInfo: ["item": target, "text": text, "source": "share"])
    }
}

extension Notification.Name {
    static let inlyHubSend = Notification.Name("inly.hub.send")
}

struct HubV6SendMenu: View {
    @Bindable var feed: HubV6FeedState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    var body: some View {
        GeometryReader { geo in
            let W = geo.size.width, H = geo.size.height
            let kbTop0 = feed.keyboardHeight > 0 ? H - feed.keyboardHeight : H
            // No measured send button (opened by the screenshot hook): the composer sits on the keyboard.
            let composerTop = kbTop0 - CGFloat(HubV6Composer.captionHeight) - 2 * CGFloat(HubV6Composer.gap)
            let anchor = feed.sendAnchor == .zero ? CGRect(x: W - 60, y: composerTop, width: 42, height: 42) : feed.sendAnchor
            let pw = min(CGFloat(HubV6Send.panelWidth(screenWidth: Double(W))), anchor.minX - 8 - CGFloat(HubV6Send.margin))
            let ph = CGFloat(HubV6Send.panelHeight)
            let minY = HubV6Screen.safeTop + CGFloat(HubV6Feed.logoBlock)
            // Fully above the keyboard and the composer: bottom clamped to the send button's top, top below the logo.
            let kbTop = feed.keyboardHeight > 0 ? H - feed.keyboardHeight : H
            let bottomLimit = min(anchor.minY - 8, kbTop - 8)
            let avail = max(120, bottomLimit - minY)
            let shownH = min(ph, avail)
            let py = max(minY, bottomLimit - shownH)
            ZStack(alignment: .topLeading) {
                ZStack { Rectangle().fill(.ultraThinMaterial); Color.black.opacity(0.4) }
                    .environment(\.colorScheme, .dark)
                    .opacity(shown ? 1 : 0)
                    .mask(alignment: .top) {
                        VStack(spacing: 0) {
                            Rectangle()
                            Color.clear.frame(height: max(0, H - composerTop + 4))
                        }
                    }
                    .onTapGesture { close() }
                    .accessibilityLabel("Dismiss")
                    .accessibilityAddTraits(.isButton)
                ScrollView {
                  VStack(alignment: .leading, spacing: 0) {
                    Text(HubV6Send.header)
                        .font(.inly(14, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.6))
                        .frame(height: CGFloat(HubV6Send.headerHeight))
                        .padding(.horizontal, 18)
                        .accessibilityAddTraits(.isHeader)
                    // "Send to" heads only Mind and Zoey (Ry, 13 Dec 2026, 10:36 PM).
                    ForEach(HubV6Send.items.filter { $0.kind == .target }, id: \.id) { item in row(item) }
                    // Thin hairline divider, like an iOS context menu, before the attach rows (no label).
                    Rectangle()
                        .fill(Color.white.opacity(0.12))
                        .frame(height: 1 / 3)
                        .padding(.vertical, CGFloat((HubV6Send.dividerBlock - 1.0 / 3.0) / 2))
                        .accessibilityHidden(true)
                    ForEach(HubV6Send.items.filter { $0.kind != .target }, id: \.id) { item in row(item) }
                  }
                  .padding(.vertical, CGFloat(HubV6Send.verticalPad))
                }
                .scrollIndicators(.hidden)
                .scrollBounceBehavior(.basedOnSize)
                .frame(width: pw, height: shownH, alignment: .top)
                .background {
                    RoundedRectangle(cornerRadius: CGFloat(HubV6Send.corner), style: .continuous)
                        .fill(.ultraThinMaterial)
                        .overlay(RoundedRectangle(cornerRadius: CGFloat(HubV6Send.corner), style: .continuous).fill(Color.white.opacity(0.06)))
                        .environment(\.colorScheme, .dark)
                }
                .scaleEffect(shown ? 1 : 0.15, anchor: .bottomTrailing)
                .opacity(shown ? 1 : 0)
                .offset(x: CGFloat(HubV6Send.margin), y: py)
            }
        }
        .ignoresSafeArea()
        .onAppear { withAnimation(reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.32, dampingFraction: 0.8)) { shown = true } }
    }

    private func row(_ item: HubSendItem) -> some View {
        HStack(spacing: 16) {
            ZStack {
                Circle().fill(Color.white.opacity(0.12))
                icon(item)
            }
            .frame(width: CGFloat(HubV6Send.iconSize), height: CGFloat(HubV6Send.iconSize))
            Text(item.title)
                .font(.inly(CGFloat(HubV6Send.labelSize)))
                .foregroundStyle(Color.white)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .frame(height: CGFloat(HubV6Send.rowHeight))
        .contentShape(Rectangle())
        .onTapGesture { pick(item) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.kind == .target ? "Send to \(item.title)" : item.title)
        .accessibilityAddTraits(.isButton)
    }

    @ViewBuilder
    private func icon(_ item: HubSendItem) -> some View {
        switch item.id {
        case "mind": HubV6MindDots().frame(width: 22, height: 22)
        case "zoey": Image("InlyLogo").renderingMode(.original).resizable().interpolation(.high).scaledToFit().frame(width: 30, height: 30)   // the existing high-res asset, never redrawn
        default:
            Image(systemName: item.symbol ?? "circle").font(.inly(19)).foregroundStyle(Color.white)
        }
    }

    private func pick(_ item: HubSendItem) {
        HubHaptics.play(.pickCommit)
        HubV6SendRouter.send(itemID: item.id, text: feed.draft)
        if item.kind == .target { feed.draft = "" }
        close()
    }

    private func close() {
        withAnimation(reduceMotion ? .easeOut(duration: 0.12) : .spring(response: 0.26, dampingFraction: 0.9)) {
            shown = false
        } completion: {
            feed.sendMenu = false
        }
    }
}

/// The share sheet for a Feed post: Mind and Zoey as direct targets at the top, then the standard iOS share sheet and Copy.
struct HubV6ShareSheet: View {
    @Bindable var feed: HubV6FeedState
    var item: InlyShareItem
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false
    @State private var copied = false

    private var text: String { HubV6Share.shareText(title: item.title, caption: item.caption) }

    var body: some View {
        GeometryReader { geo in
            let W = geo.size.width
            let ph = CGFloat(HubV6Share.panelHeight())
            let bottom = HubV6Screen.navTop - 10
            ZStack(alignment: .topLeading) {
                ZStack { Rectangle().fill(.ultraThinMaterial); Color.black.opacity(0.4) }
                    .environment(\.colorScheme, .dark)
                    .opacity(shown ? 1 : 0)
                    .onTapGesture { close() }
                    .accessibilityLabel("Dismiss")
                    .accessibilityAddTraits(.isButton)
                VStack(spacing: 0) {
                    Text(HubV6Share.header)
                        .font(.inly(14, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.6))
                        .frame(height: 28)
                        .accessibilityAddTraits(.isHeader)
                    HStack(spacing: 28) {
                        ForEach(HubV6Share.targets, id: \.id) { t in target(t) }
                    }
                    .padding(.top, 24)
                    Divider().overlay(Color.white.opacity(0.12)).padding(.top, 14).padding(.horizontal, 18)
                    actionRow(HubV6Share.systemRowTitle, symbol: "square.and.arrow.up") { feed.systemShare = true }
                    actionRow(copied ? "Copied" : HubV6Share.copyRowTitle(hasLink: item.canCopyLink), symbol: "doc.on.doc") { copy() }
                    Spacer(minLength: 0)
                }
                .padding(.top, 8)
                .frame(width: W - 2 * CGFloat(HubV6Share.sideEdge), height: ph)
                .background {
                    RoundedRectangle(cornerRadius: CGFloat(HubV6Share.corner), style: .continuous)
                        .fill(.ultraThinMaterial)
                        .overlay(RoundedRectangle(cornerRadius: CGFloat(HubV6Share.corner), style: .continuous).fill(Color.white.opacity(0.06)))
                        .overlay(RoundedRectangle(cornerRadius: CGFloat(HubV6Share.corner), style: .continuous).strokeBorder(Color.white.opacity(0.10), lineWidth: 0.5))
                        .environment(\.colorScheme, .dark)
                }
                .scaleEffect(shown ? 1 : 0.9, anchor: .bottom)
                .opacity(shown ? 1 : 0)
                .offset(x: CGFloat(HubV6Share.sideEdge), y: bottom - ph)
            }
        }
        .ignoresSafeArea()
        .onAppear { withAnimation(reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.34, dampingFraction: 0.84)) { shown = true } }
        .sheet(isPresented: $feed.systemShare, onDismiss: { close() }) {
            InlyActivitySheet(items: [text] + (item.link.map { [$0] as [Any] } ?? []))
                .presentationDetents([.medium, .large])
        }
    }

    private func target(_ t: HubSendItem) -> some View {
        Button { pick(t) } label: {
            VStack(spacing: 8) {
                ZStack {
                    Circle().fill(Color.white.opacity(0.12))
                    if t.id == "mind" { HubV6MindDots().frame(width: 28, height: 28) }
                    else { Image("InlyLogo").renderingMode(.original).resizable().interpolation(.high).scaledToFit().frame(width: 41, height: 41) }   // the existing high-res asset, never redrawn
                }
                .frame(width: CGFloat(HubV6Share.targetIcon), height: CGFloat(HubV6Share.targetIcon))
                Text(t.title).font(.inly(14, weight: .medium)).foregroundStyle(Color.white)
            }
            .frame(minWidth: 72, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Share to \(t.title)")
    }

    private func actionRow(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: symbol).font(.inly(18)).foregroundStyle(Color.white).frame(width: 28)
                Text(title).font(.inly(17)).foregroundStyle(Color.white)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 24)
            .frame(height: CGFloat(HubV6Share.rowHeight))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func pick(_ t: HubSendItem) {
        HubHaptics.play(.pickCommit)
        HubV6SendRouter.share(to: t.id, text: text)   // in-app only; nothing leaves the phone
        close()
    }

    private func copy() {
        UIPasteboard.general.string = item.link?.absoluteString ?? text
        HubHaptics.play(.pickCommit)
        copied = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { close() }
    }

    private func close() {
        withAnimation(reduceMotion ? .easeOut(duration: 0.12) : .spring(response: 0.26, dampingFraction: 0.9)) {
            shown = false
        } completion: {
            feed.shareItem = nil
            feed.systemShare = false
        }
    }
}

/// The share button on a Feed post: at least 44 x 44 pt.
struct HubV6PostShareButton: View {
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: "square.and.arrow.up")
                .font(.inly(16, weight: .regular))
                .foregroundStyle(Color.white.opacity(0.75))
                .frame(width: CGFloat(HubV6Share.buttonSize), height: CGFloat(HubV6Share.buttonSize))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Share")
    }
}

/// Mind as a send target: a small cluster of #690008 dots (Mind's dots are Inly Red only).
struct HubV6MindDots: View {
    var body: some View {
        let red = Color.hubInlyRed
        return Canvas { ctx, size in
            let pts: [(Double, Double, Double)] = [(0.5, 0.5, 0.16), (0.5, 0.14, 0.1), (0.82, 0.32, 0.1), (0.82, 0.68, 0.1),
                                                   (0.5, 0.86, 0.1), (0.18, 0.68, 0.1), (0.18, 0.32, 0.1)]
            for (x, y, r) in pts {
                let d = r * Double(size.width)
                let rect = CGRect(x: x * Double(size.width) - d / 2, y: y * Double(size.height) - d / 2, width: d, height: d)
                ctx.fill(Path(ellipseIn: rect), with: .color(red))
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Settings > Hold menus

/// Settings > Hold menus: "Icons and text" (default) or "Icons only". VoiceOver names stay either way.
struct HubV6HoldMenusPage: View {
    @AppStorage(HubHoldLabelMode.settingsKey) private var modeRaw = HubHoldLabelMode.defaultMode.rawValue
    @AppStorage(HubHoldMenuLayout.settingsKey) private var layoutRaw = HubHoldMenuLayout.defaultLayout.rawValue

    var body: some View {
        Form {
            // Native inline Picker: Side-by-side (icon beside text) or Stacked (icon above text) in the Home and LUV hold menus.
            Section {
                Picker("Layout", selection: $layoutRaw) {
                    ForEach(HubHoldMenuLayout.allCases, id: \.self) { l in Text(l.title).tag(l.rawValue) }
                }
                .pickerStyle(.inline)
                .labelsHidden()
                .accessibilityIdentifier("settings.holdMenus.layout")
            } header: {
                Text("Home and LUV menus")
            } footer: {
                Text("Side-by-side puts each icon beside its text. Stacked centers each icon above its text.")
            }
            Section {
                ForEach(HubHoldLabelMode.allCases, id: \.self) { m in
                    Button { modeRaw = m.rawValue } label: {
                        HStack {
                            Text(m.title).foregroundStyle(Color(uiColor: .label))
                            Spacer()
                            if HubHoldLabelMode.from(modeRaw) == m {
                                Image(systemName: "checkmark").font(.inly(16, weight: .semibold)).foregroundStyle(Color.hubInlyRed)
                            }
                        }
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(HubHoldLabelMode.from(modeRaw) == m ? [.isButton, .isSelected] : .isButton)
                }
            } footer: {
                Text("Labels are hidden in hold menus. VoiceOver still reads each name.")
            }
        }
        .navigationTitle("Hold menus")
        .navigationBarTitleDisplayMode(.large)
    }
}
#endif

// MARK: - Native iOS menus (Ry, 14 Dec 2026: use what Apple provides)

/// Send / + menu contents as a stock system menu: a "Send to" section (Mind, Zoey), then Photos, Videos, Files, Text.
struct HubV6NativeSendItems: View {
    @Bindable var feed: HubV6FeedState
    var body: some View {
        Section(HubV6Send.header) {
            ForEach(HubV6Send.items.filter { $0.kind == .target }, id: \.id) { item in
                Button { pick(item) } label: { sendLabel(item) }
                    .accessibilityLabel("Send to \(item.title)")
            }
        }
        Section {
            ForEach(HubV6Send.items.filter { $0.kind != .target }, id: \.id) { item in
                Button { pick(item) } label: { Label(item.title, systemImage: item.symbol ?? "circle") }
            }
        }
    }

    @ViewBuilder
    private func sendLabel(_ item: HubSendItem) -> some View {
        if item.id == "zoey" {
            Label { Text(item.title) } icon: { Image("InlyLogo").renderingMode(.original) }
        } else {
            // Mind keeps its #690008 dot mark, rendered as-is (never tinted by the menu).
            Label { Text(item.title) } icon: { Image(uiImage: HubV6MenuIcon.mind) }
        }
    }

    private func pick(_ item: HubSendItem) {
        HubHaptics.play(.pickCommit)
        if item.id == "photos" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                feed.cameraInitialMode = .photo
                feed.showingCamera = true
            }
            return
        }
        if item.id == "videos" {
            // Ry, Dec 18 2026: post a video that plays inside the post with Apple's player.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { feed.pickingVideo = true }
            return
        }
        HubV6SendRouter.send(itemID: item.id, text: feed.draft)
        if item.kind == .target { feed.draft = "" }
    }
}

/// Home, LUV and H3r nav icons all get the same native context menu (Ry, 14 Dec 2026): a real long press opens it, a tap
/// still switches island, the system blurs the whole screen including the keyboard, and a tap outside dismisses it.
struct HubV6SlotHold: ViewModifier {
    let slot: HubV6Slot
    @Bindable var model: HubModel
    @AppStorage(HubHoldMenuLayout.settingsKey) private var layoutRaw = HubHoldMenuLayout.defaultLayout.rawValue
    private var layout: HubHoldMenuLayout { HubHoldMenuLayout.from(layoutRaw) }

    func body(content: Content) -> some View {
        content.contextMenu {
            if layout == .stacked {
                // One native ControlGroup per item: each is its own full-width row with the icon centered above its
                // label, so the items form a single vertical column (a shared ControlGroup lays them side by side).
                ForEach(HubV6Hold.items(slot), id: \.id) { item in
                    ControlGroup { holdItems([item]) }
                }
            } else {
                holdItems(HubV6Hold.items(slot))
            }
        }
    }

    @ViewBuilder private func holdItems(_ items: [HubHoldItem]) -> some View {
        ForEach(items, id: \.id) { item in
            Button { pick(item) } label: {
                if let sym = item.symbol { Label(item.title, systemImage: sym) }
                else if let img = HubV6MenuIcon.luv(item.id) ?? HubV6MenuIcon.world(item.id) { Label { Text(item.title) } icon: { Image(uiImage: img) } }
                else { Text(item.title) }
            }
        }
    }

    private func pick(_ item: HubHoldItem) {
        HubHaptics.play(.pickCommit)
        switch item.id {
        case "home.profile": model.showProfile()
        case "home.sessions": model.showSessions()
        case "home.memory": model.memoriesToken += 1
        case "home.settings": model.showSettings()
        case "luv.collections": model.switchLuvWorld(.collections)
        case "luv.lookbook": model.switchLuvWorld(.lookbook)
        case "luv.drops": model.switchLuvWorld(.drops)
        case "her.bloodbook": model.switchWorld(.bloodbook)
        case "her.redroom": model.switchWorld(.redroom)
        default: break
        }
    }
}

/// Menu icons rendered from the existing marks into images that keep their own colours (alwaysOriginal).
@MainActor
enum HubV6MenuIcon {
    static let mind: UIImage = render(HubV6MindDots().frame(width: 22, height: 22))
    static func luv(_ id: String) -> UIImage? {
        let world: LuvWorld
        switch id {
        case "luv.collections": world = .collections
        case "luv.lookbook": world = .lookbook
        case "luv.drops": world = .drops
        default: return nil
        }
        return render(LuvWorldMark(world: world, size: 18).frame(width: 22, height: 22))
    }
    /// H3r's two worlds: the same marks the old hold panel drew, rendered as they are.
    static func world(_ id: String) -> UIImage? {
        switch id {
        case "her.bloodbook": return render(WorldMark(world: .bloodbook).frame(width: 26, height: 26))
        case "her.redroom": return render(WorldMark(world: .redroom).frame(width: 26, height: 26))
        default: return nil
        }
    }
    private static func render<V: View>(_ v: V) -> UIImage {
        let r = ImageRenderer(content: v.environment(\.colorScheme, .dark))
        r.scale = 3
        return (r.uiImage ?? UIImage()).withRenderingMode(.alwaysOriginal)
    }
}
