// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Command-line tests for SpaceSearchDetector. Not part of the InlyAdmin app target.
// Covers false-positive cases: fast typing, double spaces between words, and the
// iOS period shortcut. Also covers the allowed empty-field double-tap.

import Foundation

@main
enum SpaceSearchDetectorTests {
    static func main() {
        var failures = 0
        func expect(_ condition: Bool, _ message: String) {
            if !condition {
                fputs("FAIL \(message)\n", stderr)
                failures += 1
            }
        }

        // Classifier: period shortcut after a word.
        expect(SpaceSearchClassifier.key(from: "hello ", to: "hello. ") == .periodShortcut, "hello<space><space> becomes hello. ")
        expect(SpaceSearchClassifier.key(from: "hello", to: "hello. ") == .periodShortcut, "one-step period shortcut")
        expect(SpaceSearchClassifier.key(from: "hello", to: "hello ") == .space, "single trailing space is a space")
        expect(SpaceSearchClassifier.key(from: "", to: " ") == .space, "empty to one space")
        expect(SpaceSearchClassifier.key(from: " ", to: "  ") == .space, "empty-field second space")
        expect(SpaceSearchClassifier.key(from: "hello", to: "hello world") == .other, "a word after a space is other")
        expect(SpaceSearchClassifier.key(from: "hel", to: "hell") == .other, "ordinary letter")
        expect(SpaceSearchClassifier.fieldWasEmpty(""), "empty is empty")
        expect(SpaceSearchClassifier.fieldWasEmpty("   "), "whitespace-only is empty")
        expect(!SpaceSearchClassifier.fieldWasEmpty("hello"), "hello is not empty")
        expect(!SpaceSearchClassifier.fieldWasEmpty("hello "), "hello plus space is not empty")

        // Fast typing "the cat" must never open find.
        do {
            var d = SpaceSearchDetector()
            var t: TimeInterval = 1.0
            let keys: [(String, String)] = [
                ("", "t"), ("t", "th"), ("th", "the"), ("the", "the "),
                ("the ", "the c"), ("the c", "the ca"), ("the ca", "the cat"),
            ]
            var opened = false
            var text = ""
            for (old, new) in keys {
                text = new
                let r = d.handle(SpaceSearchInput(
                    time: t,
                    key: SpaceSearchClassifier.key(from: old, to: new),
                    isComposing: true,
                    fieldIsEmpty: SpaceSearchClassifier.fieldWasEmpty(old)
                ))
                if r.openSearch { opened = true }
                t += 0.04
            }
            expect(text == "the cat", "fast typing reaches the cat")
            expect(!opened, "fast typing must not open find")
        }

        // Double spaces between words: "hello  there" and the period shortcut.
        do {
            var d = SpaceSearchDetector()
            var r = d.handle(SpaceSearchInput(time: 2.00, key: .other, isComposing: true, fieldIsEmpty: true))
            r = d.handle(SpaceSearchInput(time: 2.10, key: .other, isComposing: true, fieldIsEmpty: false)) // "hello"
            r = d.handle(SpaceSearchInput(time: 2.14, key: .space, isComposing: true, fieldIsEmpty: false)) // "hello "
            expect(!r.openSearch, "first space after a word does not open find")
            r = d.handle(SpaceSearchInput(time: 2.18, key: .space, isComposing: true, fieldIsEmpty: false)) // "hello  "
            expect(!r.openSearch && r.undo == .none, "double space between words must not open find")
        }

        // iOS period shortcut: "hello " -> "hello. "
        do {
            var d = SpaceSearchDetector()
            _ = d.handle(SpaceSearchInput(time: 3.00, key: .other, isComposing: true, fieldIsEmpty: true))
            _ = d.handle(SpaceSearchInput(time: 3.10, key: .other, isComposing: true, fieldIsEmpty: false))
            _ = d.handle(SpaceSearchInput(time: 3.14, key: .space, isComposing: true, fieldIsEmpty: false))
            let r = d.handle(SpaceSearchInput(time: 3.18, key: .periodShortcut, isComposing: true, fieldIsEmpty: false))
            expect(!r.openSearch && r.undo == .none, "iOS period shortcut must not open find")
        }

        // Classifier-driven period shortcut on a real string pair, under 250 ms.
        do {
            var d = SpaceSearchDetector()
            let first = SpaceSearchClassifier.key(from: "hello", to: "hello ")
            let second = SpaceSearchClassifier.key(from: "hello ", to: "hello. ")
            expect(first == .space, "first of period shortcut is a space")
            expect(second == .periodShortcut, "second of period shortcut is classified")
            _ = d.handle(SpaceSearchInput(time: 4.00, key: first, isComposing: true, fieldIsEmpty: false))
            let r = d.handle(SpaceSearchInput(time: 4.10, key: second, isComposing: true, fieldIsEmpty: false))
            expect(!r.openSearch, "classified period shortcut must not open find")
        }

        // Allowed: empty field, two spaces 100 ms apart, no other key.
        do {
            var d = SpaceSearchDetector()
            let a = d.handle(SpaceSearchInput(time: 5.00, key: .space, isComposing: true, fieldIsEmpty: true))
            expect(!a.openSearch, "first empty-field space does not open find")
            let b = d.handle(SpaceSearchInput(time: 5.10, key: .space, isComposing: true, fieldIsEmpty: true))
            expect(b.openSearch, "deliberate empty-field double-tap opens find")
            expect(b.undo == .insertedSpaces(2), "undo the two inserted spaces")
        }

        // Empty field, two spaces slower than 250 ms: ordinary spaces, no find.
        do {
            var d = SpaceSearchDetector()
            _ = d.handle(SpaceSearchInput(time: 6.00, key: .space, isComposing: true, fieldIsEmpty: true))
            let r = d.handle(SpaceSearchInput(time: 6.40, key: .space, isComposing: true, fieldIsEmpty: true))
            expect(!r.openSearch, "spaces 400 ms apart must not open find")
        }

        // Other key between two spaces, even inside 250 ms, must not open find.
        do {
            var d = SpaceSearchDetector()
            _ = d.handle(SpaceSearchInput(time: 7.00, key: .space, isComposing: true, fieldIsEmpty: true))
            _ = d.handle(SpaceSearchInput(time: 7.08, key: .other, isComposing: true, fieldIsEmpty: false))
            let r = d.handle(SpaceSearchInput(time: 7.16, key: .space, isComposing: true, fieldIsEmpty: false))
            expect(!r.openSearch, "a letter between spaces must not open find")
        }

        // Not composing (no field focused): deliberate double-tap still opens find.
        do {
            var d = SpaceSearchDetector()
            _ = d.handle(SpaceSearchInput(time: 8.00, key: .space, isComposing: false, fieldIsEmpty: true))
            let r = d.handle(SpaceSearchInput(time: 8.12, key: .space, isComposing: false, fieldIsEmpty: true))
            expect(r.openSearch, "hardware-style double-tap with no field still opens find")
        }

        // A later letter after a single empty-field space leaves the space in place
        // (the first space is not undone, and find does not open).
        do {
            var d = SpaceSearchDetector()
            let a = d.handle(SpaceSearchInput(time: 9.00, key: .space, isComposing: true, fieldIsEmpty: true))
            let b = d.handle(SpaceSearchInput(time: 9.20, key: .other, isComposing: true, fieldIsEmpty: false))
            expect(!a.openSearch && a.undo == .none, "single space is kept")
            expect(!b.openSearch && b.undo == .none, "a letter after one space does not open find")
        }

        // Window boundary: 250 ms inclusive opens, 251 ms does not.
        do {
            var d = SpaceSearchDetector()
            _ = d.handle(SpaceSearchInput(time: 10.00, key: .space, isComposing: true, fieldIsEmpty: true))
            let on = d.handle(SpaceSearchInput(time: 10.25, key: .space, isComposing: true, fieldIsEmpty: true))
            expect(on.openSearch, "exactly 250 ms still counts as a double-tap")
            d.reset()
            _ = d.handle(SpaceSearchInput(time: 11.00, key: .space, isComposing: true, fieldIsEmpty: true))
            let off = d.handle(SpaceSearchInput(time: 11.251, key: .space, isComposing: true, fieldIsEmpty: true))
            expect(!off.openSearch, "251 ms is not a double-tap")
        }

        if failures > 0 {
            fputs("SpaceSearchDetectorTests: \(failures) failure(s)\n", stderr)
            exit(1)
        }
        print("SpaceSearchDetectorTests: all false-positive and trigger cases passed.")
    }
}
