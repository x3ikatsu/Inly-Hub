// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).

import SwiftUI
import UIKit

/// nav-photos (Ry t866u-t868u + "Build the smaller custom tab bar", 19 Nov 2026): Inly's own small tab bar, the
/// size of the centre pill in Photos: a 162x48 pt glass capsule, centred, its centre 52 pt above the screen's bottom
/// edge. Three tabs 54 pt apart, 24 pt glyphs, icon-only (a label would have to be ~9 pt to fit in 48 pt).
///
/// It drives the same HubModel as the system bar did (same selection guard, same haptic on every switch). The
/// system TabView still hosts the pages and its bar is kept alive but invisible and untouchable, so the feed's scroll drives
/// shrink-on-scroll (HubModel.barMini, a 48 pt circle) and iOS still places the LUV slot picker accessory.
/// The old bar is one launch flag away in DEBUG (`-inlySystemTabBar YES`) and in safety copies.
struct InlyMiniTabBar: View {
    @Bindable var model: HubModel
    var minimized: Bool
    var onExpand: () -> Void

    #if INLY_ADMIN
    static let size = CGSize(width: 162, height: 48)
    static let centreFromBottom: CGFloat = 52
    #else
    /// pub-navglass (Ry t939u "why does the nav bar look like that"): native iOS 26 tab bar proportions, measured
    /// against the system bar drawn by iOS in this same app (`-inlySystemTabBar YES`) on the same simulator.
    static let size = CGSize(width: NavGlass.width, height: NavGlass.height)
    static let centreFromBottom: CGFloat = NavGlass.centreFromBottom
    #endif
    static let tabs: [HubTab] = [.luv, .home, .her]
    #if INLY_ADMIN
    static let sidePad: CGFloat = 0
    #else
    static let sidePad: CGFloat = NavGlass.sidePad
    #endif
    static var pitch: CGFloat { (size.width - 2 * sidePad) / 3 }   // 54 pt (Admin), 86 pt (public)
    /// Touch area: 54 pt wide per tab and 64 pt tall (8 pt beyond the glass above and below), all over 44 pt.
    static let touchExtra: CGFloat = 8

    @State private var dragX: CGFloat?
    @State private var pressStart: Date?
    @State private var holdTask: Task<Void, Never>?
    @State private var holdFired = false
    @State private var moved = false
    /// pub-nav-glass (Ry t923u/t927u/t928u): the tab under the finger right now, for immediate press feedback.
    @State private var pressed: HubTab?
    // Haptics go through HubHaptics (HubHaptics.swift): .select on a tab change, .holdRecognized the moment a hold is
    // recognised. UIKit generators follow the iPhone's own haptics setting.
    @Namespace private var glassSpace
    /// Hold delay comes from HubNavPolicy.publicHoldDelay (0.15 s after Ry's 29 Nov 2026 2x-quicker nav request; was 0.30 s).
    /// hub-restore-nav-luv: public was 0.45 s on the 12:59 branch, which made LUV's menu feel late in Ry's video.
    #if INLY_ADMIN
    static let holdDelay: Double = 0.3
    #else
    static let holdDelay: Double = HubNavPolicy.publicHoldDelay
    #endif
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    #if !INLY_ADMIN
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled
    /// Hidden only after a downward scroll. VoiceOver and an open hold menu (LUV or H3r) keep it visible.
    private var publicBarVisible: Bool {
        !model.barHidden || voiceOverEnabled || model.holdMenu != nil
    }
    #endif

    #if INLY_ADMIN
    static var red: Color { InlyTabShell<EmptyView>.glassMark }
    #else
    static var red: Color { InlyCrimson.brand }            // #690008, the only red
    #endif

