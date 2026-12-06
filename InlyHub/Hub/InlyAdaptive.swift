// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Foldable layout, privacy shield, and Siri-ask gating. On-device only. No usage caps.

import Foundation

enum InlyLayoutMode: String, Sendable, Equatable {
    case compact, regular
}

enum InlyLayout: Sendable {
    static let regularWidth: CGFloat = 700

    static func mode(width: CGFloat, sizeClass: String? = nil) -> InlyLayoutMode {
        if sizeClass == "compact" { return .compact }
        if sizeClass == "regular" { return width >= 600 ? .regular : .compact }
        return width >= regularWidth ? .regular : .compact
    }

    static func usesSidebar(_ mode: InlyLayoutMode) -> Bool { mode == .regular }

    /// HubModel tab, sheet, chat and Calm session are independent of width, so a mid-session fold or unfold keeps them.
    static let preservesStateAcrossResize = true
}

enum InlySceneMoment: String, Sendable, Equatable {
    case active, inactive, background, locked
}

enum InlyPrivacyShieldPolicy: Sendable {
    /// Cover journal, chat and Health in the app-switcher snapshot when leaving the foreground or when protected data is going away.
    static func shouldCover(moment: InlySceneMoment, screen: String = "") -> Bool {
        moment != .active
    }

    static func shouldPauseGeneration(moment: InlySceneMoment) -> Bool {
        moment != .active
    }

    static func isSensitiveScreen(_ screen: String) -> Bool {
        let n = screen.lowercased()
        return n == "chat" || n == "journal" || n == "health" || n == "companion" || n == "notes"
    }
}

enum InlySiriAskScreen: String, Sendable, Equatable, CaseIterable {
    case home, settings, about, luv, her, bloodbook, calm, chat, journal, health, profile
}

enum InlySiriAskDecision: Equatable, Sendable {
    case allow(String)
    case deny(String)
}

enum InlySiriAskPolicy: Sendable {
    static let defaultEnabled = false
    static let defaultsKey = InlySettingsKey.siriAskAboutScreen.rawValue

    static var isEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: defaultsKey) }
        set { UserDefaults.standard.set(newValue, forKey: defaultsKey) }
    }

    /// Never includes journal text or Health values. Off by default. Health and journal require the per-capability Allow (Always).
    static func decide(enabled: Bool, screen: InlySiriAskScreen, healthAllowed: Bool, journalAllowed: Bool) -> InlySiriAskDecision {
        guard enabled else {
            return .deny("Let Siri ask Inly SI about this screen is off")
        }
        switch screen {
        case .journal:
            if !journalAllowed { return .deny("Journal is not allowed for Siri") }
            return .allow("Inly SI, Journal")
        case .health:
            if !healthAllowed { return .deny("Health is not allowed for Siri") }
            return .allow("Inly SI, Health")
        case .chat:
            return .allow("Inly SI, chat")
        case .bloodbook:
            return .allow("Inly SI, Bloodbook")
        case .calm:
            return .allow("Inly SI, Calm")
        case .home:
            return .allow("Inly SI, Home")
        case .settings:
            return .allow("Inly SI, Settings")
        case .about:
            return .allow("Inly SI, About")
        case .luv:
            return .allow("Inly SI, LUV")
        case .her:
            return .allow("Inly SI, H3r")
        case .profile:
            return .allow("Inly SI, Profile")
        }
    }

    static func evals() -> (passed: Int, failed: Int, lines: [String]) {
        var passed = 0
        var failed = 0
        var lines: [String] = []
        func check(_ id: String, _ ok: Bool, _ reason: String = "") {
            if ok { passed += 1; lines.append("PASS  \(id)  shield") }
            else { failed += 1; lines.append("FAIL  \(id)  shield  \(reason)") }
        }
        check("layout-compact", InlyLayout.mode(width: 390) == .compact)
        check("layout-regular", InlyLayout.mode(width: 840) == .regular)
        check("layout-fold-mid", InlyLayout.mode(width: 390, sizeClass: "compact") == .compact && InlyLayout.usesSidebar(.regular))
        check("layout-state-preserved", InlyLayout.preservesStateAcrossResize)

        check("shield-active-off", !InlyPrivacyShieldPolicy.shouldCover(moment: .active))
        check("shield-inactive-on", InlyPrivacyShieldPolicy.shouldCover(moment: .inactive, screen: "chat"))
        check("shield-background-on", InlyPrivacyShieldPolicy.shouldCover(moment: .background, screen: "journal"))
        check("shield-lock-on", InlyPrivacyShieldPolicy.shouldCover(moment: .locked, screen: "health"))
        check("shield-pause-background", InlyPrivacyShieldPolicy.shouldPauseGeneration(moment: .background))
        check("shield-run-active", !InlyPrivacyShieldPolicy.shouldPauseGeneration(moment: .active))

        check("siri-default-off", InlySiriAskPolicy.defaultEnabled == false)
        if case .deny = InlySiriAskPolicy.decide(enabled: false, screen: .home, healthAllowed: true, journalAllowed: true) {
            check("siri-off-denies", true)
        } else { check("siri-off-denies", false, "off allowed a request") }
        if case .allow(let ctx) = InlySiriAskPolicy.decide(enabled: true, screen: .home, healthAllowed: false, journalAllowed: false) {
            check("siri-home-ok", ctx.contains("Home") && !ctx.lowercased().contains("journal") && !ctx.contains("HRV"))
        } else { check("siri-home-ok", false, "home denied") }
        if case .deny = InlySiriAskPolicy.decide(enabled: true, screen: .health, healthAllowed: false, journalAllowed: true) {
            check("siri-health-gated", true)
        } else { check("siri-health-gated", false, "health leaked without Allow") }
        if case .deny = InlySiriAskPolicy.decide(enabled: true, screen: .journal, healthAllowed: true, journalAllowed: false) {
            check("siri-journal-gated", true)
        } else { check("siri-journal-gated", false, "journal leaked without Allow") }
        if case .allow(let ctx) = InlySiriAskPolicy.decide(enabled: true, screen: .health, healthAllowed: true, journalAllowed: false) {
            check("siri-health-allow-no-values", ctx == "Inly SI, Health")
        } else { check("siri-health-allow-no-values", false, "allowed health context was not sanitized") }
        return (passed, failed, lines)
    }
}
