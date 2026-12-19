// Feed comments ("marks"), test copy. Ry, Dec 17 2026: comments open inside the Feed and sort like Reddit,
// and "Add a comment" above the main nav becomes "Make a Mark". Ry said yes to comments collapsed by
// default to the top 1 or 2 with "View more". Comments stay on the phone under complete file protection.
// Ry, Dec 17 2026, 9:23 PM: "our comments come from our community only". Marks are written in Inly's own app.
// Nothing is imported from outside. Nothing is imported from X or another outside source, and nothing is uploaded from here.

import SwiftUI

/// Where a mark came from. Only marks written in Inly's own app are accepted.
enum InlyFeedMarkOrigin: String, Codable {
    case inlyCommunity
    case outside
}

struct InlyFeedMark: Codable, Identifiable, Equatable {
    var id = UUID()
    var post: String
    var text: String
    var date: Date
    var score: Int = 0
    var origin: InlyFeedMarkOrigin = .inlyCommunity
    /// The mark this one replies to, for Reddit-style threads.
    var parent: UUID? = nil

    enum CodingKeys: String, CodingKey { case id, post, text, date, score, origin, parent }

    init(id: UUID = UUID(), post: String, text: String, date: Date, score: Int = 0,
         origin: InlyFeedMarkOrigin = .inlyCommunity, parent: UUID? = nil) {
        self.id = id; self.post = post; self.text = text; self.date = date
        self.score = score; self.origin = origin; self.parent = parent
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        post = try c.decode(String.self, forKey: .post)
        text = try c.decode(String.self, forKey: .text)
        date = try c.decode(Date.self, forKey: .date)
        score = try c.decodeIfPresent(Int.self, forKey: .score) ?? 0
        origin = try c.decodeIfPresent(InlyFeedMarkOrigin.self, forKey: .origin) ?? .inlyCommunity
        parent = try c.decodeIfPresent(UUID.self, forKey: .parent)
    }
}

@MainActor
@Observable
final class InlyFeedMarkStore {
    static let shared = InlyFeedMarkStore()

    private(set) var marks: [InlyFeedMark] = []
    /// The post a new mark goes to: the post whose comments the user last opened.
    var selectedPost: String?
    var expanded: Set<String> = []
    /// The mark a new mark replies to, if the user tapped Reply.
    var replyTo: UUID?

    static let collapsedCount = 2