    var body: some View {
        #if !INLY_ADMIN
        // Public: X-like pill. Hides with a downward slide + fade on scroll down; springs back
        // on scroll up. Stays on screen during the LUV hold menu and while VoiceOver is running.
        publicBar
            .opacity(publicBarVisible ? 1 : 0)
            .offset(y: publicBarVisible ? 0 : hiddenOffset)
            .animation(reduceMotion ? .easeOut(duration: 0.09) : HubTheme.navSpring, value: publicBarVisible)
            .allowsHitTesting(publicBarVisible)
            .accessibilityHidden(!publicBarVisible)
        #else
        ZStack {
            if minimized {
                // Tap: open the bar. Hold (on Home): the profile menu, the same as holding Home in the full bar, so it
                // still works after a scroll has shrunk the bar (Ry 19 Nov 4:34 PM: "i can't hold to open home").
                // pub-nav-glass: real interactive Liquid Glass (lensing, specular rim, press response), no flat white disc.
                glyph(model.tab, selected: true)
                    .frame(width: 48, height: 48)
                    .glassEffect(.regular.interactive(), in: Circle())
                    .scaleEffect(pressed != nil ? 1.08 : 1)
                    .animation(.spring(response: 0.11, dampingFraction: 0.7), value: pressed)
                    .frame(width: 64, height: 64)
                    .contentShape(Rectangle())
                    .onTapGesture { HubHaptics.select(); onExpand() }
                    .onLongPressGesture(minimumDuration: Self.holdDelay, pressing: { down in
                        pressed = down ? model.tab : nil
                    }) {
                        pressed = nil
                        HubHaptics.play(.holdRecognized)
                        openHold(model.tab)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityAddTraits(.isButton)
                    .accessibilityLabel(Self.name(model.tab))
                    .accessibilityHint("Shows all tabs")
                    .accessibilityIdentifier("tab-mini")
                    .accessibilityAction(named: holdActionName(model.tab)) { openHold(model.tab) }
                .transition(.scale.combined(with: .opacity))
            } else {
                bar.transition(.scale.combined(with: .opacity))
            }
        }
        .animation(reduceMotion ? nil : .spring(response: 0.17, dampingFraction: 0.86), value: minimized)
        // pub-nav-glass haptics (Ry t927u/t928u): light selection on a tab change, a clearly heavier tap the moment a
        // hold is recognised (the menu opens on the same frame). Menu picks are light (TabHoldMenu.swift). All of them
        // play through HubHaptics at the moment itself.
        #endif
    }

    #if !INLY_ADMIN
    /// nav-A (Ry picked "A", 29 Nov 2026 9:32 PM ET): the tightest bar. One small #000000 pill that hugs
    /// its three icons, centred like X's bar (Ry: "the icons need to be closer"). Icons only. A solid black bubble sits
    /// behind the active section and slides between tabs on HubTheme.navSnappy (2x quicker nav: response 0.14,
    /// damping 0.90). Active icon is full white (Home: the official InlyLogo master as-is, plus-lighter on black);
    /// inactive icons are dimmed. No system symbols, no red fills. Each tab's touch area is NavGlass.pitch (56 pt)
    /// wide and 70 pt tall, all over 44 pt. Hold-to-switch (LUV rooms, H3r worlds) and its haptics are unchanged.
    private var bar: some View {
        let w = NavGlass.width
        let h = NavGlass.height
        let pitch = NavGlass.pitch
        return ZStack(alignment: .leading) {
            // home-black (Ry, 29 Nov 2026): the pill is the X pfp's exact #000000, no glass or material tint (those
            // read as #0D0D0D-#101010 grey). Only a 0.5 pt white hairline separates it from the page.
            Capsule()
                .fill(Inly.Color.pfpBlack)
                .overlay {
                    Capsule().strokeBorder(Inly.Color.hairline, lineWidth: Inly.Color.hairlineWidth)
                }
            // A: the solid #000000 bubble behind the active section; its brighter hairline is what reads on the pill.
            Capsule()
                .fill(Inly.Color.pfpBlack)
                .overlay { Capsule().strokeBorder(Inly.Color.bubbleHairline, lineWidth: Inly.Color.hairlineWidth) }
                .frame(width: NavGlass.bubbleWidth, height: NavGlass.bubbleHeight)
                .scaleEffect(pressed != nil && pressed == shown ? 0.96 : 1)
                .offset(x: Self.sidePad + CGFloat(Self.tabs.firstIndex(of: shown) ?? 1) * pitch + (pitch - NavGlass.bubbleWidth) / 2)
                .animation(reduceMotion ? nil : HubTheme.navSnappy, value: shown)
                .animation(.spring(response: 0.1, dampingFraction: 0.7), value: pressed)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            HStack(spacing: 0) {
                ForEach(Self.tabs, id: \.self) { t in
                    item(t, selected: shown == t)
                        .scaleEffect(pressed == t ? 0.92 : 1)
                        .animation(.spring(response: 0.1, dampingFraction: 0.7), value: pressed)
                        .animation(reduceMotion ? nil : HubTheme.navSnappy, value: shown)
                        .frame(width: pitch, height: h)
                        .contentShape(Rectangle())
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(Self.name(t))
                        // VoiceOver hears which world the H3r slot is in (the mark carries no visible name).
                        .accessibilityValue(t == .her && model.world != .h3r ? model.world.spokenName : "")
                        .accessibilityAddTraits(model.tab == t ? [.isButton, .isSelected] : .isButton)
                        .accessibilityIdentifier("tab-\(Self.name(t))")
                        .accessibilityAction { choose(t) }
                        .modifier(LuvHoldAccess(enabled: t == .luv) {
                            HubHaptics.play(.holdRecognized)
                            openHold(.luv)
                        })
                        // hub-restore-nav-luv: VoiceOver's hold on H3r opens the world switch (names it reads).
                        .modifier(HerHoldAccess(enabled: t == .her, name: holdActionName(.her)) {
                            HubHaptics.play(.holdRecognized)
                            openHold(.her)
                        })
                        // whole-hub: VoiceOver's hold on Home opens Profile, Memory, About and Settings.
                        .modifier(HerHoldAccess(enabled: t == .home, name: String(localized: "Profile menu")) {
                            HubHaptics.play(.holdRecognized)
                            openHold(.home)
                        })
                }
            }
            .padding(.horizontal, Self.sidePad)
        }
        .frame(width: w, height: h)
        .padding(.vertical, Self.touchExtra)
        .contentShape(Capsule())
        .highPriorityGesture(touch)
        .padding(.vertical, -Self.touchExtra)
        .frame(maxWidth: .infinity)
        .frame(height: NavGlass.height)
        .onDisappear { Self.navLog("bar disappear"); holdTask?.cancel() }
    }

    /// CONCEPT (liquid glass feed nav, 13 Dec 2026): DEBUG -inlyConcentricNav YES shows the concentric glass panel;
    /// otherwise today's nav A pill. Release builds never read the flag, so nothing changes until Ry approves frames.
    @ViewBuilder
    private var publicBar: some View {
        if ConcentricNav.enabled { conceptBar } else { bar }
    }

    private var hiddenOffset: CGFloat {
        ConcentricNav.enabled
            ? CGFloat(ConcentricNavGeometry.height + ConcentricNavGeometry.inset) + 8
            : NavGlass.height + NavGlass.bottomInset + 8
    }

    /// CONCEPT: one floating glass panel across the bottom of the screen, the same inset from the left, right and
    /// bottom edges. Its bottom corners are a ConcentricRectangle, so iOS gives them the display's own radius minus the
    /// inset (16 pt; concentric with the screen on every iPhone; a 22 pt minimum on square SE screens). The selection lens is
    /// a glass pill that follows the same curve (panel radius minus the 6 pt padding) and slides between three equal
    /// slots. #690008 appears only as the lens's 1 pt active rim; the glass itself stays neutral and dark (a red-tinted
    /// glass lens lifts #690008 to another red). Same icons, touch, holds, haptics and VoiceOver as nav A.
    private var conceptBar: some View {
        let g = ConcentricNav.geometry
        let sw = Double(ConcentricNav.screenWidth)
        let w = CGFloat(g.panelWidth(screenWidth: sw))
        let h = CGFloat(ConcentricNavGeometry.height)
        let slot = CGFloat(g.slotWidth(screenWidth: sw))
        let pad = CGFloat(ConcentricNavGeometry.innerPadding)
        let pillH = CGFloat(g.pillHeight)
        let pill = ConcentricNav.pillShape(g)
        let lensX = pad + CGFloat(Self.tabs.firstIndex(of: shown) ?? 1) * slot
        let lensScale: CGFloat = pressed != nil && pressed == shown ? 0.97 : 1
        return GlassEffectContainer(spacing: 0) {
            ZStack(alignment: .leading) {
                ConcentricNav.panelShape(g)
                    .fill(Color.clear)
                    .frame(width: w, height: h)
                    .glassEffect(.regular.tint(Color.black.opacity(ConcentricNav.panelTint)), in: ConcentricNav.panelShape(g))
                    .glassEffectID("concept-panel", in: glassSpace)
                pill
                    .fill(Color.clear)
                    .frame(width: slot, height: pillH)
                    .glassEffect(.regular.interactive(), in: pill)
                    .glassEffectID("concept-lens", in: glassSpace)
                    .scaleEffect(lensScale)
                    .offset(x: lensX)
                    .animation(reduceMotion ? nil : HubTheme.navSnappy, value: shown)
                    .animation(.spring(response: 0.1, dampingFraction: 0.7), value: pressed)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            .frame(width: w, height: h)
        }
        // The active rim sits above the glass so its pixels stay exactly #690008.
        .overlay(alignment: .leading) {
            pill
                .stroke(InlyCrimson.brand, lineWidth: 1)
                .frame(width: slot - 1, height: pillH - 1)
                .scaleEffect(lensScale)
                .offset(x: lensX + 0.5)
                .animation(reduceMotion ? nil : HubTheme.navSnappy, value: shown)
                .animation(.spring(response: 0.1, dampingFraction: 0.7), value: pressed)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .overlay(alignment: .leading) {
            HStack(spacing: 0) {
                ForEach(Self.tabs, id: \.self) { t in
                    conceptCell(t)
                        .frame(width: slot, height: h)
                }
            }
            .padding(.horizontal, pad)
        }
        // Soft scroll edge under the panel (screen-wide, to the bottom edge), so feed text never reads through the gap.
        .background(alignment: .bottom) {
            LinearGradient(stops: [.init(color: .black.opacity(0), location: 0),
                                   .init(color: .black.opacity(0.62), location: 0.45),
                                   .init(color: .black.opacity(0.95), location: 1)],
                           startPoint: .top, endPoint: .bottom)
                .frame(width: ConcentricNav.screenWidth, height: h + CGFloat(ConcentricNavGeometry.inset) + 40)
                .offset(y: CGFloat(ConcentricNavGeometry.inset))
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .frame(width: w, height: h)
        .padding(.vertical, Self.touchExtra)
        .contentShape(Rectangle())
        .highPriorityGesture(touch)
        .padding(.vertical, -Self.touchExtra)
        .frame(maxWidth: .infinity)
        .frame(height: h)
        .onDisappear { Self.navLog("concept bar disappear"); holdTask?.cancel() }
    }

    /// One concept slot: nav A's icon and its VoiceOver, unchanged.
    private func conceptCell(_ t: HubTab) -> some View {
        item(t, selected: shown == t)
            .scaleEffect(pressed == t ? 0.92 : 1)
            .animation(.spring(response: 0.1, dampingFraction: 0.7), value: pressed)
            .animation(reduceMotion ? nil : HubTheme.navSnappy, value: shown)
            .contentShape(Rectangle())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Self.name(t))
            .accessibilityValue(t == .her && model.world != .h3r ? model.world.spokenName : "")
            .accessibilityAddTraits(model.tab == t ? [.isButton, .isSelected] : .isButton)
            .accessibilityIdentifier("tab-\(Self.name(t))")
            .accessibilityAction { choose(t) }
            .modifier(LuvHoldAccess(enabled: t == .luv) {
                HubHaptics.play(.holdRecognized)
                openHold(.luv)
            })
            .modifier(HerHoldAccess(enabled: t == .her, name: holdActionName(.her)) {
                HubHaptics.play(.holdRecognized)
                openHold(.her)
            })
            .modifier(HerHoldAccess(enabled: t == .home, name: "Profile menu") {
                HubHaptics.play(.holdRecognized)
                openHold(.home)
            })
    }

    /// A tab item, icons only. Home is the official InlyLogo master, untouched, blended plus-lighter so its own light
    /// reads on the black bubble (never a system house). LUV and H3r are Marketing's red-only v2 logos (already #690008), never redrawn.
    @ViewBuilder
    private func item(_ t: HubTab, selected: Bool) -> some View {
        let c = selected ? Color.white : Color.white.opacity(NavGlass.unselectedOpacity)
        Group {
            switch t {
            case .home:
                InlyAppLogo()
                    .blendMode(.plusLighter)
                    .opacity(selected ? 1 : NavGlass.unselectedOpacity)
                    .frame(width: NavGlass.homeMarkSize, height: NavGlass.homeMarkSize)
            case .luv:
                if let pick = model.luvSplit {
                    LuvGlyph(kind: pick, heavy: true, color: InlyCrimson.brand)
                        .opacity(selected ? 1 : NavGlass.unselectedOpacity)
                } else {
                    Image("LogoLUVv2").resizable().interpolation(.high).scaledToFit()
                        .opacity(selected ? 1 : NavGlass.unselectedOpacity)
                }
            // h3r-tab-redo: the slot shows the current world's v2 mark (already #690008).
            case .her: WorldMark(world: model.world)
                .opacity(selected ? 1 : NavGlass.unselectedOpacity)
            }
        }
        .frame(width: NavGlass.iconBox, height: NavGlass.iconHeight)
        .overlay(alignment: .topTrailing) {
            if t == .home, model.badge {
                Circle().fill(Self.red).frame(width: 6, height: 6).offset(x: 2, y: -1)
            }
        }
        .foregroundStyle(c)
        // Ry, 1 Dec 2026: in a house (LUV, H3r) its icon is 1.4x; otherwise normal size. A visual scale applied before
        // the 44 pt frame, so the layout (pill, bubble, siblings) never shifts. Smooth spring; Reduce Motion is instant.
        .scaleEffect(CGFloat(HubNavPolicy.navIconScale(tab: t, selected: selected)))
        .animation(reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.62), value: selected)
        .frame(minWidth: 44, minHeight: 44)
    }

    #else
    private var bar: some View {
        let w = Self.size.width, h = Self.size.height
        // pub-nav-glass (Ry t923u): Apple's own Liquid Glass. The bar and the selection lens share one
        // GlassEffectContainer, so the lens is real glass that refracts the bar and the page under it, and it slides
        // and morphs between tabs (and stretches under the finger) instead of a flat white disc.
        return GlassEffectContainer(spacing: 0) {
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.clear)
                    .frame(width: w, height: h)
                    .glassEffect(.regular.interactive(), in: Capsule())
                    .glassEffectID("bar", in: glassSpace)
                // The selection lens. Its x comes from the finger while dragging, otherwise from model.tab: the same
                // value that colours the glyphs, so it can never lag behind or sit on a different tab.
                Capsule()
                    .fill(Color.clear)
                    .frame(width: lensWidth, height: h - 8)
                    // Light glass, so the #690008 glyph on it reads as clearly as on the old white disc.
                    .glassEffect(.regular.tint(Color.white.opacity(0.6)).interactive(), in: Capsule())
                    .glassEffectID("lens", in: glassSpace)
                    .scaleEffect(pressed != nil ? 1.06 : 1)
                    .offset(x: highlightX - lensWidth / 2)
                    .animation(dragX == nil && !reduceMotion ? .spring(response: 0.16, dampingFraction: 0.78) : .interactiveSpring(response: 0.09, dampingFraction: 0.86), value: highlightX)
                    .animation(.spring(response: 0.11, dampingFraction: 0.7), value: pressed)
                    .allowsHitTesting(false)
            }
            .frame(width: w, height: h)
        }
        // Glyphs sit ABOVE the glass container. Inside it they were composited under the glass and came out faded
        // (seen zoomed in on the first after-screenshot), so they are an overlay now.
        .overlay {
                HStack(spacing: 0) {
                    ForEach(Self.tabs, id: \.self) { t in
                        glyph(t, selected: shown == t)
                            .scaleEffect(pressed == t ? 0.9 : 1)
                            .animation(.spring(response: 0.1, dampingFraction: 0.7), value: pressed)
                            .frame(width: Self.pitch, height: h)
                            .contentShape(Rectangle())
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(Self.name(t))
                            .accessibilityAddTraits(model.tab == t ? [.isButton, .isSelected] : .isButton)
                            .accessibilityIdentifier("tab-\(Self.name(t))")
                            .accessibilityAction { choose(t) }
                            .accessibilityAction(named: holdActionName(t)) { HubHaptics.play(.holdRecognized); openHold(t) }
                    }
                }
                .frame(width: w, height: h)
        }
        // One touch surface for the whole bar, larger than the glass: tap, drag across, hold any tab.
        .padding(.vertical, Self.touchExtra)
        .contentShape(Rectangle())
        .gesture(touch)
        .padding(.vertical, -Self.touchExtra)
        .onDisappear { Self.navLog("bar disappear"); holdTask?.cancel() }
        .onAppear { Self.navLog("bar appear pressStart=\(pressStart != nil) holdFired=\(holdFired)") }
    }

