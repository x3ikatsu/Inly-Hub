import UIKit
import SwiftUI

extension Font {
    /// Scales with Dynamic Type. At the default (Large) size this is exactly `size`.
    /// Built with `Font.custom(_:size:relativeTo:)` on the system font, so SwiftUI rescales it live when the
    /// text size changes. The old `Font(UIFontMetrics…scaledFont(for:))` froze the size at the moment the
    /// font was made, which the accessibility audit flags as "Dynamic Type font sizes are unsupported"
    /// (P5 testAuditPublic, run 20261117-231252).
    nonisolated static func inly(_ size: CGFloat, weight: Font.Weight = .regular, relativeTo style: Font.TextStyle = .body) -> Font {
        // Sizes that match an Apple text style use that style itself. It is identical at the default
        // size and fully Dynamic Type, which the audit accepts. Custom-name system fonts were still
        // flagged "partially unsupported" on Home (run 20261118-061422). Other sizes scale relative to `style`.
        let resolved = nativeStyle(for: size) ?? nearestStyle(for: size, fallback: style)
        return Font.system(resolved).weight(weight)
    }

    /// Nearest public text style, so in-between sizes still scale with Dynamic Type.
    nonisolated private static func nearestStyle(for size: CGFloat, fallback: Font.TextStyle) -> Font.TextStyle {
        let table: [(CGFloat, Font.TextStyle)] = [
            (11, .caption), (12, .caption), (13, .footnote), (15, .subheadline),
            (16, .callout), (17, .body), (20, .title3), (22, .title2), (28, .title), (34, .largeTitle)
        ]
        return table.min(by: { abs($0.0 - size) < abs($1.0 - size) })?.1 ?? fallback
    }

    nonisolated private static func nativeStyle(for size: CGFloat) -> Font.TextStyle? {
        switch size {
        // 18 Nov 2026 evening: 11 pt used .caption2, but caption2 stays 11 pt from xSmall up to Large, so the
        // audit reported every 11 pt label (FOR YOU, LEAVE BY, WORD OF THE DAY, the date, On-device) as
        // "Dynamic Type font sizes are partially unsupported". .caption (12 pt at Large) changes size at every
        // step the audit samples (it passes for the 12 pt journal dates). 1 pt larger at the default size.
        case 11: return .caption
        case 12: return .caption
        case 13: return .footnote
        case 15: return .subheadline
        case 16: return .callout
        case 17: return .body
        case 20: return .title3
        case 22: return .title2
        case 28: return .title
        case 34: return .largeTitle
        default: return nil
        }
    }
}

/// The public description of Inly SI.
enum InlyModelCopy {
    static let line = "Inly SI runs entirely on your iPhone using Inly’s own built-in replies. Inly is building its own model."
}

/// The only red. #690008. Logo, glows, and accents. Text, selected tabs, and control tints stay white or grey:
/// this red is about 1.6:1 on black.
nonisolated enum InlyCrimson {
    static let redChannel = 105.0 / 255.0
    static let greenChannel = 0.0
    static let blueChannel = 8.0 / 255.0
    static let brand = Color(red: redChannel, green: greenChannel, blue: blueChannel)
    static let uiColor = UIColor(red: redChannel, green: greenChannel, blue: blueChannel, alpha: 1)
}

enum HubTheme {
    static let bg = Color.black
    static let fg = Color(red: 0.953, green: 0.953, blue: 0.953)
    /// Secondary text. Light enough to clear 4.5:1 on black.
    static let muted = Color(white: 0.78)
    /// Tertiary text. Still above 4.5:1 on black (the old #4A4A4A was not).
    static let dim = Color(white: 0.64)
    /// Selected tabs and control tints. White, not Inly red.
    static let control = Color.white
    /// Secondary grey of the Inly SI profile's founder line (white at 72%). Shared with the launch motto
    /// (pub-nav-back-header, Ry t929u) so both are the exact same grey.
    static let founderGrey = Color.white.opacity(0.72)
    /// Darker grey of the Inly SI profile's description paragraph (the engine line and the Basic explainer,
    /// white at 55%). Shared with the launch screen's "Inly, Inc. by Ry" credit (Ry t930u).
    static let descriptionGrey = Color.white.opacity(0.55)
    static var mark: Color { InlyPalette.mark }
    static var caret: Color { InlyPalette.caret }
    static var markDeep: Color { InlyPalette.deep }
    static var markHot: Color { InlyPalette.hot }
    static var markCore: Color { InlyPalette.core }
    static let quiet = Color.white.opacity(0.52)
    /// Near-solid dark: the permanent tint of the Liquid Glass tab bar, the Home hold menu and the Live Activity cards.
    static var nav: Color { InlySurface.nearSolidDark }

