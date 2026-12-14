// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).

import SwiftUI

/// The hub's navigation, built on the system TabView so iOS draws the real Liquid Glass tab
/// bar: the floating inset capsule, labels under the icons, the glass selection lens that slides
/// and morphs between tabs, refraction of the content scrolling underneath, and minimize on
/// scroll. Inly's red is the selected tint. The bottom accessory is the system glass capsule
/// above the bar (Apple Music's mini-player slot): Profile / About / Settings on Home, and
/// the slot picker on LUV. BB / RR lives at the top of H3r, not above the tab bar.
struct InlyTabShell<Content: View>: View {
    @Bindable var model: HubModel
    /// Hides the tab bar (e.g. while the companion covers the hub).
    var hideBar: Bool
    @ViewBuilder var content: () -> Content
    #if INLY_ADMIN
    /// 271078: the system search field for the Search tab lives on the TabView (bottom of the screen, like Apple Music).
    @Bindable private var adminSearch = AdminSearchTab.shared
    @FocusState private var adminSearchFocused: Bool
    #endif
    /// nav-photos: iOS's own minimize-on-scroll state, mirrored from the (invisible) system bar.
    @State private var systemMini = false
    /// A tap on the minimized circle opens the bar until iOS changes its state again.
    @State private var forcedOpen = false
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    /// DEBUG `-inlySystemTabBar YES`: today's system bar instead of InlyMiniTabBar (A/B behaviour check, rollback).
    static var useSystemBar: Bool {
        #if DEBUG
        return UserDefaults.standard.bool(forKey: InlySettingsKey.systemTabBar.rawValue)
        #else
        return false
        #endif
    }

