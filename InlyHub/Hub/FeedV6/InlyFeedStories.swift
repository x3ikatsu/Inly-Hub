// Feed stories, test copy. Ry, Dec 18 2026, 2:57 AM, about the empty space at the top of the Feed sheet,
// directly below the drag grabber and above the first post: "that's where instagram like stories is going".
// 2:58 AM: "build".
// A horizontal row of round story circles in that space: "Your story" first with an Inly Red #690008 + badge,
// then other stories with an Inly Red ring while unseen and a soft white ring once seen. Tapping a story opens a
// full-screen viewer with progress segments, the author and time, tap left or right to step, swipe down or X to
// close. Stories stay on this phone only. Public Hub only.

#if !INLY_ADMIN
import SwiftUI
import PhotosUI
import UIKit

// MARK: - Where the stories row lives

private struct InlyInsideFeedSheetKey: EnvironmentKey {
    static let defaultValue = false
}

private struct InlyFeedActionRevealKey: EnvironmentKey {
    static let defaultValue: CGFloat = 1
}

extension EnvironmentValues {
    /// Ry, Dec 18 2026, 3:59 AM: Feed post action buttons fade out as the Feed window scales small (0 hidden, 1 shown).
    var inlyFeedActionReveal: CGFloat {
        get { self[InlyFeedActionRevealKey.self] }
        set { self[InlyFeedActionRevealKey.self] = newValue }
    }
    /// True only for the content drawn inside the Feed sheet, so the stories row never shows on Home,
    /// which uses the same HomeFeed.
    var inlyInsideFeedSheet: Bool {
        get { self[InlyInsideFeedSheetKey.self] }
        set { self[InlyInsideFeedSheetKey.self] = newValue }
    }
}

// MARK: - Model

struct InlyFeedStory: Identifiable, Codable, Equatable {
    enum Kind: String, Codable { case photo, text }

    var id = UUID()
    var author: String
    /// Short label under the circle.
    var shortName: String
    var date: Date
    var kind: Kind
    /// Text of a text story, or the caption on a photo story.
    var text: String
    /// File name of a photo kept in the app's own Feed stories folder on this phone.
    var photoFile: String?
    /// The user's own story.
    var mine = false
    var seen = false
    /// DEBUG screenshot samples only: which drawn sample picture to show.
    var sampleArt: Int? = nil
    /// Encrypted capture file ID this story was posted from (Feed Camera), if any.
    var captureFileID: String? = nil
}

@MainActor
@Observable
final class InlyFeedStoryStore {
    static let shared = InlyFeedStoryStore()

    private(set) var stories: [InlyFeedStory] = []
    /// The story open in the full-screen viewer, if any.
    var viewing: UUID?
    /// Set by the DEBUG screenshot hook only; those stories are never saved.
    private(set) var screenshotOnly = false