    #endif

    /// The lens widens a little while a finger drags it, like the system tab bar's lens.
    #if INLY_ADMIN
    private var lensWidth: CGFloat { Self.pitch - 6 + (dragX != nil ? 8 : 0) }
    #else
    private var lensWidth: CGFloat { NavGlass.pillWidth + (dragX != nil ? 8 : 0) }
    #endif

    /// Tab drawn as selected: the tab under the finger while dragging, else the model's tab.
    private var shown: HubTab {
        if let x = dragX { return tabAt( x) }
        return model.tab
    }

    private var highlightX: CGFloat {
        if let x = dragX { return min(max(x, Self.sidePad + Self.pitch / 2), Self.size.width - Self.sidePad - Self.pitch / 2) }
        return Self.centre(model.tab)
    }

    static func centre(_ t: HubTab) -> CGFloat { sidePad + CGFloat(tabs.firstIndex(of: t) ?? 1) * pitch + pitch / 2 }
    static func tab(at x: CGFloat) -> HubTab { tabs[min(2, max(0, Int(floor((x - sidePad) / pitch))))] }
    static func name(_ t: HubTab) -> String {
        switch t { case .luv: "LUV"; case .home: "Home"; case .her: "H3r" }
    }

    /// Width used to hit-test tabs. Public measures the floating pill; Admin uses the fixed 162 pt bar.
    private var currentWidth: CGFloat {
        #if INLY_ADMIN
        Self.size.width
        #else
        ConcentricNav.enabled ? CGFloat(ConcentricNav.geometry.panelWidth(screenWidth: Double(ConcentricNav.screenWidth))) : NavGlass.width
        #endif
    }
    private var itemPitch: CGFloat { (currentWidth - 2 * Self.sidePad) / 3 }
    private func tabAt(_ x: CGFloat) -> HubTab {
        #if !INLY_ADMIN
        if ConcentricNav.enabled {
            return Self.tabs[ConcentricNav.geometry.slot(atPanelX: Double(x), screenWidth: Double(ConcentricNav.screenWidth))]
        }
        #endif
        return Self.tabs[min(2, max(0, Int(floor((x - Self.sidePad) / itemPitch))))]
    }

