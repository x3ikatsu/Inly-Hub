// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// pub-profile-popover (big push, awaiting Ry's Face ID): the profile opens as its own floating card again.
// Hold the Home tab and a Liquid Glass menu, tinted Inly's near-solid dark (HubTheme.nav), grows out of it.
// Ry, 18 Nov 18:05: "remove the section above the main nav ... the home hold menu should be liquid glass".
// Size, spring, dimming, tap-outside, Reduce Motion fade and haptic unchanged from the first version.

import SwiftUI

/// Size and placement rules, kept in one place so the UI tests and the layout agree.
enum ProfilePopoverLayout {
    /// 55–60 % of the screen wide, 30–35 % tall (spec). These are the middle of each range.
    static let widthFraction: CGFloat = 0.58
    static let heightFraction: CGFloat = 0.32
    /// Gap between the card (with its caret) and the profile entry, and to the screen edges.
    static let margin: CGFloat = 10
    static let cornerRadius: CGFloat = HubRadius.popover
    static let caretSize = CGSize(width: 18, height: 9)
    static let cardColor = Color(red: 22 / 255, green: 22 / 255, blue: 24 / 255)

    static func size(in screen: CGSize) -> CGSize {
        CGSize(width: (screen.width * widthFraction).rounded(), height: (screen.height * heightFraction).rounded())
    }

    /// Card origin (top-left) for an entry frame, both in the overlay's coordinates.
    static func origin(card: CGSize, anchor: CGRect, screen: CGSize) -> CGPoint {
        // Centered over the Home tab, clamped to the screen edges.
        let x = min(max(margin, anchor.midX - card.width / 2), screen.width - card.width - margin)
        let bottom = (anchor.minY > 0 ? anchor.minY : screen.height - 110) - margin
        return CGPoint(x: x, y: max(margin, bottom - card.height))
    }
}

/// The dimmed backdrop and the card. Present while `model.profileMenu` is true.
struct ProfilePopoverOverlay: View {
    @Bindable var model: HubModel
    var onMemories: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var shown = false

    var body: some View {
        GeometryReader { geo in
            let screen = geo.size
            let origin0 = geo.frame(in: .global).origin
            let anchor = model.profileEntryFrame.offsetBy(dx: -origin0.x, dy: -origin0.y)
            let size = ProfilePopoverLayout.size(in: screen)
            let tall = typeSize.isAccessibilitySize
            let height = tall ? max(size.height, anchor.minY - 80) : size.height
            let card = CGSize(width: size.width, height: height)
            let origin = ProfilePopoverLayout.origin(card: card, anchor: anchor, screen: screen)
            // Grows out of the Home tab.
            let tabX = anchor.width > 0 ? anchor.midX - origin.x : card.width / 2
            let growFrom = UnitPoint(x: min(max(tabX / card.width, 0), 1), y: 1 + ProfilePopoverLayout.margin / card.height)

            ZStack(alignment: .topLeading) {
                Color.black
                    .opacity(shown ? 0.5 : 0)
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture { close() }
                    .accessibilityLabel("Close profile menu")
                    .accessibilityAddTraits(.isButton)
                    .accessibilityIdentifier("profilePopover.dim")
                    .accessibilityAction { close() }

                ProfilePopoverCard(model: model, height: card.height, tall: tall,
                                   onProfile: { pick { model.showProfile() } },
                                   onMemories: { pick { onMemories() } },
                                   onAbout: { pick { model.showAbout() } },
                                   onSettings: { pick { model.showSettings() } })
                .frame(width: card.width, height: card.height)
                .scaleEffect(reduceMotion ? 1 : (shown ? 1 : 0.35), anchor: growFrom)
                .opacity(shown ? 1 : 0)
                .offset(x: origin.x, y: origin.y)
                .accessibilityElement(children: .contain)
                // One container: the card's own id lives here (a nested container with the same frame was merged
                // into this one and its "profilePopover.card" id was lost, 18 Nov 2026).
                .accessibilityIdentifier("profilePopover.card")
                .accessibilityAddTraits(.isModal)
                .accessibilityAction(.escape) { close() }
            }
        }
        .ignoresSafeArea()
        .onAppear {
            withAnimation(openAnimation) { shown = true }
        }
        .onChange(of: model.profileMenu) { _, open in
            if !open { shown = false }
        }
    }

    /// About 0.25 s with a subtle bounce. Reduce Motion: a plain fade.
    private var openAnimation: Animation {
        HubMotion.resolve(HubMotion.popIn, reduceMotion: reduceMotion)
    }

