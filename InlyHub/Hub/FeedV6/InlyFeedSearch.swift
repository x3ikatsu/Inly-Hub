// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
//
// Feed search (Ry, Dec 17 2026): an iOS search field above the "Make a Mark" bar. It searches the Feed posts
// and marks, journal entries and chat history, Settings, files saved by this app, search history, and shows
// phone storage, battery level and whether the iPhone has a gyroscope.
// Files outside this app's own storage can't be read by an iPhone app, so only the app's files are searched.
// Public Hub only. Inly Admin never compiles this file.

#if !INLY_ADMIN
import CoreMotion
import SwiftData
import SwiftUI
import UIKit

struct InlyFeedSearchResult: Identifiable {
    let id = UUID()
    var section: String
    var title: String
    var detail: String
    var symbol: String
    /// The Feed post this result shows, if any, so a deleted post leaves Search that second.
    var postID: String? = nil
}

@MainActor
@Observable
final class InlyFeedSearchHistory {
    static let shared = InlyFeedSearchHistory()
    private(set) var items: [String] = []

    private var fileURL: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("inly-feed-search-history.json")
    }

    private init() {
        if let fileURL, let data = try? Data(contentsOf: fileURL),
           let saved = try? JSONDecoder().decode([String].self, from: data) {
            items = saved
        }
    }

    func add(_ raw: String) {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        items.removeAll { $0.caseInsensitiveCompare(text) == .orderedSame }
        items.insert(text, at: 0)
        if items.count > 30 { items = Array(items.prefix(30)) }
        save()
    }

    func remove(_ text: String) {
        items.removeAll { $0 == text }
        save()
    }

    private func save() {
        guard let fileURL, let data = try? JSONEncoder().encode(items) else { return }
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: fileURL, options: [.atomic, .completeFileProtection])
        InlyFileProtection.apply(to: fileURL, untilFirstAuth: false)
        InlyFileProtection.excludeFromBackup(fileURL)
    }
}

enum InlyFeedSearchIndex {
    static let settings = ["Privacy", "Storage", "Security", "Privacy Policy", "Acknowledgements",
                           "What Inly SI remembers", "Future Self", "What Left Your Phone", "Places",
                           "For You", "Voice", "Lessons", "Access Log", "Diagnostics", "Music", "Hold Menus"]

    static func matches(_ query: String, _ parts: [String]) -> Bool {
        parts.contains { $0.localizedCaseInsensitiveContains(query) }
    }

    static func appFiles() -> [URL] {
        let fm = FileManager.default
        let roots = [fm.urls(for: .documentDirectory, in: .userDomainMask).first,
                     fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first].compactMap { $0 }
        var files: [URL] = []
        for root in roots {
            guard let e = fm.enumerator(at: root, includingPropertiesForKeys: [.isRegularFileKey],
                                        options: [.skipsHiddenFiles]) else { continue }
            for case let url as URL in e {
                if (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true {
                    files.append(url)
                }
                if files.count >= 500 { return files }
            }
        }
        return files
    }

    static func storage() -> String {
        let url = URL(fileURLWithPath: NSHomeDirectory())
        let values = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey])
        guard let free = values?.volumeAvailableCapacityForImportantUsage, let total = values?.volumeTotalCapacity else {
            return "Storage information isn't available"
        }
        let f = ByteCountFormatter.string(fromByteCount: free, countStyle: .file)
        let t = ByteCountFormatter.string(fromByteCount: Int64(total), countStyle: .file)
        return "\(f) available of \(t)"
    }

    static func battery() -> String {
        UIDevice.current.isBatteryMonitoringEnabled = true
        let level = UIDevice.current.batteryLevel
        guard level >= 0 else { return "Battery level isn't available" }
        return "\(Int((level * 100).rounded()))%"
    }

    static func gyroscope() -> String {
        #if canImport(CoreMotion) && os(iOS)
        return CMMotionManager().isGyroAvailable ? "Gyroscope available" : "No gyroscope on this iPhone"
        #else
        return "Gyroscope isn't available"
        #endif
    }
}