    @ViewBuilder
    private func glyph(_ t: HubTab, selected: Bool) -> some View {
        let c = selected ? Self.red : Color.white.opacity(0.88)
        Group {
            switch t {
            case .home: Image(systemName: "house.fill").font(.inly(21, weight: .semibold))
            case .luv: Image("LuvTab").renderingMode(.template).resizable().scaledToFit()
            #if INLY_ADMIN
            case .her: Image("HerTab").renderingMode(.template).resizable().scaledToFit()
            #else
            // The minimized circle shows the current world's mark too.
            case .her: WorldMark(world: model.world)
            #endif
            }
        }
        .frame(width: 24, height: 24)
        .foregroundStyle(c)
        .overlay(alignment: .topTrailing) {
            if t == .home, model.badge {
                Circle().fill(Self.red).frame(width: 7, height: 7).offset(x: 3, y: -2)
            }
        }
    }

    private var touch: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .local)
            .onChanged { v in
                if pressStart == nil {
                    Self.navLog("down x=\(Int(v.startLocation.x)) tab=\(tabAt( v.startLocation.x)) model=\(model.tab) holdFired=\(holdFired)")
                    #if INLY_ADMIN
                    pressStart = Date(); moved = false; holdFired = false
                    #else
                    pressStart = v.time; moved = false; holdFired = false   // the touch's own time, not when we saw it
                    #endif
                    pressed = tabAt( v.startLocation.x)
                    let start = tabAt( v.startLocation.x)
                    holdTask?.cancel()
                    // Hold any tab (Home: profile card, LUV: slots, H3r: Bloodbook / RR). The timer starts on touch
                    // down whatever is already selected, and is cancelled by a 10 pt move, so drags and taps win.
                    holdTask = Task { @MainActor in
                        try? await Task.sleep(for: .seconds(Self.holdDelay))
                        guard !Task.isCancelled, !moved else { return }
                        #if !INLY_ADMIN
                        // Public: every tab's hold opens its menu (Home: Profile, Memory, About, Settings).
                        guard HubNavPolicy.publicHoldOpensMenu(start) else { return }
                        model.holdSlid = false
                        #endif
                        Self.navLog("hold fired \(start)")
                        holdFired = true
                        pressed = nil
                        HubHaptics.play(.holdRecognized)
                        openHold(start)
                    }
                }
                if abs(v.translation.width) > 10 || abs(v.translation.height) > 10 { moved = true; holdTask?.cancel(); pressed = nil }
                if moved, !holdFired { dragX = v.location.x }
                #if !INLY_ADMIN
                // whole-hub game quick-select: after the hold opens a menu the same finger keeps driving it. Its
                // window position goes to the menu (lights the row under it); release picks, slide-off cancels.
                if holdFired {
                    model.holdFinger = globalPoint(v.location)
                    if moved, !model.holdSlid { model.holdSlid = true }
                }
                #endif
            }
            .onEnded { v in
                holdTask?.cancel()
                defer { pressStart = nil; dragX = nil; moved = false; pressed = nil }
                Self.navLog("up x=\(Int(v.location.x)) holdFired=\(holdFired) moved=\(moved) model=\(model.tab)")
                if holdFired {
                    holdFired = false
                    #if !INLY_ADMIN
                    model.holdFinger = globalPoint(v.location)
                    model.holdReleaseToken += 1
                    #endif
                    return
                }
                #if INLY_ADMIN
                // Admin only: if the app was busy, the touch-down can reach us late and the 0.3 s timer never gets to run.
                // Judge the hold by the touches' own timestamps too, so a long press is never turned into a tap.
                if !moved, let t0 = pressStart, v.time.timeIntervalSince(t0) >= Self.holdDelay {
                    let start = tabAt(v.startLocation.x)
                    Self.navLog("hold (late) \(start) dur=\(v.time.timeIntervalSince(t0))")
                    HubHaptics.play(.holdRecognized)
                    openHold(start)
                    return
                }
                #endif
                choose(tabAt( v.location.x))
            }
    }

    /// Same guard and haptic as the system bar's selection binding.
    /// A first tap always switches. A re-tap of the current tab pops to root / scrolls to the top in public (never a
    /// popup). Admin keeps the old dismiss-LUV-or-sheet re-tap, and a re-tap of H3r in the current world does nothing.
    private func choose(_ next: HubTab) {
        Self.navLog("choose \(next) model=\(model.tab) luvSplit=\(String(describing: model.luvSplit)) sheet=\(String(describing: model.sheet))")
        if next == model.tab {
            #if INLY_ADMIN
            guard model.luvSplit != nil || model.sheet != nil else { return }
            HubHaptics.select()
            model.select(next)
            #else
            let dismissing = model.luvSplit != nil || model.sheet != nil || model.profileMenu || model.holdMenu != nil || model.menu
            model.retapCurrentTab()
            if dismissing { HubHaptics.select() }
            #endif
            return
        }
        HubHaptics.select()
        model.select(next)
    }

    /// DEBUG `-inlyHapticLog YES`: each touch on the bar, appended to tmp/navtouch.log (behaviour test diagnosis).
    static func navLog(_ s: String) {
        #if DEBUG
        guard UserDefaults.standard.bool(forKey: InlySettingsKey.hapticLog.rawValue) else { return }
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("navtouch.log")
        let line = Data("\(Date().timeIntervalSince1970) \(s)\n".utf8)
        if let h = try? FileHandle(forWritingTo: u) { h.seekToEndOfFile(); h.write(line); try? h.close() } else { try? line.write(to: u) }
        #endif
    }

    /// VoiceOver's name for a tab's hold. H3r names the two worlds the picker will offer.
    private func holdActionName(_ t: HubTab) -> String {
        switch t {
        case .home: "Profile menu"
        case .luv: "LUV slots"
        #if INLY_ADMIN
        case .her: "Bloodbook or RR"
        #else
        case .her: model.otherWorlds.map(\.spokenName).joined(separator: " or ")
        #endif
        }
    }

    private func openHold(_ t: HubTab) {
        #if INLY_ADMIN
        model.openHoldMenu(t, anchor: frameGlobal(t))
        #else
        guard HubNavPolicy.publicHoldOpensMenu(t) else { return }
        model.openHoldMenu(t, anchor: frameGlobal(t))
        #endif
    }

    #if !INLY_ADMIN
    /// The bar's local touch point (the touch gesture's .local space: the pill plus `touchExtra` above and below) in
    /// window coordinates, from the same geometry as `frameGlobal`.
    private func globalPoint(_ p: CGPoint) -> CGPoint {
        if ConcentricNav.enabled {
            let b = UIScreen.main.bounds
            let g = ConcentricNav.geometry
            return CGPoint(x: b.minX + CGFloat(ConcentricNavGeometry.inset) + p.x,
                           y: b.maxY - CGFloat(g.topFromScreenBottom) - Self.touchExtra + p.y)
        }
        let home = frameGlobal(.home)
        return CGPoint(x: home.minX - Self.sidePad + p.x, y: home.minY - Self.touchExtra + p.y)
    }
    #endif

    /// A tab's window frame (its hold menu grows out of it).
    private func frameGlobal(_ t: HubTab) -> CGRect {
        let b = UIScreen.main.bounds
        #if INLY_ADMIN
        let cx = b.midX - Self.size.width / 2 + Self.centre(t), cy = b.maxY - Self.centreFromBottom
        if minimized { return CGRect(x: b.midX - 24, y: cy - 24, width: 48, height: 48) }
        return CGRect(x: cx - Self.pitch / 2, y: cy - Self.size.height / 2, width: Self.pitch, height: Self.size.height)
        #else
        if ConcentricNav.enabled {
            let g = ConcentricNav.geometry
            let slot = CGFloat(g.slotWidth(screenWidth: Double(b.width)))
            let x = b.minX + CGFloat(ConcentricNavGeometry.inset + ConcentricNavGeometry.innerPadding)
                + CGFloat(Self.tabs.firstIndex(of: t) ?? 1) * slot
            return CGRect(x: x, y: b.maxY - CGFloat(g.topFromScreenBottom), width: slot, height: CGFloat(ConcentricNavGeometry.height))
        }
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        let safeBottom = scene?.windows.first(where: \.isKeyWindow)?.safeAreaInsets.bottom ?? 34
        let w = currentWidth
        let h = NavGlass.height
        let pitch = itemPitch
        let cx = b.midX - w / 2 + Self.sidePad + CGFloat(Self.tabs.firstIndex(of: t) ?? 1) * pitch + pitch / 2
        let cy = b.maxY - safeBottom - NavGlass.bottomInset - h / 2
        return CGRect(x: cx - pitch / 2, y: cy - h / 2, width: pitch, height: h)
        #endif
    }
}

