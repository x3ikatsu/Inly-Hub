// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// nav-hold-menus (Ry t877u, 19 Nov 2026 4:36 PM: "move extra unnecessary buts to correlated houses main button in nav
// bar, to then act like homes hold-to-see more option"). Hold LUV: its three slots (circle, equals, diamond), which
// used to float above the tab bar. Hold H3r: Bloodbook or RR, which used to be the switch at the top of H3r. Same
// card glass, dim, grow-from-the-tab spring, open haptic and tap-outside as Home's profile menu.
// h3r-tab-redo (Ry, 29 Nov 2026): holding H3r shows only the two worlds you're not in (H3r, Bloodbook, REDROOM), each
// as its mark alone (logos only, no names on screen; look-spec "Hold card, logos-only layout"): the 220x104 card is
// two 110x104 halves split by a thin divider, one 40 pt mark centred in each, white by default and #690008 on a light
// #690008 fill when picked. A pick lights its half for 0.075 s, then commits: one light tap, the slot's icon swaps,
// the 1.00 s splash starts, and the card dismisses in 0.075 s (look-spec §6-§8, 2x quicker nav). Names are VoiceOver labels only.
// Hold bubble (Ry, 30 Nov 2026; 1 Dec 2026: "the profile should only show up when you long tap the Inly logo",
// "same goes with Your Sessions"): the profile row and Your Sessions appear only in the Inly (Home) hold bubble.
// LUV and H3r keep their own style and items, with no profile row and no Your Sessions. About lives in Settings.
// No Add account or Sign Out.
// LUV hold (Ry, 1 Dec 2026): Collections, Lookbook and Drops, plus their icons, get the same Inly Red #690008
// laser-light treatment as the red-only logos (red glow, no white, no grey). The card stays pure #000000 with
// a thin #690008 edge glow. Hold behavior and haptics stay the same.

import SwiftUI

struct TabHoldMenuOverlay: View {
    @Bindable var model: HubModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false
    /// h3r-tab-redo: the H3r row that is lit for 0.075 s before its pick commits (was 0.15 s).
    @State private var picking: String?
    /// The card's dismiss on a world pick: 0.075 s to scale 0.92 and opacity 0 (was 0.15 s; 2x quicker nav).
    @State private var committing = false
    /// whole-hub game quick-select: the row (or H3r half) under the finger while it is still down after the hold.
    @State private var hover: String?

    static let width: CGFloat = 220
    #if INLY_ADMIN
    static let row: CGFloat = 52
    #else
    static let row = CGFloat(HubNavPolicy.holdRowHeight)   // 44: Ry, 1 Dec 2026, "make this smaller"
    #endif
    /// H3r's logos-only card: 220x104, two 110x104 halves, a 40 pt mark in each.
    static let worldCardHeight: CGFloat = 104
    static let worldMark: CGFloat = 40
    #if INLY_ADMIN
    static let headerHeight: CGFloat = 72
    #else
    static let headerHeight = CGFloat(HubNavPolicy.holdProfileHeaderHeight)
    #endif

    #if INLY_ADMIN
    static let cardCorner: CGFloat = ProfilePopoverLayout.cornerRadius
    #else
    static let cardCorner = CGFloat(HubNavPolicy.holdCardCorner)
    #endif

    private struct Item: Identifiable {
        var id: String
        var title: String
        var on: Bool
        var subtitle: String? = nil
        var glyph: AnyView
        /// Set for H3r's world rows: the pick commits with the splash.
        var world: HubWorld? = nil
        var choose: () -> Void
    }

    #if !INLY_ADMIN
    private var showsProfileHeader: Bool { HubNavPolicy.publicHoldShowsProfile(model.holdMenu) }
    private var cardWidth: CGFloat { CGFloat(HubNavPolicy.publicHoldCardWidth(model.holdMenu)) }
    #else
    private var showsProfileHeader: Bool { false }
    private var cardWidth: CGFloat { Self.width }
    #endif