    static let ease = Animation.timingCurve(0.16, 1, 0.3, 1, duration: 0.44)
    /// Native spring for screen-to-screen moves. Interruptible if the user taps again.
    static let spring = Animation.spring(response: 0.46, dampingFraction: 0.86)
    /// Quick interruptible spring for tab changes and light transitions.
    static let snappy = Animation.spring(response: 0.28, dampingFraction: 0.9)
    /// web `state-in` on Bloodbook / Redroom: 640ms cubic-bezier(0.22, 1, 0.36, 1)
    static let stateIn = Animation.timingCurve(0.22, 1, 0.36, 1, duration: 0.64)
    /// stance fade 520ms, cubic-bezier(0.22, 1, 0.36, 1)
    static let stateIn520 = Animation.timingCurve(0.22, 1, 0.36, 1, duration: 0.52)
    /// web `bb-switch` 520ms cubic-bezier(0.16, 0.84, 0.28, 1)
    static let bbSwitch = Animation.timingCurve(0.16, 0.84, 0.28, 1, duration: 0.52)
    /// web `bb-punch` 520ms cubic-bezier(0.2, 0.8, 0.2, 1)
    static let bbPunch = Animation.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.52)
    static let holdDuration: Double = 0.42
    static let dockHeight: CGFloat = 64
    static let dockMenuHeight: CGFloat = 272
    /// Distance from the physical screen bottom to the capsule on Face ID phones.
    /// Instagram sits ~22 pt up (about 8–10 pt above the home indicator).
    static let dockBottomFromScreen: CGFloat = 22
    /// Compact capsule cap. The bar hugs its tabs and stays narrower than a
    /// full-width system tab bar (~402 pt on iPhone 18 Pro).
    static let dockMaxWidth: CGFloat = 268
    /// Additional scroll inset on top of the system 34 pt home-indicator safe area.
    /// 64 + 22 + 16 - 34 = 68, so content still clears the lowered dock.
    /// The inset only reserves rest space; scroll content still draws under the bar
    /// so Liquid Glass can lens it.
    static let dockClearance: CGFloat = 64 + 22 + 16 - 34
}

enum HubTab: String, CaseIterable, Identifiable {
    case luv, home, her
    var id: String { rawValue }
    var islandX: CGFloat {
        switch self {
        case .luv: 8
        case .home: 80
        case .her: 152
        }
    }
}

enum HerPick: String, CaseIterable, Identifiable {
    case bb, rr
    var id: String { rawValue }
    var islandX: CGFloat { self == .bb ? 8 : 100 }
}

enum LuvPick: String, CaseIterable, Identifiable {
    case a, b, c
    var id: String { rawValue }
    var islandX: CGFloat {
        switch self {
        case .a: 8
        case .b: 80
        case .c: 152
        }
    }
}

enum HubSheet: String, Identifiable {
    case about, settings, profile
    var id: String { rawValue }
}

enum HubOverlay: Equatable {
    case none
    case menu
    case about
    case settings
    case profile
    case her(HerPick)
    case luv(LuvPick)
}

enum FigureID: String, Identifiable {
    case road, wet
    var id: String { rawValue }
}


/// Light haptics for Enter, keys, and the dock. Honors the system setting automatically.
enum HubHaptics {
    static func enter() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred(intensity: 0.85)
    }

    static func key() {
        UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.55)
    }

    static func select() {
        UISelectionFeedbackGenerator().selectionChanged()
        #if DEBUG
        // nav-photos behaviour check: `-inlyHapticLog YES` appends each tab-selection haptic to tmp/haptics.log.
        if UserDefaults.standard.bool(forKey: "inlyHapticLog") {
            let u = FileManager.default.temporaryDirectory.appendingPathComponent("haptics.log")
            let line = Data("select \(Date().timeIntervalSince1970)\n".utf8)
            if let h = try? FileHandle(forWritingTo: u) { h.seekToEndOfFile(); h.write(line); try? h.close() } else { try? line.write(to: u) }
        }
        #endif
    }

    // pub-profile-popover (big push): haptics for important buttons only, never ordinary rows or scrolling.
    // UIKit feedback generators already follow Settings › Sounds & Haptics › System Haptics, so nothing
    // plays when the person has turned system haptics off.

    /// The profile card opening.
    static func open() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    /// Inly SI's send button, and the mic starting or stopping.
    static func press() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred(intensity: 0.8)
    }

    /// A Monday check-in finished, or a refresh landed.
    static func success() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    /// Confirming something destructive (clear, delete).
    static func warning() {
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
    }
}