    private var folder: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("InlyFeedStories", isDirectory: true)
    }
    private var indexURL: URL? { folder?.appendingPathComponent("stories.json") }

    /// Inly Security, Dec 18 2026: the stories folder stays out of iCloud/computer backups, next to its
    /// Complete file protection. Best effort and silent.
    private func excludeFolderFromBackup(_ folder: URL) {
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var dir = folder
        try? dir.setResourceValues(values)
    }
    /// Stories last 24 hours, like Instagram.
    static let lifetime: TimeInterval = 24 * 60 * 60

    init() {
        // Stories saved before this change: take the existing folder out of backups on launch too.
        if let folder, FileManager.default.fileExists(atPath: folder.path) { excludeFolderFromBackup(folder) }
        load()
    }

    /// Other people's stories, unseen first, then newest first.
    var others: [InlyFeedStory] {
        stories.filter { !$0.mine }.sorted {
            if $0.seen != $1.seen { return !$0.seen }
            return $0.date > $1.date
        }
    }

    var mine: [InlyFeedStory] {
        stories.filter(\.mine).sorted { $0.date < $1.date }
    }

    /// The order the viewer steps through.
    var playbackOrder: [InlyFeedStory] { mine + others }

    func story(_ id: UUID) -> InlyFeedStory? { stories.first { $0.id == id } }

    func photo(for story: InlyFeedStory) -> UIImage? {
        guard let name = story.photoFile, let folder else { return nil }
        return UIImage(contentsOfFile: folder.appendingPathComponent(name).path)
    }

    func markSeen(_ id: UUID) {
        guard let i = stories.firstIndex(where: { $0.id == id }), !stories[i].seen else { return }
        stories[i].seen = true
        save()
    }

    func addTextStory(_ text: String) {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        stories.append(InlyFeedStory(author: "Your story", shortName: "Your story", date: .now, kind: .text,
                                     text: clean, photoFile: nil, mine: true, seen: true))
        save()
    }

    func addPhotoStory(_ data: Data, caption: String, captureFileID: String? = nil) {
        guard let folder, let image = UIImage(data: data), let jpeg = image.jpegData(compressionQuality: 0.9) else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                 attributes: [.protectionKey: FileProtectionType.complete])
        excludeFolderFromBackup(folder)
        let name = UUID().uuidString + ".jpg"
        do {
            try jpeg.write(to: folder.appendingPathComponent(name), options: [.atomic, .completeFileProtection])
        } catch { return }
        stories.append(InlyFeedStory(author: "Your story", shortName: "Your story", date: .now, kind: .photo,
                                     text: caption.trimmingCharacters(in: .whitespacesAndNewlines), photoFile: name,
                                     mine: true, seen: true, captureFileID: captureFileID))
        save()
    }

    /// Instant deletion: removes the user's own stories for a deleted post or capture, with their photo files.
    @discardableResult
    func removeDeletedPost(postID: String, captureFileIDs: [String]) -> Bool {
        let doomed = stories.filter { s in
            s.mine && (s.id.uuidString == postID || (s.captureFileID.map { captureFileIDs.contains($0) } ?? false))
        }
        guard !doomed.isEmpty else { return false }
        let ids = Set(doomed.map(\.id))
        stories.removeAll { ids.contains($0.id) }
        if let viewing, ids.contains(viewing) { self.viewing = nil }
        save()
        if let folder, !screenshotOnly {
            for s in doomed {
                guard let name = s.photoFile, !name.contains("/") else { continue }
                InlyCaptureVault.secureRemoveTemporaryFile(at: folder.appendingPathComponent(name))
            }
        }
        return true
    }

    private func load() {
        guard let indexURL, let data = try? Data(contentsOf: indexURL),
              let saved = try? JSONDecoder().decode([InlyFeedStory].self, from: data) else { return }
        let cutoff = Date.now.addingTimeInterval(-Self.lifetime)
        stories = saved.filter { $0.date > cutoff }
    }

    private func save() {
        guard !screenshotOnly, let folder, let indexURL else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                 attributes: [.protectionKey: FileProtectionType.complete])
        excludeFolderFromBackup(folder)
        guard let data = try? JSONEncoder().encode(stories) else { return }
        try? data.write(to: indexURL, options: [.atomic, .completeFileProtection])
    }

    #if DEBUG
    /// Sample stories for simulator screenshots only. openViewer also opens the first unseen story.
    func seedForScreenshots(openViewer: Bool) {
        screenshotOnly = true
        let now = Date.now
        stories = [
            InlyFeedStory(author: "Inly Editor", shortName: "Inly Editor", date: now.addingTimeInterval(-12 * 60),
                          kind: .text, text: "Tonight's pick: evening walks by the water.", sampleArt: 0),
            InlyFeedStory(author: "Mara", shortName: "Mara", date: now.addingTimeInterval(-48 * 60),
                          kind: .photo, text: "Last light over the ridge.", sampleArt: 1),
            InlyFeedStory(author: "Noa", shortName: "Noa", date: now.addingTimeInterval(-2 * 3600),
                          kind: .photo, text: "", sampleArt: 2),
            InlyFeedStory(author: "Studio North", shortName: "Studio N.", date: now.addingTimeInterval(-5 * 3600),
                          kind: .text, text: "New session out at midnight.", sampleArt: 3),
            InlyFeedStory(author: "Kai", shortName: "Kai", date: now.addingTimeInterval(-9 * 3600),
                          kind: .photo, text: "", seen: true, sampleArt: 4),
        ]
        if openViewer { viewing = stories.first?.id }
    }
    #endif
}

// MARK: - Stories row

/// The stories row at the top of the Feed sheet, directly below the drag grabber and above the first post.
struct InlyFeedStoriesRow: View {
    var store = InlyFeedStoryStore.shared
    @State private var adding = false