    private var actionItems: [Item] {
        switch model.holdMenu {
        case .luv:
            #if !INLY_ADMIN
            // Same labeled rows as Inly: Collections, Lookbook, Drops, each with its own mark.
            return [LuvWorld.collections, .lookbook, .drops].map { w in
                Item(id: "luv.\(w.rawValue)", title: w.spokenName, on: model.luvWorld == w,
                     glyph: AnyView(LuvWorldMark(world: w, size: HubNavPolicy.holdLogoSize)),
                     choose: { [model] in model.switchLuvWorld(w) })
            }
            #else
            return LuvPick.allCases.map { p in
                Item(id: "luv.\(p.rawValue)", title: Self.luvName(p), on: model.luvSplit == p, subtitle: Self.luvDetail(p),
                     glyph: AnyView(LuvGlyph(kind: p, heavy: model.luvSplit == p).frame(width: 22, height: 16)),
                     choose: { [model] in
                        if model.tab != .luv { model.select(.luv) }
                        model.pickLuv(p)
                     })
            }
            #endif
        case .her:
            #if !INLY_ADMIN
            // Same labeled rows as Inly: Bloodbook and REDROOM, the v2 logos, never a profile header.
            return [HubWorld.bloodbook, .redroom].map { w in
                Item(id: "her.\(w.rawValue)", title: w.spokenName, on: model.world == w,
                     glyph: AnyView(WorldMark(world: w).frame(width: CGFloat(HubNavPolicy.holdLogoSize),
                                                              height: CGFloat(HubNavPolicy.holdLogoSize))),
                     world: w,
                     choose: { [model] in model.switchWorld(w) })
            }
            #else
            return []
            #endif
        case .home:
            #if !INLY_ADMIN
            return [
                Item(id: "home.sessions", title: String(localized: "Your Sessions"), on: false,
                     glyph: AnyView(Image(systemName: "point.3.connected.trianglepath.dotted").font(.inly(CGFloat(HubNavPolicy.holdCardIconSize)))),
                     choose: { [model] in model.showSessions() }),
                Item(id: "home.memories", title: MemoryName.pick("What Inly SI remembers"), on: false,
                     glyph: AnyView(Image(systemName: "text.book.closed").font(.inly(CGFloat(HubNavPolicy.holdCardIconSize)))),
                     choose: { [model] in model.memoriesToken += 1 }),
                Item(id: "home.settings", title: String(localized: "Settings"), on: false,
                     glyph: AnyView(Image(systemName: "gearshape").font(.inly(CGFloat(HubNavPolicy.holdCardIconSize)))),
                     choose: { [model] in model.showSettings() })
            ]
            #else
            return [
                Item(id: "home.profile", title: "Profile", on: false,
                     glyph: AnyView(PopoverAvatar(initials: IntroMemory.initials(from: model.username), photo: model.profilePhoto, size: 22)),
                     choose: { [model] in model.showProfile() }),
                Item(id: "home.memories", title: MemoryName.pick("What Inly SI remembers"), on: false,
                     glyph: AnyView(Image(systemName: "text.book.closed").font(.inly(16))),
                     choose: { [model] in model.memoriesToken += 1 }),
                Item(id: "home.about", title: "About", on: false,
                     glyph: AnyView(Image(systemName: "info.circle").font(.inly(16))),
                     choose: { [model] in model.showAbout() }),
                Item(id: "home.settings", title: "Settings", on: false,
                     glyph: AnyView(Image(systemName: "gearshape").font(.inly(16))),
                     choose: { [model] in model.showSettings() })
            ]
            #endif
        default:
            return []
        }
    }