/// Keeps the system tab bar alive but invisible and untouchable, and reports when iOS minimizes it on scroll.
struct SystemTabBarMirror: UIViewRepresentable {
    var hide: Bool
    var onMinimized: (Bool) -> Void

    final class Probe: UIView {
        var hide = true
        var onMinimized: ((Bool) -> Void)?
        private var timer: Timer?
        private var last: Bool?
        /// The tab bar found last time. Walking the whole window tree ten times a second cost frames while scrolling.
        private weak var bar: UITabBar?
        override func didMoveToWindow() {
            super.didMoveToWindow()
            timer?.invalidate(); timer = nil
            guard window != nil else { return }
            timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.tick() }
            }
            tick()
        }
        func tick() {
            guard let w = window else { return }
            if bar == nil || bar?.window !== w { bar = Self.find(UITabBar.self, in: w) }
            guard let bar else { return }
            #if DEBUG
            if hide, bar.alpha != 0 || bar.isUserInteractionEnabled { InlyMiniTabBar.navLog("probe rehide alpha=\(bar.alpha) touch=\(bar.isUserInteractionEnabled) bar=\(ObjectIdentifier(bar).hashValue)") }
            if TouchLog.on, !(w.gestureRecognizers ?? []).contains(where: { $0 is TouchLog }) { w.addGestureRecognizer(TouchLog()) }
            #endif
            if hide {
                if bar.alpha != 0 { bar.alpha = 0 }
                if bar.isUserInteractionEnabled { bar.isUserInteractionEnabled = false }
                if !bar.accessibilityElementsHidden { bar.accessibilityElementsHidden = true }
            } else if bar.alpha == 0 {
                bar.alpha = 1; bar.isUserInteractionEnabled = true; bar.accessibilityElementsHidden = false
            }
            // Minimized = the item platter is hidden and the single 48 pt platter is showing.
            let item = bar.subviews.first { NSStringFromClass(type(of: $0)).contains("ItemPlatter") }
            let mini = item.map { $0.isHidden || $0.alpha < 0.05 || $0.bounds.width < 80 } ?? false
            if mini != last { last = mini; onMinimized?(mini) }
        }
        static func find<T: UIView>(_ type: T.Type, in v: UIView) -> T? {
            if let t = v as? T { return t }
            for c in v.subviews { if let t = find(type, in: c) { return t } }
            return nil
        }
        isolated deinit { timer?.invalidate() }
    }

    func makeUIView(context: Context) -> Probe {
        let p = Probe(frame: .zero); p.isUserInteractionEnabled = false; p.hide = hide; p.onMinimized = onMinimized; return p
    }
    func updateUIView(_ p: Probe, context: Context) { p.hide = hide; p.onMinimized = onMinimized; p.tick() }
}