/// Results and search history, shown in the Feed just above the search field.
struct InlyFeedSearchResults: View {
    @Binding var query: String
    var focused: Bool
    @Query(sort: \JournalEntry.date, order: .reverse) private var journal: [JournalEntry]
    @Query(sort: \ChatSession.lastAt, order: .reverse) private var chats: [ChatSession]
    var history = InlyFeedSearchHistory.shared
    var marks = InlyFeedMarkStore.shared
    // Ry, Dec 18 2026, 8:16 AM ET: searching in Feed acts like Google Search (links, images, related results).
    var web = InlyFeedWebSearch.shared
    @State private var tab: InlyFeedSearchTab = .all
    /// Text the user explicitly submitted (keyboard Search / Return). Nil until they submit.
    @Binding var submittedQuery: String?
    @State private var webSubmitToken = 0
    @Environment(\.openURL) private var openURL

    private var trimmed: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var results: [InlyFeedSearchResult] {
        let q = trimmed
        guard !q.isEmpty else { return [] }
        var out: [InlyFeedSearchResult] = []

        if let w = DailyStore.shared.word(on: .now),
           InlyFeedSearchIndex.matches(q, ["Word of the Day", w.word, w.definition]) {
            out.append(.init(section: "Feed", title: w.word, detail: "Word of the Day: \(w.definition)", symbol: "text.book.closed"))
        }
        if let p = DailyStore.shared.person(on: .now),
           InlyFeedSearchIndex.matches(q, ["Person of the Day", p.name, p.who, p.story]) {
            out.append(.init(section: "Feed", title: p.name, detail: "Person of the Day: \(p.who)", symbol: "person"))
        }
        // The user's own Feed posts (Ry, Dec 18 2026, 8:20 AM: a deleted post leaves Search that second).
        let deleted = InlyFeedDeletedPostIndex.shared.deletedPostIDs
        for post in InlyFeedVideoPostStore.shared.posts where !deleted.contains(post.id.uuidString)
            && !post.text.isEmpty && post.text.localizedCaseInsensitiveContains(q) {
            out.append(.init(section: "Feed", title: post.text,
                             detail: post.videoFile != nil ? "Your video post" : "Your Feed post",
                             symbol: post.videoFile != nil ? "play.rectangle" : "text.bubble",
                             postID: post.id.uuidString))
        }
        for mark in marks.marks where mark.origin == .inlyCommunity && mark.text.localizedCaseInsensitiveContains(q) {
            out.append(.init(section: "Marks", title: mark.text,
                             detail: mark.post == "person" ? "Mark on Person of the Day" : "Mark on Word of the Day",
                             symbol: "text.bubble"))
        }
        for entry in journal where entry.text.localizedCaseInsensitiveContains(q) {
            out.append(.init(section: "Journal", title: entry.text,
                             detail: entry.date.formatted(date: .abbreviated, time: .shortened), symbol: "book"))
        }
        for chat in chats where InlyFeedSearchIndex.matches(q, [chat.title, chat.summary]) {
            out.append(.init(section: "History", title: chat.title.isEmpty ? "Chat" : chat.title,
                             detail: chat.lastAt.formatted(date: .abbreviated, time: .shortened), symbol: "clock"))
        }
        for entry in InlyMindHistory.shared.entries where entry.text.localizedCaseInsensitiveContains(q) {
            out.append(.init(section: "Mind History", title: entry.text,
                             detail: entry.sentAt.formatted(date: .abbreviated, time: .shortened), symbol: "sparkles"))
        }
        for name in InlyFeedSearchIndex.settings where name.localizedCaseInsensitiveContains(q) {
            out.append(.init(section: "Settings", title: name, detail: "Settings", symbol: "gearshape"))
        }
        for file in InlyFeedSearchIndex.appFiles() where file.lastPathComponent.localizedCaseInsensitiveContains(q) {
            out.append(.init(section: "Files", title: file.lastPathComponent,
                             detail: file.deletingLastPathComponent().lastPathComponent, symbol: "doc"))
        }
        for past in history.items where past.localizedCaseInsensitiveContains(q) && past.caseInsensitiveCompare(q) != .orderedSame {
            out.append(.init(section: "Search History", title: past, detail: "Earlier search", symbol: "magnifyingglass"))
        }
        if InlyFeedSearchIndex.matches(q, ["storage", "phone storage", "space"]) {
            out.append(.init(section: "iPhone", title: "Storage", detail: InlyFeedSearchIndex.storage(), symbol: "internaldrive"))
        }
        if InlyFeedSearchIndex.matches(q, ["battery", "battery level", "charge"]) {
            out.append(.init(section: "iPhone", title: "Battery", detail: InlyFeedSearchIndex.battery(), symbol: "battery.100"))
        }
        if InlyFeedSearchIndex.matches(q, ["gyro", "gyroscope", "motion"]) {
            out.append(.init(section: "iPhone", title: "Gyroscope", detail: InlyFeedSearchIndex.gyroscope(), symbol: "gyroscope"))
        }
        return out
    }

