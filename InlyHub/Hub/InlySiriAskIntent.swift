// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Opt-in Siri intent: only non-sensitive screen context. Off by default. No journal or Health values.

import AppIntents
import Foundation

@MainActor
enum InlySiriScreenBroker {
    static var current: InlySiriAskScreen = .home
}

/// Standard AppIntent (the iOS 27.3 "Ask about this page" Safari API is not required and may be absent from this SDK).
struct AskInlySIAboutScreenIntent: AppIntent {
    static let title: LocalizedStringResource = "Ask Inly SI about this screen"
    static let description: IntentDescription = IntentDescription("Lets Siri ask Inly SI about the screen you are on, only if you have turned this on in Settings. Journal and Health stay off unless you have allowed them. Inly SI runs on this iPhone and has no usage limits.")
    static let openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let decision = await MainActor.run {
            InlySiriAskPolicy.decide(
                enabled: InlySiriAskPolicy.isEnabled,
                screen: InlySiriScreenBroker.current,
                healthAllowed: InlyAccessStore.allows(.health),
                journalAllowed: InlyAccessStore.allows(.journal)
            )
        }
        switch decision {
        case .allow(let context):
            return .result(dialog: IntentDialog("\(context). Runs on your iPhone, no usage limits."))
        case .deny(let reason):
            return .result(dialog: IntentDialog(stringLiteral: reason))
        }
    }
}

struct InlyAppShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: AskInlySIAboutScreenIntent(),
            phrases: [
                "Ask \(.applicationName) about this screen",
                "Ask Inly SI about this screen in \(.applicationName)",
            ],
            shortTitle: "Ask Inly SI",
            systemImageName: "sparkle"
        )
    }
}