/// Liquid Glass on iOS 26+, ultra-thin material on older systems.
enum HubGlass {
    /// Subtle light tint so the black / #8B0D16 world stays intact.
    static let tint = Color.white.opacity(0.04)
    static let cardTint = Color.black.opacity(0.22)
}

enum HubGlassKind {
    case regular, card, dock
    var tint: Color {
        switch self {
        case .card: return HubGlass.cardTint
        case .dock: return Color.white.opacity(0.03)
        case .regular: return HubGlass.tint
        }
    }
}

extension View {
    /// Real Liquid Glass (refraction, specular edge, optional touch response).
    /// Admin keeps the previous glass on every kind. The public app draws content cards solid,
    /// and drops glass when Reduce Transparency or Increase Contrast is on.
    @ViewBuilder
    func hubGlass<S: Shape>(_ kind: HubGlassKind = .regular, in shape: S, interactive: Bool = false) -> some View {
        #if INLY_ADMIN
        if #available(iOS 26.0, *) {
            // The dock must stay untinted. A Glass.tint or opaque fill underneath
            // flattens Liquid Glass into a solid capsule.
            if kind == .dock {
                self.glassEffect(interactive ? .regular.interactive() : .regular, in: shape)
            } else {
                let base = Glass.regular.tint(kind.tint)
                self.glassEffect(interactive ? base.interactive() : base, in: shape)
            }
        } else {
            self.background {
                shape
                    .fill(.ultraThinMaterial)
                    .environment(\.colorScheme, .dark)
                    .overlay {
                        if kind != .dock {
                            shape.fill(kind.tint)
                        }
                    }
            }
        }
        #else
        modifier(PublicHubGlass(kind: kind, shape: shape, interactive: interactive))
        #endif
    }

    @ViewBuilder
    func hubGlassID(_ id: String, in namespace: Namespace.ID) -> some View {
        if #available(iOS 26.0, *) {
            self.glassEffectID(id, in: namespace)
        } else {
            self
        }
    }

    /// Leave the system Liquid Glass sheet on iOS 26+. Opaque black on older iOS.
    @ViewBuilder
    func hubSheetBackground() -> some View {
        if #available(iOS 26.0, *) {
            self
        } else {
            self.presentationBackground(HubTheme.bg)
        }
    }

    /// Apple-style sheet chrome for every Inly sheet: the system drag indicator
    /// only, Inly's sheet background, and dark scheme. Apply this on the sheet
    /// content. Do not also draw a custom handle in the header.
    func hubSheetChrome() -> some View {
        #if INLY_ADMIN
        self
            .hubSheetBackground()
            .presentationDragIndicator(.visible)
            .preferredColorScheme(.dark)
        #else
        // GB-49 (c): the system's flat black dim is replaced by InlySheetBackdropView (SheetBackdrop.swift).
        self
            .hubSheetBackground()
            .presentationDragIndicator(.visible)
            .preferredColorScheme(.dark)
            .modifier(InlySheetBackdropRegistration())
        #endif
    }
}

struct HubGlassContainer<Content: View>: View {
    var spacing: CGFloat = 20
    @ViewBuilder var content: Content

    init(spacing: CGFloat = 20, @ViewBuilder content: () -> Content) {
        self.spacing = spacing
        self.content = content()
    }

    var body: some View {
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) { content }
        } else {
            content
        }
    }
}

/// Press dim used on Settings rows and similar chrome, without changing layout.
struct HubPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.62 : 1)
            .scaleEffect(configuration.isPressed ? 0.992 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}


// MARK: - pub-theme-checks (big push, awaiting Ry's Face ID). Ry, 18 Nov 2026: "each part of the app should follow
// the same theme, it's one coehearten system" and "animations too, with load times". This file is the one place
// both apps read their look from (Inly Admin compiles InlyHub/Hub). TESTING/tools/theme_audit.py flags any view
// that writes its own curve, color, font, spinner or radius instead of these.

