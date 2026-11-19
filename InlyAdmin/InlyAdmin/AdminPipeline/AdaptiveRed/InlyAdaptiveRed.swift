// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// pub-inlysi-adaptive-red: detect a dark room without the camera or any private light sensor API,
// and lift Inly's reds a little, with a slow fade, so they stay visible at night.

#if !INLY_ADMIN
#error("InlyAdmin/ code is admin-only: it must be built by the InlyAdmin target with INLY_ADMIN defined.")
#endif

import Foundation
import SwiftUI
import UIKit
import InlySICore

/// Custom trait so a change in the boost retriggers color appearance, the way Increase Contrast does,
/// without rebuilding layout or resetting view identity.
nonisolated struct InlyRedBoostTrait: UITraitDefinition {
    static let defaultValue: CGFloat = 0
    static let affectsColorAppearance = true
}

nonisolated extension UITraitCollection {
    var inlyRedBoost: CGFloat { self[InlyRedBoostTrait.self] }
}

nonisolated extension UIMutableTraits {
    var inlyRedBoost: CGFloat {
        get { self[InlyRedBoostTrait.self] }
        set { self[InlyRedBoostTrait.self] = newValue }
    }
}

/// Settings key. Missing means on, as shipped.
enum InlyAdaptiveRedPrefs {
    static let key = "inly.adaptiveRed.enabled"

    static var isEnabled: Bool {
        get {
            if UserDefaults.standard.object(forKey: key) == nil { return true }
            return UserDefaults.standard.bool(forKey: key)
        }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }

    #if DEBUG
    static var force: InlyAdaptiveRedForce? {
        switch UserDefaults.standard.string(forKey: "inlyAdaptiveRed")?.lowercased() {
        case "dark": return .dark
        case "light": return .light
        default: return nil
        }
    }
    #endif
}

/// Hook used by `InlyPalette` and the mark's glow so every red in the app stays on one path.
enum InlyAdaptiveRedBridge {
    static func installPalette() {
        InlyPaletteResolver.override = { token in
            InlyAdaptiveRed.color(InlyAdaptiveRed.token(token))
        }
        InlyPaletteResolver.glow = { InlyAdaptiveRed.shared?.glowScale ?? 1 }
    }
}

@MainActor
@Observable
final class InlyAdaptiveRed {
    static var shared: InlyAdaptiveRed?

    private(set) var output = InlyAdaptiveRedOutput(
        isDark: false, boost: 0, glow: 0,
        source: "Screen brightness", confidence: 0, confidenceWord: "Not sure",
        sourceLine: "Screen brightness · Not sure"
    )
    /// Displayed boost, eased toward `output.boost` over 1.8 seconds.
    private(set) var displayBoost: CGFloat = 0
    /// 1...1.08, opacity only. 1 when Reduce Transparency or Increase Contrast is on.
    private(set) var glowScale: CGFloat = 1

    private var hysteresis = InlyAdaptiveRedHysteresis()
    private var fadeFrom: CGFloat = 0
    private var fadeTo: CGFloat = 0
    private var fadeStarted: Date?
    private var fadeTimer: Timer?
    private var brightnessObserver: NSObjectProtocol?
    private var contrastObserver: NSObjectProtocol?
    private var transparencyObserver: NSObjectProtocol?
    private var poll: Timer?
    private var lastCoreAt: Date?
    private var lastLatched: Bool?
    private var installed = false