    private var worldItems: [Item] {
        #if !INLY_ADMIN
        return []   // public build: H3r's worlds are ordinary rows (actionItems)
        #else
        guard model.holdMenu == .her else { return [] }
        return model.otherWorlds.map { w in
            Item(id: "her.\(w.rawValue)", title: w.spokenName, on: false,
                 glyph: AnyView(WorldMark(world: w).frame(width: 24, height: 24)),
                 world: w,
                 choose: { [model] in model.switchWorld(w) })
        }
        #endif
    }

    /// All pickable rows and halves, for hover and release (the profile header is a separate hit).
    private var items: [Item] { actionItems + worldItems }

    static func luvName(_ p: LuvPick) -> String {
        #if INLY_ADMIN
        switch p { case .a: "Circle"; case .b: "Equals"; case .c: "Diamond" }
        #else
        // 271059 (Ry's recording: "Circle, Equals, Diamond" read as placeholders): LUV's three rooms by what they hold.
        // The glyphs stay LUV's own marks. Names live only here and in LuvSlotView's copy.
        switch p { case .a: "Collections"; case .b: "Lookbook"; case .c: "Drops" }
        #endif
    }
    static func luvDetail(_ p: LuvPick) -> String? {
        #if INLY_ADMIN
        return nil
        #else
        switch p { case .a: return String(localized: "LUV's collections"); case .b: return String(localized: "Looks, page by page"); case .c: return String(localized: "Limited releases") }
        #endif
    }

    var body: some View {
        GeometryReader { geo in
            let screen = geo.size
            let origin0 = geo.frame(in: .global).origin
            let anchor = model.holdMenuAnchor.offsetBy(dx: -origin0.x, dy: -origin0.y)
            let header: CGFloat = showsProfileHeader ? profileHeaderHeight : 0
            let cardHeight: CGFloat = header
                + CGFloat(actionItems.count) * Self.row
                + (worldItems.isEmpty ? 0 : Self.worldCardHeight)
            let card = CGSize(width: cardWidth, height: cardHeight)
            let origin = ProfilePopoverLayout.origin(card: card, anchor: anchor, screen: screen)
            let tabX = anchor.width > 0 ? anchor.midX - origin.x : card.width / 2
            let growFrom = UnitPoint(x: min(max(tabX / card.width, 0), 1), y: 1 + ProfilePopoverLayout.margin / max(card.height, 1))
            ZStack(alignment: .topLeading) {
                // pub-nav-glass (Ry t923u): the dim no longer greys out the tab bar. The bar's own glass stays lit, as
                // the system tab bar does while a menu from it is open; taps on the dim still close the menu.
                Color.black
                    .opacity(shown ? 0.5 : 0)
                    .mask {
                        Rectangle()
                            .overlay {
                                Capsule()
                                    .frame(width: InlyMiniTabBar.size.width + 4, height: InlyMiniTabBar.size.height + 4)
                                    .position(x: screen.width / 2, y: screen.height - InlyMiniTabBar.centreFromBottom)
                                    .blendMode(.destinationOut)
                            }
                            .compositingGroup()
                    }
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture { close() }
                    .accessibilityLabel("Close menu")
                    .accessibilityAddTraits(.isButton)
                    .accessibilityIdentifier("holdMenu.dim")
                    .accessibilityAction { close() }
                VStack(spacing: 0) {
                    if showsProfileHeader {
                        profileHeader
                    }
                    rows
                    if !worldItems.isEmpty {
                        worldHalves(CGSize(width: card.width, height: Self.worldCardHeight))
                    }
                }
                .frame(width: card.width, height: card.height)
                .holdMenuSurface(luvLaser: false, in: RoundedRectangle(cornerRadius: Self.cardCorner, style: .continuous))
                #if INLY_ADMIN
                .clipShape(RoundedRectangle(cornerRadius: ProfilePopoverLayout.cornerRadius, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: ProfilePopoverLayout.cornerRadius, style: .continuous)
                    .stroke(InlyCrimson.brand.opacity(0.8), lineWidth: 0.8))
                .shadow(color: InlyCrimson.brand.opacity(0.35), radius: 12)
                #endif
                .scaleEffect(reduceMotion ? 1 : (committing ? 0.92 : (shown ? 1 : 0.35)), anchor: growFrom)
                .opacity(shown ? 1 : 0)
                .offset(x: origin.x, y: origin.y)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("holdMenu.card")
                .accessibilityAddTraits(.isModal)
                .accessibilityAction(.escape) { close() }
            }
            // whole-hub game quick-select: the finger is still down after the hold. Light the row under it (a crisp
            // tick on each new row) and pick it on release; slid off and released = cancel; never moved = stay open.
            .onChange(of: model.holdFinger) { _, finger in
                guard let finger, picking == nil else { return }
                let local = CGPoint(x: finger.x - origin0.x - origin.x, y: finger.y - origin0.y - origin.y)
                let hit = HubNavPolicy.holdHit(
                    x: local.x, y: local.y,
                    width: card.width,
                    headerHeight: header,
                    rowHeight: Self.row,
                    rowCount: actionItems.count,
                    worldHeight: model.holdMenu == .her ? Self.worldCardHeight : 0,
                    worldCount: worldItems.count
                )
                let next: String?
                switch hit {
                case .profile: next = "profile"
                case .row(let i): next = actionItems[i].id
                case .world(let i): next = worldItems[i].id
                case nil: next = nil
                }
                if next != hover {
                    hover = next
                    if next != nil { HubHaptics.play(.select) }
                }
            }
            .onChange(of: model.holdReleaseToken) { _, _ in
                if hover == "profile" {
                    switch HubNavPolicy.holdRelease(hovered: 0, slid: model.holdSlid) {
                    case .pick: pickProfile()
                    case .cancel: close()
                    case .stayOpen: break
                    }
                } else if let id = hover, let item = items.first(where: { $0.id == id }) {
                    let index = items.firstIndex { $0.id == id }
                    switch HubNavPolicy.holdRelease(hovered: index, slid: model.holdSlid) {
                    case .pick: pick(item)
                    case .cancel: close()
                    case .stayOpen: break
                    }
                } else {
                    switch HubNavPolicy.holdRelease(hovered: nil, slid: model.holdSlid) {
                    case .pick: break
                    case .cancel: close()
                    case .stayOpen: break
                    }
                }
                hover = nil
                model.holdFinger = nil
                model.holdSlid = false
            }
        }
        .ignoresSafeArea()
        .onAppear { withAnimation(HubMotion.resolve(HubMotion.popIn, reduceMotion: reduceMotion)) { shown = true } }
        .onChange(of: model.holdMenu) { _, m in if m == nil { shown = false } }
    }