/// One set of motion tokens. Use these instead of writing `.spring(...)` / `.easeOut(...)` in a view.
enum HubMotion {
    /// Screen-to-screen moves (push, chat open). Interruptible.
    static let standard = HubTheme.spring
    /// Tabs, toggles, small state changes.
    static let quick = HubTheme.snappy
    /// Calm content fades (cards, captions).
    static let ease = HubTheme.ease
    /// Popovers and menus growing out of their anchor: about 0.25 s with a subtle bounce.
    static let popIn = Animation.spring(response: 0.25, dampingFraction: 0.74)
    static let popOut = Animation.spring(response: 0.22, dampingFraction: 0.95)
    /// Bloodbook's web-matched curves.
    static let stateIn = HubTheme.stateIn
    static let stance = HubTheme.stateIn520
    static let bbSwitch = HubTheme.bbSwitch
    static let bbPunch = HubTheme.bbPunch
    /// Reduce Motion: every move becomes a plain fade of this length.
    static let fade = Animation.easeOut(duration: 0.2)
    static let fadeOut = Animation.easeOut(duration: 0.16)

    /// The token, or the Reduce Motion fade.
    static func resolve(_ a: Animation, reduceMotion: Bool) -> Animation { reduceMotion ? fade : a }

    /// Shared transitions: scale-and-fade from an anchor, or a plain fade under Reduce Motion.
    static func pop(from anchor: UnitPoint, reduceMotion: Bool) -> AnyTransition {
        reduceMotion ? .opacity : .scale(scale: 0.35, anchor: anchor).combined(with: .opacity)
    }
    static func slide(reduceMotion: Bool) -> AnyTransition {
        reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity)
    }
}

/// Corner radius scale (the audit's on-scale values).
enum HubRadius {
    static let small: CGFloat = 10
    static let control: CGFloat = 12
    static let card: CGFloat = 16
    static let popover: CGFloat = 15
    static let sheet: CGFloat = 22
    static let scale: Set<CGFloat> = [10, 12, 14, 15, 16, 18, 20, 22, 24, 28]
}

/// The one loading style: three soft red dots breathing in turn (a still row under Reduce Motion).
/// Use `HubLoading()` for "working", `.hubPlaceholder(loading)` for content that hasn't arrived yet.
struct HubLoading: View {
    var label: String = "Loading"
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            HStack(spacing: 5) {
                ForEach(0..<3, id: \.self) { i in
                    let phase = reduceMotion ? 1 : (sin(t * 4.2 - Double(i) * 0.9) + 1) / 2
                    Circle()
                        .fill(HubTheme.mark)
                        .frame(width: 6, height: 6)
                        .opacity(0.35 + 0.65 * phase)
                }
            }
        }
        .frame(minWidth: 28, minHeight: 16)
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityIdentifier("hub.loading")
    }
}

extension View {
    /// Skeleton for content still loading: system placeholder shapes, softly pulsing (still under Reduce Motion).
    func hubPlaceholder(_ loading: Bool) -> some View {
        modifier(HubPlaceholder(loading: loading))
    }
}

#if !INLY_ADMIN
/// Public glass. Content cards stay solid. Chrome glass turns solid under Reduce Transparency or Increase Contrast.
private struct PublicHubGlass<S: Shape>: ViewModifier {
    var kind: HubGlassKind
    var shape: S
    var interactive: Bool
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityContrast) private var contrast

    private var solid: Bool {
        kind == .card || reduceTransparency || contrast == .increased
    }

    private var fill: Color {
        switch kind {
        case .dock: Color(red: 16 / 255, green: 16 / 255, blue: 18 / 255)
        case .card: Color(white: 0.12)
        case .regular: Color(white: 0.16)
        }
    }

    @ViewBuilder
    func body(content: Content) -> some View {
        if solid {
            content.background { shape.fill(fill) }
        } else {
            glass(content)
        }
    }

    @ViewBuilder
    private func glass(_ content: Content) -> some View {
        if #available(iOS 26.0, *) {
            if kind == .dock {
                content.glassEffect(interactive ? .regular.interactive() : .regular, in: shape)
            } else {
                let base = Glass.regular.tint(kind.tint)
                content.glassEffect(interactive ? base.interactive() : base, in: shape)
            }
        } else {
            content.background {
                shape
                    .fill(.ultraThinMaterial)
                    .environment(\.colorScheme, .dark)
                    .overlay { shape.fill(kind.tint) }
            }
        }
    }
}
#endif

private struct HubPlaceholder: ViewModifier {
    var loading: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dim = false
    func body(content: Content) -> some View {
        content
            .redacted(reason: loading ? .placeholder : [])
            .opacity(loading && dim && !reduceMotion ? 0.55 : 1)
            .onAppear { if loading && !reduceMotion { withAnimation(HubMotion.ease.repeatForever(autoreverses: true)) { dim = true } } }
            .accessibilityLabel(loading ? Text("Loading") : Text(""))
    }
}
