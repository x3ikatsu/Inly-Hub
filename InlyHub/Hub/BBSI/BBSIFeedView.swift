import MediaAccessibility
import SwiftUI
import UIKit

nonisolated enum BBSIPalette {
    static let mark = Color(red: 139 / 255, green: 13 / 255, blue: 22 / 255)
    static let deep = Color(red: 77 / 255, green: 6 / 255, blue: 11 / 255)
    static let hot = Color(red: 199 / 255, green: 56 / 255, blue: 56 / 255)
    static let core = Color(red: 255 / 255, green: 227 / 255, blue: 224 / 255)
}

/// Bloodbook's SI generative feed. A new film every fresh session; Stay keeps
/// it for the next open; Enough unravels it back to its first frame.
public struct BBSIFeedView: View {
    @State private var engine: BBSIFeedEngine
    @State private var confirmStop = false
    @State private var stayNote = false
    /// The Deeper "cut": a 520 ms punch + light swipe, from the web Bloodbook switch.
    @State private var cut = false
    /// -1.3...1.3, in units of view width. The swipe starts off the left edge.
    @State private var cutSwipe: CGFloat = -1.3
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.scenePhase) private var scenePhase
    /// In-app "Reduce flashing" (also on whenever the system's Dim Flashing Lights is on).
    @AppStorage(BBSIFeedView.reduceFlashingKey) private var reduceFlashingPref = false
    public static let reduceFlashingKey = "bbsi.reduceFlashing"
    private let showStats: Bool
    private let controlsBottom: CGFloat
    private let titleTop: CGFloat
    private let onClose: () -> Void
    private let isActive: Bool

    /// `controlsBottom` lifts Stay / Deeper / Enough clear of a host's own bottom chrome;
    /// `titleTop` drops the title below the status bar when the host ignores the safe area.
    public init(engine: BBSIFeedEngine, showStats: Bool = false, controlsBottom: CGFloat = 28, titleTop: CGFloat = 8, isActive: Bool = true, onClose: @escaping () -> Void = {}) {
        _engine = State(initialValue: engine)
        self.showStats = showStats
        self.controlsBottom = controlsBottom
        self.titleTop = titleTop
        self.isActive = isActive
        self.onClose = onClose
    }

    public var body: some View {
        GeometryReader { geo in
            ZStack {
                BBSIMetalView(engine: engine, isActive: isActive)
                    .ignoresSafeArea()
                    .scaleEffect(cut ? 1.045 : 1)
                    .blur(radius: cut ? 7 : 0)
                    .saturation(cut ? 0.4 : 1)
                    .accessibilityElement()
                    .accessibilityLabel("Bloodbook")
                    .accessibilityValue(feedValue)
                    .accessibilityHint(engine.mode == .forward ? "A living sky. Double tap to send a gust of wind." : "")
                    .accessibilityAddTraits(.allowsDirectInteraction)
                    .onTapGesture(coordinateSpace: .local) { p in
                        guard geo.size.width > 0 else { return }
                        engine.touch(u: p.x / geo.size.width, v: p.y / geo.size.height, aspect: geo.size.width / max(geo.size.height, 1))
                    }

                VStack(spacing: 0) {
                    VStack(spacing: 3) {
                        Text("Bloodbook")
                            .font(Font.custom(".AppleSystemUIFont", size: 13, relativeTo: .caption).weight(.semibold))
                            .tracking(2.4)
                            .textCase(.uppercase)
                            .foregroundStyle(BBSIPalette.core.opacity(0.42))
                            .accessibilityAddTraits(.isHeader)
                        Text(engine.weather.label.lowercased())
                            .font(Font.custom(".AppleSystemUIFont", size: 12, relativeTo: .caption2).weight(.regular))
                            .foregroundStyle(BBSIPalette.core.opacity(0.32))
                            .contentTransition(.opacity)
                            .animation(reduceMotion ? nil : .easeInOut(duration: 1.2), value: engine.weather)
                            .accessibilityLabel("Weather: \(engine.weather.label)")
                    }
                    .padding(.top, titleTop)
                    .contextMenu {
                        Toggle(isOn: $reduceFlashingPref) { Label("Reduce flashing", systemImage: "bolt.slash") }
                    }
                    Spacer()
                    controls
                        .padding(.bottom, controlsBottom)
                }
                .padding(.horizontal, 24)

                if cut {
                    LinearGradient(
                        colors: [
                            .clear,
                            Color(red: 1, green: 236 / 255, blue: 228 / 255).opacity(0.72),
                            Color(red: 120 / 255, green: 8 / 255, blue: 8 / 255).opacity(0.35),
                            .clear
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                    .blendMode(.screen)
                    .offset(x: geo.size.width * cutSwipe)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }

                if showStats { statsOverlay }

                Color.black
                    .opacity(engine.closeFade)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
            }
        }
        .background(Color.black)
        .preferredColorScheme(.dark)
        .statusBarHidden(engine.mode != .forward)
        .onAppear {
            engine.reduceMotion = reduceMotion
            engine.reduceFlashing = reduceFlashingPref || MADimFlashingLightsEnabled()
            engine.livingPaused = !isActive || ProcessInfo.processInfo.isLowPowerModeEnabled
            engine.onClosed = onClose
            engine.sound?.start()
            #if DEBUG
            if UserDefaults.standard.bool(forKey: "inlyLivingDemo") {
                Task { @MainActor in
                    try? await Task.sleep(for: .seconds(2.2))
                    let rose = engine.deeper()
                    if rose { playCut() }
                    try? await Task.sleep(for: .seconds(2.6))
                    let rose2 = engine.deeper()
                    if rose2 { playCut() }
                }
            }
            #endif
        }
        .onChange(of: isActive) { _, active in
            engine.livingPaused = !active || ProcessInfo.processInfo.isLowPowerModeEnabled
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)) { _ in
            engine.livingPaused = !isActive || ProcessInfo.processInfo.isLowPowerModeEnabled
        }
        .onChange(of: reduceMotion) { _, v in engine.reduceMotion = v }
        .onChange(of: reduceFlashingPref) { _, v in engine.reduceFlashing = v || MADimFlashingLightsEnabled() }
        .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name(kMADimFlashingLightsChangedNotification as String))) { _ in
            engine.reduceFlashing = reduceFlashingPref || MADimFlashingLightsEnabled()
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .background, .inactive:
                engine.persistIfStayed()
                engine.pauseClock()
                engine.sound?.stop()
            case .active:
                engine.pauseClock()
                engine.sound?.start()
            @unknown default: break
            }
        }
        .onDisappear {
            engine.persistIfStayed()
            engine.sound?.stop()
        }
        .confirmationDialog("Stop unraveling?", isPresented: $confirmStop, titleVisibility: .visible) {
            Button("Stop here", role: .destructive) { engine.stopUnravel() }
            Button("Keep unraveling", role: .cancel) {}
        } message: {
            Text("The time already unwound stays unwound. The sky carries on from this moment.")
        }
    }

    private var feedValue: String {
        switch engine.mode {
        case .forward:
            var v = "\(engine.weather.label). " + (engine.stayed ? "Kept for next time" : "A new sky for this session")
            if engine.depth > 0 { v += ". Depth \(engine.depth) of 2" }
            return v
        case .unraveling: return "Unraveling, \(clock(engine.remaining)) left"
        case .resting, .closed: return "Back at the first frame"
        }
    }

    @ViewBuilder private var controls: some View {
        switch engine.mode {
        case .forward:
            VStack(spacing: 12) {
                if stayNote {
                    Text("Kept. It'll be right here next time.")
                        .font(.footnote)
                        .foregroundStyle(BBSIPalette.core.opacity(0.7))
                        .transition(.opacity)
                }
                GlassEffectContainer(spacing: 10) {
                    // At accessibility text sizes the three buttons stack, so each word has the full width.
                    let stack = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
                    stack {
                        glassButton(engine.stayed ? "Staying" : "Stay", icon: engine.stayed ? "pin.fill" : "pin",
                                    hint: "Keeps this exact moment, picture and sound, for the next time you open Bloodbook.") {
                            haptic()
                            engine.stay()
                            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.4)) { stayNote = true }
                            Task {
                                try? await Task.sleep(for: .seconds(2.6))
                                withAnimation(.easeInOut(duration: 0.6)) { stayNote = false }
                            }
                        }
                        glassButton("Deeper", icon: "square.3.layers.3d",
                                    hint: engine.depth >= 2
                                    ? "Already at the deepest layer. Another Deeper hardens the sky again, without going further."
                                    : "Takes the sky one layer deeper, up to two times. The camera eases into the artwork, and finer ink and grain resolve as you go.") {
                            haptic()
                            let rose = engine.deeper()
                            if rose { playCut() }
                        }
                        glassButton("Enough", icon: "hourglass.bottomhalf.filled",
                                    hint: "Slowly unwinds this session's weather back to its first sky over about \(Int(BBSIStretch.duration(forSpent: engine.seconds) / 60)) minutes. The camera eases back out and the ink settles.") {
                            haptic()
                            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.6)) { engine.enough() }
                        }
                    }
                }
            }
        case .unraveling:
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("unraveling")
                        .font(.footnote)
                        .foregroundStyle(BBSIPalette.core.opacity(0.55))
                    Text("\(clock(engine.remaining)) left")
                        .font(.system(.subheadline, design: .rounded).monospacedDigit())
                        .foregroundStyle(BBSIPalette.core.opacity(0.78))
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Unraveling, \(clock(engine.remaining)) left")
                Spacer()
                Button { confirmStop = true } label: {
                    Image(systemName: "xmark")
                        .font(Font.custom(".AppleSystemUIFont", size: 15, relativeTo: .subheadline).weight(.semibold))
                        .foregroundStyle(BBSIPalette.core.opacity(0.8))
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.tint(BBSIPalette.deep.opacity(0.35)).interactive(), in: .circle)
                .accessibilityLabel("Stop unraveling")
            }
            .padding(.horizontal, 6)
            .transition(.opacity)
        case .resting, .closed:
            Text("back to the beginning")
                .font(.footnote)
                .foregroundStyle(BBSIPalette.core.opacity(0.5))
                .transition(.opacity)
        }
    }

    private func glassButton(_ title: String, icon: String, hint: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(Font.custom(".AppleSystemUIFont", size: 16, relativeTo: .body).weight(.semibold))
                .labelStyle(.titleAndIcon)
                // 18 Nov evening: was lineLimit(1) + minimumScaleFactor(0.8), which the audit reported as clipped
                // at larger text. Now it wraps, and the row stacks at accessibility sizes.
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .foregroundStyle(BBSIPalette.core)
                .padding(.horizontal, 12)
                .frame(minHeight: 50) // 50 pt at the default text size; grows with larger text instead of clipping
                .frame(maxWidth: .infinity)
                // The whole capsule is the tap target, not just the words and icon (P5 audit "Hit area is too small").
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.tint(BBSIPalette.mark.opacity(0.28)).interactive(), in: .capsule)
        .accessibilityLabel(title)
        .accessibilityHint(hint)
    }

    /// Debug stats sit just above the controls, clear of the title and
    /// weather caption, and show the full 64-bit seed.
    private var statsOverlay: some View {
        let s = engine.stats
        return VStack {
            Spacer()
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(String(format: "%.0f fps (target %d)  gpu %.1f ms  scene %.2fx  step %d",
                                s.fps, s.targetFPS, s.gpuMs, s.sceneScale, s.step))
                    Text("seed \(String(engine.params.seed))")
                        .textSelection(.enabled)
                }
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(.white.opacity(0.75))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(6)
                .background(.black.opacity(0.5), in: .rect(cornerRadius: 6))
                Spacer()
            }
            .padding(.bottom, 112)
            .padding(.leading, 10)
        }
        .allowsHitTesting(false)
    }

    /// Web `bb-punch` + `bb-switch` (styles.css, 520 ms). Skipped when Reduce Motion is on.
    /// Reduce flashing is already applied to lightning; the cut is a single swipe, not a strobe.
    private func playCut() {
        guard !reduceMotion else { return }
        cutSwipe = -1.3
        // Punch peaks around 28% of 520 ms (web bb-punch), then eases back.
        // The light bar wipes left to right over the same window (web bb-switch).
        withAnimation(.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.15)) { cut = true }
        withAnimation(.timingCurve(0.16, 0.84, 0.28, 1, duration: 0.52)) { cutSwipe = 1.3 }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(150))
            withAnimation(.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.37)) { cut = false }
            try? await Task.sleep(for: .milliseconds(370))
            cutSwipe = -1.3
        }
    }

    private func haptic() {
        UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.45)
    }

    private func clock(_ s: Double) -> String {
        let t = Int(s.rounded(.up))
        return String(format: "%d:%02d", t / 60, t % 60)
    }
}

#Preview("Bloodbook SI feed") {
    BBSIFeedView(engine: BBSIFeedEngine(store: BBSIStore(directory: URL(fileURLWithPath: NSTemporaryDirectory())), seed: 271_045, audio: false), showStats: true)
}