    private var closeAnimation: Animation {
        reduceMotion ? HubMotion.fadeOut : HubMotion.popOut
    }

    /// Scales back down toward the entry, then removes the overlay.
    private func close(then action: (() -> Void)? = nil) {
        withAnimation(closeAnimation) {
            shown = false
        } completion: {
            model.closeProfileMenu()
            action?()
        }
    }

    private func pick(_ action: @escaping () -> Void) { close(then: action) }
}

/// Rows: you (avatar, name; the profile in use on this iPhone, no visible check since t781u), what Inly SI remembers,
/// About and Settings. Faint dividers between rows. Plain rows: no haptics (spec).
struct ProfilePopoverCard: View {
    @Bindable var model: HubModel
    var height: CGFloat
    var tall: Bool
    var onProfile: () -> Void
    var onMemories: () -> Void
    var onAbout: () -> Void
    var onSettings: () -> Void
    /// Icon box for the ~15 pt row icons; grows with Dynamic Type.
    @ScaledMetric(relativeTo: .subheadline) private var iconBox: CGFloat = 20

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: ProfilePopoverLayout.cornerRadius, style: .continuous)
        Group {
            if tall {
                ScrollView { rows }.scrollBounceBehavior(.basedOnSize)
            } else {
                rows
            }
        }
        .clipShape(shape)
        .popoverGlass(in: shape)
        .environment(\.colorScheme, .dark)
    }

    private var name: String {
        let n = model.username.trimmingCharacters(in: .whitespacesAndNewlines)
        return n.isEmpty ? "Your profile" : n
    }

    // Ry, 19 Nov 2026 00:07 ET (t747u): "have everything in this menu centered, with the users pfp, above the
    // user's username". Header: the profile photo (or the initials fallback) centered, the username under it, then
    // "View profile" (or the bio). Rows: icon and title centered together on one line, as in Apple's centered sheets.
    // Ry, 19 Nov 2026 (t781u): the red check in the header's top-right corner is removed (only that; the row keeps
    // its "selected" accessibility trait). Ry (t783u): row titles and icons smaller, Apple-menu style: subheadline
    // (15 pt regular, scales with Dynamic Type), icons ~15 pt, rows a little shorter, still centered.
    private var rows: some View {
        VStack(spacing: 0) {
            Button(action: onProfile) {
                VStack(spacing: 4) {
                    PopoverAvatar(initials: IntroMemory.initials(from: model.username), photo: model.profilePhoto, size: 52)
                        .padding(.bottom, 2)
                    Text(name).font(.inly(16, weight: .semibold)).foregroundStyle(HubTheme.fg)
                        .lineLimit(tall ? nil : 1).minimumScaleFactor(0.85)
                    Text(model.userBio.isEmpty ? "View profile" : model.userBio)
                        .font(.inly(13)).foregroundStyle(HubTheme.muted)
                        .lineLimit(tall ? nil : 1)
                }
                .multilineTextAlignment(.center)
                .padding(.horizontal, 30)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
            }
            .buttonStyle(ProfilePopoverRowStyle())
            .accessibilityLabel("\(name), your profile")
            .accessibilityAddTraits(.isSelected)
            .accessibilityIdentifier("profilePopover.row.profile")
            divider
            row(id: "memories", label: MemoryName.pick("What Inly SI remembers"), action: onMemories) {
                Image(systemName: "text.book.closed")
            } text: { title(MemoryName.pick("What Inly SI remembers")) }
            divider
            row(id: "about", label: "About", action: onAbout) {
                Image(systemName: "info.circle")
            } text: { title("About") }
            divider
            row(id: "settings", label: "Settings", action: onSettings) {
                Image(systemName: "gearshape")
            } text: { title("Settings") }
        }
        .padding(.vertical, 4)
    }

    private func title(_ s: String) -> some View {
        Text(s).font(.inly(15, relativeTo: .subheadline)).foregroundStyle(HubTheme.fg)
            .multilineTextAlignment(.center)
            .lineLimit(tall ? nil : 2)
    }

    private var divider: some View {
        Rectangle()
            .fill(Color.white.opacity(0.08))
            .frame(height: 0.5)
            .padding(.horizontal, 16)
            .accessibilityHidden(true)
    }

    private func row<Icon: View, Label: View>(id: String, label: String, action: @escaping () -> Void,
                                               @ViewBuilder icon: () -> Icon, @ViewBuilder text: () -> Label) -> some View {
        Button(action: action) {
            HStack(spacing: 7) {
                icon()
                    .font(.inly(15, weight: .regular, relativeTo: .subheadline))
                    .foregroundStyle(HubTheme.fg)
                    .frame(minWidth: iconBox, minHeight: iconBox)
                text()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, tall ? 8 : 0)
            .frame(maxWidth: .infinity, minHeight: 40, maxHeight: tall ? nil : 46)
            .contentShape(Rectangle())
        }
        .buttonStyle(ProfilePopoverRowStyle())
        .accessibilityLabel(label)
        .accessibilityIdentifier("profilePopover.row.\(id)")
    }
}