    /// Ry, 19 Nov 03:24 ET (t808u "this doesn't really look crimson red"): was a hard-coded #E93426 (orange-red; the
    /// glass lens showed it as ~#FF4B3D). Now Inly's own crimson token, the same as AccentColor, the Live Activity's
    /// Open button and the Bloodbook mark.
    static var selectedTint: Color {
        #if DEBUG
        // Tint sweep hook (19 Nov 04:05 ET): `-inlyTabTintHex RRGGBB` renders the selected tab with this tint, so the
        // glass compensation can be measured on one build. Tests and screenshots never pass it.
        if let h = UserDefaults.standard.string(forKey: InlySettingsKey.tabTintHex.rawValue), let c = hexColor(h) { return c }
        #endif
        return glassMark
    }
    /// What the selected tab is tinted with so that, after the Liquid Glass lens lightens it, the pixels on screen
    /// land on Inly crimson #8B0D16 (InlyPalette.mark). Measured on the simulator, dark nav, 19 Nov 04:15 ET: the lens
    /// lifts every channel by ~0x27-0x33, so tint #8B0D16 shows as #B1333C (ΔE2000 11.0). Sweep (selected tab median,
    /// ΔE2000 to #8B0D16): 5A0000 6.9, 600000 6.1, 650000 5.4, 6E0000 5.2, 720000 4.7, 760000 5.3; any blue in the tint
    /// made it worse (720008 7.2). Green/blue can't go below 0, so ~4.7 is the floor. Checked by tab_color_check.py (≤6).
    #if INLY_ADMIN
    static var glassMark: Color { Color(red: 0x72 / 255, green: 0, blue: 0) }
    #else
    /// Public: the label is still tinted by the glass. Sweep vs #690008 (19 Nov 05:25 ET, selected Home label + icon,
    /// ΔE2000): 300000 23.8, 400000 16.3, 480000 14.1, 500000 12.4, 600000 11.1, 650000 10.8, 720000 11.1. The lens
    /// floor is ~10.8, so the tint stays #690008 itself and the icon carries the exact colour.
    /// Selected tab label and icon tint. White: #690008 on the dark bar is about 1.6:1.
    static var glassMark: Color { HubTheme.control }
    #endif
    #if !INLY_ADMIN
    /// The selected tab's icon in exact #690008, rendered as an original-colour image (not tinted by the glass).
    @ViewBuilder
    private func tabIcon(_ tab: HubTab, _ name: String, system: Bool) -> some View {
        if model.tab == tab, let red = Self.brandIcon(name, system: system) {
            Image(uiImage: red)
        } else if system {
            Image(systemName: name)
        } else {
            Image(name)
        }
    }
    /// home-fix: Home's tab is Inly's own mark (the InlyLogo master, drawn down to 28 pt, original colours), never
    /// the system house. Only the DEBUG system-bar rollback uses this; the shipping bar is InlyMiniTabBar.
    /// Computed: a generic View cannot hold a static stored property (Swift 6).
    static var homeLogoIcon: UIImage { InlyTabHomeLogo.icon }
    static func brandIcon(_ name: String, system: Bool) -> UIImage? {
        let base = system ? UIImage(systemName: name) : UIImage(named: name)
        return base?.withTintColor(UIColor(InlyCrimson.brand), renderingMode: .alwaysOriginal)
    }
    #endif
    static func hexColor(_ h: String) -> Color? {
        let t = h.trimmingCharacters(in: CharacterSet(charactersIn: "# ")); guard t.count == 6, let v = UInt32(t, radix: 16) else { return nil }
        return Color(red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
    }

    var body: some View {
        #if INLY_ADMIN
        systemTabView
        #else
        if Self.useSystemBar {
            systemTabView
        } else {
            publicShell
        }
        #endif
    }


#if !INLY_ADMIN
    /// Shipping public path: one content tree driven by `model.tab`, plus the floating pill.
    /// The hidden three-page TabView is gone so the highlighted tab can never disagree with the page.
    @ViewBuilder
    private var publicShell: some View {
        content()
            #if DEBUG
            .overlay(alignment: .topLeading) {
                if UserDefaults.standard.bool(forKey: InlySettingsKey.perfMarks.rawValue) {
                    Color.clear.frame(width: 1, height: 1)
                        .accessibilityElement()
                        .accessibilityLabel("\(model.tab.rawValue) ready")
                        .accessibilityIdentifier("screen.\(model.tab.rawValue)")
                }
            }
            #endif
            .overlay {
                if !hideBar, !HubV6Switch.legacyNav {
                    // Hub v6 (Ry, 13 Dec 2026): 201.3 x 50 pt, centred, bottom edge 21 pt (Face ID) / 18 pt (SE) above
                    // the screen's bottom. Hides on scroll down (not for VoiceOver), back on scroll up. Stays at the
                    // bottom under the keyboard.
                    VStack {
                        Spacer(minLength: 0)
                        HubNavV6(model: model)
                            .offset(y: (model.barHidden && !voiceOver) || HubV6FeedState.shared.typing ? CGFloat(HubV6Nav.height + 40) : 0)
                            .animation(.spring(response: 0.34, dampingFraction: 0.82), value: HubV6FeedState.shared.typing)
                            .animation(.spring(response: 0.34, dampingFraction: 0.82), value: model.barHidden)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.bottom, CGFloat(HubV6Nav.bottomGap(screenHeight: Double(HubV6Screen.size.height), hasHomeIndicator: HubV6Screen.hasHomeIndicator)))
                    .ignoresSafeArea(.all, edges: .bottom)
                    .ignoresSafeArea(.keyboard)
                } else if !hideBar {
                    VStack {
                        Spacer(minLength: 0)
                        InlyMiniTabBar(model: model, minimized: false) { }
                            .transaction { $0.animation = nil }
                    }
                    // CONCEPT (-inlyConcentricNav YES): the panel sits the same inset from the screen's own bottom
                    // and side edges (outside the safe area), so its bottom corners can be concentric with the display.
                    .padding(.horizontal, ConcentricNav.enabled ? 0 : NavGlass.horizontalInset)
                    .padding(.bottom, ConcentricNav.enabled ? CGFloat(ConcentricNavGeometry.inset) : NavGlass.bottomInset)
                    .ignoresSafeArea(ConcentricNav.enabled ? .all : .keyboard, edges: ConcentricNav.enabled ? .bottom : .all)
                }
            }
            .onAppear { model.refreshProfile() }
    }
#endif

    /// Admin, and the public DEBUG `-inlySystemTabBar YES` rollback, still use a system TabView.
    private var systemTabView: some View {
        TabView(selection: selection) {
            #if INLY_ADMIN
            Tab(value: AdminTabID.hub(.luv)) { page(.luv) } label: { Label { Text("LUV") } icon: { adminHouseIcon(.luv, "LuvTab") } }
            Tab("Home", systemImage: "house.fill", value: AdminTabID.hub(.home)) { page(.home) }
                .badge(model.badge ? Text("") : nil)
            Tab(value: AdminTabID.hub(.her)) { page(.her) } label: { Label { Text("H3r") } icon: { adminHouseIcon(.her, "HerTab") } }
            // 271078: Search is its own tab, the way Apple Music does it. The system draws the magnifier
            // beside the tab capsule and the field at the bottom.
            Tab("Search", systemImage: "magnifyingglass", value: AdminTabID.search, role: .search) {
                AdminSearchScreen(ownsField: false)
                    .searchable(text: $adminSearch.query, prompt: "Find on this screen")
                    .searchFocused($adminSearchFocused)
                    .toolbarVisibility(hideBar ? .hidden : .visible, for: .tabBar)
                    .toolbarBackground(HubTheme.nav, for: .tabBar)
                    .toolbarBackgroundVisibility(.visible, for: .tabBar)
            }
            #else
            // Public (Ry t810u/t816u, #690008 everywhere): the glass lens lifts any tint to at least ~#8A3A3A (a
            // tint sweep from #300000 to #8B0D16 never got within ΔE2000 10 of #690008). So the SELECTED tab's icon is
            // drawn as an original-colour #690008 image, which the lens leaves alone; unselected icons stay template.
            Tab(value: HubTab.luv) { page(.luv) } label: { Label { Text("LUV") } icon: { tabIcon(.luv, "LogoLUVv2", system: false) } }
            Tab(value: HubTab.home) { page(.home) } label: { Label { Text("Home") } icon: { Image(uiImage: Self.homeLogoIcon) } }
                .badge(model.badge ? Text("") : nil)
            Tab(value: HubTab.her) { page(.her) } label: { Label { Text("H3r") } icon: { tabIcon(.her, "LogoH3rv2", system: false) } }
            #endif
        }
        .tint(Self.selectedTint)
        #if INLY_ADMIN
        .onChange(of: adminSearch.isOpen) { _, open in
            // 271079: leaving Search must drop the field's focus, or the next tab shows the field and the keyboard.
            if !open { adminSearchFocused = false }
        }
        .task(id: adminSearch.isOpen) {
            guard adminSearch.isOpen else { return }
            for delay in [0.2, 0.5, 1.0, 1.8] {
                try? await Task.sleep(for: .seconds(delay))
                if adminSearch.isOpen, !adminSearchFocused {
                    adminSearchFocused = true
                }
            }
        }
        #endif
        .tabBarMinimizeBehavior(.onScrollDown)
        // pub-profile-popover (Ry, 18 Nov 18:05: "remove the section above the main nav, 'your profile' i don't like
        // it, also the home hold menu should be liquid glass"): no accessory on Home any more. Holding the Home tab
        // opens the profile menu (HomeTabHold below). LUV keeps its slot picker.
        // nav-hold-menus: LUV's slot picker no longer floats above the bar; it is LUV's hold menu (TabHoldMenu.swift).
        // Kept for the DEBUG system-bar rollback only.
        .tabViewBottomAccessory(isEnabled: Self.useSystemBar && !hideBar && model.tab == .luv) {
            InlyTabAccessory(model: model)
        }
        .background {
            if Self.useSystemBar {
                HomeTabHold(model: model).frame(width: 0, height: 0).accessibilityHidden(true)
            }
        }
        .background(SystemTabBarMirror(hide: {
            #if INLY_ADMIN
            false
            #else
            !Self.useSystemBar
            #endif
        }()) { mini in
            if mini != systemMini { systemMini = mini }
            forcedOpen = false
        }.frame(width: 0, height: 0).accessibilityHidden(true))
        .overlay {
            #if !INLY_ADMIN
            if !Self.useSystemBar, !hideBar {
                GeometryReader { g in
                    // 271059 #10 (Ry t1008u: "remove the grey haze at the bottom of the screen in the public app"):
                    // the public app no longer lays NavGlass.edgeEffect (96 pt of ultraThinMaterial + black fade) under
                    // the bar. Content runs clean to the bottom edge; the bar's own Liquid Glass keeps it readable.
                    InlyMiniTabBar(model: model, minimized: model.barMini) { model.barMini = false }
                        #if !INLY_ADMIN
                        // 271059: the bar runs only its own animations (pill slide, press, minimize). The hub's
                        // page-switch animation no longer reaches it, so labels don't drift while a tab changes.
                        .transaction { $0.animation = nil }
                        #endif
                        .position(x: g.size.width / 2, y: g.size.height - InlyMiniTabBar.centreFromBottom)
                }
                .ignoresSafeArea()
                .ignoresSafeArea(.keyboard)
                .transition(.opacity)
            }
            #endif
        }
        .onAppear { model.refreshProfile() }
    }

    #if INLY_ADMIN
    @ViewBuilder
    private func adminHouseIcon(_ tab: HubTab, _ name: String) -> some View {
        if model.tab == tab, !AdminSearchTab.shared.isOpen, let red = UIImage(named: name)?.withTintColor(UIColor(red: 105 / 255, green: 0, blue: 8 / 255, alpha: 1), renderingMode: .alwaysOriginal) {
            Image(uiImage: red)
        } else {
            Image(name)
        }
    }

    private var selection: Binding<AdminTabID> {
        Binding(
            get: { AdminSearchTab.shared.isOpen ? .search : .hub(model.tab) },
            set: { next in
                switch next {
                case .search:
                    HubHaptics.select()
                    AdminSearchTab.shared.open()
                case .hub(let tab):
                    if AdminSearchTab.shared.isOpen { AdminSearchTab.shared.close("tab tapped: \(tab.rawValue)") }
                    guard tab != model.tab || model.luvSplit != nil || model.sheet != nil else { return }
                    HubHaptics.select()
                    model.select(tab)
                }
            }
        )
    }
    #else
    private var selection: Binding<HubTab> {
        Binding(
            get: { model.tab },
            set: { next in
                // nav-bugs (final test, 19 Nov 5:45 PM): with the custom bar, the hidden system TabView is not
                // touchable, so any write from it is UIKit settling its own initial selection. It used to land a
                // second after launch and send the first LUV tap back to Home. Only the custom bar picks tabs.
                guard Self.useSystemBar else { return }
                guard next != model.tab || model.luvSplit != nil || model.sheet != nil else { return }
                HubHaptics.select()
                model.select(next)
            }
        )
    }
    #endif

    /// Only the selected tab builds the hub, so hidden tabs never run a second copy of the
    /// feed or Bloodbook's Metal sky.
    @ViewBuilder
    private func page(_ tab: HubTab) -> some View {
        Group {
            if model.tab == tab {
                content()
                    #if DEBUG
                    // pub-theme-checks load timing: a test-only marker that the tab's page is in the tree.
                    .overlay(alignment: .topLeading) {
                        if UserDefaults.standard.bool(forKey: InlySettingsKey.perfMarks.rawValue) {
                            Color.clear.frame(width: 1, height: 1)
                                .accessibilityElement()
                                .accessibilityLabel("\(tab.rawValue) ready")
                                .accessibilityIdentifier("screen.\(tab.rawValue)")
                        }
                    }
                    #endif
            } else {
                HubTheme.bg.ignoresSafeArea()
            }
        }
        .toolbarVisibility(hideBar ? .hidden : .visible, for: .tabBar)
        // Ry, 18 Nov 2026: "make that near-soild dark the liquid glasses nav's permeant color theme".
        .toolbarBackground(HubTheme.nav, for: .tabBar)
        .toolbarBackgroundVisibility(.visible, for: .tabBar)
    }
}

/// Contents of the system bottom accessory capsule. Plain controls only: the system supplies
/// the glass. Compacts when the tab bar minimizes (inline placement).
struct InlyTabAccessory: View {
    @Bindable var model: HubModel
    @Environment(\.tabViewBottomAccessoryPlacement) private var placement
    @Environment(\.dynamicTypeSize) private var typeSize

