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
                .accessibilityIdentifier("profilePopover")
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

/// Rows: you (avatar, name, a red check as the profile in use on this iPhone), what Inly SI remembers,
/// About and Settings. Faint dividers between rows. Plain rows: no haptics (spec).
private struct ProfilePopoverCard: View {
    @Bindable var model: HubModel
    var height: CGFloat
    var tall: Bool
    var onProfile: () -> Void
    var onMemories: () -> Void
    var onAbout: () -> Void
    var onSettings: () -> Void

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
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("profilePopover.card")
    }

    private var name: String {
        let n = model.username.trimmingCharacters(in: .whitespacesAndNewlines)
        return n.isEmpty ? "Your profile" : n
    }

    private var rows: some View {
        VStack(spacing: 0) {
            row(id: "profile", label: "\(name), your profile", checked: true, action: onProfile) {
                PopoverAvatar(initials: IntroMemory.initials(from: model.username), photo: model.profilePhoto)
            } text: {
                VStack(alignment: .leading, spacing: 1) {
                    Text(name).font(.inly(16, weight: .semibold)).foregroundStyle(HubTheme.fg)
                    Text(model.userBio.isEmpty ? "View profile" : model.userBio)
                        .font(.inly(13)).foregroundStyle(HubTheme.muted)
                        .lineLimit(tall ? nil : 1)
                }
            }
            divider
            row(id: "memories", label: "What Inly SI remembers", action: onMemories) {
                Image(systemName: "text.book.closed")
            } text: { title("What Inly SI remembers") }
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
        Text(s).font(.inly(16)).foregroundStyle(HubTheme.fg)
    }

    private var divider: some View {
        Rectangle()
            .fill(Color.white.opacity(0.08))
            .frame(height: 0.5)
            .padding(.leading, 52)
            .accessibilityHidden(true)
    }

    private func row<Icon: View, Label: View>(id: String, label: String, checked: Bool = false, action: @escaping () -> Void,
                                               @ViewBuilder icon: () -> Icon, @ViewBuilder text: () -> Label) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                icon()
                    .font(.inly(17, weight: .regular))
                    .foregroundStyle(HubTheme.fg)
                    .frame(width: 28, height: 28)
                text()
                    .frame(maxWidth: .infinity, alignment: .leading)
                if checked {
                    Image(systemName: "checkmark")
                        .font(.inly(15, weight: .semibold))
                        .foregroundStyle(HubTheme.mark)
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 44, maxHeight: tall ? nil : .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(ProfilePopoverRowStyle())
        .accessibilityLabel(label)
        .accessibilityAddTraits(checked ? .isSelected : [])
        .accessibilityIdentifier("profilePopover.row.\(id)")
    }
}

private struct ProfilePopoverRowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(Color.white.opacity(configuration.isPressed ? 0.08 : 0))
    }
}

private struct PopoverAvatar: View {
    var initials: String
    var photo: UIImage?
    var body: some View {
        ZStack {
            if let photo {
                Image(uiImage: photo).resizable().scaledToFill()
            } else {
                Circle().fill(HubTheme.mark.opacity(0.22))
                if initials.isEmpty {
                    Image(systemName: "person.fill").font(.inly(13, weight: .semibold))
                } else {
                    Text(initials).font(.inly(12, weight: .semibold))
                }
            }
        }
        .frame(width: 28, height: 28)
        .clipShape(Circle())
        .overlay(Circle().stroke(HubTheme.mark.opacity(0.6), lineWidth: 0.75))
        .accessibilityHidden(true)
    }
}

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
