import MediaAccessibility
import SwiftUI
#if !INLY_ADMIN
import SwiftData
#endif
import UIKit

nonisolated enum BBSIPalette {
    #if INLY_ADMIN
    static let mark = Color(red: 139 / 255, green: 13 / 255, blue: 22 / 255)
    static let deep = Color(red: 77 / 255, green: 6 / 255, blue: 11 / 255)
    static let hot = Color(red: 199 / 255, green: 56 / 255, blue: 56 / 255)
    #else
    // Public: Inly crimson tokens (t810u).
    static let mark = InlyCrimson.brand
    static let deep = InlyCrimson.brand
    static let hot = InlyCrimson.brand
    #endif
    #if INLY_ADMIN
    static let core = Color(red: 255 / 255, green: 227 / 255, blue: 224 / 255)
    #else
    /// Public (photoreal B&W pass): a soft neutral off-white (film paper), never pink.
    static let core = Color(red: 228 / 255, green: 226 / 255, blue: 222 / 255)
    #endif
}

/// Bloodbook's SI generative feed. A new film every fresh session; Stay keeps
/// it for the next open; Enough unravels it back to its first frame.
public struct BBSIFeedView: View {
    @State private var engine: BBSIFeedEngine
    @State private var confirmStop = false
    /// The Deeper "cut": a 520 ms punch + light swipe, from the web Bloodbook switch.
    @State private var cut = false
    /// -1.3...1.3, in units of view width. The swipe starts off the left edge.
    @State private var cutSwipe: CGFloat = -1.3
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    #if !INLY_ADMIN
    /// GB-33 360: the phone-as-a-window look. Drag state, and whether motion look is on (for the toggle).
    @State private var lastDrag: CGSize = .zero
    @State private var motionLook = false
    #endif
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.scenePhase) private var scenePhase
    #if !INLY_ADMIN
    @Environment(\.modelContext) private var modelContext
    #endif
    /// In-app "Reduce flashing" (also on whenever the system's Dim Flashing Lights is on).
    @AppStorage(BBSIFeedView.reduceFlashingKey) private var reduceFlashingPref = false
    public static let reduceFlashingKey = InlySettingsKey.bbsiReduceFlashing.rawValue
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
                    .accessibilityHint(engine.mode == .forward ? skyHint : "")
                    .accessibilityAddTraits(.allowsDirectInteraction)
                    #if !INLY_ADMIN
                    .accessibilityAction(named: "Recenter view") { engine.look360?.recenter() }
                    .accessibilityAction(named: "Turn left") { engine.look360?.turn(by: -45) }
                    .accessibilityAction(named: "Turn right") { engine.look360?.turn(by: 45) }
                    .accessibilityAction(named: "Look up") { engine.look360?.tilt(by: 30) }
                    .accessibilityAction(named: "Look down") { engine.look360?.tilt(by: -30) }
                    .simultaneousGesture(
                        DragGesture(minimumDistance: 6)
                            .onChanged { g in
                                let d = CGSize(width: g.translation.width - lastDrag.width, height: g.translation.height - lastDrag.height)
                                lastDrag = g.translation
                                engine.look360?.drag(dx: Float(d.width), dy: Float(d.height), width: Float(geo.size.width))
                            }
                            .onEnded { _ in lastDrag = .zero }
                    )
                    .onTapGesture(count: 2) { engine.look360?.recenter() }
                    #endif
                    .onTapGesture(coordinateSpace: .local) { p in
                        guard geo.size.width > 0 else { return }
                        engine.touch(u: p.x / geo.size.width, v: p.y / geo.size.height, aspect: geo.size.width / max(geo.size.height, 1))
                    }

                VStack(spacing: 0) {
                    #if !INLY_ADMIN
                    // 271074 calm H3r (houses mockup 07): the H3r mark instead of the BLOODBOOK title, a faint cloud
                    // instead of the weather word. VoiceOver keeps "Bloodbook" and the weather.
                    VStack(spacing: 6) {
                        CalmHouseMark(kind: .her, size: 34, glow: 0.7)
                            .accessibilityElement()
                            .accessibilityLabel("Bloodbook")
                            .accessibilityAddTraits(.isHeader)
                        Image(systemName: "cloud")
                            .font(.inlyText(11, weight: .regular, admin: .system(size: 11, weight: .regular)))
                            .foregroundStyle(BBSIPalette.core.opacity(0.32))
                            .id(engine.weather.label)
                            .transition(.opacity)
                            .animation(reduceMotion ? nil : .easeInOut(duration: 1.2), value: engine.weather)
                            .accessibilityLabel("Weather: \(engine.weather.label)")
                    }
                    .padding(.top, titleTop)
                    .contextMenu {
                        Toggle(isOn: $reduceFlashingPref) { Label("Reduce flashing", systemImage: "bolt.slash") }
                    }
                    #else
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
                    #endif
                    Spacer()
                    controls
                        .padding(.bottom, controlsBottom)
                }
                .padding(.horizontal, 24)

                #if !INLY_ADMIN
                // The look control: always there by default. Ry's wording may mean it appears only when super close
                // to a pin; that is the single flag BBSIHuntRules.lookControlOnlyWhenSuperClose.
                if engine.look360?.motionAvailable == true,
                   !BBSIHuntRules.lookControlOnlyWhenSuperClose || engine.huntSuperClose {
                    VStack {
                        HStack {
                            Spacer()
                            Button {
                                motionLook.toggle()
                                engine.look360?.setMotion(motionLook)
                            } label: {
                                Image(systemName: motionLook ? "gyroscope" : "hand.draw")
                                    .font(Font.custom(".AppleSystemUIFont", size: 15, relativeTo: .body).weight(.semibold))
                                    .foregroundStyle(BBSIPalette.core.opacity(0.7))
                                    .frame(width: 44, height: 44)
                                    .contentShape(Circle())
                            }
                            .buttonStyle(.plain)
                            .glassEffect(.regular.tint(BBSIPalette.mark.opacity(0.22)).interactive(), in: .circle)
                            .accessibilityLabel("Motion look")
                            .accessibilityValue(motionLook ? "On" : "Off")
                            .accessibilityHint("When on, turn and tilt your phone to look around the sky. When off, drag to look around.")
                        }
                        .padding(.top, titleTop - 4)
                        .padding(.trailing, 16)
                        Spacer()
                    }
                }
                #endif

                if cut {
                    LinearGradient(
                        colors: [
                            .clear,
                            Color(red: 1, green: 236 / 255, blue: 228 / 255).opacity(0.72),
                            BloodbookGlow.ember.opacity(0.35),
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
            #if !INLY_ADMIN
            if engine.look360 == nil {
                let look = BBSILook360()
                engine.look360 = look
                // Reduce Motion: the calmer mode starts drag-only (motion look stays one tap away).
                look.start(calm: reduceMotion)
                motionLook = look.motionOn
                #if DEBUG
                Self.installLookScript(look, engine: engine)
                #endif
            }
            #endif
            engine.reduceFlashing = reduceFlashingPref || MADimFlashingLightsEnabled()
            #if !INLY_ADMIN
            if !engine.affectionSet { engine.setAffection(Self.visitAffection(context: modelContext)) }
            #endif
            engine.livingPaused = !isActive || ProcessInfo.processInfo.isLowPowerModeEnabled
            engine.onClosed = onClose
            engine.sound?.start()
            #if DEBUG
            if UserDefaults.standard.bool(forKey: InlySettingsKey.livingDemo.rawValue) {
                Task { @MainActor in
                    try? await Task.sleep(for: .seconds(2.2))
                    let rose = engine.deeper()
                    if rose { playCut() }
                    try? await Task.sleep(for: .seconds(2.6))
                    let rose2 = engine.deeper()
                    if rose2 { playCut() }
                }
            }
            #if !INLY_ADMIN
            // Bloodbook pins (DEBUG): `-inlyBBHuntReset YES` forgets the hunt (body, count, Stay save) at launch;
            // `-inlyBBFirstPinAt N` makes the first pin come at lifetime Deeper N instead of the seeded 67...186.
            Self.applyHuntDebug(engine)
            // Simulator check (Bloodbook Stay crash): `-inlyBBScript "wait:4,deeper*5,stay,enough"` presses the
            // controls in order and logs each step with the engine mode ("BBSCRIPT ..."). Debug builds only.
            // Pins: `face` turns the view onto the nearest pin, `look:YAW:PITCH` holds a view (degrees),
            // `huntreset` forgets the hunt mid-run, `dim:N` flies straight into dimension N. Every line also logs the hunt ("hunt p ... tier ... body ...").
            if let script = UserDefaults.standard.string(forKey: InlySettingsKey.bbScript.rawValue) {
                Task { @MainActor in
                    for raw in script.split(separator: ",") {
                        let parts = raw.split(separator: "*")
                        let step = String(parts[0])
                        let times = parts.count > 1 ? Int(parts[1]) ?? 1 : 1
                        for _ in 0..<times {
                            if step.hasPrefix("wait:") {
                                try? await Task.sleep(for: .seconds(Double(step.dropFirst(5)) ?? 1))
                            } else if step == "stay" { engine.stay() }
                            else if step == "deeper" { if engine.deeper() { playCut() } }
                            else if step.hasPrefix("dim:") { engine.debugEnterDimension(Int(step.dropFirst(4)) ?? 0) }
                            else if step == "enough" { engine.enough() }
                            else if step == "touch" { engine.touch(u: 0.5, v: 0.4, aspect: 0.46) }
                            else if step == "face" { Self.faceNearestPin(engine) }
                            else if step == "unface" { engine.look360?.scripted = nil }
                            else if step == "huntreset" { engine.hunt.store.reset(); Self.applyHuntDebug(engine) }
                            else if step.hasPrefix("flora:") {
                                engine.debugFloraMode = BBSIFloraDebugMode(rawValue: String(step.dropFirst(6)).lowercased()) ?? .auto
                            }
                            else if step.hasPrefix("look:") {
                                let v = step.dropFirst(5).split(separator: ":").compactMap { Float($0) }
                                if v.count == 2, let look = engine.look360 { look.recenter(); look.turn(by: v[0]); look.tilt(by: v[1]) }
                            }
                            print("BBSCRIPT \(step) mode \(engine.mode) depth \(engine.depth) seed \(engine.params.seed) t \(String(format: "%.1f", engine.seconds)) \(Self.huntLog(engine))")
                            try? await Task.sleep(for: .milliseconds(600))
                        }
                    }
                    // Watch the unravel through to the new world.
                    for _ in 0..<120 {
                        try? await Task.sleep(for: .seconds(1))
                        print("BBSCRIPT tick mode \(engine.mode) seed \(engine.params.seed) t \(String(format: "%.1f", engine.seconds)) fade \(String(format: "%.2f", engine.closeFade)) fps \(String(format: "%.0f", engine.stats.fps)) \(Self.huntLog(engine))")
                    }
                }
            }
            // GB-33 simulator check: `-inlyDeeperAuto N` presses Deeper N times, every `-inlyDeeperEvery` seconds
            // (default 2.5), after `-inlyDeeperDelay` seconds (default 4), and logs each press with the live fps.
            let autoN = UserDefaults.standard.integer(forKey: InlySettingsKey.deeperAuto.rawValue)
            if autoN > 0 {
                let every = max(UserDefaults.standard.double(forKey: InlySettingsKey.deeperEvery.rawValue), 0.3)
                let every2 = UserDefaults.standard.object(forKey: InlySettingsKey.deeperEvery.rawValue) == nil ? 2.5 : every
                let delay = UserDefaults.standard.object(forKey: InlySettingsKey.deeperDelay.rawValue) == nil ? 4 : UserDefaults.standard.double(forKey: InlySettingsKey.deeperDelay.rawValue)
                Task { @MainActor in
                    try? await Task.sleep(for: .seconds(delay))
                    // `-inlyDeeperPassive YES`: the same loop and log without pressing (an fps control run).
                    let passive = UserDefaults.standard.bool(forKey: InlySettingsKey.deeperPassive.rawValue)
                    for i in 1...autoN {
                        let rose = passive ? false : engine.deeper()
                        if rose { playCut() }
                        let st = engine.stats
                        print(String(format: "GB33 press %d depth %d dim %d jumped %d cut %d fps %.1f target %d gpu %.2f lens %.3f dolly %.2f",
                                     i, engine.depth, engine.dimension, engine.lastDeeperJumped ? 1 : 0, rose && !reduceMotion ? 1 : 0,
                                     st.fps, st.targetFPS, st.gpuMs, engine.living.zoom, engine.living.dolly))
                        // `-inlyDeeperHold "1,4,20"`: linger after these presses (and every jump) for clean stills.
                        let hold = (UserDefaults.standard.string(forKey: InlySettingsKey.deeperHold.rawValue) ?? "").split(separator: ",").compactMap { Int($0) }
                        let linger = hold.contains(i) || (engine.lastDeeperJumped && !hold.isEmpty) ? 8.0 : 0
                        try? await Task.sleep(for: .seconds((engine.lastDeeperJumped ? max(every2, 3.0) : every2) + linger))
                    }
                    let st = engine.stats
                    print(String(format: "GB33 done depth %d dim %d fps %.1f target %d gpu %.2f", engine.depth, engine.dimension, st.fps, st.targetFPS, st.gpuMs))
                }
            }
            #endif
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
            #if !INLY_ADMIN
            engine.look360?.stop()
            engine.look360 = nil
            #endif
            engine.persistIfStayed()
            engine.sound?.stop()
        }
        .confirmationDialog("Stop unraveling?", isPresented: $confirmStop, titleVisibility: .visible) {
            Button("Stop here", role: .destructive) { engine.stopUnravel() }
            Button("Keep unraveling", role: .cancel) {}
        }
    }

    private var skyHint: String {
        #if INLY_ADMIN
        "A living sky. Double tap to send a gust of wind."
        #else
        "A living sky all around you. Turn or tilt your phone, or drag, to look around. Double tap to look ahead again. Tap to send a gust of wind."
        #endif
    }

    #if !INLY_ADMIN
    /// Zoey's affection for this visit, from Your Sessions only (start and length of each session already on this
    /// phone; nothing else is read, nothing leaves the phone). Eased from the last visit's value, kept on this phone.
    /// DEBUG: `-inlyZoeyAffection 0.1|0.5|0.9` sets it for captures (and is not stored).
    static func visitAffection(context: ModelContext, now: Date = Date()) -> Float {
        let d = UserDefaults.standard
        #if DEBUG
        if let s = d.string(forKey: BBSIAffection.debugKey), let v = Float(s) { return min(max(v, 0), 1) }
        #endif
        let events = InlySessionLog.collect(in: context, now: now)
        let agg = BBSISessionAggregates.from(sessions: events.map { (start: $0.start, duration: $0.duration) }, now: now)
        let previous = d.object(forKey: BBSIAffection.storeKey) == nil ? nil : d.float(forKey: BBSIAffection.storeKey)
        let a = BBSIAffection.visit(previous: previous, target: BBSIAffection.target(agg))
        d.set(a, forKey: BBSIAffection.storeKey)
        return a
    }
    #endif

    #if !INLY_ADMIN && DEBUG
    static func applyHuntDebug(_ engine: BBSIFeedEngine) {
        let d = UserDefaults.standard
        if d.bool(forKey: "inlyBBHuntReset") { engine.hunt.store.reset() }
        engine.hunt.store.thresholdOverride = d.string(forKey: "inlyBBFirstPinAt").flatMap(Int.init)
    }

    /// `face`: the view follows whichever pin is nearest, as it drifts (the scripted way to show a find after the
    /// first pin). `unface` hands the look back.
    static func faceNearestPin(_ engine: BBSIFeedEngine) {
        guard let look = engine.look360 else { return }
        weak var e = engine
        look.scripted = { _ in
            guard let h = e?.hunt else { return SIMD2(0, BBSILook360.basePitch) }
            let a = h.angles(of: h.nearest)
            return SIMD2(Float(a.x), Float(a.y))
        }
    }

    static func huntLog(_ engine: BBSIFeedEngine) -> String {
        let h = engine.hunt, st = h.store
        return String(format: "hunt p %.2f live %.2f carry %.2f tier %d deepers %d first %d body %d book %d save %d found %d",
                      h.proximity, h.live, h.carry, h.zoey.rawValue, st.lifetimeDeepers, st.firstPinThreshold,
                      st.bodyUnlocked ? 1 : 0, h.bookOpen ? 1 : 0, st.staySave == nil ? 0 : 1, st.pinsFound)
    }
    #endif

    #if !INLY_ADMIN && DEBUG
    /// Simulator checks (no gyro there). `-inlyLookSweep S`: a full 360 turn then up 60 and down 60, every S seconds.
    /// `-inlyLookTour "0:0,90:0,180:0,270:0,0:60,0:-60"`: hold each yaw:pitch (degrees) for `-inlyLookHold` s (6).
    /// Both start after `-inlyLookDelay` s (6) and log "GB33 look ..." with the live fps.
    static func installLookScript(_ look: BBSILook360, engine: BBSIFeedEngine) {
        let d = UserDefaults.standard
        let delay = d.object(forKey: InlySettingsKey.lookDelay.rawValue) == nil ? 6.0 : d.double(forKey: InlySettingsKey.lookDelay.rawValue)
        let rad = Float.pi / 180
        if d.double(forKey: InlySettingsKey.lookSweep.rawValue) > 0 {
            let S = d.double(forKey: InlySettingsKey.lookSweep.rawValue)
            look.scripted = { t in
                guard t > delay else { return SIMD2(0, BBSILook360.basePitch) }
                let x = (t - delay).truncatingRemainder(dividingBy: S) / S
                if x < 0.6 { return SIMD2(Float(x / 0.6) * 360 * rad, BBSILook360.basePitch) }
                let y = (x - 0.6) / 0.4   // 0 -> +60 -> -60 -> 0
                let p = y < 0.25 ? y / 0.25 * 60 : (y < 0.75 ? 60 - (y - 0.25) / 0.5 * 120 : -60 + (y - 0.75) / 0.25 * 60)
                return SIMD2(0, Float(p) * rad)
            }
        } else if let tour = d.string(forKey: InlySettingsKey.lookTour.rawValue) {
            let stops: [SIMD2<Float>] = tour.split(separator: ",").compactMap {
                let v = $0.split(separator: ":").compactMap { Float($0) }
                return v.count == 2 ? SIMD2(v[0] * rad, v[1] * rad) : nil
            }
            let hold = d.object(forKey: InlySettingsKey.lookHold.rawValue) == nil ? 6.0 : d.double(forKey: InlySettingsKey.lookHold.rawValue)
            guard !stops.isEmpty else { return }
            look.scripted = { t in
                guard t > delay else { return SIMD2(0, BBSILook360.basePitch) }
                let i = min(Int((t - delay) / hold), stops.count - 1)
                return stops[i]
            }
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(delay + 0.2))
                for (i, s) in stops.enumerated() {
                    try? await Task.sleep(for: .seconds(hold * 0.6))
                    let st = engine.stats
                    print(String(format: "GB33 look %d yaw %.0f pitch %.0f fps %.1f target %d", i, s.x / rad, s.y / rad, st.fps, st.targetFPS))
                    try? await Task.sleep(for: .seconds(hold * 0.4))
                }
            }
            return
        } else { return }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(delay))
            while engine.look360 === look {
                try? await Task.sleep(for: .seconds(1))
                let st = engine.stats
                print(String(format: "GB33 sweep yaw %.0f pitch %.0f fps %.1f target %d", look.yaw / rad, look.pitch / rad, st.fps, st.targetFPS))
            }
        }
    }
    #endif

    private var deeperHint: String {
        #if INLY_ADMIN
        engine.depth >= 2
            ? "Already at the deepest layer. Another Deeper hardens the sky again, without going further."
            : "Takes the sky one layer deeper, up to two times. The camera eases into the artwork, and finer ink and grain resolve as you go."
        #else
        "Takes the sky one layer deeper, as many times as you like. The camera flies into the artwork and finer ink resolves. Every few dozen layers it carries you through into a new world."
        #endif
    }

    private var feedValue: String {
        switch engine.mode {
        case .forward:
            var v = "\(engine.weather.label). " + (engine.stayed ? "Kept for next time" : "A new sky for this session")
            #if INLY_ADMIN
            if engine.depth > 0 { v += ". Depth \(engine.depth) of 2" }
            #else
            if engine.depth > 0 { v += ". Depth \(engine.depth)" + (engine.dimension > 0 ? ", world \(engine.dimension + 1)" : "") }
            if let look = engine.look360 { v += ". " + look.spokenHeading.prefix(1).uppercased() + look.spokenHeading.dropFirst() }
            #endif
            return v
        case .unraveling: return "Unraveling, \(clock(engine.remaining)) left"
        case .resting, .closed: return "Back at the first frame"
        }
    }

    @ViewBuilder private var controls: some View {
        #if INLY_ADMIN
        legacyControls
        #else
        calmControls
        #endif
    }

    #if !INLY_ADMIN
    /// 271074 calm Bloodbook controls: round glass icons (same glyphs), no words on screen. VoiceOver keeps every
    /// label and hint; Stay announces "Kept…" instead of showing it. Stay adds a soft double pulse.
    @ViewBuilder private var calmControls: some View {
        switch engine.mode {
        case .forward:
            GlassEffectContainer(spacing: 18) {
                HStack(spacing: 18) {
                    // Ry (Dec 1): Stay only exists after the first pin's book gives the body (hidden, not disabled,
                    // before it). It fades in once that happens; instantly with Reduce Motion.
                    if engine.stayUnlocked {
                    iconButton(engine.stayed ? "Staying" : "Stay", icon: engine.stayed ? "pin.fill" : "pin", lit: engine.stayed,
                               hint: "Keeps this exact moment, picture and sound, for the next time you open Bloodbook.") {
                        haptic()
                        engine.stay()
                        // Stay is also the hunt's hidden save. Saved: the usual soft double pulse. Resumed: two
                        // quick rigid taps. Nothing on screen says either.
                        if engine.lastStay == .resumed {
                            BloodbookHuntHaptics.resumed()
                        } else {
                            CalmHaptics.orb(1)
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) { CalmHaptics.orb(2) }
                        }
                        UIAccessibility.post(notification: .announcement, argument: "Kept. It'll be right here next time.")
                    }
                    .transition(.opacity)
                    }
                    iconButton("Deeper", icon: "square.3.layers.3d", lit: false, hint: deeperHint) {
                        haptic()
                        let rose = engine.deeper()
                        if rose { playCut() }
                    }
                    iconButton("Enough", icon: "hourglass.bottomhalf.filled", lit: false,
                               hint: "Unwinds this session's weather back to its first sky in about \(Int(BBSIStretch.duration(forSpent: engine.seconds).rounded())) seconds. The camera eases back out and the ink settles.") {
                        haptic()
                        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.6)) { engine.enough() }
                    }
                }
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.9), value: engine.stayUnlocked)
            }
        case .unraveling:
            VStack(spacing: 14) {
                Text(clock(engine.remaining))
                    .font(.system(size: 22, weight: .light, design: .rounded).monospacedDigit())
                    .foregroundStyle(BBSIPalette.core.opacity(0.78))
                    .accessibilityLabel("Unraveling, \(clock(engine.remaining)) left")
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
            .transition(.opacity)
        case .resting, .closed:
            Image(systemName: "arrow.counterclockwise")
                .font(.inlyText(14, weight: .regular, admin: .system(size: 14)))
                .foregroundStyle(BBSIPalette.core.opacity(0.45))
                .accessibilityLabel("Back to the beginning")
                .transition(.opacity)
        }
    }

    private func iconButton(_ title: String, icon: String, lit: Bool, hint: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.inlyText(18, weight: .semibold, admin: .system(size: 18, weight: .semibold)))
                .foregroundStyle(BBSIPalette.core)
                .frame(width: 54, height: 54)
                .background(Circle().fill(BBSIPalette.mark.opacity(lit ? 0.85 : 0)))
                .shadow(color: BBSIPalette.mark.opacity(lit ? 0.9 : 0), radius: lit ? 12 : 0)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.tint(BBSIPalette.mark.opacity(0.28)).interactive(), in: .circle)
        .accessibilityLabel(title)
        .accessibilityHint(hint)
    }
    #endif

    @ViewBuilder private var legacyControls: some View {
        switch engine.mode {
        case .forward:
            VStack(spacing: 12) {
                GlassEffectContainer(spacing: 10) {
                    // At accessibility text sizes the three buttons stack, so each word has the full width.
                    let stack = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
                    stack {
                        glassButton(engine.stayed ? "Staying" : "Stay", icon: engine.stayed ? "pin.fill" : "pin",
                                    hint: "Keeps this exact moment, picture and sound, for the next time you open Bloodbook.") {
                            haptic()
                            engine.stay()
                        }
                        glassButton("Deeper", icon: "square.3.layers.3d",
                                    hint: deeperHint) {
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
                        .font(.inlyText(13, admin: .footnote))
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
                .font(.inlyText(13, admin: .footnote))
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
                    #if !INLY_ADMIN
                    Text(String(format: "depth %d  world %d  lens %.2f  fly %.1f km", engine.depth, engine.dimension, engine.living.zoom, engine.living.dolly))
                    #endif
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