    private var inline: Bool { placement == .inline }

    var body: some View {
        HStack(spacing: 0) {
            switch model.tab {
            case .home: homeRow
            case .her: EmptyView()
            case .luv: luvRow
            }
        }
        .padding(.horizontal, inline ? 10 : 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(Color.white)
        .animation(HubTheme.navEase, value: model.tab)
        .onAppear { model.refreshProfile() }
        .onChange(of: model.sheet == nil) { _, closed in if closed { model.refreshProfile() } }
    }

    /// pub-profile-popover: the profile entry. A tap opens the floating profile card (ProfilePopover.swift),
    /// which holds About and Settings too, so the entry gets the whole capsule.
    private var homeRow: some View {
        Button { model.toggleProfileMenu() } label: {
            HStack(spacing: 10) {
                InlyAccessoryAvatar(initials: IntroMemory.initials(from: model.username), photo: model.profilePhoto)
                if !inline && !typeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(model.username.isEmpty ? "Your profile" : model.username)
                            .font(.inly(15, weight: .semibold))
                            .lineLimit(1)
                        // The capsule has a fixed height: the second line steps aside at the larger sizes
                        // instead of clipping (P5 "Text clipped" on "Your profile").
                        if typeSize < .xxLarge {
                            Text(model.userBio.isEmpty ? "Inly" : model.userBio)
                                .lineLimit(1)
                                .font(.inly(13))
                                .foregroundStyle(Color.white.opacity(0.6))
                        }
                    }
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.up")
                    .font(.inly(13, weight: .semibold))
                    .foregroundStyle(model.profileMenu ? InlyTabShell<EmptyView>.selectedTint : Color.white.opacity(0.7))
                    .rotationEffect(.degrees(model.profileMenu ? 180 : 0))
                    .animation(HubTheme.navSnappy, value: model.profileMenu)
                    .accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Profile")
        .accessibilityValue([model.username, model.userBio, model.profilePhoto == nil ? "No photo" : "Photo"].filter { !$0.isEmpty }.joined(separator: ", "))
        .accessibilityHint(model.profileMenu ? "Closes the profile menu" : "Opens the profile menu")
        .accessibilityIdentifier("profileBar")
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { model.profileEntryFrame = $0 }
    }

    private var luvRow: some View {
        HStack(spacing: 6) {
            ForEach(LuvPick.allCases) { pick in
                let on = model.luvSplit == pick
                Button {
                    HubHaptics.select()
                    if on { model.closeOverlays() } else { model.pickLuv(pick) }
                } label: {
                    LuvGlyph(kind: pick, heavy: on)
                        .frame(width: 22, height: 16)
                        .foregroundStyle(on ? InlyTabShell<EmptyView>.selectedTint : Color.white)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("LUV \(pick.rawValue.uppercased())")
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .buttonStyle(.plain)
    }

    private func accessoryIcon(_ name: String, label: String, action: @escaping () -> Void) -> some View {
        Button { HubHaptics.select(); action() } label: {
            Image(systemName: name)
                .font(.inly(inline ? 17 : 20, weight: .medium))
                .frame(width: 36, height: 36)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(label)
    }
}

private struct InlyAccessoryAvatar: View {
    var initials: String
    var photo: UIImage?
    var body: some View {
        ZStack {
            if let photo {
                Image(uiImage: photo).resizable().scaledToFill()
            } else {
                Circle().fill(Color.white.opacity(0.14))
                if initials.isEmpty {
                    Image(systemName: "person.fill").font(.inly(15, weight: .semibold))
                } else {
                    Text(initials).font(.inly(13, weight: .semibold))
                }
            }
        }
        .frame(width: 36, height: 36)
        .clipShape(Circle())
        .accessibilityHidden(true)
    }
}

/// Hold the Home tab to open the profile menu. The system tab bar has no long-press API, so a
/// UILongPressGestureRecognizer watches the window, but only receives touches that land inside the
/// system tab bar (it never cancels the tab's own tap). Fix 18 Nov 2026 23:25 ET: the old installer ran
/// once, async, before this view had a window, and never retried, so the hold did nothing. It now
/// installs from didMoveToWindow. The Home tab is found by its accessibility label on any view, or,
/// failing that, as the middle third of the bar's glass platter. It reports the Home frame
/// so the menu grows out of it. VoiceOver: the "Profile menu" action on the Home tab.
private struct HomeTabHold: UIViewRepresentable {
    var model: HubModel

    func makeCoordinator() -> Coordinator { Coordinator(model: model) }

    /// Installs as soon as it joins a window (a plain async install could run before that and never retry).
    final class WindowWatcher: UIView {
        var onWindow: ((UIView) -> Void)?
        override func didMoveToWindow() { super.didMoveToWindow(); if window != nil { onWindow?(self) } }
    }

    func makeUIView(context: Context) -> UIView {
        let v = WindowWatcher(frame: .zero)
        v.isUserInteractionEnabled = false
        let c = context.coordinator
        v.onWindow = { view in c.install(from: view) }
        DispatchQueue.main.async { c.install(from: v) }
        return v
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.model = model
        DispatchQueue.main.async { context.coordinator.install(from: uiView) }
    }

    @MainActor final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var model: HubModel
        weak var window: UIWindow?
        private var tries = 0
        init(model: HubModel) { self.model = model }

        func install(from view: UIView) {
            guard window == nil else { addVoiceOverAction(); return }
            guard let w = view.window else { return }
            let hold = UILongPressGestureRecognizer(target: self, action: #selector(held(_:)))
            hold.minimumPressDuration = HubTheme.holdDuration
            hold.cancelsTouchesInView = false
            hold.delaysTouchesBegan = false
            hold.delegate = self
            w.addGestureRecognizer(hold)
            window = w

            addVoiceOverAction()
            #if DEBUG
            if UserDefaults.standard.bool(forKey: InlySettingsKey.dumpTabBar.rawValue) { DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.dump() } }
            #endif
        }

        func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }

        /// Only touches on the tab bar reach this recognizer.
        func gestureRecognizer(_ g: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            guard let v = touch.view else { return false }
            let ok = Self.tabBarAncestor(of: v) != nil
            return ok
        }


        @objc func held(_ g: UILongPressGestureRecognizer) {
            guard g.state == .began, let w = window, let hit = w.hitTest(g.location(in: w), with: nil),
                  let bar = Self.tabBarAncestor(of: hit) else { return }
            guard let home = homeFrame(in: bar) else { return }
            guard home.insetBy(dx: -6, dy: -6).contains(g.location(in: nil)) else { return }
            open(homeFrame: home)
        }

        private func open(homeFrame: CGRect) {
            model.profileEntryFrame = homeFrame
            if model.tab != .home { model.select(.home) }
            if !model.profileMenu { model.toggleProfileMenu() }
        }

        private func addVoiceOverAction() {
            guard tries < 20, let w = window, let bar = Self.find(UITabBar.self, in: w), let home = Self.labelled(String(localized: "Home"), in: bar) else {
                if tries < 20, window != nil { tries += 1; DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.addVoiceOverAction() } }
                return
            }
            tries = 20
            home.accessibilityCustomActions = [UIAccessibilityCustomAction(name: "Profile menu") { [weak self] _ in
                self?.open(homeFrame: home.convert(home.bounds, to: nil)); return true
            }]
        }

        /// The Home tab's frame in window coordinates.
        private func homeFrame(in bar: UIView) -> CGRect? {
            if let home = Self.labelled(String(localized: "Home"), in: bar) { return home.convert(home.bounds, to: nil) }
            // Fallback: the middle third of the glass platter (the widest visible child of the bar).
            let plate = bar.subviews.filter { !$0.isHidden && $0.alpha > 0.01 }.max { $0.bounds.width < $1.bounds.width } ?? bar
            let r = plate.convert(plate.bounds, to: nil)
            return CGRect(x: r.minX + r.width / 3, y: r.minY, width: r.width / 3, height: r.height)
        }

        /// The nearest ancestor that is the system tab bar (UITabBar, or the iOS 26+ floating bar).
        static func tabBarAncestor(of v: UIView) -> UIView? {
            var cur: UIView? = v
            while let c = cur {
                if c is UITabBar || NSStringFromClass(type(of: c)).contains("TabBar") && !(c is UIWindow) { return c }
                cur = c.superview
            }
            return nil
        }

        static func labelled(_ label: String, in v: UIView) -> UIView? {
            for c in v.subviews {
                if c.accessibilityLabel == label, c.bounds.width > 20, c.bounds.height > 20, !c.isHidden { return c }
                if let f = labelled(label, in: c) { return f }
            }
            return nil
        }

        static func find<T: UIView>(_ type: T.Type, in v: UIView) -> T? {
            if let t = v as? T { return t }
            for c in v.subviews { if let t = find(type, in: c) { return t } }
            return nil
        }

        #if DEBUG
        /// -inlyDumpTabBar YES: writes the tab bar's view tree to tmp/tabbar-dump.txt (class, frame, label) for diagnosis.
        private func dump() {
            guard let w = window else { return }
            var lines: [String] = []
            func walk(_ v: UIView, _ d: Int, _ inBar: Bool) {
                let name = NSStringFromClass(type(of: v))
                let bar = inBar || v is UITabBar || name.contains("TabBar")
                if bar { lines.append(String(repeating: "  ", count: d) + "\(name) \(v.convert(v.bounds, to: nil).integral) label=\(v.accessibilityLabel ?? "-") ctl=\(v is UIControl) hidden=\(v.isHidden)") }
                for c in v.subviews { walk(c, d + 1, bar) }
            }
            walk(w, 0, false)
            try? lines.joined(separator: "\n").write(to: FileManager.default.temporaryDirectory.appendingPathComponent("tabbar-dump.txt"), atomically: true, encoding: .utf8)
        }
        #endif
    }
}


#if !INLY_ADMIN
/// Stored off InlyTabShell because generic types cannot have static stored properties.
private enum InlyTabHomeLogo {
    static let icon: UIImage = {
        guard let logo = UIImage(named: InlyAppLogo.assetName) else { return UIImage() }
        let side: CGFloat = 28
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side)).image { _ in
            logo.draw(in: CGRect(x: 0, y: 0, width: side, height: side))
        }.withRenderingMode(.alwaysOriginal)
    }()
}
#endif

#if !INLY_ADMIN
/// Hub v6 nav switch. DEBUG launch flag -inlyLegacyNav YES brings back the previous pill (A/B check, rollback).
/// Release builds never read it.
enum HubV6Switch {
    static var legacyNav: Bool {
        #if DEBUG
        return UserDefaults.standard.bool(forKey: "inlyLegacyNav")
        #else
        return false
        #endif
    }
}
#endif