    private let circle: CGFloat = 64

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: 14) {
                yourStory
                ForEach(store.others) { story in
                    Button {
                        store.viewing = story.id
                    } label: {
                        item(title: story.shortName) {
                            avatar(for: story)
                                .frame(width: circle, height: circle)
                                .padding(3.5)
                                .overlay {
                                    Circle().strokeBorder(story.seen ? Color.white.opacity(0.28) : Color.hubInlyRed,
                                                          lineWidth: story.seen ? 1.5 : 2.5)
                                }
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(story.author)'s story\(story.seen ? ", seen" : "")")
                    .accessibilityIdentifier("feed.story.\(story.shortName)")
                }
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 2)
        }
        .scrollClipDisabled()
        .padding(.top, 4)
        .padding(.bottom, 2)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("feed.stories")
        .sheet(isPresented: $adding) {
            InlyFeedStoryComposer(store: store)
        }
        .fullScreenCover(isPresented: Binding(get: { store.viewing != nil }, set: { if !$0 { store.viewing = nil } })) {
            InlyFeedStoryViewer(store: store)
        }
    }

    private var yourStory: some View {
        let mine = store.mine
        return Button {
            if mine.isEmpty { adding = true } else { store.viewing = mine.first?.id }
        } label: {
            item(title: "Your story") {
                ZStack {
                    if let first = mine.first {
                        avatar(for: first)
                            .frame(width: circle, height: circle)
                            .padding(3.5)
                            .overlay { Circle().strokeBorder(Color.white.opacity(0.28), lineWidth: 1.5) }
                    } else {
                        Circle().fill(Color.white.opacity(0.07))
                            .overlay { Image(systemName: "person.fill").font(.system(size: 26, weight: .regular)).foregroundStyle(Color.white.opacity(0.55)) }
                            .frame(width: circle, height: circle)
                            .padding(3.5)
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    // The + badge always adds a new story, even when you already have one.
                    Button { adding = true } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(Color.white)
                            .frame(width: 22, height: 22)
                            .background(Circle().fill(Color.hubInlyRed))
                            .overlay { Circle().strokeBorder(Color.black, lineWidth: 2.5) }
                    }
                    .buttonStyle(.plain)
                    .offset(x: 1, y: 1)
                    .accessibilityLabel("Add to your story")
                    .accessibilityIdentifier("feed.story.add")
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(mine.isEmpty ? "Add to your story" : "Your story")
        .accessibilityIdentifier("feed.story.yours")
    }

    private func item<C: View>(title: String, @ViewBuilder circle: () -> C) -> some View {
        VStack(spacing: 6) {
            circle()
            Text(title)
                .font(.inly(11, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.82))
                .lineLimit(1)
                .frame(width: 74)
        }
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private func avatar(for story: InlyFeedStory) -> some View {
        ZStack {
            if let image = store.photo(for: story) {
                Image(uiImage: image).resizable().scaledToFill()
            } else if let art = story.sampleArt {
                InlyFeedStoryArt(index: art)
            } else if story.kind == .text {
                Circle().fill(Color.white.opacity(0.10))
                Text(String(story.text.prefix(1)).uppercased())
                    .font(.inly(24, weight: .medium))
                    .foregroundStyle(Color.white)
            } else {
                Circle().fill(Color.white.opacity(0.08))
                Text(String(story.author.prefix(1)).uppercased())
                    .font(.inly(24, weight: .medium))
                    .foregroundStyle(Color.white)
            }
        }
        .clipShape(Circle())
    }
}

// MARK: - Viewer

/// Full-screen story viewer: progress segments on top, author and time, the story, tap right for the next
/// story and left for the previous, press and hold to pause, swipe down or X to close.
struct InlyFeedStoryViewer: View {
    var store: InlyFeedStoryStore
    @Environment(\.dismiss) private var dismiss
    @State private var current: UUID?
    @State private var progress: Double = 0
    @State private var paused = false
    @State private var dragOffset: CGFloat = 0

    private let duration: Double = 6

    private var order: [InlyFeedStory] { store.playbackOrder }
    private var index: Int { order.firstIndex { $0.id == current } ?? 0 }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color.black.ignoresSafeArea()
                if order.indices.contains(index) {
                    let story = order[index]
                    storyContent(story)
                        .frame(width: geo.size.width, height: geo.size.height)
                        .clipped()
                    tapZones(width: geo.size.width)
                    VStack(spacing: 0) {
                        progressBar
                            .padding(.horizontal, 12)
                            .padding(.top, 8)
                        header(story)
                            .padding(.horizontal, 14)
                            .padding(.top, 10)
                        Spacer()
                        if !story.text.isEmpty, story.kind == .photo || store.photo(for: story) != nil {
                            Text(story.text)
                                .font(.inly(16, weight: .medium))
                                .foregroundStyle(Color.white)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 18)
                                .padding(.vertical, 12)
                                .background(Capsule().fill(Color.black.opacity(0.45)))
                                .padding(.bottom, 36)
                        }
                    }
                }
            }
            .offset(y: max(0, dragOffset))
            .scaleEffect(1 - min(max(0, dragOffset), 400) / 2400)
            .gesture(
                DragGesture(minimumDistance: 12)
                    .onChanged { v in
                        dragOffset = v.translation.height
                        paused = true
                    }
                    .onEnded { v in
                        if v.translation.height > 120 || v.predictedEndTranslation.height > 260 {
                            close()
                        } else {
                            withAnimation(.spring(response: 0.35, dampingFraction: 0.86)) { dragOffset = 0 }
                            paused = false
                        }
                    }
            )
        }
        .background(Color.black)
        .statusBarHidden(true)
        .accessibilityIdentifier("feed.story.viewer")
        .onAppear {
            current = store.viewing ?? order.first?.id
            markCurrentSeen()
        }
        .task(id: current) { await runProgress() }
    }

    private var progressBar: some View {
        HStack(spacing: 4) {
            ForEach(Array(order.enumerated()), id: \.element.id) { i, _ in
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.3))
                        Capsule().fill(Color.white)
                            .frame(width: g.size.width * (i < index ? 1 : (i == index ? progress : 0)))
                    }
                }
                .frame(height: 2.5)
            }
        }
    }

    private func header(_ story: InlyFeedStory) -> some View {
        HStack(spacing: 10) {
            ZStack {
                if let image = store.photo(for: story) {
                    Image(uiImage: image).resizable().scaledToFill()
                } else if let art = story.sampleArt {
                    InlyFeedStoryArt(index: art)
                } else {
                    Circle().fill(Color.white.opacity(0.12))
                    Text(String(story.author.prefix(1)).uppercased()).font(.inly(14, weight: .medium)).foregroundStyle(Color.white)
                }
            }
            .frame(width: 32, height: 32)
            .clipShape(Circle())
            Text(story.author)
                .font(.inly(14, weight: .semibold))
                .foregroundStyle(Color.white)
            Text(Self.ago(story.date))
                .font(.inly(13))
                .foregroundStyle(Color.white.opacity(0.65))
            Spacer()
            Button { close() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .frame(width: 40, height: 40)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close story")
            .accessibilityIdentifier("feed.story.viewer.close")
        }
    }

    @ViewBuilder
    private func storyContent(_ story: InlyFeedStory) -> some View {
        if let image = store.photo(for: story) {
            ZStack {
                Color.black
                Image(uiImage: image).resizable().scaledToFit()
            }
        } else if story.kind == .photo, let art = story.sampleArt {
            InlyFeedStoryArt(index: art, full: true)
        } else {
            ZStack {
                if let art = story.sampleArt {
                    InlyFeedStoryArt(index: art, full: true)
                } else {
                    LinearGradient(colors: [Color(white: 0.10), Color.black], startPoint: .top, endPoint: .bottom)
                }
                Text(story.text)
                    .font(.inly(28, weight: .medium))
                    .foregroundStyle(Color.white)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 36)
            }
        }
    }

    private func tapZones(width: CGFloat) -> some View {
        HStack(spacing: 0) {
            Color.clear.contentShape(Rectangle())
                .frame(width: width * 0.32)
                .onTapGesture { step(-1) }
                .onLongPressGesture(minimumDuration: 0.25, pressing: { paused = $0 }, perform: {})
            Color.clear.contentShape(Rectangle())
                .onTapGesture { step(1) }
                .onLongPressGesture(minimumDuration: 0.25, pressing: { paused = $0 }, perform: {})
        }
        .padding(.top, 110)
    }

    private func step(_ delta: Int) {
        let next = index + delta
        if next < 0 {
            progress = 0
        } else if next >= order.count {
            close()
        } else {
            progress = 0
            current = order[next].id
            markCurrentSeen()
        }
    }

    private func markCurrentSeen() {
        if let current { store.markSeen(current) }
    }

    private func close() {
        store.viewing = nil
        dismiss()
    }

    private func runProgress() async {
        progress = 0
        #if DEBUG
        // Screenshot samples hold still so the captured frame is steady.
        if store.screenshotOnly { progress = 0.42; return }
        #endif
        let tick: Double = 1.0 / 30.0
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(tick))
            if Task.isCancelled { return }
            if paused { continue }
            progress += tick / duration
            if progress >= 1 {
                step(1)
                return
            }
        }
    }

    static func ago(_ date: Date) -> String {
        let s = max(0, Date.now.timeIntervalSince(date))
        if s < 60 { return "now" }
        if s < 3600 { return "\(Int(s / 60))m" }
        return "\(Int(s / 3600))h"
    }
}

