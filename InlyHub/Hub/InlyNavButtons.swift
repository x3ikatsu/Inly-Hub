// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// pub-nav-back-header (Ry t918u/t921u/t922u, 20 Nov 2026): one shared back / close button for the whole public app,
// so every screen matches Apple's own iOS 26+ back button. Public app only: Inly Admin keeps its frozen buttons.

#if !INLY_ADMIN
import SwiftUI

/// Where a nav button sits.
enum InlyNavPlacement {
    /// Inside `.toolbar { ToolbarItem(...) }`. The label is a plain SF Symbol and the system draws the Liquid Glass
    /// circle, exactly like the native back button and the trailing "More" menu. Never add our own glass here:
    /// a glass circle inside the bar's own glass was the doubled, off-size button Ry circled (t918u).
    case toolbar
    /// In a custom header with no navigation bar. Draws the same 44 pt interactive glass circle the bar would.
    case floating
}

/// Apple-native back button. `chevron.backward` mirrors itself for right-to-left languages.
struct InlyBackButton: View {
    var label: String = String(localized: "Back")
    var placement: InlyNavPlacement = .toolbar
    var action: () -> Void

    var body: some View {
        InlyNavIconButton(systemName: "chevron.backward", label: label, placement: placement, action: action)
            .accessibilityIdentifier("inly.nav.back")
    }
}

/// Apple-native close (xmark) button, for sheets.
struct InlyCloseButton: View {
    var label: String = String(localized: "Close")
    var placement: InlyNavPlacement = .toolbar
    var action: () -> Void

    var body: some View {
        InlyNavIconButton(systemName: "xmark", label: label, placement: placement, action: action)
            .accessibilityIdentifier("inly.nav.close")
    }
}

/// The one icon-button shape behind back, close and the chat's More menu label.
struct InlyNavIconButton: View {
    var systemName: String
    var label: String
    var placement: InlyNavPlacement = .toolbar
    var action: () -> Void

    var body: some View {
        switch placement {
        case .toolbar:
            Button(action: action) {
                InlyNavIcon(systemName: systemName, label: label)
            }
        case .floating:
            Button(action: action) {
                InlyNavIcon(systemName: systemName, label: label)
                    .frame(width: InlyNavMetrics.circle, height: InlyNavMetrics.circle)
                    .contentShape(Circle())
                    .inlyBlackSurface(in: Circle()) { $0.glassEffect(.regular.interactive(), in: Circle()) }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(label)
        }
    }
}

/// Glyph only, sized like the system bar's own icons (17 pt, semibold for chevrons as in UIKit's back indicator).
struct InlyNavIcon: View {
    var systemName: String
    var label: String

    var body: some View {
        Label(label, systemImage: systemName)
            .labelStyle(.iconOnly)
            .font(.system(size: InlyNavMetrics.glyph, weight: systemName.hasPrefix("chevron") ? .semibold : .medium))
            .foregroundStyle(.white)
            .imageScale(.medium)
    }
}

enum InlyNavMetrics {
    /// Apple's bar button circle on iOS 26+.
    static let circle: CGFloat = 44
    /// Apple's bar glyph point size.
    static let glyph: CGFloat = 17
    /// Leading inset of the bar button from the screen edge in a custom header (matches the system bar's 16 pt).
    static let edge: CGFloat = 16
}
#endif