    private var fileURL: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("inly-feed-marks.json")
    }

    init() { load() }

    /// Sorted like Reddit: top-level marks by highest score, newer first on ties, with each reply under the mark it answers.
    func marks(for post: String) -> [InlyFeedMark] {
        let mine = marks.filter { $0.post == post && $0.origin == .inlyCommunity }
        let ids = Set(mine.map(\.id))
        func rank(_ a: InlyFeedMark, _ b: InlyFeedMark) -> Bool {
            a.score != b.score ? a.score > b.score : a.date > b.date
        }
        var out: [InlyFeedMark] = []
        func place(_ mark: InlyFeedMark, depth: Int) {
            guard depth < 20 else { return }
            out.append(mark)
            for reply in mine.filter({ $0.parent == mark.id }).sorted(by: rank) { place(reply, depth: depth + 1) }
        }
        for top in mine.filter({ $0.parent == nil || !ids.contains($0.parent!) }).sorted(by: rank) { place(top, depth: 0) }
        return out
    }

    /// Tapping a post selects it for the next mark and opens or closes its comments inside the Feed.
    func openFromPost(_ post: String) {
        selectedPost = post
        if marks(for: post).count > InlyFeedMarkStore.collapsedCount {
            if expanded.contains(post) { expanded.remove(post) } else { expanded.insert(post) }
        }
    }

    func topLevelCount(for post: String) -> Int {
        marks(for: post).filter { $0.parent == nil }.count
    }

    /// Instant deletion: removes every mark (and reply) on a deleted post.
    @discardableResult
    func removeDeletedPost(_ post: String) -> Bool {
        let before = marks.count
        marks.removeAll { $0.post == post }
        let ids = Set(marks.map(\.id))
        pendingShare.removeAll { !ids.contains($0) }
        guard marks.count != before else { return false }
        save()
        return true
    }

    func add(text: String, to post: String, parent: UUID? = nil) {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        let parent = parent ?? replyTo
        replyTo = nil
        let mark = InlyFeedMark(post: post, text: clean, date: .now, origin: .inlyCommunity, parent: parent)
        marks.append(mark)
        // Kept on this phone in Inly's own app. Nothing sends it anywhere yet.
        if !pendingShare.contains(mark.id) { pendingShare.append(mark.id) }
        save()
    }

    /// Marks written on this phone in Inly's own app.
    private(set) var pendingShare: [UUID] = []

    /// Adds marks written in Inly's own app. Marks from any outside source are dropped.
    func receiveFromCommunity(_ incoming: [InlyFeedMark]) {
        let known = Set(marks.map(\.id))
        marks.append(contentsOf: incoming.filter { $0.origin == .inlyCommunity && !known.contains($0.id) })
        save()
    }

    private struct Saved: Codable {
        var marks: [InlyFeedMark]
        var pendingShare: [UUID]
    }

    private func load() {
        guard let fileURL, let data = try? Data(contentsOf: fileURL) else { return }
        if let saved = try? JSONDecoder().decode(Saved.self, from: data) {
            marks = saved.marks
            pendingShare = saved.pendingShare
        } else if let old = try? JSONDecoder().decode([InlyFeedMark].self, from: data) {
            // Marks saved by the earlier test copy were written in this app's composer.
            marks = old
        }
    }

    private func save() {
        guard let fileURL, let data = try? JSONEncoder().encode(Saved(marks: marks, pendingShare: pendingShare)) else { return }
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: fileURL, options: [.atomic, .completeFileProtection])
        InlyFileProtection.apply(to: fileURL, untilFirstAuth: false)
        InlyFileProtection.excludeFromBackup(fileURL)
    }
}

/// Comments shown inside the Feed, under the post. Collapsed: the top 2 and "View more".
struct InlyFeedMarkSection: View {
    let post: String
    var store = InlyFeedMarkStore.shared

    var body: some View {
        let all = store.marks(for: post)
        let open = store.expanded.contains(post)
        let visible = open ? all : Array(all.prefix(InlyFeedMarkStore.collapsedCount))
        if !all.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(visible) { mark in
                    VStack(alignment: .leading, spacing: 2) {
                        // Ry, Dec 18 2026, 2:51 AM: links smaller, under the text, in Inly Red.
                        InlyFeedPostText(text: mark.text, captionSize: 14, captionColor: Color.white, lineSpacing: 0)
                        Button {
                            store.replyTo = mark.id
                            store.selectedPost = post
                            HubV6FeedState.shared.typing = true
                        } label: {
                            Text(store.replyTo == mark.id ? "Replying" : "Reply")
                                .font(.inly(12, weight: .medium))
                                .foregroundStyle(Color.white.opacity(0.5))
                                .frame(minHeight: 28)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.leading, mark.parent == nil ? 0 : 16)
                }
                if all.count > InlyFeedMarkStore.collapsedCount {
                    Button {
                        withAnimation(.easeOut(duration: 0.2)) {
                            if open { store.expanded.remove(post) } else { store.expanded.insert(post) }
                            store.selectedPost = post
                        }
                    } label: {
                        Text(open ? "Collapse" : "View more")
                            .font(.inly(13, weight: .medium))
                            .foregroundStyle(Color.white.opacity(0.6))
                            .frame(minHeight: 32)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 2)
            .contentShape(Rectangle())
            .onTapGesture { store.selectedPost = post }
        }
    }
}
