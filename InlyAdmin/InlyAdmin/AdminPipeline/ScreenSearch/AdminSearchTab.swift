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

    func open() {
        guard !isOpen else { return }
        items = ScreenSearchIndexer.snapshot()
        query = ""
        isOpen = true
        ScreenSearchSession.shared.trace("search tab open items=\(items.count)")
    }

    /// For the sheet case (the Admin control room covers the tab bar): take the snapshot, then show the search screen.
    func prepareForSheet() {
        items = ScreenSearchIndexer.snapshot()
        query = ""
        ScreenSearchSession.shared.trace("search sheet prepared items=\(items.count)")
    }

    func close(_ why: String) {
        ScreenSearchSession.shared.trace("search tab close: \(why)")
        isOpen = false
        query = ""
        items = []
    }

    var results: [ScreenSearchHit] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return [] }
        return items
            .filter { $0.text.range(of: q, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
            .sorted { ($0.rect.minY, $0.rect.minX) < ($1.rect.minY, $1.rect.minX) }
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
                        Text("No matches")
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
        if let onDone { onDone() } else { search.close("picked result") }
        // The screen it came from is back; scroll to the text if that view is still alive.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            if let view, view.window != nil { ScreenSearchIndexer.scrollToVisible(view) }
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