    var body: some View {
        if !trimmed.isEmpty {
            let found = results
            VStack(alignment: .leading, spacing: 6) {
                InlyFeedSearchTabs(selection: $tab)
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        switch tab {
                        case .all:
                            tapSearchPrompt
                            webSummary
                            linkList(limit: 3)
                            imageStrip
                            feedRows(found, showEmpty: webLinks.isEmpty && webImages.isEmpty)
                        case .links:
                            tapSearchPrompt
                            linkList(limit: nil)
                        case .images:
                            tapSearchPrompt
                            imageGrid
                        case .feed:
                            feedRows(found, showEmpty: true)
                        }
                    }
                    .padding(.horizontal, 18)
                }
                .frame(maxHeight: 300)
                .scrollDismissesKeyboard(.interactively)
            }
            // Tap-to-search only (Ry, Dec 18 2026, 8:21 AM ET): local Feed results filter live while typing,
            // but the outbound web + image lookup through Zoey runs ONLY after the user taps Search / Return.
            .task(id: webSubmitToken) {
                guard webSubmitToken > 0,
                      let q = InlyFeedWebSearchGate.outboundQuery(submittedQuery: submittedQuery, currentText: trimmed)
                else { return }
                await web.searchWeb(q)
            }
            .onChange(of: submittedQuery) { _, _ in webSubmitToken += 1 }
            .onChange(of: trimmed) { _, newValue in
                // Editing after a submit hides the old web results; nothing is sent until the next submit.
                if InlyFeedWebSearchGate.outboundQuery(submittedQuery: submittedQuery, currentText: newValue) == nil,
                   newValue.isEmpty || submittedQuery != nil {
                    web.clear()
                }
            }
        } else if focused && !history.items.isEmpty {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    Text("Search History")
                        .font(.inly(13, weight: .semibold))
                        .foregroundStyle(Color.white)
                        .padding(.vertical, 6)
                    ForEach(history.items, id: \.self) { past in
                        HStack {
                            Button { query = past } label: {
                                row(symbol: "clock.arrow.circlepath", title: past, detail: "")
                            }
                            .buttonStyle(.plain)
                            Button { history.remove(past) } label: {
                                Image(systemName: "xmark")
                                    .font(.inly(12, weight: .semibold))
                                    .foregroundStyle(Color.white)
                                    .frame(width: 32, height: 32)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Remove \(past) from search history")
                        }
                    }
                }
                .padding(.horizontal, 18)
            }
            .frame(maxHeight: 220)
        }
    }

    // MARK: Web results (vetted by ISS, distilled by Mind, delivered by Zoey)

    /// True only when the current text was explicitly submitted and its web lookup finished.
    private var webSubmitted: Bool {
        InlyFeedWebSearchGate.outboundQuery(submittedQuery: submittedQuery, currentText: trimmed) != nil
    }
    private var webAwaitingSubmit: Bool {
        InlyFeedWebSearchGate.awaitingExplicitSearch(submittedQuery: submittedQuery, currentText: trimmed)
    }
    private var webIsCurrent: Bool { webSubmitted && web.lastQuery == trimmed && !web.isSearching }
    private var webLinks: [InlyFeedWebLinkItem] { webIsCurrent ? web.links : [] }
    private var webImages: [InlyFeedWebImageItem] { webIsCurrent ? web.images : [] }

    /// Subtle prompt shown while the user has typed but not tapped Search.
    @ViewBuilder
    private var tapSearchPrompt: some View {
        if webAwaitingSubmit {
            Text("Tap Search to browse web links & images")
                .font(.inly(13))
                .foregroundStyle(Color.white.opacity(0.7))
                .padding(.vertical, 8)
                .accessibilityLabel("Tap Search to browse web links and images")
        }
    }

    @ViewBuilder
    private var webSummary: some View {
        if webIsCurrent, let summary = web.result?.answer.summary, !summary.isEmpty {
            Text(InlyFeedWebBrowse.shortSnippet(summary, limit: 280))
                .font(.inly(14))
                .foregroundStyle(Color.white)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, 8)
        }
    }

    @ViewBuilder
    private func linkList(limit: Int?) -> some View {
        let links = limit.map { Array(webLinks.prefix($0)) } ?? webLinks
        if webAwaitingSubmit {
            EmptyView()
        } else if !webIsCurrent {
            statusText(web.isSearching ? "Searching the web…" : "")
        } else if links.isEmpty {
            if limit == nil || tab == .links {
                statusText("No web links for “\(trimmed)” right now.")
            }
        } else {
            ForEach(links) { link in
                Button {
                    history.add(trimmed)
                    // Firewall-validated tap-to-open: only https links the egress policy allows.
                    openURL.callFirewallChecked(link.url)
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(link.domain)
                            .font(.inly(12))
                            .foregroundStyle(Color.white.opacity(0.75))
                            .lineLimit(1)
                        Text(link.title)
                            .font(.inly(16, weight: .medium))
                            .foregroundStyle(Color.white)
                            .lineLimit(2)
                        if !link.snippet.isEmpty {
                            Text(link.snippet)
                                .font(.inly(13))
                                .foregroundStyle(Color.white.opacity(0.85))
                                .lineLimit(2)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 8)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(link.title), \(link.domain)")
                .accessibilityHint("Opens the link")
            }
        }
    }

    @ViewBuilder
    private var imageStrip: some View {
        if !webImages.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(webImages.prefix(8)) { image in
                        InlyFeedWebImageCard(item: image, side: 96) { openImage(image) }
                    }
                }
            }
            .padding(.vertical, 6)
        }
    }

    @ViewBuilder
    private var imageGrid: some View {
        if webAwaitingSubmit {
            EmptyView()
        } else if !webIsCurrent {
            statusText(web.isSearching ? "Searching the web…" : "")
        } else if webImages.isEmpty {
            // Graceful fallback: offline, refused, or no image results. No counts are shown.
            statusText("No images for “\(trimmed)” right now.")
        } else {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8),
                                GridItem(.flexible(), spacing: 8)], spacing: 8) {
                ForEach(webImages) { image in
                    InlyFeedWebImageCard(item: image, side: nil) { openImage(image) }
                }
            }
            .padding(.vertical, 6)
        }
    }

    private func openImage(_ image: InlyFeedWebImageItem) {
        let target = image.pageURL ?? image.imageURL
        guard InlyFeedWebBrowse.isVettedHTTPS(target) else { return }
        openURL.callFirewallChecked(target)
    }

    @ViewBuilder
    private func feedRows(_ found: [InlyFeedSearchResult], showEmpty: Bool) -> some View {
        if found.isEmpty {
            if showEmpty && (tab == .feed || webIsCurrent) {
                statusText("No results for “\(trimmed)”")
            }
        }
        ForEach(found.prefix(60)) { result in
            row(symbol: result.symbol, title: result.title, detail: "\(result.section) · \(result.detail)")
        }
    }

    @ViewBuilder
    private func statusText(_ text: String) -> some View {
        if !text.isEmpty {
            Text(text)
                .font(.inly(15))
                .foregroundStyle(Color.white)
                .padding(.vertical, 10)
        }
    }

    private func row(symbol: String, title: String, detail: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.inly(15))
                .foregroundStyle(Color.white)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.inly(15)).foregroundStyle(Color.white).lineLimit(2)
                if !detail.isEmpty {
                    Text(detail).font(.inly(12)).foregroundStyle(Color.white).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 7)
        .contentShape(Rectangle())
    }
}