#if DEBUG
/// DEBUG `-inlyHapticLog YES`: logs which view each touch lands on (never recognizes, never delays or cancels a touch).
final class TouchLog: UIGestureRecognizer {
    static var on: Bool { UserDefaults.standard.bool(forKey: InlySettingsKey.hapticLog.rawValue) }
    init() { super.init(target: nil, action: nil); cancelsTouchesInView = false; delaysTouchesBegan = false; delaysTouchesEnded = false }
    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        for t in touches {
            var chain: [String] = []; var v = t.view
            while let c = v, chain.count < 5 { chain.append(String(NSStringFromClass(type(of: c)).suffix(40))); v = c.superview }
            InlyMiniTabBar.navLog("touch \(Int(t.location(in: nil).x)),\(Int(t.location(in: nil).y)) view=\(chain.joined(separator: "<"))")
        }
        state = .failed
    }
}
#endif

#if !INLY_ADMIN
/// pub-navglass (Ry t939u): the public bar's numbers in one place, matched to iOS 26's own tab bar.
enum NavGlass {
    /// X-like floating pill (Ry, 29 Nov 2026). Width is the screen minus these insets; height is in the 50–56 pt range.
    static let horizontalInset: CGFloat = 18
    static let bottomInset: CGFloat = 16
    static let height: CGFloat = 54
    /// nav-A: the pill hugs its icons. 56 pt per tab (touch area over 44 pt), 5 pt end padding: 178 pt wide.
    static let pitch: CGFloat = 56
    static let sidePad: CGFloat = 5
    static let width: CGFloat = 3 * pitch + 2 * sidePad
    /// nav-A: the solid black bubble behind the active section.
    static let bubbleWidth: CGFloat = 50
    static let bubbleHeight: CGFloat = 44
    static let iconBox: CGFloat = 30
    static let iconHeight: CGFloat = 24
    /// The InlyLogo master is a square with its light reaching the edges; 30 pt shows the cross at icon weight.
    static let homeMarkSize: CGFloat = 30
    static let unselectedOpacity: Double = 0.45
    static let pillWidth: CGFloat = 93
    static let centreFromBottom: CGFloat = 52
    static let pillInset: CGFloat = 4
    static let pillDarken: Double = 0.45
    static let labelSize: CGFloat = 10
    static let labelGap: CGFloat = 2
    /// The bottom scroll-edge band (iOS's soft edge effect) height above the screen's bottom edge.
    static let edgeHeight: CGFloat = 96