private struct ProfilePopoverRowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(Color.white.opacity(configuration.isPressed ? 0.08 : 0))
    }
}

struct PopoverAvatar: View {
    var initials: String
    var photo: UIImage?
    var size: CGFloat = 28
    var body: some View {
        ZStack {
            if let photo {
                Image(uiImage: photo).resizable().scaledToFill()
            } else {
                Circle().fill(HubTheme.mark.opacity(0.22))
                if initials.isEmpty {
                    Image(systemName: "person.fill").font(.inly(size * 0.46, weight: .semibold))
                } else {
                    Text(initials).font(.inly(size * 0.43, weight: .semibold))
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(Circle().stroke(HubTheme.mark.opacity(0.6), lineWidth: 0.75))
        .accessibilityHidden(true)
    }
}

#if !INLY_ADMIN
/// Downward caret under the card, pointing at the profile entry.
nonisolated struct ProfilePopoverCaret: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addQuadCurve(to: CGPoint(x: rect.midX, y: rect.maxY), control: CGPoint(x: rect.midX - rect.width * 0.12, y: rect.minY + rect.height * 0.2))
        p.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY), control: CGPoint(x: rect.midX + rect.width * 0.12, y: rect.minY + rect.height * 0.2))
        p.closeSubpath()
        return p
    }
}
#endif


private extension View {
    /// Real Liquid Glass (iOS 26 glassEffect) tinted near-solid dark; Reduce Transparency: the solid card.
    func popoverGlass(in shape: RoundedRectangle) -> some View {
        modifier(PopoverGlass(shape: shape))
    }
}

private struct PopoverGlass: ViewModifier {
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


#if !INLY_ADMIN
/// Public Home: the same profile card (Memory, About, Settings) in a system sheet, opened from the in-screen button.
struct ProfileMenuSheet: View {
    @Bindable var model: HubModel
    var onMemories: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        GeometryReader { geo in
            let tall = typeSize.isAccessibilitySize
            ProfilePopoverCard(
                model: model,
                height: geo.size.height,
                tall: tall,
                onProfile: { pick { model.showProfile() } },
                onMemories: { pick { onMemories() } },
                onAbout: { pick { model.showAbout() } },
                onSettings: { pick { model.showSettings() } }
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
        .accessibilityIdentifier("profilePopover.card")
        .accessibilityAddTraits(.isModal)
    }

    private func pick(_ action: @escaping () -> Void) {
        model.closeProfileMenu()
        DispatchQueue.main.async { action() }
    }
}
#endif


/// Public: presents the profile menu sheet. Admin: a no-op, so HubRootView can attach one modifier without `#if`.
struct PublicProfileMenuHost: ViewModifier {
    @Bindable var model: HubModel
    var onMemories: () -> Void

    func body(content: Content) -> some View {
        #if INLY_ADMIN
        content
        #else
        content
            .sheet(isPresented: Binding(
                get: { model.profileMenu && model.tab == .home },
                set: { if !$0 { model.closeProfileMenu() } }
            )) {
                ProfileMenuSheet(model: model, onMemories: onMemories)
                    .hubSheetChrome()
            }
        #endif
    }
}


/// Public: the in-screen Home profile button. Admin: a no-op, so HubRootView needs no `#if` in the stack.
struct HomeProfileButtonOverlay: ViewModifier {
    @Bindable var model: HubModel
    var chatProgress: CGFloat

    func body(content: Content) -> some View {
        #if INLY_ADMIN
        content
        #else
        content
            .overlay(alignment: .topTrailing) {
                if model.tab == .home, model.sheet == nil, chatProgress < 0.02 {
                    Button {
                        model.openProfileMenu()
                    } label: {
                        PopoverAvatar(initials: IntroMemory.initials(from: model.username), photo: model.profilePhoto, size: 32)
                    }
                    .accessibilityIdentifier("home.profile")
                    .accessibilityLabel("Profile")
                    .padding(.trailing, 16)
                    .offset(y: 69.5 - 22)
                }
            }
        #endif
    }
}