/// The search field itself, directly above the "Make a Mark" bar.
struct InlyFeedSearchBar: View {
    @Binding var query: String
    @FocusState.Binding var focused: Bool
    /// Called only when the user explicitly taps the keyboard Search button / Return.
    var onSearch: () -> Void = {}
    var history = InlyFeedSearchHistory.shared

    var body: some View {
        HStack(spacing: 6) {
            // Ry, Dec 18 2026, 3:25 AM: "my search doesn't look like apples": crisp light white icon and label.
            Image(systemName: "magnifyingglass")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.86))
            TextField("", text: $query, prompt: Text("Search").font(.inly(14, weight: .medium)).foregroundStyle(Color.white.opacity(0.86)))
                .focused($focused)
                .font(.inly(14))
                // Ry, Dec 18 2026, 12:30 AM: "that search bar isn't what i sent in the chat".
                // Match the small, centered iPhone Home Screen "Search" pill he circled:
                // sized to the word "Search" while empty, and wider only while typing.
                .frame(width: query.isEmpty && !focused ? nil : 180)
                .fixedSize(horizontal: query.isEmpty && !focused, vertical: false)
                .foregroundStyle(Color.white)
                .tint(Color.hubInlyRed)
                .submitLabel(.search)
                .autocorrectionDisabled()
                .onSubmit {
                    history.add(query)
                    onSearch()
                }
            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.inly(15))
                        .foregroundStyle(Color.white)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            }
        }
        // Ry, Dec 18 2026, 1:09 AM: the two tabs above the main nav, smaller.
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .frame(height: 32)
        .fixedSize(horizontal: true, vertical: false)
        // Clear native liquid glass with no dark tint, plus a subtle luminous hairline rim on the top and bottom edges.
        .glassEffect(.regular.interactive(), in: Capsule())
        .overlay {
            Capsule().strokeBorder(
                LinearGradient(colors: [Color.white.opacity(0.32), Color.white.opacity(0.10), Color.white.opacity(0.22)],
                               startPoint: .top, endPoint: .bottom),
                lineWidth: 0.75
            )
            .allowsHitTesting(false)
        }
        .frame(maxWidth: .infinity, alignment: .center)
        .padding(.horizontal, 10)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Search")
    }
}