    /// iOS 26's soft scroll-edge effect under a floating bar: content fades into a blur and darkens towards the
    /// bottom edge, so text scrolling under the glass doesn't read through it.
    static var edgeEffect: some View {
        ZStack {
            Rectangle().fill(.ultraThinMaterial)
            LinearGradient(colors: [.black.opacity(0), .black.opacity(0.5)], startPoint: .top, endPoint: .bottom)
        }
        .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.7), .init(color: .black, location: 1)], startPoint: .top, endPoint: .bottom))
        .frame(height: edgeHeight)
        .frame(maxHeight: .infinity, alignment: .bottom)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// CONCEPT (liquid glass feed nav, 13 Dec 2026): the concentric panel's shapes and switches. Math lives in
/// InlyDisplayCorners.swift (ConcentricNavGeometry), which HubSuite checks on Linux.
enum ConcentricNav {
    /// DEBUG -inlyConcentricNav YES only. Release builds never read it, so the shipping nav stays nav A.
    static var enabled: Bool {
        #if DEBUG
        return UserDefaults.standard.bool(forKey: InlySettingsKey.concentricNav.rawValue)
        #else
        return false
        #endif
    }

    /// DEBUG -inlyConcentricFallback YES: draw the panel from the per-model table instead of ConcentricRectangle,
    /// to A/B the table against what iOS resolves on each simulator.
    static var useTableFallback: Bool {
        #if DEBUG
        return UserDefaults.standard.bool(forKey: InlySettingsKey.concentricFallback.rawValue)
        #else
        return false
        #endif
    }

