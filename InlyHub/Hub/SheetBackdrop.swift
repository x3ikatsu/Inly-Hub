// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// GB-49 (c) sheet backdrop (Ry, 26 Nov 2026): behind an Inly sheet the Hub no longer goes flat black. It softens
// instead: a blur that ramps from about 2 px at the top of the screen to about 16 px toward the sheet, under a
// dark-tuned gradient (light at the top so the page keeps its colour, settling into the sheet). Every sheet that uses
// `hubSheetChrome()` turns the system dim off and registers here; HubRootView draws the backdrop while any is up.
// Tapping the backdrop dismisses the top sheet, as tapping the old dim did.

import SwiftUI
import UIKit

#if !INLY_ADMIN
@MainActor
@Observable
final class InlySheetBackdrop {
    static let shared = InlySheetBackdrop()
    @ObservationIgnored private var stack: [(id: UUID, dismiss: () -> Void)] = []
    private(set) var shown = false

    func present(_ id: UUID, dismiss: @escaping () -> Void) {
        stack.removeAll { $0.id == id }
        stack.append((id, dismiss))
        if !shown { shown = true }
    }

    func dismissed(_ id: UUID) {
        stack.removeAll { $0.id == id }
        if stack.isEmpty, shown { shown = false }
    }

    func dismissTop() { stack.last?.dismiss() }
}

/// Applied on sheet content by `hubSheetChrome()`.
struct InlySheetBackdropRegistration: ViewModifier {
    @Environment(\.dismiss) private var dismiss
    @State private var id = UUID()

    func body(content: Content) -> some View {
        content
            .presentationBackgroundInteraction(.enabled)      // no system dim; InlySheetBackdropView replaces it
            .onAppear { InlySheetBackdrop.shared.present(id) { dismiss() } }
            .onDisappear { InlySheetBackdrop.shared.dismissed(id) }
    }
}

enum InlySheetBackdropSpec {
    /// Blur, in points, at the top and toward the sheet (bottom).
    static let blurTop: CGFloat = 2
    static let blurSheet: CGFloat = 16
    /// Gradient scrim alpha from top (0) to the sheet (1): 0.10 + 0.52 * u^1.15 (dark-tuned).
    static func scrim(_ u: CGFloat) -> CGFloat { 0.10 + 0.52 * pow(min(max(u, 0), 1), 1.15) }
}

/// Drawn by HubRootView over the whole Hub while a sheet is up.
struct InlySheetBackdropView: View {
    var shown: Bool

    var body: some View {
        ZStack {
            if shown {
                RampBlurView()
                    .ignoresSafeArea()
                LinearGradient(stops: stride(from: 0.0, through: 1.0, by: 0.125).map {
                    .init(color: Color.black.opacity(InlySheetBackdropSpec.scrim($0)), location: $0)
                }, startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { InlySheetBackdrop.shared.dismissTop() }
        .allowsHitTesting(shown)
        .opacity(shown ? 1 : 0)
        .animation(.easeOut(duration: 0.35), value: shown)
        .accessibilityHidden(true)
    }
}

/// A vertical blur ramp from public UIKit pieces: stacked UIVisualEffectViews, each held part way through a paused
/// UIViewPropertyAnimator (blur radius scales with the fraction), each faded in by a gradient mask a little further
/// down. Stacked blurs add up (about sqrt of the sum of squares), so the steps below give roughly 2, 5, 9 and 16 pt.
struct RampBlurView: UIViewRepresentable {
    /// (blur added by this layer in pt, mask ramp start, mask ramp end) as fractions of the height.
    static let layers: [(blur: CGFloat, from: CGFloat, to: CGFloat)] = [
        (2.0, -1, 0), (4.6, 0.10, 0.40), (7.5, 0.35, 0.65), (13.2, 0.60, 0.92),
    ]
    /// Approximate full blur radius of UIBlurEffect(style: .regular), in points, at fraction 1.
    static let fullRadius: CGFloat = 30

    func makeUIView(context: Context) -> RampBlurHost { RampBlurHost() }
    func updateUIView(_ view: RampBlurHost, context: Context) {}
    static func dismantleUIView(_ view: RampBlurHost, coordinator: ()) { view.tearDown() }
}

final class RampBlurHost: UIView {
    private var effects: [UIVisualEffectView] = []
    private var masks: [CAGradientLayer] = []
    private var animators: [UIViewPropertyAnimator] = []
    private var observer: NSObjectProtocol?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        backgroundColor = .clear
        build()
        // Paused blur animators are reset when the app goes to the background; rebuild on return.
        observer = NotificationCenter.default.addObserver(forName: UIApplication.willEnterForegroundNotification,
                                                          object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.build() }
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    private func build() {
        tearDownLayers()
        for layer in RampBlurView.layers {
            let v = UIVisualEffectView(effect: nil)
            v.frame = bounds
            v.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            addSubview(v)
            let a = UIViewPropertyAnimator(duration: 1, curve: .linear) { v.effect = UIBlurEffect(style: .regular) }
            a.pausesOnCompletion = true
            a.fractionComplete = min(max(layer.blur / RampBlurView.fullRadius, 0), 1)
            if layer.from >= 0 {
                let m = CAGradientLayer()
                m.colors = [UIColor.clear.cgColor, UIColor.black.cgColor]
                m.locations = [NSNumber(value: Double(layer.from)), NSNumber(value: Double(layer.to))]
                m.startPoint = CGPoint(x: 0.5, y: 0); m.endPoint = CGPoint(x: 0.5, y: 1)
                m.frame = bounds
                let maskView = UIView(frame: bounds)
                maskView.layer.addSublayer(m)
                v.mask = maskView
                masks.append(m)
            }
            effects.append(v); animators.append(a)
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        for v in effects { v.frame = bounds; v.mask?.frame = bounds }
        CATransaction.begin(); CATransaction.setDisableActions(true)
        for m in masks { m.frame = bounds }
        CATransaction.commit()
    }

    private func tearDownLayers() {
        for a in animators where a.state == .active { a.stopAnimation(true) }
        animators.removeAll()
        for v in effects { v.removeFromSuperview() }
        effects.removeAll(); masks.removeAll()
    }

    func tearDown() {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        tearDownLayers()
    }
}
#endif
