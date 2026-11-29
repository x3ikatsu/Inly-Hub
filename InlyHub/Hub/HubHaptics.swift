// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// hub-haptics (Ry, 29 Nov 2026: unify haptics). Every Hub haptic goes through HubHaptics.play(_:), one named event per
// moment, each with the feel it already had. UIKit feedback generators follow Settings › Sounds & Haptics › System
// Haptics, so nothing plays when the person has turned system haptics off. No SwiftUI .sensoryFeedback in Hub.
// DEBUG `-inlyHapticLog YES` appends every event to tmp/haptics.log ("select <time>" for tab selection, as before).
//
// Admin compiles this file too. Admin's frozen Theme.swift (PublicFrozenNav-20261119, never edited) still declares
// its own `enum HubHaptics` with the seven legacy calls, so the enum and those names are public-only here; the events
// below compile in both apps as an extension.

import Foundation
#if canImport(UIKit)
import UIKit
#endif

#if !INLY_ADMIN
/// Light haptics for Enter, keys, tabs and important buttons. Honors the system setting automatically.
enum HubHaptics {
    static func enter() { play(.enter) }
    static func key() { play(.key) }
    static func select() { play(.select) }
    /// The profile card opening.
    static func open() { play(.open) }
    /// Inly SI's send button, and the mic starting or stopping.
    static func press() { play(.press) }
    /// A Monday check-in finished, or a refresh landed.
    static func success() { play(.success) }
    /// Confirming something destructive (clear, delete), or the mic being unavailable.
    static func warning() { play(.warning) }
}
#endif

@MainActor
extension HubHaptics {
    /// One case per moment. The feel of each is fixed in `feel`; call sites only name the moment.
    nonisolated enum Event: Equatable, Sendable {
        case enter, key, select, open, press, success, warning
        /// A nav-tab hold recognised at 0.3 s (the menu opens on the same frame). Heavy, full strength.
        case holdRecognized
        /// A hold-menu pick committing (and, for H3r, the world switch starting). One light tap, never two.
        case pickCommit
        /// The chat's crimson button pressed with nothing to send.
        case chatNudge
        /// A chat line kept (the keep bar showing, or the line saved to the journal).
        case chatKeep
        /// The companion settling open (Admin's swipe).
        case companionOpen
        /// The companion coming to rest fully open (`true`) or fully closed (`false`).
        case companionRest(open: Bool)
        /// History sliding in over the chat.
        case historyOpen
        /// Home refresh: armed past the threshold, refresh started, line settled.
        case pullArmed, pullFire, pullSettle
        /// Calm screens: a sheet's slow swell (two taps), a mood orb (0...4), a quiet exit, a switch turning on.
        case calmSwellIn, calmSwellPeak
        case calmOrb(Int)
        case calmDull, calmWarm
        /// An H3r title card's hard cut to the title, on the hit. One firm tap.
        case titleCut

        /// Name in the DEBUG haptic log.
        var logName: String {
            switch self {
            case .enter: "enter"
            case .key: "key"
            case .select: "select"
            case .open: "open"
            case .press: "press"
            case .success: "success"
            case .warning: "warning"
            case .holdRecognized: "holdRecognized"
            case .pickCommit: "pickCommit"
            case .chatNudge: "chatNudge"
            case .chatKeep: "chatKeep"
            case .companionOpen: "companionOpen"
            case .companionRest(let open): open ? "companionRestOpen" : "companionRestClosed"
            case .historyOpen: "historyOpen"
            case .pullArmed: "pullArmed"
            case .pullFire: "pullFire"
            case .pullSettle: "pullSettle"
            case .calmSwellIn: "calmSwellIn"
            case .calmSwellPeak: "calmSwellPeak"
            case .calmOrb(let level): "calmOrb\(max(0, min(4, level)))"
            case .calmDull: "calmDull"
            case .calmWarm: "calmWarm"
            case .titleCut: "titleCut"
            }
        }
    }