// MARK: - Adding a story

/// A simple on-device composer for your story: a photo from Apple's photo picker, or a text story.
struct InlyFeedStoryComposer: View {
    var store: InlyFeedStoryStore
    @Environment(\.dismiss) private var dismiss
    @State private var picked: PhotosPickerItem?
    @State private var photoData: Data?
    @State private var text = ""
    @FocusState private var typing: Bool

    private var canShare: Bool {
        photoData != nil || !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 18) {
                ZStack {
                    RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Color.white.opacity(0.06))
                    if let photoData, let image = UIImage(data: photoData) {
                        Image(uiImage: image).resizable().scaledToFill()
                    } else if !text.isEmpty {
                        Text(text)
                            .font(.inly(24, weight: .medium))
                            .foregroundStyle(Color.white)
                            .multilineTextAlignment(.center)
                            .padding(24)
                    } else {
                        VStack(spacing: 10) {
                            Image(systemName: "photo.on.rectangle.angled").font(.system(size: 30)).foregroundStyle(Color.white.opacity(0.5))
                            Text("Pick a photo or write something")
                                .font(.inly(14))
                                .foregroundStyle(Color.white.opacity(0.55))
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: 320)
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))

                let hasPhoto = photoData != nil
                PhotosPicker(selection: $picked, matching: .images) {
                    Label(hasPhoto ? "Change photo" : "Choose photo", systemImage: "photo")
                        .font(.inly(15, weight: .medium))
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 10)
                        .glassEffect(.regular.interactive(), in: Capsule())
                }
                .buttonStyle(.plain)

                TextField(photoData == nil ? "Write your story" : "Add a caption", text: $text, axis: .vertical)
                    .font(.inly(16))
                    .foregroundStyle(Color.white)
                    .tint(Color.hubInlyRed)
                    .focused($typing)
                    .lineLimit(1...4)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 18, style: .continuous))

                Spacer()
            }
            .padding(20)
            .background(Color.black.ignoresSafeArea())
            .navigationTitle("Your story")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.tint(Color.white)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Share") {
                        if let photoData { store.addPhotoStory(photoData, caption: text) } else { store.addTextStory(text) }
                        dismiss()
                    }
                    .disabled(!canShare)
                    .tint(Color.hubInlyRed)
                }
            }
            .onChange(of: picked) { _, item in
                guard let item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self) { photoData = data }
                    picked = nil
                }
            }
        }
        .preferredColorScheme(.dark)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }
}