/// Search results, search field and nothing else; placed above the "Make a Mark" bar.
struct InlyFeedSearch: View {
    @State private var query = ""
    @FocusState private var focused: Bool
    /// Set only by an explicit Search submit; cleared when the field is cleared.
    @State private var submittedQuery: String?

    var body: some View {
        VStack(spacing: 6) {
            InlyFeedSearchResults(query: $query, focused: focused, submittedQuery: $submittedQuery)
            InlyFeedSearchBar(query: $query, focused: $focused) {
                let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
                submittedQuery = q.isEmpty ? nil : q
            }
        }
        .onChange(of: query) { _, newValue in
            if newValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { submittedQuery = nil }
        }
        // Ry, Dec 18 2026, 1:09 AM: closer to the "Make a Mark" bar (was 6).
        .padding(.bottom, 2)
    }
}
// MARK: - Web results through the WebPipe (WebPipe everywhere, Dec 18 2026)

/// Feed search result tabs. Ry, Dec 18 2026, 8:16 AM ET: searching in Feed acts like Google Search.
enum InlyFeedSearchTab: String, CaseIterable, Identifiable {
    case all = "All"
    case links = "Links"
    case images = "Images"
    case feed = "Feed"
    var id: String { rawValue }
}

/// Feed search's web results. Web lookups go only through Zoey (Zoey <-> Mind <-> ISS <-> Firewall <-> (Web));
/// this type holds no transport and never opens a connection itself. Results are untrusted external data
/// that ISS already vetted and Mind distilled; every URL is re-checked by the Firewall policy before display.
@MainActor
@Observable
final class InlyFeedWebSearch {
    static let shared = InlyFeedWebSearch()
    private(set) var lastQuery = ""
    private(set) var result: ZoeySearchResult?
    private(set) var isSearching = false
    private var generation = 0