    static func install() {
        if shared == nil { shared = InlyAdaptiveRed() }
        InlyAdaptiveRedBridge.installPalette()
        shared?.start()
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "inlyAdaptiveRedProbe") { runOffMainProbe() }
        #endif
    }

    var enabled: Bool {
        get { InlyAdaptiveRedPrefs.isEnabled }
        set {
            InlyAdaptiveRedPrefs.isEnabled = newValue
            sample(reason: "settings")
        }
    }

    func start() {
        guard !installed else { return }
        installed = true
        brightnessObserver = NotificationCenter.default.addObserver(
            forName: UIScreen.brightnessDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            self?.sample(reason: "brightness")
        }
        contrastObserver = NotificationCenter.default.addObserver(
            forName: UIAccessibility.darkerSystemColorsStatusDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            self?.sample(reason: "contrast")
        }
        transparencyObserver = NotificationCenter.default.addObserver(
            forName: UIAccessibility.reduceTransparencyStatusDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            self?.sample(reason: "transparency")
        }
        poll = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            self?.sample(reason: "poll")
        }
        if let poll { RunLoop.main.add(poll, forMode: .common) }
        sample(reason: "start")
    }

    func stop() {
        if let brightnessObserver { NotificationCenter.default.removeObserver(brightnessObserver) }
        if let contrastObserver { NotificationCenter.default.removeObserver(contrastObserver) }
        if let transparencyObserver { NotificationCenter.default.removeObserver(transparencyObserver) }
        poll?.invalidate()
        fadeTimer?.invalidate()
        brightnessObserver = nil
        contrastObserver = nil
        transparencyObserver = nil
        poll = nil
        fadeTimer = nil
        installed = false
    }

    func sample(reason: String) {
        var input = InlyAdaptiveRedInput(
            brightness: Double(UIScreen.main.brightness),
            now: Date(),
            timeZone: .current,
            enabled: InlyAdaptiveRedPrefs.isEnabled,
            reduceTransparency: UIAccessibility.isReduceTransparencyEnabled,
            increaseContrast: UIAccessibility.isDarkerSystemColorsEnabled
        )
        let sun = InlyDaylight.civilSun(on: input.now, timeZone: input.timeZone)
        input.sunrise = sun.sunrise
        input.sunset = sun.sunset
        // Living worlds already keeps a night flag from local hour; use it when that type is in this build.
        input.livingWorldsNight = LivingWorlds.shared.conditions.night
        #if DEBUG
        input.force = InlyAdaptiveRedPrefs.force
        #endif
        let out = hysteresis.update(input)
        let boostChanged = abs(out.boost - output.boost) > 0.012
        let latchChanged = lastLatched.map { $0 != out.isDark } ?? true
        output = out
        glowScale = 1 + 0.08 * CGFloat(out.glow)
        if boostChanged {
            beginFade(to: CGFloat(out.boost))
        }
        if latchChanged || lastCoreAt.map({ Date().timeIntervalSince($0) > 30 }) == true {
            publishToCore(out, latchChanged: latchChanged)
            lastLatched = out.isDark
        }
        _ = reason
    }

    private func beginFade(to value: CGFloat) {
        fadeFrom = displayBoost
        fadeTo = value
        fadeStarted = Date()
        fadeTimer?.invalidate()
        // Scheduled on the main run loop (this runs on the main actor); the tick hops back in explicitly.
        fadeTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tickFade() }
        }
    }

    private func tickFade() {
        let t: Double
        if let start = fadeStarted {
            t = Date().timeIntervalSince(start) / InlyAdaptiveRedColor.fadeDuration
        } else {
            t = 1
        }
        let e = InlyAdaptiveRedColor.easeInOut(t)
        displayBoost = fadeFrom + (fadeTo - fadeFrom) * CGFloat(e)
        applyTrait(displayBoost)
        if t >= 1 {
            displayBoost = fadeTo
            applyTrait(displayBoost)
            fadeTimer?.invalidate()
            fadeTimer = nil
            fadeStarted = nil
        }
    }

    private func applyTrait(_ boost: CGFloat) {
        let value = min(1, max(0, boost))
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            for window in windowScene.windows {
                window.traitOverrides.inlyRedBoost = value
            }
        }
    }

    private func publishToCore(_ out: InlyAdaptiveRedOutput, latchChanged: Bool) {
        lastCoreAt = Date()
        InlySICoreHooks.adaptiveRedAmbient(out, latchChanged: latchChanged)
    }

    static func token(_ raw: String) -> InlyRedToken {
        InlyRedToken(rawValue: raw) ?? .mark
    }

    /// UIKit and SwiftUI resolve dynamic colors on any thread (for example `resolvedHDRColor` during rendering),
    /// so the provider must not inherit main-actor isolation. It reads only the trait collection it is handed
    /// (the boost travels as a trait value, a per-window snapshot) and pure math. No shared or main-actor state.
    nonisolated static func uiColor(_ token: InlyRedToken) -> UIColor {
        UIColor(dynamicProvider: Self.provider(token))
    }

    nonisolated private static func provider(_ token: InlyRedToken) -> @Sendable (UITraitCollection) -> UIColor {
        { @Sendable traits in
            let boost = Double(traits.inlyRedBoost)
            let c = InlyAdaptiveRedColor.lifted(token, boost: boost)
            return UIColor(red: c.r, green: c.g, blue: c.b, alpha: 1)
        }
    }

    #if DEBUG
    /// `-inlyAdaptiveRedProbe YES`: resolve every red off the main thread at several boosts, the way the renderer
    /// does. A wrong isolation traps here at launch (regression test for the 11:00 PM ET Nov 17 crash).
    nonisolated static func runOffMainProbe() {
        DispatchQueue.global(qos: .userInitiated).async {
            var n = 0
            for token in InlyRedToken.allCases {
                let color = uiColor(token)
                for boost in [0.0, 0.5, 1.0] {
                    let traits = UITraitCollection { $0.inlyRedBoost = boost }
                    _ = color.resolvedColor(with: traits)
                    n += 1
                }
            }
            print("Inly adaptive red probe: resolved \(n) colors off the main thread")
            DispatchQueue.main.async {
                UserDefaults.standard.set(n, forKey: "inly.adaptiveRed.probeResolved")
                NotificationCenter.default.post(name: Notification.Name("InlyAdaptiveRed.probeDone"), object: nil)
            }
        }
    }
    #endif

    static func color(_ token: InlyRedToken) -> Color {
        Color(uiColor: uiColor(token))
    }
}

/// Applied at the root of Inly Admin so the observer is running and the fade is in the environment.
struct InlyAdaptiveRedHost: ViewModifier {
    func body(content: Content) -> some View {
        content
            .onAppear { InlyAdaptiveRed.install() }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
                InlyAdaptiveRed.shared?.sample(reason: "active")
            }
    }
}