// MARK: - Sample pictures (DEBUG screenshots only)

/// Quiet monochrome sample pictures for the screenshot stories, drawn on the phone.
struct InlyFeedStoryArt: View {
    let index: Int
    var full = false

    private static let palettes: [[Color]] = [
        [Color(white: 0.30), Color(white: 0.08)],
        [Color(white: 0.42), Color(white: 0.12)],
        [Color(white: 0.22), Color(white: 0.05)],
        [Color(white: 0.36), Color(white: 0.10)],
        [Color(white: 0.26), Color(white: 0.07)],
    ]

    var body: some View {
        GeometryReader { g in
            let p = Self.palettes[index % Self.palettes.count]
            ZStack {
                LinearGradient(colors: p, startPoint: .top, endPoint: .bottom)
                Circle()
                    .fill(Color.white.opacity(0.75))
                    .frame(width: g.size.width * 0.18)
                    .offset(x: g.size.width * (index.isMultiple(of: 2) ? 0.22 : -0.2), y: -g.size.height * (full ? 0.2 : 0.18))
                Ellipse()
                    .fill(Color.black.opacity(0.55))
                    .frame(width: g.size.width * 1.4, height: g.size.height * (full ? 0.36 : 0.5))
                    .offset(y: g.size.height * (full ? 0.42 : 0.38))
                Ellipse()
                    .fill(Color.black.opacity(0.8))
                    .frame(width: g.size.width * 1.5, height: g.size.height * (full ? 0.26 : 0.4))
                    .offset(x: -g.size.width * 0.2, y: g.size.height * (full ? 0.5 : 0.48))
            }
        }
    }
}
#endif
