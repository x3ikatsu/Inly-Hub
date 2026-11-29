// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// h3r-tab-redo (Ry, 29 Nov 2026; marks approved in Inly All Hands): the H3r nav slot holds three worlds, H3r,
// Bloodbook and REDROOM. Hold the slot for 0.3 s and the picker shows the two you're not in; a pick swaps the slot's
// icon to that world's mark and plays the 1.00 s splash (look-spec §7) while the world loads behind it.
// Logos only (Ry): the world names are never visible text here, only marks. VoiceOver reads the names.
// Public InlyHub only. Admin compiles this folder, so the whole file is behind !INLY_ADMIN.

#if !INLY_ADMIN
import SwiftUI
import UIKit

/// The three worlds behind the H3r nav slot. H3r is the title screen; Bloodbook and REDROOM are the two wings.
enum HubWorld: String, CaseIterable, Identifiable {
    case h3r, bloodbook, redroom
    var id: String { rawValue }

    /// VoiceOver only. Never drawn as text (logos only). REDROOM is always one word in caps.
    var spokenName: String {
        switch self {
        case .h3r: "H3r"
        case .bloodbook: "Bloodbook"
        case .redroom: "REDROOM"
        }
    }

    /// The H3r wing this world maps to in HubModel (nil is the H3r title screen).
    var herPick: HerPick? {
        switch self {
        case .h3r: nil
        case .bloodbook: .bb
        case .redroom: .rr
        }
    }

    init(_ pick: HerPick?) {
        switch pick {
        case nil: self = .h3r
        case .bb?: self = .bloodbook
        case .rr?: self = .redroom
        }
    }

    /// Nav slot / hold-menu art (28 pt tab box). H3r is the shipping HerTab asset, unchanged.
    var tabAsset: String {
        switch self {
        case .h3r: "HerTab"
        case .bloodbook: "BloodbookMark"
        case .redroom: "REDROOMMark"
        }
    }

    /// Splash art (120 pt box). Vector PDFs from Marketing's approved package, never redrawn.
    var splashAsset: String {
        switch self {
        case .h3r: "H3rMarkSplash"
        case .bloodbook: "BloodbookMarkSplash"
        case .redroom: "REDROOMMarkSplash"
        }
    }
}

extension HubModel {
    /// The world the H3r slot is in right now.
    var world: HubWorld { HubWorld(herSplit) }
    /// What the picker shows: the two worlds you're not in, in H3r, Bloodbook, REDROOM order.
    var otherWorlds: [HubWorld] { HubWorld.allCases.filter { $0 != world } }
}

/// A world's mark as a template image (vector PDF, Preserve Vector Data on, so it stays sharp at any size).
/// The caller tints it (#690008 selected, white otherwise). Hidden from VoiceOver; the control carries the name.
struct WorldMark: View {
    var world: HubWorld
    var splash = false

    var body: some View {
        Image(splash ? world.splashAsset : world.tabAsset)
            .renderingMode(.template)
            .resizable()
            .scaledToFit()
            .accessibilityHidden(true)
    }
}

// MARK: - Splash (look-spec §7)

/// Every world switch, t = 0 at the pick's commit:
///   0.00-0.15 s  outgoing content fades to pure black (ease-out); the nav icon already shows the new mark
///   0.00-0.18 s  the destination mark, 120 pt, #690008 on black, scales 0.92 -> 1.00 and fades in (ease-out cubic)
///   0.18-0.40 s  hold
///   0.40-1.00 s  the mark fades out (ease-in-out 0.60 s) while the world dissolves in behind it
/// Total 1.00 s, not skippable. Reduce Motion: no scale; 0.3 s fade-in, 0.3 s hold, 0.4 s fade-out (still 1.00 s).
/// Never waits on the network: the world mounts behind the black at t = 0 and shows its own black/empty state.
/// No haptic here (the pick's light tap is the only one). The nav bar and status bar stay visible: this sits in the
/// H3r page, under the bar.
struct WorldSplashOverlay: View {
    @Bindable var model: HubModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var black: Double = 0
    @State private var markOpacity: Double = 0
    @State private var markScale: CGFloat = 0.92

    enum Timing {
        static let total: Double = 1.00
        static let blackIn: Double = 0.15
        static let markIn: Double = 0.18
        static let holdUntil: Double = 0.40
        static let markOut: Double = 0.60
        // Reduce Motion
        static let rmIn: Double = 0.3
        static let rmHold: Double = 0.3
        static let rmOut: Double = 0.4
    }

    /// ease-out cubic, as in the spec.
    private static let easeOutCubic = Animation.timingCurve(0.33, 1, 0.68, 1, duration: Timing.markIn)

    var body: some View {
        ZStack {
            if let world = model.worldSplash {
                Color.black
                    .opacity(black)
                    .ignoresSafeArea()
                WorldMark(world: world, splash: true)
                    .foregroundStyle(InlyCrimson.brand)
                    .frame(width: 120, height: 120)
                    .scaleEffect(reduceMotion ? 1 : markScale)
                    .opacity(markOpacity)
                    .task(id: model.worldSplashID) { await run(id: model.worldSplashID) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // Not skippable, and nothing under it takes a stray tap while it plays.
        .allowsHitTesting(model.worldSplash != nil)
        .accessibilityHidden(true)
    }

    private func run(id: Int) async {
        black = 0; markOpacity = 0; markScale = 0.92
        if reduceMotion {
            withAnimation(.easeOut(duration: Timing.rmIn)) { black = 1; markOpacity = 1 }
            guard await sleep(Timing.rmIn + Timing.rmHold) else { return }
            withAnimation(.easeInOut(duration: Timing.rmOut)) { black = 0; markOpacity = 0 }
            guard await sleep(Timing.rmOut) else { return }
        } else {
            withAnimation(.easeOut(duration: Timing.blackIn)) { black = 1 }
            withAnimation(Self.easeOutCubic) { markOpacity = 1; markScale = 1 }
            guard await sleep(Timing.holdUntil) else { return }
            withAnimation(.easeInOut(duration: Timing.markOut)) { markOpacity = 0; black = 0 }
            guard await sleep(Timing.markOut) else { return }
        }
        model.endWorldSplash(id)
    }

    /// false when a newer switch replaced this one (the task was cancelled).
    private func sleep(_ seconds: Double) async -> Bool {
        do { try await Task.sleep(for: .seconds(seconds)) } catch { return false }
        return !Task.isCancelled
    }
}

// MARK: - Landscape player support

/// The public app is portrait. The H3r preview's full-screen player is the one place that turns landscape; while it
/// is up, this delegate widens the allowed orientations, and narrows them again when it closes.
final class InlyOrientationDelegate: NSObject, UIApplicationDelegate {
    static var mask: UIInterfaceOrientationMask = .portrait

    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        Self.mask
    }

    /// Allows `mask` and asks the scene to rotate into it.
    static func request(_ mask: UIInterfaceOrientationMask) {
        Self.mask = mask
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            scene.keyWindow?.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
            scene.requestGeometryUpdate(.iOS(interfaceOrientations: mask)) { _ in }
        }
    }
}
#endif
