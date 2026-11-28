import SwiftUI

private struct DockTabFrameKey: PreferenceKey {
    static var defaultValue: [HubTab: CGRect] = [:]
    static func reduce(value: inout [HubTab: CGRect], nextValue: () -> [HubTab: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { $1 })
    }
}

struct CapsuleBar: View {
    @Bindable var model: HubModel
    var glassNamespace: Namespace.ID
    var reduceMotion: Bool
    var reduceTransparency: Bool
    var iconSize: CGFloat
    var minimized: Bool = false

    @State private var tabFrames: [HubTab: CGRect] = [:]
    @State private var pillX: CGFloat = 0
    @State private var pillW: CGFloat = 0
    @State private var pillReady = false
    @State private var scrubbing = false
    @State private var fingerX: CGFloat?
    @State private var press: Press?
    @State private var holdTask: Task<Void, Never>?
    @State private var lastCrossed: HubTab?

    private struct Press {
        var tab: HubTab
        var startX: CGFloat
        var time: Date
    }

    var body: some View {
        Group {
            if let split = model.luvSplit {
                HStack(spacing: 0) {
                    ForEach(LuvPick.allCases) { pick in
                        splitLuvButton(pick, selected: split == pick)
                    }
                }
                .padding(.horizontal, 8)
            } else if minimized {
                minimizedBar
            } else {
                tabBar
            }
        }
        .animation(reduceMotion ? nil : HubTheme.ease, value: model.luvSplit)
        .onChange(of: model.tab) { _, tab in
            if !scrubbing { settlePill(to: tab, animated: true) }
        }
        .onChange(of: model.debugScrubX) { _, x in
            #if DEBUG
            applyDebugScrub(x)
            #endif
        }
    }

