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
    /// A playing video docks at the bottom of the Feed in a liquid glass window.
    var docked: HubV6Docked?
    var sendMenu = false
    #if DEBUG
    /// Simulator screenshot hook (DEBUG only; release never reads it): -inlyFeedV6 full|half|typing|send|dock.
    init() {
        switch UserDefaults.standard.string(forKey: "inlyFeedV6") {
        case "full": detent = .full
        case "half": detent = .half
        case "typing": detent = .full; typing = true
        case "send": detent = .full; typing = true; sendMenu = true
        default: break
        }
    }
    #endif
    /// A Feed post being shared (the share sheet), and whether the system share sheet is up over it.
    var shareItem: InlyShareItem?
    var systemShare = false
    var sendAnchor: CGRect = .zero
    /// Height of the keyboard over the bottom of the screen (0 when hidden).
    var keyboardHeight: CGFloat = 0
    var lastOffset: CGFloat = 0
}

struct HubV6Docked: Equatable {
    var url: URL
    var title: String
    var subtitle: String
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
                    pill
                        .opacity(drag == 0 ? 1 : 0)
                        // Placed with offset, not .position: a positioned pill fills the whole layer, and its tap and drag
                        // then covered the nav, so tapping a nav button opened the Feed (Ry, 14 Dec 2026, 4:41 PM).
                        .offset(x: (W - 88) / 2, y: navTop - 12 - 22)
                }
                if feed.detent != .hidden || drag != 0 {
                    sheet(width: max(0, W - 2 * CGFloat(HubV6Feed.sideEdge)), height: max(0, H - y - CGFloat(HubV6Feed.sideEdge) - kb), navTop: navTop - y)
                        .offset(x: CGFloat(HubV6Feed.sideEdge), y: y)
                        .transition(.move(edge: .bottom))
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
        // Typing: the Feed keeps its top under the logo and shrinks above the composer on the keyboard.
        // Closed means closed: the nav comes back, whatever hid it while the Feed list was scrolled.
        .onChange(of: feed.detent) { _, now in
            if now == .hidden {
                feed.lastOffset = 0
                if model.barHidden { withAnimation(spring) { model.barHidden = false } }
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
            .onTapGesture { withAnimation(spring) { feed.detent = HubV6Feed.tap(.hidden) } }
            .gesture(dragDown, including: settling ? .subviews : .all)   // follows the finger and settles like the sheet itself (the same gesture)
            .accessibilityLabel("Feed")
            .accessibilityHint("Opens the Feed")
            .accessibilityAddTraits(.isButton)
    }

    private func sheet(width: CGFloat, height: CGFloat, navTop: CGFloat) -> some View {
        let bottomRadius = max(22, CGFloat(ConcentricNav.geometry.displayRadius) - CGFloat(HubV6Feed.sideEdge))
        let shape = UnevenRoundedRectangle(topLeadingRadius: CGFloat(HubV6Feed.topCorner), bottomLeadingRadius: bottomRadius,
                                           bottomTrailingRadius: bottomRadius, topTrailingRadius: CGFloat(HubV6Feed.topCorner), style: .continuous)
        return VStack(spacing: 0) {
            grabber
            ScrollView {
                content()
                    .padding(.bottom, 12)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y } action: { _, new in
                let delta = new - feed.lastOffset
                feed.lastOffset = new
                let hide = HubV6Nav.hidden(wasHidden: model.barHidden, offset: Double(new), delta: Double(delta))
                if hide != model.barHidden { withAnimation(spring) { model.barHidden = hide } }
            }
            if let d = feed.docked { HubV6DockWindow(docked: d) { feed.docked = nil }.padding(.horizontal, 8).padding(.top, 6) }
            HubV6ComposerBar(feed: feed)
                .padding(.vertical, CGFloat(HubV6Composer.gap))
            // Room for the nav, which floats over the bottom of the sheet (hidden by the keyboard while typing).
            // Always laid out (zero height while typing), so the composer glides back above the nav as the keyboard
            // leaves instead of jumping when the room for the nav comes back.
            Color.clear.frame(height: feed.typing ? 0 : max(0, height - navTop + CGFloat(HubV6Feed.sideEdge)))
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
        // The nav floats over the bottom of the sheet: the sheet takes no touches from the nav's top down, so every
        // nav tap reaches the nav even if the sheet is drawn above it.
        .contentShape(FeedAboveNav(cut: feed.typing ? 0 : max(0, height - navTop + CGFloat(HubV6Feed.sideEdge))), eoFill: false)
    }

    private var grabber: some View {
        Capsule().fill(Color.white.opacity(0.9))
            .frame(width: 36, height: 5)
            .frame(maxWidth: .infinity)
            .frame(height: 30)
            .contentShape(Rectangle())
            .onTapGesture { withAnimation(spring) { feed.detent = HubV6Feed.tap(feed.detent) } }
            // Drag down from the top of the Feed: half screen or hidden (the list itself keeps its own scroll).
            .gesture(dragDown, including: settling ? .subviews : .all)
            .accessibilityLabel(feed.detent == .full ? "Half screen" : "Hide Feed")
            .accessibilityAddTraits(.isButton)
    }

    private var dragDown: some Gesture {
        DragGesture(minimumDistance: 10)
            .updating($drag) { v, s, _ in s = v.translation.height }
            .onEnded { v in
                let H = Double(HubV6Screen.size.height)
                let next = HubV6Feed.settle(from: feed.detent, translation: Double(v.translation.height),
                                            velocity: Double(v.velocity.height), screenHeight: H, safeTop: Double(HubV6Screen.safeTop))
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

/// A playing video docks at the bottom of the Feed in a liquid glass window.
struct HubV6DockWindow: View {
    var docked: HubV6Docked
    var onClose: () -> Void
    @State private var player: AVPlayer?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .topTrailing) {
                VideoPlayer(player: player)
                    .aspectRatio(16 / 10, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                Button(action: onClose) {
                    Image(systemName: "xmark").font(.inly(14, weight: .semibold)).foregroundStyle(Color.white)
                        .frame(width: 44, height: 44)
                }
                .glassEffect(.regular.interactive(), in: Circle())
                .accessibilityLabel("Close video")
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(docked.title).font(.inly(16, weight: .semibold)).foregroundStyle(Color.white)
                Text(docked.subtitle).font(.inly(14)).foregroundStyle(Color.white.opacity(0.6))
            }
            .padding(.horizontal, 6)
        }
        .padding(8)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .onAppear { let p = AVPlayer(url: docked.url); player = p; p.play() }
        .onDisappear { player?.pause() }
    }
}

// MARK: - Composer and the long-press send menu

struct HubV6ComposerBar: View {
    @Bindable var feed: HubV6FeedState
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 8) {
            if feed.typing {
                Menu {
                    HubV6NativeSendItems(feed: feed)
                } label: {
                    Image(systemName: "plus").font(.inly(18, weight: .medium)).foregroundStyle(Color.white)
                        .frame(width: 42, height: 42)
                }
                .glassEffect(.regular.interactive(), in: Circle())
                .accessibilityLabel("Attach")
                TextField("Add a comment", text: $feed.draft)
                    .focused($focused)
                    .font(.inly(16))
                    .foregroundStyle(Color.white)
                    .submitLabel(.return)   // no system-blue send key
                    .tint(Color(hubHex: HubV6Composer.sendHex))   // caret in Inly Red, never blue
                    .onSubmit { send(to: nil) }
                    .padding(.horizontal, 16)
                    .frame(height: CGFloat(HubV6Composer.captionHeight))
                    .glassEffect(.regular, in: Capsule())
                sendButton
            } else {
                // The caption line: 183 x 42 pt, no profile button.
                Button { feed.typing = true; focused = true } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "plus").font(.inly(15, weight: .medium))
                        Text("Add a comment").font(.inly(15))
                        Spacer(minLength: 0)
                        Image(systemName: "photo").font(.inly(14))
                    }
                    .foregroundStyle(Color.white.opacity(0.85))
                    .padding(.horizontal, 14)
                    .frame(width: CGFloat(HubV6Composer.captionWidth), height: CGFloat(HubV6Composer.captionHeight))
                }
                .glassEffect(.regular.interactive(), in: Capsule())
                // Only the visible field takes the tap (and starts typing).
                .contentShape(Capsule())
                .accessibilityLabel("Add a comment")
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

    /// Solid Inly Red. Tap sends; long-press opens "Send to".
    private var sendButton: some View {
        Image(systemName: "arrow.up")
            .font(.inly(17, weight: .bold))
            .foregroundStyle(Color.white)
            .frame(width: CGFloat(HubV6Composer.sendDiameter), height: CGFloat(HubV6Composer.sendDiameter))
            .background(Circle().fill(Color(hubHex: HubV6Composer.sendHex)))
            .contentShape(Circle())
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
        HubV6SendRouter.send(itemID: target ?? "text", text: feed.draft)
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
