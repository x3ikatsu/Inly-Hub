// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Inly Admin: on-device find-on-this-screen session, indexer, and space-bar hook.
// Nothing leaves this iPhone. Admin-only; not compiled into the public app.

#if !INLY_ADMIN
#error("InlyAdmin/ code is admin-only: it must be built by the InlyAdmin target with INLY_ADMIN defined.")
#endif

import Combine
import SwiftUI
import UIKit

struct ScreenSearchHit: Identifiable, Equatable {
    let id: String
    var text: String
    var rect: CGRect
    weak var view: UIView?

    init(text: String, rect: CGRect, view: UIView?) {
        if let view {
            self.id = "\(ObjectIdentifier(view))-\(text)"
        } else {
            self.id = "rect-\(Int(rect.minX))-\(Int(rect.minY))-\(text)"
        }
        self.text = text
        self.rect = rect
        self.view = view
    }

    static func == (lhs: ScreenSearchHit, rhs: ScreenSearchHit) -> Bool {
        lhs.id == rhs.id && lhs.text == rhs.text && lhs.rect == rhs.rect
    }
}

@MainActor
@Observable
final class ScreenSearchSession {
    static let shared = ScreenSearchSession()

    var isOpen = false
    var query = ""
    var hits: [ScreenSearchHit] = []
    var currentIndex = 0
    var keyboardHeight: CGFloat = 0
    var magnifierTop: CGFloat = 54
    var magnifierTrailing: CGFloat = 16
    /// Status-bar / Dynamic Island inset for the find bar, taken from the app window.
    var chromeSafeTop: CGFloat = 54

    var ignoreView: UIView?
    /// Where the magnifier and the open find bar are drawn, in window points. The
    /// pass-through window only takes touches inside these. Not observed: layout writes them.
    @ObservationIgnored var magnifierRect: CGRect = .zero
    @ObservationIgnored var barRect: CGRect = .zero
    @ObservationIgnored weak var chromeWindow: UIWindow?
    fileprivate var detector = SpaceSearchDetector()
    fileprivate var lastTextByField: [ObjectIdentifier: String] = [:]
    private var applyingUndo = false
    private var displayLink: CADisplayLink?
    private var observers: [NSObjectProtocol] = []
    private var hooked = false

    var matchLabel: String {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if q.isEmpty { return "" }
        if hits.isEmpty { return "No matches" }
        return "\(currentIndex + 1) of \(hits.count)"
    }