    #if !INLY_ADMIN
    /// Stacked and centered (Ry, 1 Dec 2026): the profile picture sits ON TOP of the username, then the bio line if
    /// there is one. Tap opens Profile.
    private var profileHeader: some View {
        Button { pickProfile() } label: {
            VStack(spacing: 4) {
                PopoverAvatar(initials: IntroMemory.initials(from: model.username), photo: model.profilePhoto, size: CGFloat(HubNavPolicy.holdCardAvatar))
                if HubNavPolicy.holdMenuShowsText {
                    Text(profileName)
                        .font(profileNameFont)
                        .foregroundStyle(HubTheme.fg)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
                if HubNavPolicy.holdMenuShowsText, !profileSubtitle.isEmpty {
                    Text(profileSubtitle)
                        .font(.inly(11))
                        .foregroundStyle(Color.white.opacity(0.55))
                        .lineLimit(1)
                }
            }
            .multilineTextAlignment(.center)
            .padding(.horizontal, CGFloat(HubNavPolicy.holdCardPad))
            .frame(maxWidth: .infinity)
            .frame(height: profileHeaderHeight)
            .background(hover == "profile" ? InlyCrimson.brand.opacity(0.22) : Color.clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Profile, \(profileName)")
        .accessibilityHint(profileSubtitle)
        .accessibilityIdentifier("holdMenu.profile")
        .overlay(alignment: .bottom) {
            Rectangle().fill(Inly.Color.hairline).frame(height: Inly.Color.hairlineWidth)
        }
    }

    private var profileHeaderHeight: CGFloat {
        Self.headerHeight + (HubNavPolicy.holdMenuShowsText && !profileSubtitle.isEmpty ? CGFloat(HubNavPolicy.holdProfileSubtitleExtra) : 0)
    }

    private var profileName: String {
        let n = model.username.trimmingCharacters(in: .whitespacesAndNewlines)
        return n.isEmpty ? String(localized: "You") : n
    }

    private var profileSubtitle: String {
        model.userBio.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var profileNameFont: Font {
        // The profile header is Inly-only, so the name is always Inter Tight. EB Garamond stays H3r's face on H3r itself.
        .inly(CGFloat(HubNavPolicy.holdCardTextSize), weight: .semibold)
    }
    #else
    private var profileHeader: some View { EmptyView() }
    private var profileHeaderHeight: CGFloat { Self.headerHeight }
    #endif

    private func pickProfile() {
        HubHaptics.play(.pickCommit)
        close(then: { model.showProfile() })
    }


    #if INLY_ADMIN
    private var rowTextSize: CGFloat { 16 }
    private var rowSpacing: CGFloat { 10 }
    private var rowGlyphWidth: CGFloat { 24 }
    private var rowPad: CGFloat { 16 }
    #else
    private var rowTextSize: CGFloat { CGFloat(HubNavPolicy.holdCardTextSize) }
    private var rowSpacing: CGFloat { 8 }
    private var rowGlyphWidth: CGFloat { CGFloat(HubNavPolicy.holdLogoSize) }
    private var rowPad: CGFloat { CGFloat(HubNavPolicy.holdCardPad) }
    #endif

    /// Action rows: on Inly, Your Sessions, Memory, and Settings; on LUV, the three rooms.
    private var rows: some View {
        VStack(spacing: 0) {
            ForEach(Array(actionItems.enumerated()), id: \.element.id) { i, item in
                Button { pick(item) } label: {
                    // Ry, 1 Dec 2026: text and icons in the Inly (and shared) hold rows are centred.
                    HStack(spacing: 0) {
                        Spacer(minLength: 0)
                        HStack(spacing: rowSpacing) {
                            item.glyph
                                .foregroundStyle(item.on ? InlyMiniTabBar.red : HubTheme.fg)
                                .frame(width: rowGlyphWidth, height: rowGlyphWidth)
                            // Ry, 1 Dec 2026 ("hold menu*"): the three hold menus are icons only. The name is the
                            // VoiceOver label, not on screen. Flip HubNavPolicy.holdMenuShowsText to bring text back.
                            if HubNavPolicy.holdMenuShowsText {
                                Text(item.title)
                                    .font(.inly(rowTextSize, weight: item.on ? .semibold : .regular))
                                    .foregroundStyle(HubTheme.fg)
                            }
                            // Icons only: the row fill and the lit mark show the pick. The 7 pt
                            // side dot would force leftover width around the icon.
                            if item.on, HubNavPolicy.holdMenuShowsText {
                                Circle().fill(InlyCrimson.brand).frame(width: 7, height: 7)
                                    .shadow(color: InlyCrimson.brand, radius: 4)
                                    .accessibilityHidden(true)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, rowPad)
                    .frame(maxWidth: .infinity, minHeight: Self.row, maxHeight: Self.row)
                    .background(item.on || hover == item.id || picking == item.id ? InlyCrimson.brand.opacity(0.22) : Color.clear)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .overlay(alignment: .top) {
                    // Hairline sits on the row, so it doesn't add a gap between 44 pt targets.
                    if i > 0 {
                        Rectangle()
                            .fill(Inly.Color.hairline)
                            .frame(height: Inly.Color.hairlineWidth)
                    }
                }
                .accessibilityLabel(item.title)
                .accessibilityHint(item.subtitle ?? "")
                .accessibilityAddTraits(item.on ? .isSelected : [])
                .accessibilityIdentifier("holdMenu.\(item.id)")
            }
        }
    }

    /// H3r's worlds, logos only: two 110x104 halves split by a thin divider, one 40 pt mark centred in each. White by
    /// default; #690008 on a light #690008 fill once picked. The name is the VoiceOver label, never drawn.
    private func worldHalves(_ card: CGSize) -> some View {
        HStack(spacing: 0) {
            ForEach(Array(worldItems.enumerated()), id: \.element.id) { i, item in
                if i > 0 {
                    Rectangle()
                        .fill(Color.white.opacity(0.12))
                        .frame(width: 0.5, height: card.height * 0.58)
                        .accessibilityHidden(true)
                }
                Button { pick(item) } label: {
                    Group {
                        if let world = item.world {
                            WorldMark(world: world)
                                .foregroundStyle(picking == item.id ? InlyCrimson.brand : HubTheme.fg)
                                .frame(width: Self.worldMark, height: Self.worldMark)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(picking == item.id || hover == item.id ? InlyCrimson.brand.opacity(0.22) : Color.clear)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(item.title)
                .accessibilityIdentifier("holdMenu.\(item.id)")
            }
        }
        .frame(height: card.height)
    }

    private func pick(_ item: Item) {
        guard picking == nil else { return }
        guard item.world != nil else {
            // LUV rooms and Home rows: the light tap on the pick, then the card closes and the action runs.
            HubHaptics.play(.pickCommit)
            close(then: item.choose)
            return
        }
        // H3r worlds: the row lights #690008 at 22% for 0.075 s, then the pick commits (look-spec §6, 2x quicker).
        picking = item.id
        HubHaptics.prepare(.pickCommit)
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(0.075))
            commit(item)
        }
    }

    /// t = 0 of the switch: one light tap, the world (and the slot's icon) changes with the splash, and the card
    /// dismisses over 0.075 s (scale 0.92, opacity 0, dim 0) at the same time (was 0.15 s).
    private func commit(_ item: Item) {
        HubHaptics.play(.pickCommit)
        item.choose()
        withAnimation(.easeOut(duration: 0.075)) {
            committing = true
            shown = false
        } completion: {
            model.holdMenu = nil
        }
    }

    private func close(then action: (() -> Void)? = nil) {
        withAnimation(reduceMotion ? HubMotion.fadeOut : HubMotion.popOut) {
            shown = false
        } completion: {
            model.holdMenu = nil
            action?()
        }
    }
}

private extension View {
    func holdMenuGlass(in shape: RoundedRectangle) -> some View { modifier(HoldMenuGlass(shape: shape)) }

    /// LUV's hold card is pure #000000 with a thin #690008 edge glow (no grey glass panel).
    /// Home and H3r keep the existing Liquid Glass card.
    @ViewBuilder func holdMenuSurface(luvLaser: Bool, in shape: RoundedRectangle) -> some View {
        #if !INLY_ADMIN
        if luvLaser {
            // Look-spec §3: #000000 at 94%, 0.8 pt #690008 border at 80%, #690008 shadow at 35% r12. No grey panel.
            self
                .background(Inly.Color.pfpBlack.opacity(0.94), in: shape)
                .overlay {
                    shape.strokeBorder(InlyCrimson.brand.opacity(0.8), lineWidth: 0.8)
                }
                .shadow(color: InlyCrimson.brand.opacity(0.35), radius: 12)
        } else {
            holdMenuGlass(in: shape)
        }
        #else
        holdMenuGlass(in: shape)
        #endif
    }
}

private struct HoldMenuGlass: ViewModifier {
    var shape: RoundedRectangle
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @ViewBuilder func body(content: Content) -> some View {
        #if !INLY_ADMIN
        if reduceTransparency {
            content
                .background(Inly.Color.pfpBlack, in: shape)
                .overlay { shape.strokeBorder(Inly.Color.hairline, lineWidth: Inly.Color.hairlineWidth) }
        } else {
            // Real Liquid Glass (iOS 26 glassEffect), tinted near-solid dark, 0.5 pt hairline.
            content
                .glassEffect(Glass.regular.tint(InlySurface.nearSolidDark), in: shape)
                .overlay { shape.strokeBorder(Inly.Color.hairline, lineWidth: Inly.Color.hairlineWidth) }
        }
        #else
        content
            .background(Inly.Color.pfpBlack, in: shape)
            .overlay { shape.strokeBorder(Inly.Color.hairline, lineWidth: Inly.Color.hairlineWidth) }
        #endif
    }
}

#if !INLY_ADMIN
/// Mark for a LUV world: LogoLUVv2 (never redrawn) or LuvGlyph, always Inly Red #690008.
struct LuvWorldMark: View {
    var world: LuvWorld
    var size: CGFloat
    var body: some View {
        Group {
            switch world {
            case .luv:
                Image("LogoLUVv2")
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
            case .collections:
                LuvGlyph(kind: .a, heavy: true, color: InlyCrimson.brand)
            case .lookbook:
                LuvGlyph(kind: .b, heavy: true, color: InlyCrimson.brand)
            case .drops:
                LuvGlyph(kind: .c, heavy: true, color: InlyCrimson.brand)
            }
        }
        .foregroundStyle(InlyCrimson.brand)
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// LUV hold-switch splash, same timing as H3r look-spec §7 / LUV look-spec §4 (1.00 s, 120 pt mark).
struct LuvSplashOverlay: View {
    @Bindable var model: HubModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var black: Double = 0
    @State private var markOpacity: Double = 0
    @State private var markScale: CGFloat = 0.92

    var body: some View {
        ZStack {
            if let world = model.luvSplash {
                Color.black
                    .opacity(black)
                    .ignoresSafeArea()
                LuvWorldMark(world: world, size: 120)
                    .shadow(color: InlyCrimson.brand.opacity(0.8), radius: 16)
                    .scaleEffect(reduceMotion ? 1 : markScale)
                    .opacity(markOpacity)
                    .task(id: model.luvSplashID) { await run(id: model.luvSplashID) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .allowsHitTesting(model.luvSplash != nil)
        .accessibilityHidden(true)
    }

    private func run(id: Int) async {
        black = 0; markOpacity = 0; markScale = 0.92
        if reduceMotion {
            withAnimation(.easeOut(duration: WorldSplashOverlay.Timing.rmIn)) { black = 1; markOpacity = 1 }
            guard await sleep(WorldSplashOverlay.Timing.rmIn + WorldSplashOverlay.Timing.rmHold) else { return }
            withAnimation(.easeInOut(duration: WorldSplashOverlay.Timing.rmOut)) { black = 0; markOpacity = 0 }
            guard await sleep(WorldSplashOverlay.Timing.rmOut) else { return }
        } else {
            withAnimation(.easeOut(duration: WorldSplashOverlay.Timing.blackIn)) { black = 1 }
            withAnimation(Animation.timingCurve(0.33, 1, 0.68, 1, duration: WorldSplashOverlay.Timing.markIn)) {
                markOpacity = 1; markScale = 1
            }
            guard await sleep(WorldSplashOverlay.Timing.holdUntil) else { return }
            withAnimation(.easeInOut(duration: WorldSplashOverlay.Timing.markOut)) { markOpacity = 0; black = 0 }
            guard await sleep(WorldSplashOverlay.Timing.markOut) else { return }
        }
        model.endLuvSplash(id)
    }

    private func sleep(_ seconds: Double) async -> Bool {
        do { try await Task.sleep(for: .seconds(seconds)) } catch { return false }
        return !Task.isCancelled
    }
}
#endif