    var links: [InlyFeedWebLinkItem] { result.map(InlyFeedWebBrowse.links(from:)) ?? [] }
    var images: [InlyFeedWebImageItem] { result.map(InlyFeedWebBrowse.images(from:)) ?? [] }

    /// Runs one web search through the pipe. A refused, offline or failed lookup leaves the result nil,
    /// and the tabs show a plain "none right now" line (no counts).
    func searchWeb(_ query: String) async {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { clear(); return }
        if q == lastQuery, !isSearching { return }
        generation += 1
        let mine = generation
        isSearching = true
        let answer = await InlyHubZoeyWebQueries.search(q, maxFacts: 5)
        guard mine == generation else { return }
        lastQuery = q
        result = answer
        isSearching = false
    }

    func clear() { generation += 1; result = nil; lastQuery = ""; isSearching = false }
}

/// Liquid glass tab row: All, Links, Images, Feed. Selected tab is a brighter glass capsule; text stays white.
struct InlyFeedSearchTabs: View {
    @Binding var selection: InlyFeedSearchTab
    @Namespace private var glass

    var body: some View {
        GlassEffectContainer(spacing: 6) {
            HStack(spacing: 6) {
                ForEach(InlyFeedSearchTab.allCases) { tab in
                    Button {
                        withAnimation(.snappy(duration: 0.25)) { selection = tab }
                    } label: {
                        Text(tab.rawValue)
                            .font(.inly(13, weight: selection == tab ? .semibold : .medium))
                            .foregroundStyle(Color.white.opacity(selection == tab ? 1 : 0.78))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .glassEffect(selection == tab ? .regular.interactive() : .clear.interactive(), in: Capsule())
                            .glassEffectID(tab.rawValue, in: glass)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selection == tab ? .isSelected : [])
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .center)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Search results tabs")
    }
}

/// One image result card. The image bytes come only through the Firewall-gated loader; while loading or on
/// failure the card shows a neutral glass tile with the source domain (never a fake image or count).
struct InlyFeedWebImageCard: View {
    let item: InlyFeedWebImageItem
    var side: CGFloat?
    var onOpen: () -> Void
    @State private var image: UIImage?
    @State private var failed = false

    var body: some View {
        Button(action: onOpen) {
            ZStack {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                } else {
                    VStack(spacing: 4) {
                        Image(systemName: failed ? "photo" : "photo.badge.arrow.down")
                            .font(.inly(18))
                        Text(item.domain)
                            .font(.inly(10))
                            .lineLimit(1)
                    }
                    .foregroundStyle(Color.white.opacity(0.8))
                    .padding(6)
                }
            }
            .frame(width: side, height: side)
            .frame(maxWidth: side == nil ? .infinity : nil)
            .aspectRatio(1, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Image from \(item.domain)")
        .task(id: item.id) {
            guard image == nil else { return }
            guard let data = await InlyFeedWebImageLoader.fetch(item.imageURL), let ui = UIImage(data: data) else {
                failed = true
                return
            }
            image = ui
        }
    }
}
#endif
