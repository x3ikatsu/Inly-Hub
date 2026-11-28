// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// nav-hold-menus (Ry t877u, 19 Nov 2026 4:36 PM: "move extra unnecessary buts to correlated houses main button in nav
// bar, to then act like homes hold-to-see more option"). Hold LUV: its three slots (circle, equals, diamond), which
// used to float above the tab bar. Hold H3r: Bloodbook or RR, which used to be the switch at the top of H3r. Same
// card glass, dim, grow-from-the-tab spring, open haptic and tap-outside as Home's profile menu.

import SwiftUI

struct TabHoldMenuOverlay: View {
    @Bindable var model: HubModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false
    /// pub-nav-glass (Ry t927u): a light tap when a menu item is picked.
    @State private var pickTick = 0

    static let width: CGFloat = 220
    static let row: CGFloat = 52

    private struct Item: Identifiable {
        var id: String
        var title: String
        var on: Bool
        var subtitle: String? = nil
        var glyph: AnyView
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
            return HerPick.allCases.map { p in
                Item(id: "her.\(p.rawValue)", title: p == .bb ? "Bloodbook" : "RR", on: model.herSplit == p, subtitle: Self.herDetail(p),
                     glyph: Self.herGlyph(p),
                     choose: { [model] in
                        if model.tab != .her { model.select(.her) }
                        model.pickHer(p)
                     })
            }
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
    static func herDetail(_ p: HerPick) -> String? {
        #if INLY_ADMIN
        return nil
        #else
        return p == .bb ? "Story, sky and check-ins" : "The other wing"
        #endif
    }
    /// Bloodbook and RR by their own twin marks (BB, RR drawn as the brand mark), not typed letters.
    static func herGlyph(_ p: HerPick) -> AnyView {
        #if INLY_ADMIN
        return AnyView(Text(p == .bb ? "BB" : "RR").font(.system(size: 13, weight: .heavy)).frame(width: 22))
        #else
        return AnyView(TwinMark(letter: p == .bb ? "B" : "R").scaleEffect(0.8).frame(width: 24, height: 18))
        #endif
    }

    var body: some View {
        GeometryReader { geo in
            let screen = geo.size
            let origin0 = geo.frame(in: .global).origin
            let anchor = model.holdMenuAnchor.offsetBy(dx: -origin0.x, dy: -origin0.y)
            let card = CGSize(width: Self.width, height: CGFloat(items.count) * Self.row)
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
                VStack(spacing: 0) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { i, item in
                        if i > 0 { Rectangle().fill(Color.white.opacity(0.08)).frame(height: 0.5).padding(.leading, 52) }
                        Button { pickTick += 1; close(then: item.choose) } label: {
                            HStack(spacing: 14) {
                                item.glyph
                                    .foregroundStyle(item.on ? InlyMiniTabBar.red : HubTheme.fg)
                                    .frame(width: 24)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(item.title)
                                        .font(.inly(16, weight: item.on ? .semibold : .regular))
                                        .foregroundStyle(HubTheme.fg)
                                    #if INLY_ADMIN
                                    if let sub = item.subtitle {
                                        Text(sub)
                                            .font(.inly(12))
                                            .foregroundStyle(HubTheme.fg.opacity(0.6))
                                            .lineLimit(1)
                                    }
                                    #endif
                                }
                                Spacer(minLength: 8)
                                if item.on {
                                    #if INLY_ADMIN
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 15, weight: .semibold))
                                        .foregroundStyle(HubTheme.fg)
                                    #else
                                    // 271074 calm hold menu: the current room is a lit dot on a soft #690008 pill.
                                    Circle().fill(InlyCrimson.brand).frame(width: 7, height: 7)
                                        .shadow(color: InlyCrimson.brand, radius: 4)
                                        .accessibilityHidden(true)
                                    #endif
                                }
                            }
                            .padding(.horizontal, 16)
                            .frame(height: Self.row)
                            #if !INLY_ADMIN
                            .background(item.on ? InlyCrimson.brand.opacity(0.22) : Color.clear)
                            #endif
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(item.title)
                        .accessibilityHint(item.subtitle ?? "")
                        .accessibilityAddTraits(item.on ? .isSelected : [])
                        .accessibilityIdentifier("holdMenu.\(item.id)")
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
                .scaleEffect(reduceMotion ? 1 : (shown ? 1 : 0.35), anchor: growFrom)
                .opacity(shown ? 1 : 0)
                .offset(x: origin.x, y: origin.y)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("holdMenu.card")
                .accessibilityAddTraits(.isModal)
                .accessibilityAction(.escape) { close() }
            }
        }
        .ignoresSafeArea()
        .sensoryFeedback(.impact(weight: .light), trigger: pickTick)
        .onAppear { withAnimation(HubMotion.resolve(HubMotion.popIn, reduceMotion: reduceMotion)) { shown = true } }
        .onChange(of: model.holdMenu) { _, m in if m == nil { shown = false } }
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

/// Same glass as the profile popover (ProfilePopover.swift's PopoverGlass, which is file-private there).
private extension View {
    func holdMenuGlass(in shape: RoundedRectangle) -> some View { modifier(HoldMenuGlass(shape: shape)) }
}

private struct HoldMenuGlass: ViewModifier {
    var shape: RoundedRectangle
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @ViewBuilder func body(content: Content) -> some View {
        if reduceTransparency {
            content.background(ProfilePopoverLayout.cardColor, in: shape)
        } else {
            content.glassEffect(Glass.regular.tint(InlySurface.nearSolidDark), in: shape)
        }
    }
}
