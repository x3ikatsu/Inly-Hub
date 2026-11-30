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
    static let row: CGFloat = 52
    /// H3r's logos-only card: 220x104, two 110x104 halves, a 40 pt mark in each.
    static let worldCardHeight: CGFloat = 104
    static let worldMark: CGFloat = 40

    private struct Item: Identifiable {
        var id: String
        var title: String
        var on: Bool
        var subtitle: String? = nil
        var glyph: AnyView
        /// Set for H3r's world rows: drawn as the mark alone, and the pick commits with the splash.
        var world: HubWorld? = nil
        var choose: () -> Void
    }

    private var items: [Item] {
        switch model.holdMenu {
        case .luv:
            return LuvPick.allCases.map { p in
                Item(id: "luv.\(p.rawValue)", title: Self.luvName(p), on: model.luvSplit == p, subtitle: Self.luvDetail(p),
                     glyph: AnyView(LuvGlyph(kind: p, heavy: model.luvSplit == p).frame(width: 22, height: 16)),
                     choose: { [model] in
                        if model.tab != .luv { model.select(.luv) }
                        model.pickLuv(p)
                     })
            }
        case .her:
            // Only the two worlds you're not in. No checkmark row and no step-through.
            return model.otherWorlds.map { w in
                Item(id: "her.\(w.rawValue)", title: w.spokenName, on: false,
                     glyph: AnyView(WorldMark(world: w).frame(width: 24, height: 24)),
                     world: w,
                     choose: { [model] in model.switchWorld(w) })
            }
        case .home:
            // whole-hub (Ry: "profile stays when you click profile in the home holding menu in the nav"): Home's
            // actions live here, not on the screen. Same rows, labels and glyphs as the old profile card.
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
        default:
            return []
        }
    }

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
        switch p { case .a: return "LUV's collections"; case .b: return "Looks, page by page"; case .c: return "Limited releases" }
        #endif
    }

    var body: some View {
        GeometryReader { geo in
            let screen = geo.size
            let origin0 = geo.frame(in: .global).origin
            let anchor = model.holdMenuAnchor.offsetBy(dx: -origin0.x, dy: -origin0.y)
            let card = CGSize(width: Self.width, height: model.holdMenu == .her ? Self.worldCardHeight : CGFloat(items.count) * Self.row)
            let origin = ProfilePopoverLayout.origin(card: card, anchor: anchor, screen: screen)
            let tabX = anchor.width > 0 ? anchor.midX - origin.x : card.width / 2
            let growFrom = UnitPoint(x: min(max(tabX / card.width, 0), 1), y: 1 + ProfilePopoverLayout.margin / card.height)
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
                Group {
                    if model.holdMenu == .her {
                        worldHalves(card)
                    } else {
                        rows
                    }
                }
                .frame(width: card.width, height: card.height)
                .holdMenuGlass(in: RoundedRectangle(cornerRadius: ProfilePopoverLayout.cornerRadius, style: .continuous))
                #if !INLY_ADMIN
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
                let slot = model.holdMenu == .her
                    ? HubNavPolicy.holdSlot(along: local.x, length: card.width, cross: local.y, crossLength: card.height, count: items.count)
                    : HubNavPolicy.holdSlot(along: local.y, length: card.height, cross: local.x, crossLength: card.width, count: items.count)
                let next = slot.map { items[$0].id }
                if next != hover {
                    hover = next
                    if next != nil { HubHaptics.play(.select) }
                }
            }
            .onChange(of: model.holdReleaseToken) { _, _ in
                let index = hover.flatMap { id in items.firstIndex { $0.id == id } }
                switch HubNavPolicy.holdRelease(hovered: index, slid: model.holdSlid) {
                case .pick(let i): pick(items[i])
                case .cancel: close()
                case .stayOpen: break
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

    /// LUV's rooms: one 52 pt row each, glyph and name (unchanged).
    private var rows: some View {
        VStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { i, item in
                if i > 0 { Rectangle().fill(Color.white.opacity(0.08)).frame(height: 0.5).padding(.leading, 52) }
                Button { pick(item) } label: {
                    HStack(spacing: 14) {
                        item.glyph
                            .foregroundStyle(item.on ? InlyMiniTabBar.red : HubTheme.fg)
                            .frame(width: 24)
                        Text(item.title)
                            .font(.inly(16, weight: item.on ? .semibold : .regular))
                            .foregroundStyle(HubTheme.fg)
                        Spacer(minLength: 8)
                        if item.on {
                            // 271074 calm hold menu: the current room is a lit dot on a soft #690008 pill.
                            Circle().fill(InlyCrimson.brand).frame(width: 7, height: 7)
                                .shadow(color: InlyCrimson.brand, radius: 4)
                                .accessibilityHidden(true)
                        }
                    }
                    .padding(.horizontal, 16)
                    .frame(height: Self.row)
                    .background(item.on || hover == item.id ? InlyCrimson.brand.opacity(0.22) : Color.clear)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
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
            ForEach(Array(items.enumerated()), id: \.element.id) { i, item in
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
    }

    private func pick(_ item: Item) {
        guard picking == nil else { return }
        guard item.world != nil else {
            // LUV rooms: the light tap on the pick, then the card closes and the room opens (unchanged).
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

/// home-black (Ry, 29 Nov 2026): the hold menus are #000000 like Home and the nav pill, with no glass tint (it read as
/// grey). A 0.5 pt white hairline is the only edge. Same in Reduce Transparency, so there's one look.
private extension View {
    func holdMenuGlass(in shape: RoundedRectangle) -> some View { modifier(HoldMenuGlass(shape: shape)) }
}

private struct HoldMenuGlass: ViewModifier {
    var shape: RoundedRectangle
    func body(content: Content) -> some View {
        content
            .background(Inly.Color.pfpBlack, in: shape)
            .overlay { shape.strokeBorder(Inly.Color.hairline, lineWidth: Inly.Color.hairlineWidth) }
    }
}
