// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Inly Admin search (271078): one Search entry in the bottom tab bar, the way Apple Music does it on iOS 26.
// A real Tab(role: .search): the system draws the magnifier circle beside the tab capsule and the field at the bottom.
// It replaces the floating find bar and the magnifier next to the "..." menu. Nothing leaves this iPhone. Admin-only.

#if !INLY_ADMIN
#error("InlyAdmin/ code is admin-only: it must be built by the InlyAdmin target with INLY_ADMIN defined.")
#endif

import SwiftUI
import UIKit

/// What the Admin TabView selects: one of the hub tabs, or Search.
enum AdminTabID: Hashable {
    case hub(HubTab)
    case search
}

@MainActor
@Observable
final class AdminSearchTab {
    static let shared = AdminSearchTab()

    /// True while the Search tab is the selected tab. Only a person's own tab tap, Done, or a picked result clears it.
    var isOpen = false
    var query = ""
    /// The text that was on the screen the person came from, taken before the Search tab replaced it.
    private(set) var items: [ScreenSearchHit] = []

    /// Bumped on every open/close so a slow screen read can't land in a newer search.
    private var generation = 0
    /// True while the screen's pixels are still being read, so "No matches" isn't claimed early.
    private(set) var reading = false

    func open() {
        guard !isOpen else { return }
        items = ScreenSearchIndexer.snapshot()
        query = ""
        isOpen = true
        readScreen()
        ScreenSearchSession.shared.trace("search tab open items=\(items.count)")
    }

    /// For the sheet case (the Admin control room covers the tab bar): take the snapshot, then show the search screen.
    func prepareForSheet() {
        items = ScreenSearchIndexer.snapshot()
        query = ""
        readScreen()
        ScreenSearchSession.shared.trace("search sheet prepared items=\(items.count)")
    }

    /// SwiftUI draws its Text without exposing it to UIKit, so also read what is drawn (Vision, off the main thread).
    private func readScreen() {
        generation += 1
        let mine = generation
        let frames = ScreenSearchOCR.capture()
        guard !frames.isEmpty else { reading = false; return }
        reading = true
        Task { [weak self] in
            let lines = await ScreenSearchOCR.recognize(frames)
            guard let self, self.generation == mine else { return }
            self.merge(lines, frames: frames)
            self.reading = false
        }
    }

    private func merge(_ lines: [ScreenSearchOCRLine], frames: [ScreenSearchFrame]) {
        func norm(_ s: String) -> String { s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }
        var known = items.map { norm($0.text) }
        let scroll = frames.compactMap(\.scroll).first
        var added = 0
        for line in lines {
            let n = norm(line.text)
            if known.contains(where: { $0 == n || $0.contains(n) }) { continue }
            var hit = ScreenSearchHit(text: line.text, rect: line.rect, view: nil)
            hit.scrollOffsetY = line.scrollOffsetY
            hit.scroll = scroll
            items.append(hit)
            known.append(n)
            added += 1
        }
        ScreenSearchSession.shared.trace("search read screen: \(lines.count) lines, \(added) new, items=\(items.count)")
    }

    func close(_ why: String) {
        ScreenSearchSession.shared.trace("search tab close: \(why)")
        generation += 1
        reading = false
        isOpen = false
        query = ""
        items = []
    }

    var results: [ScreenSearchHit] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return [] }
        return items
            .filter { $0.text.range(of: q, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
            .sorted { ($0.rect.minY + ($0.scrollOffsetY ?? 0), $0.rect.minX) < ($1.rect.minY + ($1.scrollOffsetY ?? 0), $1.rect.minX) }
    }
}

/// Installs the space-bar hook (double space in a field opens Search). No window, no floating controls.
struct AdminSearchHost: ViewModifier {
    func body(content: Content) -> some View {
        content.onAppear { ScreenSearchSession.shared.hookIfNeeded() }
    }
}

/// The search screen: the system search field at the bottom, focused with the keyboard up, results above it.
struct AdminSearchScreen: View {
    @Bindable private var search = AdminSearchTab.shared
    @FocusState private var focused: Bool
    @Environment(\.dismissSearch) private var dismissSearch
    /// Set when the screen is shown in a sheet over the control room (it has no tab bar there). In the tab, the
    /// TabView owns the system search field (bottom of the screen, like Apple Music) and this shows only the results.
    var onDone: (() -> Void)?
    /// False in the tab: InlyTabShell puts .searchable on the TabView so iOS draws the field at the bottom.
    var ownsField: Bool = true

    var body: some View {
        NavigationStack {
            ZStack {
                AdminTheme.bg.ignoresSafeArea()
                let results = search.results
                if results.isEmpty {
                    if !search.query.trimmingCharacters(in: .whitespaces).isEmpty {
                        Text(search.reading ? "Reading the screen…" : "No matches")
                            .font(AdminTheme.text(15))
                            .foregroundStyle(AdminTheme.muted)
                    }
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(results) { hit in
                                Button {
                                    pick(hit)
                                } label: {
                                    Text(hit.text)
                                        .font(AdminTheme.text(16))
                                        .foregroundStyle(AdminTheme.fg)
                                        .multilineTextAlignment(.leading)
                                        .lineLimit(3)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .padding(.vertical, 12)
                                        .padding(.horizontal, 20)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("inly.search.result")
                                Divider().overlay(AdminTheme.lineHot.opacity(0.18))
                            }
                        }
                    }
                    .scrollDismissesKeyboard(.never)
                }
            }
            .navigationTitle("Search")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(AdminTheme.bg, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                if !ownsField {
                    // In the tab, pin the system field to the bottom bar every time (like Apple Music), not only the second time.
                    DefaultToolbarItem(kind: .search, placement: .bottomBar)
                }
                if let onDone {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Done") { onDone() }
                            .font(AdminTheme.text(15, weight: .medium))
                    }
                }
            }
            .modifier(OwnField(enabled: ownsField, text: $search.query, focused: $focused))
        }
        .tint(AdminTheme.lineHot)
        .onDisappear {
            // Leaving the Search tab ends the system search too, or the next tab (LUV) shows the field at its top.
            if !ownsField { dismissSearch() }
        }
        .task {
            guard ownsField else { return }
            // The field takes focus as the screen appears, and again for the first moments while the tab switch
            // and the keyboard settle, so a late system focus change can't leave it without the keyboard.
            for delay in [0.15, 0.5, 1.0, 1.8] {
                try? await Task.sleep(for: .seconds(delay))
                if !focused { focused = true; ScreenSearchSession.shared.trace("search field refocused at +\(delay)") }
            }
        }
    }

    private func pick(_ hit: ScreenSearchHit) {
        let view = hit.view
        let scroll = hit.scroll, offsetY = hit.scrollOffsetY
        if let onDone { onDone() } else { search.close("picked result") }
        // The screen it came from is back; scroll to the text if that view is still alive.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            if let view, view.window != nil { ScreenSearchIndexer.scrollToVisible(view) }
            else if let scroll, let offsetY, scroll.window != nil {
                scroll.setContentOffset(CGPoint(x: scroll.contentOffset.x, y: offsetY), animated: true)
            }
        }
    }
}

private struct OwnField: ViewModifier {
    var enabled: Bool
    var text: Binding<String>
    var focused: FocusState<Bool>.Binding
    @ViewBuilder
    func body(content: Content) -> some View {
        if enabled {
            content
                .searchable(text: text, prompt: "Find on this screen")
                .searchFocused(focused)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
        } else {
            content
        }
    }
}