    /// Dark glass: neutral, never a white blowout on #000000 pages.
    static let panelTint: Double = 0.35

    /// The hardware model (the simulated one on the simulator).
    static var modelIdentifier: String {
        if let sim = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] { return sim }
        var info = utsname()
        uname(&info)
        return withUnsafeBytes(of: &info.machine) { raw in
            String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
        }
    }

    @MainActor static var screenWidth: CGFloat { UIScreen.main.bounds.width }

    @MainActor static var geometry: ConcentricNavGeometry {
        ConcentricNavGeometry(displayRadius: InlyDisplayCorners.radius(
            model: modelIdentifier, nativeHeightPixels: Double(UIScreen.main.nativeBounds.height)))
    }

    /// The panel: fixed top corners, bottom corners concentric with the display (iOS resolves the real radius).
    static func panelShape(_ g: ConcentricNavGeometry) -> AnyShape {
        let top = CGFloat(ConcentricNavGeometry.topRadius)
        if useTableFallback {
            let bottom = CGFloat(g.panelBottomRadius)
            return AnyShape(UnevenRoundedRectangle(topLeadingRadius: top, bottomLeadingRadius: bottom,
                                                   bottomTrailingRadius: bottom, topTrailingRadius: top, style: .continuous))
        }
        return AnyShape(ConcentricRectangle(
            uniformTopCorners: .fixed(top),
            uniformBottomCorners: .concentric(minimum: .fixed(CGFloat(ConcentricNavGeometry.minimumBottomRadius)))))
    }

    /// The lens: the same curve, one padding further in (panel bottom radius - 6 pt), continuous corners.
    static func pillShape(_ g: ConcentricNavGeometry) -> UnevenRoundedRectangle {
        let top = CGFloat(g.pillTopRadius), bottom = CGFloat(g.pillBottomRadius)
        return UnevenRoundedRectangle(topLeadingRadius: top, bottomLeadingRadius: bottom,
                                      bottomTrailingRadius: bottom, topTrailingRadius: top, style: .continuous)
    }
}

/// hub-restore-nav-luv: VoiceOver hold action on the H3r tab (public): the world switch, named by the two worlds
/// it offers (the marks carry no visible names).
private struct HerHoldAccess: ViewModifier {
    var enabled: Bool
    var name: String
    var action: () -> Void
    @ViewBuilder
    func body(content: Content) -> some View {
        if enabled {
            content.accessibilityAction(named: Text(name), action)
        } else {
            content
        }
    }
}

/// VoiceOver hold action on the LUV tab (public). Home has no hold menu; H3r's is HerHoldAccess.
private struct LuvHoldAccess: ViewModifier {
    var enabled: Bool
    var action: () -> Void
    @ViewBuilder
    func body(content: Content) -> some View {
        if enabled {
            content.accessibilityAction(named: "Choose a LUV room", action)
        } else {
            content
        }
    }
}

/// nav-A previews on an iPhone 17 Pro canvas (402 x 874 pt). Real HubModel, real assets.
#Preview("Nav A · Home", traits: .fixedLayout(width: 402, height: 874)) {
    ZStack(alignment: .bottom) {
        Color.black.ignoresSafeArea()
        InlyMiniTabBar(model: HubModel(), minimized: false) { }
            .padding(.bottom, NavGlass.bottomInset)
    }
    .preferredColorScheme(.dark)
}

#Preview("Nav A · LUV", traits: .fixedLayout(width: 402, height: 874)) {
    let model = HubModel()
    model.tab = .luv
    return ZStack(alignment: .bottom) {
        Color.black.ignoresSafeArea()
        InlyMiniTabBar(model: model, minimized: false) { }
            .padding(.bottom, NavGlass.bottomInset)
    }
    .preferredColorScheme(.dark)
}

#endif