    /// Plays one event. Generators are kept and reused, so a prepared one fires without waking the Taptic Engine.
    static func play(_ event: Event) {
        log(event)
        #if canImport(UIKit)
        switch feel(event) {
        case .selection:
            selection.selectionChanged()
        case .notification(let type):
            notification.notificationOccurred(type)
        case .impact(let style, let intensity):
            let g = impact(style)
            if let intensity { g.impactOccurred(intensity: intensity) } else { g.impactOccurred() }
        }
        #endif
    }

    /// Wakes the generator an event will use, so the next `play` of it lands on time.
    static func prepare(_ event: Event) {
        #if canImport(UIKit)
        switch feel(event) {
        case .selection: selection.prepare()
        case .notification: notification.prepare()
        case .impact(let style, _): impact(style).prepare()
        }
        #endif
    }

    #if canImport(UIKit)
    private enum Feel {
        case selection
        case notification(UINotificationFeedbackGenerator.FeedbackType)
        /// nil intensity is the generator's default (full) strength.
        case impact(UIImpactFeedbackGenerator.FeedbackStyle, CGFloat?)
    }

    /// The feel of every event. Values are the ones each call site used before the move.
    private static func feel(_ event: Event) -> Feel {
        switch event {
        case .enter: .impact(.light, 0.85)
        case .key: .impact(.soft, 0.55)
        case .select: .selection
        case .open: .impact(.light, nil)
        case .press: .impact(.light, 0.8)
        case .success: .notification(.success)
        case .warning: .notification(.warning)
        case .holdRecognized: .impact(.heavy, 1.0)        // was .sensoryFeedback(.impact(weight: .heavy, intensity: 1.0))
        case .pickCommit: .impact(.light, nil)            // was .sensoryFeedback(.impact(weight: .light))
        case .chatNudge: .impact(.light, nil)
        case .chatKeep: .impact(.light, nil)
        case .companionOpen: .impact(.soft, 0.6)
        case .companionRest(let open): .impact(.light, open ? 0.7 : 0.55)
        case .historyOpen: .impact(.soft, 0.5)
        case .pullArmed: .impact(.light, nil)
        case .pullFire: .impact(.medium, nil)
        case .pullSettle: .impact(.soft, 0.5)
        case .calmSwellIn: .impact(.soft, 0.3)
        case .calmSwellPeak: .impact(.soft, 0.5)
        case .calmOrb(let level): .impact(.soft, 0.3 + 0.1 * CGFloat(max(0, min(4, level))))
        case .calmDull: .impact(.rigid, 0.28)
        case .calmWarm: .impact(.soft, 0.45)
        case .titleCut: .impact(.rigid, 0.7)
        }
    }

    private static let selection = UISelectionFeedbackGenerator()
    private static let notification = UINotificationFeedbackGenerator()
    private static var impacts: [UIImpactFeedbackGenerator.FeedbackStyle: UIImpactFeedbackGenerator] = [:]

    private static func impact(_ style: UIImpactFeedbackGenerator.FeedbackStyle) -> UIImpactFeedbackGenerator {
        if let g = impacts[style] { return g }
        let g = UIImpactFeedbackGenerator(style: style)
        impacts[style] = g
        return g
    }
    #endif

    private static func log(_ event: Event) {
        #if DEBUG
        // nav-photos behaviour check: `-inlyHapticLog YES` appends each haptic to tmp/haptics.log.
        guard UserDefaults.standard.bool(forKey: InlySettingsKey.hapticLog.rawValue) else { return }
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("haptics.log")
        let line = Data("\(event.logName) \(Date().timeIntervalSince1970)\n".utf8)
        if let h = try? FileHandle(forWritingTo: u) { h.seekToEndOfFile(); h.write(line); try? h.close() } else { try? line.write(to: u) }
        #endif
    }
}
