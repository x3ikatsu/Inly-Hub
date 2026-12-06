// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Pure, testable rules for the Lens-style "double-tap space to find on this screen" shortcut.
// Normal typing must never open find. The iOS period shortcut and a double space
// between words never open find. A trigger is only two space taps in a tight window
// (under 250 ms), with no other key in between, and only when the field is empty
// or no composing field is focused. Admin-only; not compiled into the public app.

import Foundation

enum SpaceSearchKey: Equatable, Sendable {
    case space
    case periodShortcut
    case other
}

struct SpaceSearchInput: Equatable, Sendable {
    var time: TimeInterval
    var key: SpaceSearchKey
    /// A text field or text view is first responder and the user is composing in it.
    var isComposing: Bool
    /// The field's text was empty (or only whitespace) *before* this key.
    var fieldIsEmpty: Bool
}

enum SpaceSearchUndo: Equatable, Sendable {
    case none
    /// Remove the two spaces that were inserted on an empty field.
    case insertedSpaces(Int)
    /// Remove a ". " inserted by the period shortcut (defensive; the detector
    /// should not fire on that shortcut in the first place).
    case periodShortcut
}

struct SpaceSearchResult: Equatable, Sendable {
    var openSearch: Bool
    var undo: SpaceSearchUndo

    static let ignore = SpaceSearchResult(openSearch: false, undo: .none)
}

/// Classifies a text-field edit so the UI hook does not have to guess.
enum SpaceSearchClassifier {
    static func fieldWasEmpty(_ text: String) -> Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    static func key(from oldText: String, to newText: String) -> SpaceSearchKey {
        if newText == oldText { return .other }

        // iOS period shortcut: a trailing space becomes ". " after a word.
        // "hello " -> "hello. "
        if oldText.hasSuffix(" "), newText.hasSuffix(". "),
           oldText.dropLast() + ". " == newText {
            return .periodShortcut
        }
        // Same shortcut in one step from the word: "hello" -> "hello. "
        if newText.hasSuffix(". "), oldText + ". " == newText, !fieldWasEmpty(oldText) {
            return .periodShortcut
        }
        // Empty field becoming ". " is not a period shortcut we should treat as find.
        if fieldWasEmpty(oldText), newText == ". " || newText.trimmingCharacters(in: .whitespacesAndNewlines) == "." {
            return .periodShortcut
        }

        if newText == oldText + " " { return .space }
        if newText == oldText + "  " { return .space }
        if fieldWasEmpty(oldText), newText.allSatisfy({ $0 == " " }), newText.count > oldText.filter({ $0 == " " }).count {
            return .space
        }
        // A space was appended after trimming-equal prefix, e.g. mid-field insert of a space.
        if newText.count == oldText.count + 1, newText.hasPrefix(oldText), newText.hasSuffix(" ") {
            return .space
        }
        return .other
    }
}

struct SpaceSearchDetector {
    /// Deliberate double-tap window. Longer than this is two ordinary spaces.
    static let window: TimeInterval = 0.250

    private var pendingSpaceTime: TimeInterval?

    mutating func reset() {
        pendingSpaceTime = nil
    }

    mutating func handle(_ input: SpaceSearchInput) -> SpaceSearchResult {
        // Never hijack the space bar while the person is composing in a field
        // that already has text. This covers fast typing, "word  word", and
        // the iOS period shortcut (which only happens after a word).
        if input.isComposing && !input.fieldIsEmpty {
            pendingSpaceTime = nil
            return .ignore
        }

        if input.key == .periodShortcut {
            pendingSpaceTime = nil
            return .ignore
        }

        if input.key == .other {
            pendingSpaceTime = nil
            return .ignore
        }

        // Space, and either no composing field or the field was empty.
        if let first = pendingSpaceTime, input.time >= first, input.time - first <= Self.window {
            pendingSpaceTime = nil
            return SpaceSearchResult(openSearch: true, undo: .insertedSpaces(2))
        }

        pendingSpaceTime = input.time
        return .ignore
    }
}
