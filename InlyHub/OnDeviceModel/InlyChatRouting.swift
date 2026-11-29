// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Which chat path answers. A verified pin uses Inly's runtime. Everything else is built-in replies.
// There is no other engine.

import Foundation

enum InlyChatRoute: Equatable, Sendable {
    case runtime
    case basic
}

/// What Settings and the chat header report.
enum InlySIReadinessState: Equatable, Sendable {
    /// Built-in replies. The pin is empty, the bundle is missing, or the hash does not match.
    case basic
    /// The pinned bundle was verified and loaded.
    case modelLoaded
    /// DEBUG smoke bundle. Its replies are labeled as a test model.
    case testModel
}

enum InlyChatRouting {
    #if DEBUG && !INLY_ADMIN
    /// On every reply from the DEBUG smoke bundle. Release builds do not contain this sentence.
    static let testOutputPrefix = "Test model: "
    #endif

    /// The smoke bundle is eligible only while the compiled pin is empty. A set pin is the trained model.
    nonisolated static func usesSmokeBundle(pinIsEmpty: Bool, testRequested: Bool) -> Bool {
        pinIsEmpty && testRequested
    }

    /// Loaded and verified uses the runtime. Any other state is the built-in replies.
    static func route(loadedAndVerified: Bool) -> InlyChatRoute {
        loadedAndVerified ? .runtime : .basic
    }

    static func readiness(loadedAndVerified: Bool, testModel: Bool) -> InlySIReadinessState {
        guard loadedAndVerified else { return .basic }
        return testModel ? .testModel : .modelLoaded
    }

    /// The Settings "Inly SI" value.
    static func settingsLabel(loadedAndVerified: Bool, testModel: Bool) -> String {
        switch readiness(loadedAndVerified: loadedAndVerified, testModel: testModel) {
        case .basic: return "Basic"
        case .modelLoaded: return "Inly SI"
        case .testModel:
            #if DEBUG && !INLY_ADMIN
            return "Test model"
            #else
            return "Inly SI"
            #endif
        }
    }

    /// `basic` is the public sentence. It is returned unchanged while no model is loaded.
    static func profileLine(loadedAndVerified: Bool, testModel: Bool, basic: String) -> String {
        switch readiness(loadedAndVerified: loadedAndVerified, testModel: testModel) {
        case .basic:
            return basic
        case .modelLoaded:
            return "Inly SI model, on this iPhone."
        case .testModel:
            #if DEBUG && !INLY_ADMIN
            return "Test model on this iPhone. This is not the trained model."
            #else
            return "Inly SI model, on this iPhone."
            #endif
        }
    }

    static func present(_ text: String, testModel: Bool) -> String {
        #if DEBUG && !INLY_ADMIN
        guard testModel else { return text }
        if text.hasPrefix(testOutputPrefix) { return text }
        return testOutputPrefix + text
        #else
        _ = testModel
        return text
        #endif
    }
}