    private var minimizedBar: some View {
        Button {
            model.expandDock()
        } label: {
            tabIcon(model.tab, heavy: true)
                .frame(width: 64, height: 64)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(Color.white)
        .accessibilityLabel(label(for: model.tab))
        .accessibilityHint("Expands the dock")
        .accessibilityAddTraits(.isSelected)
    }

    private var tabBar: some View {
        ZStack {
            HStack(spacing: 0) {
                tabView(.luv)
                tabView(.home)
                tabView(.her)
            }
            .padding(.horizontal, 8)

            if pillReady, model.luvSplit == nil {
                selectedPill
                    .frame(width: max(pillW, 44), height: 48)
                    .position(x: pillX, y: barMidY)
                    .allowsHitTesting(false)
                    .animation(reduceMotion ? nil : nil, value: pillX)
            }
        }
        .onPreferenceChange(DockTabFrameKey.self) { frames in
            tabFrames = frames
            if !pillReady, let frame = frames[model.tab] {
                pillX = frame.midX
                pillW = frame.width
                pillReady = true
            }
        }
        .gesture(barDrag)
        .onDisappear { holdTask?.cancel() }
    }

    private var barMidY: CGFloat {
        tabFrames[model.tab]?.midY ?? 32
    }

    private var barDrag: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named("dockStack"))
            .onChanged(handleDragChanged)
            .onEnded(handleDragEnded)
    }

    private func tabView(_ id: HubTab) -> some View {
        let selected = model.tab == id && !scrubbing
        let scale = magnification(for: id)
        return tabIcon(id, heavy: selected || scale > 1.04)
            .padding(.horizontal, 20)
            .padding(.vertical, 11)
            .fixedSize()
            .frame(minWidth: 56, minHeight: 44)
            .scaleEffect(scale)
            .contentShape(Rectangle())
            .foregroundStyle(Color.white)
            .accessibilityLabel(label(for: id))
            .accessibilityAddTraits(model.tab == id ? .isSelected : [])
            .background(tabAnchor(id))
    }

    @ViewBuilder
    private func tabIcon(_ id: HubTab, heavy: Bool) -> some View {
        switch id {
        case .luv:
            LuvMark(heavy: heavy)
        case .home:
            ZStack(alignment: .bottomTrailing) {
                HomeMark(heavy: heavy, size: iconSize)
                if model.badge {
                    Circle()
                        .fill(HubTheme.caret)
                        .frame(width: 7, height: 7)
                        .offset(x: 3, y: 2)
                        .accessibilityLabel("Unread")
                }
            }
        case .her:
            HerMark(heavy: heavy)
        }
    }

    private func label(for id: HubTab) -> String {
        id == .luv ? "LUV" : id == .home ? "Home" : "H3r"
    }

    private func magnification(for id: HubTab) -> CGFloat {
        guard !reduceMotion, let x = fingerX, scrubbing, let frame = tabFrames[id] else { return 1 }
        let distance = abs(frame.midX - x)
        return 1 + 0.22 * max(0, 1 - distance / 70)
    }

    /// Morphing selected highlight. On iOS 26+ this is a glass element in the
    /// same GlassEffectContainer as the dock, so it flows between tabs.
    @ViewBuilder
    private var selectedPill: some View {
        if #available(iOS 26.0, *), !reduceTransparency {
            Capsule()
                .fill(Color.clear)
                .glassEffect(.regular.interactive(), in: .capsule)
                .glassEffectID("dockPill", in: glassNamespace)
        } else {
            Capsule()
                .fill(Color.white.opacity(0.12))
        }
    }

    private func tabAnchor(_ id: HubTab) -> some View {
        GeometryReader { geo in
            Color.clear.preference(
                key: DockTabFrameKey.self,
                value: [id: geo.frame(in: .named("dockStack"))]
            )
        }
    }

    // MARK: - Gesture

    private func handleDragChanged(_ value: DragGesture.Value) {
        if model.menu {
            trackMenu(at: value.location)
            return
        }
        if press == nil {
            let tab = tab(at: value.startLocation.x) ?? model.tab
            press = Press(tab: tab, startX: value.startLocation.x, time: Date())
            lastCrossed = tab
            holdTask?.cancel()
            holdTask = Task { @MainActor in
                try? await Task.sleep(for: .seconds(HubTheme.holdDuration))
                guard !Task.isCancelled, !scrubbing, let press, !model.menu else { return }
                fireHold(press.tab)
            }
        }
        let dx = value.translation.width
        let dy = value.translation.height
        if !scrubbing, abs(dx) > 12, abs(dx) > abs(dy) * 1.15 {
            holdTask?.cancel()
            beginScrub(at: value.location.x)
        }
        if scrubbing {
            updateScrub(at: value.location.x)
        }
    }

    private func handleDragEnded(_ value: DragGesture.Value) {
        holdTask?.cancel()
        holdTask = nil
        if model.menu {
            if let item = model.menuHighlight {
                choose(item)
            } else {
                model.closeOverlays()
            }
            model.menuHighlight = nil
            press = nil
            return
        }
        if scrubbing {
            let tab = tab(at: value.location.x) ?? nearest(to: value.location.x) ?? model.tab
            endScrub(on: tab)
        } else if let press, Date().timeIntervalSince(press.time) < HubTheme.holdDuration {
            // A short press is a tap — even if the lift happens on the same tab.
            select(press.tab)
        }
        press = nil
        fingerX = nil
    }

    private func fireHold(_ tab: HubTab) {
        HubHaptics.enter()
        switch tab {
        case .home:
            model.holdHome()
        case .luv:
            model.holdLuv()
        case .her:
            model.holdHer()
        }
    }

    private func beginScrub(at x: CGFloat) {
        scrubbing = true
        fingerX = x
        updateScrub(at: x)
        FramePace.shared.note()
    }

    private func updateScrub(at x: CGFloat) {
        fingerX = x
        guard let press, let start = tabFrames[press.tab] else { return }
        let half = start.width / 2
        let left = min(start.minX, x - half)
        let right = max(start.maxX, x + half)
        let spring = Animation.interactiveSpring(response: 0.18, dampingFraction: 0.86)
        if reduceMotion {
            pillX = (left + right) / 2
            pillW = right - left
        } else {
            withAnimation(spring) {
                pillX = (left + right) / 2
                pillW = right - left
            }
        }
        if let current = tab(at: x), current != lastCrossed {
            lastCrossed = current
            HubHaptics.select()
        }
    }

    private func endScrub(on tab: HubTab) {
        scrubbing = false
        fingerX = nil
        lastCrossed = nil
        select(tab)
        FramePace.shared.note()
    }

    private func select(_ tab: HubTab) {
        if model.tab != tab {
            HubHaptics.select()
        } else {
            HubHaptics.select()
        }
        model.select(tab)
        settlePill(to: tab, animated: true)
    }

    private func settlePill(to tab: HubTab, animated: Bool) {
        guard let frame = tabFrames[tab] else { return }
        let apply = {
            pillX = frame.midX
            pillW = frame.width
        }
        if animated, !reduceMotion {
            withAnimation(HubTheme.snappy) { apply() }
        } else {
            apply()
        }
    }

    private func tab(at x: CGFloat) -> HubTab? {
        // Locations may be in dockStack space; prefer dockBar frames first,
        // then fall back to a simple x mapping if the spaces differ slightly.
        if let hit = tabFrames.first(where: { $0.value.minX - 4 <= x && x <= $0.value.maxX + 4 })?.key {
            return hit
        }
        // If the gesture is in dockStack space, x is still comparable along
        // the bar's width because the bar is horizontally centered.
        let frames = tabFrames.values
        guard let minX = frames.map(\.minX).min(), let maxX = frames.map(\.maxX).max(), maxX > minX else {
            return nil
        }
        // When x is clearly outside the measured bar (menu space), don't pick a tab.
        if x < minX - 40 || x > maxX + 40 { return nil }
        return tabFrames.min(by: { abs($0.value.midX - x) < abs($1.value.midX - x) })?.key
    }

    private func nearest(to x: CGFloat) -> HubTab? {
        tabFrames.min(by: { abs($0.value.midX - x) < abs($1.value.midX - x) })?.key
    }

    private func trackMenu(at point: CGPoint) {
        if let item = model.menuFrames.first(where: { $0.value.insetBy(dx: 0, dy: -4).contains(point) })?.key {
            if model.menuHighlight != item {
                model.menuHighlight = item
                HubHaptics.select()
            }
        } else {
            model.menuHighlight = nil
        }
    }

    private func choose(_ item: HomeMenuItem) {
        switch item {
        case .profile: model.showProfile()
        case .about: model.showAbout()
        case .settings: model.showSettings()
        }
    }

    #if DEBUG
    private func applyDebugScrub(_ x: CGFloat?) {
        guard let x else {
            if scrubbing {
                endScrub(on: lastCrossed ?? model.tab)
            }
            return
        }
        if !scrubbing { beginScrub(at: x) }
        updateScrub(at: x)
    }
    #endif

    // MARK: - Split (BB/RR and LUV slots). These stay a split dock, not a menu.

    private func splitButton<L: View>(_ pick: HerPick, selected: Bool, @ViewBuilder label: () -> L) -> some View {
        Button {
            HubHaptics.select()
            model.pickHer(pick)
        } label: {
            ZStack {
                if selected { selectedPill }
                label()
                    .padding(.horizontal, 20)
                    .padding(.vertical, 11)
            }
            .fixedSize()
            .frame(minWidth: 56, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(DockTabPressStyle(reduceTransparency: reduceTransparency))
        .foregroundStyle(Color.white)
        .accessibilityLabel(pick == .bb ? "BB" : "RR")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func splitLuvButton(_ pick: LuvPick, selected: Bool) -> some View {
        Button {
            HubHaptics.select()
            model.pickLuv(pick)
        } label: {
            ZStack {
                if selected { selectedPill }
                LuvGlyph(kind: pick, heavy: selected)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 11)
            }
            .fixedSize()
            .frame(minWidth: 56, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(DockTabPressStyle(reduceTransparency: reduceTransparency))
        .foregroundStyle(Color.white)
        .accessibilityLabel(pick.rawValue)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

#if !INLY_ADMIN
/// Compact Liquid Glass dock, sitting just above the home indicator.
struct CapsuleDock: View {
    @Bindable var model: HubModel
    /// 0 = visible, 1 = hidden. Matches web `.tab-dock.is-away` when the chat covers the hub.
    var away: CGFloat = 0
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var glassSpace
    @ScaledMetric(relativeTo: .body) private var iconSizeRaw: CGFloat = 26

    private var iconSize: CGFloat { min(31, max(22, iconSizeRaw)) }
    private var dockHeight: CGFloat {
        min(76, max(HubTheme.dockHeight, iconSize + 38))
    }
    private var shrink: Bool {
        model.mini && !model.menu && model.luvSplit == nil
    }

    var body: some View {
        let hide = min(max(away, 0), 1)
        dockStack
            .padding(.bottom, HubTheme.dockBottomFromScreen)
            .ignoresSafeArea(.container, edges: .bottom)
            .modifier(DockHide(hide: hide, reduceMotion: reduceMotion))
            .animation(reduceMotion ? nil : HubTheme.spring, value: shrink)
            .animation(reduceMotion ? nil : HubTheme.spring, value: model.menu)
            .animation(reduceMotion ? nil : HubTheme.spring, value: model.luvSplit != nil)
            .animation(reduceMotion ? nil : HubTheme.spring, value: model.luvSplit != nil)
            .allowsHitTesting(hide < 0.5)
            .accessibilityHidden(hide >= 0.5)
    }

    private var overlayOpen: Bool {
        model.menu || model.luvSplit != nil
    }

    private var dockStack: some View {
        VStack(spacing: 10) {
            if overlayOpen {
                Button {
                    model.closeOverlays()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.9))
                        .frame(width: 28, height: 28)
                        .hubGlass(.regular, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close")
                .transition(.scale.combined(with: .opacity))
            }
            if model.menu {
                HomeMenu(
                    username: model.username,
                    onProfile: { model.showProfile() },
                    onAbout: { model.showAbout() },
                    onSettings: { model.showSettings() },
                    highlighted: model.menuHighlight,
                    onRowFrames: { model.menuFrames = $0 }
                )
                .transition(.asymmetric(
                    insertion: .scale(scale: 0.86, anchor: .bottom).combined(with: .opacity),
                    removal: .scale(scale: 0.92, anchor: .bottom).combined(with: .opacity)
                ))
            }
            dockChrome
        }
        .coordinateSpace(name: "dockStack")
        // Intrinsic width only — no full-width hit strip under the dock.
        .fixedSize(horizontal: true, vertical: false)
        .frame(maxWidth: HubTheme.dockMaxWidth)
        .simultaneousGesture(dismissDrag)
        .animation(reduceMotion ? nil : HubTheme.spring, value: overlayOpen)
    }

    private var dismissDrag: some Gesture {
        DragGesture(minimumDistance: 16)
            .onEnded { value in
                guard overlayOpen else { return }
                let t = value.translation
                if t.height > 36, abs(t.height) > abs(t.width) {
                    model.closeOverlays()
                }
            }
    }

    @ViewBuilder
    private var dockChrome: some View {
        let bar = CapsuleBar(
            model: model,
            glassNamespace: glassSpace,
            reduceMotion: reduceMotion,
            reduceTransparency: reduceTransparency,
            iconSize: iconSize,
            minimized: shrink
        )
        .frame(height: shrink ? 64 : dockHeight)
        DockChrome(
            reduceTransparency: reduceTransparency,
            glassNamespace: glassSpace,
            circular: shrink
        ) {
            bar
        }
        .frame(width: shrink ? 64 : nil)
    }
}

/// Opacity/offset are applied only while the companion hides the dock.
/// They rasterize Liquid Glass, so the resting dock stays live.
private struct DockHide: ViewModifier {
    var hide: CGFloat
    var reduceMotion: Bool
    func body(content: Content) -> some View {
        if hide > 0 {
            content
                .offset(y: hide * 36)
                .opacity(1 - hide)
        } else {
            content
        }
    }
}

private struct DockChrome<Content: View>: View {
    var reduceTransparency: Bool
    var glassNamespace: Namespace.ID
    var circular: Bool = false
    @ViewBuilder var content: Content

    @ViewBuilder
    var body: some View {
        if circular {
            chrome(in: Circle())
        } else {
            chrome(in: Capsule())
        }
    }

    @ViewBuilder
    private func chrome<S: InsettableShape>(in shape: S) -> some View {
        if reduceTransparency {
            let rim = Color.white.opacity(0.22)
            let fill = Color(red: 28 / 255, green: 28 / 255, blue: 30 / 255)
            content
                .background(shape.fill(fill))
                .overlay(shape.strokeBorder(rim, lineWidth: 0.5))
                .clipShape(shape)
        } else if #available(iOS 26.0, *) {
            content
                .glassEffect(.regular.interactive(), in: shape)
                .glassEffectID("dock", in: glassNamespace)
        } else {
            content.hubGlass(.dock, in: shape, interactive: true)
        }
    }
}
#endif

private struct DockTabPressStyle: ButtonStyle {
    var reduceTransparency: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        // When glass is live, let .interactive() handle the press flex / shimmer.
        // The 0.94 scale is only a fallback for the Reduce Transparency chrome.
        configuration.label
            .scaleEffect((reduceTransparency && !reduceMotion && configuration.isPressed) ? 0.94 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
