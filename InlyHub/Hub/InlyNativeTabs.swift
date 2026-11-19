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

    static var selectedTint: Color { Color(red: 233 / 255, green: 52 / 255, blue: 38 / 255) }

    var body: some View {
        TabView(selection: selection) {
            Tab("LUV", image: "LuvTab", value: HubTab.luv) { page(.luv) }
            Tab("Home", systemImage: "house.fill", value: HubTab.home) { page(.home) }
                .badge(model.badge ? Text("") : nil)
            Tab("H3r", image: "HerTab", value: HubTab.her) { page(.her) }
        }
        .tint(Self.selectedTint)
        .tabBarMinimizeBehavior(.onScrollDown)
        // pub-profile-popover (Ry, 18 Nov 18:05: "remove the section above the main nav, 'your profile' i don't like
        // it, also the home hold menu should be liquid glass"): no accessory on Home any more. Holding the Home tab
        // opens the profile menu (HomeTabHold below). LUV keeps its slot picker.
        .tabViewBottomAccessory(isEnabled: !hideBar && model.tab == .luv) {
            InlyTabAccessory(model: model)
        }
        .background(HomeTabHold(model: model).frame(width: 0, height: 0).accessibilityHidden(true))
        .onAppear { model.refreshProfile() }
    }

    private var selection: Binding<HubTab> {
        Binding(
            get: { model.tab },
            set: { next in
                guard next != model.tab || model.luvSplit != nil || model.sheet != nil else { return }
                HubHaptics.select()
                model.select(next)
            }
        )
    }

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
                        if UserDefaults.standard.bool(forKey: "inlyPerfMarks") {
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
        .animation(HubTheme.ease, value: model.tab)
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
                    .animation(HubTheme.snappy, value: model.profileMenu)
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
/// UILongPressGestureRecognizer is added to the real UITabBar (it never cancels the tab's own tap).
/// It reports the Home button's frame so the menu grows out of it. VoiceOver: double-tap and hold
/// on Home, or the "Profile menu" action on the Home tab.
private struct HomeTabHold: UIViewRepresentable {
    var model: HubModel

    func makeCoordinator() -> Coordinator { Coordinator(model: model) }

    func makeUIView(context: Context) -> UIView {
        let v = UIView(frame: .zero)
        v.isUserInteractionEnabled = false
        DispatchQueue.main.async { context.coordinator.install(from: v) }
        return v
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.model = model
        DispatchQueue.main.async { context.coordinator.install(from: uiView) }
    }

    @MainActor final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var model: HubModel
        weak var bar: UITabBar?
        init(model: HubModel) { self.model = model }

        func install(from view: UIView) {
            guard bar == nil, let window = view.window, let tabBar = Self.find(UITabBar.self, in: window) else {
                if bar == nil, view.window != nil {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self, weak view] in
                        if let view { self?.install(from: view) }
                    }
                }
                return
            }
            let hold = UILongPressGestureRecognizer(target: self, action: #selector(held(_:)))
            hold.minimumPressDuration = HubTheme.holdDuration
            hold.cancelsTouchesInView = false
            hold.delegate = self
            tabBar.addGestureRecognizer(hold)
            bar = tabBar
            if let home = homeButton(in: tabBar) {
                home.accessibilityCustomActions = [UIAccessibilityCustomAction(name: "Profile menu") { [weak self] _ in
                    self?.open(from: home); return true
                }]
            }
        }

        func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }

        @objc func held(_ g: UILongPressGestureRecognizer) {
            guard g.state == .began, let tabBar = bar, let home = homeButton(in: tabBar) else { return }
            let p = g.location(in: home)
            guard home.bounds.insetBy(dx: -6, dy: -6).contains(p) else { return }
            open(from: home)
        }

        private func open(from home: UIView) {
            model.profileEntryFrame = home.convert(home.bounds, to: nil)
            if model.tab != .home { model.select(.home) }
            if !model.profileMenu { model.toggleProfileMenu() }
        }

        /// The Home tab's button: the middle of the three tab buttons, left to right.
        private func homeButton(in tabBar: UITabBar) -> UIView? {
            var buttons: [UIView] = []
            func walk(_ v: UIView) {
                for c in v.subviews {
                    if c is UIControl, c.bounds.width > 20, c.bounds.height > 20, c.accessibilityTraits.contains(.button) || c.isAccessibilityElement {
                        buttons.append(c)
                    } else { walk(c) }
                }
            }
            walk(tabBar)
            let tabs = buttons.filter { $0.accessibilityLabel == "Home" }
            if let t = tabs.first { return t }
            let sorted = buttons.sorted { $0.convert($0.bounds, to: nil).minX < $1.convert($1.bounds, to: nil).minX }
            return sorted.count == 3 ? sorted[1] : nil
        }

        static func find<T: UIView>(_ type: T.Type, in v: UIView) -> T? {
            if let t = v as? T { return t }
            for c in v.subviews { if let t = find(type, in: c) { return t } }
            return nil
        }
    }
}
