// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Shared Live Activity model. Local ActivityKit only; no push, no network.

import ActivityKit
import Foundation
import SwiftUI

nonisolated enum CalmSessionKind: String, Codable, Hashable, Sendable {
    case breathing
    case bloodbook
    case windDown
    /// Weekly Bloodbook check-in on the lock screen (not a breathing session).
    case weeklyCheckIn

    var title: String {
        switch self {
        case .breathing: return "Breathing"
        case .bloodbook: return "Bloodbook"
        case .windDown: return "Wind down"
        case .weeklyCheckIn: return "Bloodbook"
        }
    }

    var isBreathSession: Bool {
        self != .weeklyCheckIn
    }
}

nonisolated enum CalmBreathPhase: String, Codable, Hashable, Sendable {
    case inhale
    case hold
    case exhale

    var label: String {
        switch self {
        case .inhale: return "Inhale"
        case .hold: return "Hold"
        case .exhale: return "Exhale"
        }
    }

    var short: String {
        switch self {
        case .inhale: return "In"
        case .hold: return "Hold"
        case .exhale: return "Out"
        }
    }

    /// SF Symbols used in the Live Activity and in-app session (HIG: glanceable system glyphs).
    var symbol: String {
        switch self {
        case .inhale: return "lungs.fill"
        case .hold: return "pause.fill"
        case .exhale: return "wind"
        }
    }

    var next: CalmBreathPhase {
        switch self {
        case .inhale: return .hold
        case .hold: return .exhale
        case .exhale: return .inhale
        }
    }

    var duration: TimeInterval { 4 }
}

/// Optional color override used by Inly Admin for "Brighter reds in the dark."
/// The public app leaves this unset, so the base tokens never change.
enum InlyPaletteResolver {
    static var override: ((String) -> Color)?
    static var glow: (() -> CGFloat)?
    static func resolved(_ token: String, base: Color) -> Color {
        override?(token) ?? base
    }
    static var glowScale: CGFloat { glow?() ?? 1 }
}

/// Inly crimson tokens, shared by the app, the widget and the mark.
/// Shaded toward black (RGB mixed with #000): lower value, hue and saturation held.
/// Do not make these "darker" by lowering opacity or mixing toward grey.
enum InlyPalette {
    /// Primary crimson. Old #C1121F, mixed 28% black.
    static let baseMark = Color(red: 139 / 255, green: 13 / 255, blue: 22 / 255)
    /// Wide glow / bloom. Old #6E0810, mixed 30% black.
    static let baseDeep = Color(red: 77 / 255, green: 6 / 255, blue: 11 / 255)
    /// Caret and compact accents. Old #FF2D2D, mixed 30% black.
    static let baseCaret = Color(red: 179 / 255, green: 32 / 255, blue: 32 / 255)
    /// Hot filament along a stroke. Old #FF9E9E was washed; this is a saturated ember, then shaded.
    static let baseHot = Color(red: 199 / 255, green: 56 / 255, blue: 56 / 255)
    /// Crossing highlight. Still luminous, a touch deeper than #FFF0F0.
    static let baseCore = Color(red: 255 / 255, green: 227 / 255, blue: 224 / 255)

    static var mark: Color { InlyPaletteResolver.resolved("mark", base: baseMark) }
    static var deep: Color { InlyPaletteResolver.resolved("deep", base: baseDeep) }
    static var caret: Color { InlyPaletteResolver.resolved("caret", base: baseCaret) }
    static var hot: Color { InlyPaletteResolver.resolved("hot", base: baseHot) }
    static var core: Color { InlyPaletteResolver.resolved("core", base: baseCore) }
}

enum CalmTheme {
    /// Same token as `InlyPalette.mark` (#8B0D16).
    static var crimson: Color { InlyPalette.mark }
}

nonisolated struct CalmSessionAttributes: ActivityAttributes, Sendable {
    var kind: CalmSessionKind

    nonisolated struct ContentState: Codable, Hashable, Sendable {
        var phase: CalmBreathPhase
        var phaseStart: Date
        var phaseEnd: Date
        var sessionStart: Date
        var sessionEnd: Date
        /// Inly SI's current whispered line, if any (shown as text; audio stays in the app).
        var line: String? = nil
        /// "Rain · soft thunder", "Whisper only" or "Silent".
        var ambience: String? = nil
        /// Whole minutes left, refreshed every breath phase.
        var minutesLeft: Int? = nil
        /// True while the whisper is playing (drives the still waveform's emphasis).
        var speaking: Bool? = nil

        var phaseRange: ClosedRange<Date> { phaseStart...max(phaseEnd, phaseStart.addingTimeInterval(0.1)) }
        var sessionRange: ClosedRange<Date> { sessionStart...max(sessionEnd, sessionStart.addingTimeInterval(0.1)) }
    }
}

enum CalmSessionActions: Sendable {
    @MainActor
    static func endAll() async {
        // Breathing / Bloodbook / Wind down only. The weekly check-in lives on the same
        // attributes and must survive Calm session start/end and launch reap.
        await end(kinds: [.breathing, .bloodbook, .windDown])
    }

    @MainActor
    static func end(kinds: Set<CalmSessionKind>) async {
        for activity in Activity<CalmSessionAttributes>.activities {
            if kinds.contains(activity.attributes.kind) {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
        }
    }
}


extension Notification.Name {
    /// Posted by EndCalmSessionIntent so the in-app ticker stops too.
    nonisolated static let inlyEndCalmSession = Notification.Name("com.inly.hub.endCalmSession")
    /// Weekly Bloodbook check-in: open the short Monday sheet.
    nonisolated static let inlyOpenWeeklyCheckIn = Notification.Name("com.inly.hub.openWeeklyCheckIn")
    /// Weekly Bloodbook check-in: put this week away.
    nonisolated static let inlyDismissWeeklyCheckIn = Notification.Name("com.inly.hub.dismissWeeklyCheckIn")
}