    func hookIfNeeded() {
        guard !hooked else { return }
        hooked = true
        let center = NotificationCenter.default
        // Notifications are delivered on the main queue. Hop with assumeIsolated
        // so we do not Task-send the Notification (or its UIView) across isolation.
        observers.append(center.addObserver(forName: UIResponder.keyboardWillChangeFrameNotification, object: nil, queue: .main) { [weak self] note in
            let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect
            MainActor.assumeIsolated { self?.applyKeyboardFrame(frame) }
        })
        observers.append(center.addObserver(forName: UIResponder.keyboardWillHideNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.keyboardHeight = 0 }
        })
        func fieldHook(_ handle: @escaping @MainActor (ScreenSearchSession, Any?) -> Void) -> (Notification) -> Void {
            return { [weak self] note in
                let object = note.object
                MainActor.assumeIsolated { if let self { handle(self, object) } }
            }
        }
        observers.append(center.addObserver(forName: UITextField.textDidBeginEditingNotification, object: nil, queue: .main, using: fieldHook { $0.beganEditing($1) }))
        observers.append(center.addObserver(forName: UITextView.textDidBeginEditingNotification, object: nil, queue: .main, using: fieldHook { $0.beganEditing($1) }))
        observers.append(center.addObserver(forName: UITextField.textDidChangeNotification, object: nil, queue: .main, using: fieldHook { $0.textChanged($1) }))
        observers.append(center.addObserver(forName: UITextView.textDidChangeNotification, object: nil, queue: .main, using: fieldHook { $0.textChanged($1) }))
        observers.append(center.addObserver(forName: UITextField.textDidEndEditingNotification, object: nil, queue: .main, using: fieldHook { $0.endedEditing($1) }))
        observers.append(center.addObserver(forName: UITextView.textDidEndEditingNotification, object: nil, queue: .main, using: fieldHook { $0.endedEditing($1) }))
    }

    func open(haptic: Bool) {
        if !isOpen {
            isOpen = true
            // The find field lives in its own window; it has to be key to take the keyboard.
            chromeWindow?.makeKey()
            if haptic {
                UIImpactFeedbackGenerator(style: .light).impactOccurred(intensity: 0.85)
            }
            UIAccessibility.post(notification: .announcement, argument: "Find on this screen")
        }
        startTracking()
        reindex()
        refreshMagnifierPlacement()
    }

    func close() {
        isOpen = false
        if chromeWindow?.isKeyWindow == true {
            UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
                .flatMap(\.windows)
                .first { !($0 is ScreenSearchPassthroughWindow) && !$0.isHidden && $0.windowLevel == .normal }?
                .makeKey()
        }
        query = ""
        hits = []
        currentIndex = 0
        detector.reset()
        stopTracking()
    }

    func setQuery(_ value: String) {
        query = value
        currentIndex = 0
        reindex()
    }

    func nextMatch() {
        guard !hits.isEmpty else { return }
        currentIndex = (currentIndex + 1) % hits.count
        revealCurrent()
        UISelectionFeedbackGenerator().selectionChanged()
    }

    func previousMatch() {
        guard !hits.isEmpty else { return }
        currentIndex = (currentIndex - 1 + hits.count) % hits.count
        revealCurrent()
        UISelectionFeedbackGenerator().selectionChanged()
    }

    func reindex() {
        refreshMagnifierPlacement()
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isOpen else {
            hits = []
            return
        }
        guard !q.isEmpty else {
            hits = []
            currentIndex = 0
            return
        }
        let fresh = ScreenSearchIndexer.hits(query: q, ignoring: ignoreView)
        // Keep the current hit if it is still on screen; otherwise restart at the first.
        if currentIndex < hits.count {
            let current = hits[currentIndex]
            if let idx = fresh.firstIndex(where: { $0.view === current.view && $0.text == current.text }) {
                hits = fresh
                currentIndex = idx
            } else {
                hits = fresh
                currentIndex = 0
            }
        } else {
            hits = fresh
            currentIndex = 0
        }
        if !hits.isEmpty { revealCurrent(scroll: false) }
    }

    func revealCurrent(scroll: Bool = true) {
        guard hits.indices.contains(currentIndex) else { return }
        var hit = hits[currentIndex]
        if scroll, let view = hit.view {
            ScreenSearchIndexer.scrollToVisible(view)
            hit.rect = ScreenSearchIndexer.rect(of: view)
            hits[currentIndex] = hit
        }
    }

    func refreshMagnifierPlacement() {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return }
        let appWindows = scene.windows.filter { !($0 is ScreenSearchPassthroughWindow) && !$0.isHidden }
        let window = appWindows.first(where: { $0.isKeyWindow }) ?? appWindows.first
        let safeTop = window?.safeAreaInsets.top ?? 54
        chromeSafeTop = safeTop
        if let nav = ScreenSearchIndexer.topNavigationBar(in: window), !nav.isHidden, nav.alpha > 0.4, nav.frame.height > 1 {
            // Centered in the bar like the system bar buttons, one 44 pt button plus an 8 pt gap left of More.
            magnifierTop = nav.frame.minY + max(0, (nav.frame.height - 44) / 2)
            magnifierTrailing = 68
        } else {
            magnifierTop = safeTop + InlyHeaderLayout.rowTop + (InlyHeaderLayout.markHeight - 44) / 2
            magnifierTrailing = 16
        }
    }

    private func startTracking() {
        stopTracking()
        let link = CADisplayLink(target: DisplayLinkProxy(session: self), selector: #selector(DisplayLinkProxy.tick))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 8, maximum: 12, preferred: 10)
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    private func stopTracking() {
        displayLink?.invalidate()
        displayLink = nil
    }

    fileprivate func displayTick() {
        guard isOpen else { return }
        reindex()
    }

    private func applyKeyboardFrame(_ frame: CGRect?) {
        guard let frame else { return }
        let height = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first?.screen.bounds.height ?? 0
        keyboardHeight = max(0, height - frame.minY)
        if isOpen { reindex() }
    }

    private func beganEditing(_ object: Any?) {
        if let field = object as? UITextField {
            if isFindField(field) { return }
            lastTextByField[ObjectIdentifier(field)] = field.text ?? ""
        } else if let view = object as? UITextView {
            if isFindField(view) { return }
            lastTextByField[ObjectIdentifier(view)] = view.text ?? ""
        }
    }

    private func endedEditing(_ object: Any?) {
        if let field = object as? UITextField {
            lastTextByField.removeValue(forKey: ObjectIdentifier(field))
        } else if let view = object as? UITextView {
            lastTextByField.removeValue(forKey: ObjectIdentifier(view))
        }
        detector.reset()
    }

    private func textChanged(_ object: Any?) {
        if let field = object as? UITextField {
            if isFindField(field) { return }
            applyEdit(id: ObjectIdentifier(field), old: lastTextByField[ObjectIdentifier(field)] ?? "", new: field.text ?? "", composer: field)
            lastTextByField[ObjectIdentifier(field)] = field.text ?? ""
        } else if let view = object as? UITextView {
            if isFindField(view) { return }
            applyEdit(id: ObjectIdentifier(view), old: lastTextByField[ObjectIdentifier(view)] ?? "", new: view.text ?? "", composer: view)
            lastTextByField[ObjectIdentifier(view)] = view.text ?? ""
        }
    }

    private func applyEdit(id: ObjectIdentifier, old: String, new: String, composer: UIView) {
        if applyingUndo { return }
        let input = SpaceSearchInput(
            time: ProcessInfo.processInfo.systemUptime,
            key: SpaceSearchClassifier.key(from: old, to: new),
            isComposing: true,
            fieldIsEmpty: SpaceSearchClassifier.fieldWasEmpty(old)
        )
        let result = detector.handle(input)
        guard result.openSearch else { return }
        switch result.undo {
        case .none:
            break
        case .insertedSpaces, .periodShortcut:
            applyingUndo = true
            // Undo through UITextInput so the field's delegate hears it. SwiftUI's TextField
            // (a UITextView when it grows vertically) only updates its bound text from the
            // delegate. Setting .text directly left the two spaces in the chat draft (run 20261118-061422).
            if let input = composer as? (UIView & UITextInput),
               let all = input.textRange(from: input.beginningOfDocument, to: input.endOfDocument) {
                input.replace(all, withText: old)
            } else if let field = composer as? UITextField {
                field.text = old
                field.sendActions(for: .editingChanged)
            } else if let view = composer as? UITextView {
                view.text = old
                NotificationCenter.default.post(name: UITextView.textDidChangeNotification, object: view)
            }
            lastTextByField[id] = old
            applyingUndo = false
        }
        composer.resignFirstResponder()
        open(haptic: true)
    }

    private func isFindField(_ view: UIView) -> Bool {
        if view.accessibilityIdentifier == "inly.screenSearch.field" { return true }
        var walk: UIView? = view
        while let current = walk {
            if current is ScreenSearchPassthroughWindow { return true }
            walk = current.superview
        }
        return false
    }
}

/// CADisplayLink target that does not retain the session in a cycle through the run loop.
private final class DisplayLinkProxy: NSObject {
    weak var session: ScreenSearchSession?
    init(session: ScreenSearchSession) { self.session = session }
    @objc func tick() {
        // CADisplayLink was added to the main run loop.
        MainActor.assumeIsolated { session?.displayTick() }
    }
}

enum ScreenSearchIndexer {
    static func hits(query: String, ignoring ignore: UIView?) -> [ScreenSearchHit] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return [] }
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return [] }
        var collected: [ScreenSearchHit] = []
        var visited = Set<ObjectIdentifier>()
        for window in scene.windows where !window.isHidden && !(window is ScreenSearchPassthroughWindow) && !isKeyboardWindow(window) {
            walk(window, query: needle, ignoring: ignore, visited: &visited, into: &collected)
        }
        return dedup(collected)
    }

    static func rect(of view: UIView) -> CGRect {
        view.convert(view.bounds, to: nil)
    }

    static func scrollToVisible(_ view: UIView) {
        var current: UIView? = view
        let rectInView = view.bounds.insetBy(dx: -12, dy: -24)
        while let node = current {
            if let scroll = node as? UIScrollView {
                let rect = view.convert(rectInView, to: scroll)
                scroll.scrollRectToVisible(rect, animated: true)
            }
            current = node.superview
        }
    }

    static func topNavigationBar(in window: UIWindow?) -> UINavigationBar? {
        guard let window else { return nil }
        var found: UINavigationBar?
        func hunt(_ view: UIView) {
            if found != nil { return }
            if let bar = view as? UINavigationBar, !bar.isHidden, bar.alpha > 0.4, bar.bounds.height > 1 {
                found = bar
                return
            }
            for sub in view.subviews { hunt(sub) }
        }
        hunt(window)
        return found
    }

    private static func isKeyboardWindow(_ window: UIWindow) -> Bool {
        let name = NSStringFromClass(type(of: window))
        return name.contains("Keyboard") || name.contains("TextEffects") || name.contains("RemoteKeyboard")
    }

    private static let skipLabels: Set<String> = [
        "Close", "Back", "Dismiss", "Settings", "Profile", "About", "More",
        "Find on this screen", "Close find", "Previous match", "Next match", "Write a note"
    ]

    private static func walk(_ view: UIView, query: String, ignoring ignore: UIView?, visited: inout Set<ObjectIdentifier>, into hits: inout [ScreenSearchHit]) {
        let oid = ObjectIdentifier(view)
        if visited.contains(oid) { return }
        visited.insert(oid)
        if view === ignore { return }
        if view.isHidden || view.alpha < 0.04 { return }
        if view is UITabBar || view is UINavigationBar { return }
        if let text = extract(from: view), text.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil {
            hits.append(ScreenSearchHit(text: text, rect: rect(of: view), view: view))
        }
        // SwiftUI often exposes visible text as accessibility elements that are not UIViews.
        if let elements = view.accessibilityElements {
            for item in elements {
                if let child = item as? UIView {
                    walk(child, query: query, ignoring: ignore, visited: &visited, into: &hits)
                } else if let obj = item as? NSObject {
                    let label = obj.accessibilityLabel ?? (obj.accessibilityValue as? String) ?? obj.accessibilityAttributedLabel?.string ?? ""
                    if !label.isEmpty, !skipLabels.contains(label),
                       label.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil {
                        let frame = obj.accessibilityFrame
                        if !frame.isNull, !frame.isEmpty {
                            hits.append(ScreenSearchHit(text: label, rect: frame, view: view))
                        }
                    }
                }
            }
        }
        for sub in view.subviews {
            walk(sub, query: query, ignoring: ignore, visited: &visited, into: &hits)
        }
    }

    private static func extract(from view: UIView) -> String? {
        if let label = view as? UILabel, let text = label.text, !text.isEmpty { return text }
        if let field = view as? UITextField {
            let text = field.text ?? ""
            return text.isEmpty ? nil : text
        }
        if let tv = view as? UITextView {
            let text = tv.text ?? ""
            return text.isEmpty ? nil : text
        }
        if let button = view as? UIButton {
            let title = button.title(for: .normal) ?? button.currentTitle ?? ""
            if !title.isEmpty { return title }
        }
        if let layerText = firstCAText(in: view.layer), !layerText.isEmpty {
            return layerText
        }
        let candidates = [
            view.accessibilityLabel,
            view.accessibilityAttributedLabel?.string,
            view.accessibilityValue as? String,
            view.accessibilityAttributedValue?.string
        ].compactMap { $0 }.filter { !$0.isEmpty }
        for label in candidates {
            if skipLabels.contains(label) { return nil }
            return label
        }
        return nil
    }

    private static func firstCAText(in layer: CALayer) -> String? {
        if let text = layer as? CATextLayer {
            if let s = text.string as? String, !s.isEmpty { return s }
            if let a = text.string as? NSAttributedString, !a.string.isEmpty { return a.string }
        }
        for sub in layer.sublayers ?? [] {
            if let s = firstCAText(in: sub) { return s }
        }
        return nil
    }

    private static func dedup(_ hits: [ScreenSearchHit]) -> [ScreenSearchHit] {
        var kept: [ScreenSearchHit] = []
        for hit in hits {
            let overlap = kept.contains { existing in
                existing.text == hit.text && existing.rect.insetBy(dx: -8, dy: -8).intersects(hit.rect)
            }
            if !overlap { kept.append(hit) }
        }
        return kept
    }
}
