import Foundation
import PhotosUI
import SwiftData
import SwiftUI
import UIKit

/// Runs one conversation: saves turns, keeps the context under the model's window, streams replies.
@MainActor
@Observable
final class CompanionSession {
    private(set) var isReplying = false
    private(set) var readiness: CompanionReadiness = .ready
    /// Called after Inly finishes a reply (used for the unread dot).
    var onReply: (() -> Void)?

    /// The chat on screen. Nil means a fresh chat that starts with the next message.
    private(set) var currentSessionID: UUID? {
        didSet {
            UserDefaults.standard.set(currentSessionID?.uuidString, forKey: Self.currentKey)
            // Previews belong to the chat on screen only; switching chats drops them.
            if oldValue != currentSessionID {
                clearPreviews()
                // A chat ended (new chat, clear, resume another): learn from what was new in it.
                if let oldValue { learn(from: oldValue) }
            }
        }
    }

    /// Shows "What Inly remembers".
    var notesShown = false
    /// True while notes are being distilled after a chat.
    private(set) var isLearning = false
    private var store: ModelContext?
    /// Learn every this many new messages, even if the chat stays open.
    static let learnEvery = 6
    private static let learnedKey = "inlyLearnedThrough"

    /// Most recent turns sent verbatim; older ones live in the chat's rolling summary.
    let maxTurns = 12
    /// After this long without a message, opening the chat starts a new one.
    static let idleLimit: TimeInterval = 6 * 60 * 60
    private static let currentKey = "inlyCurrentSession"
    private let model: any CompanionModel
    private var task: Task<Void, Never>?
    /// A photo or video being described. Nil when idle.
    private(set) var media: MediaProgress?
    private var mediaTask: Task<Void, Never>?
    /// Display-only photo/video previews for this run, keyed by message id. Memory only: never SwiftData, never
    /// saved. Gone on relaunch, chat switch or clear; history shows only the text.
    private(set) var previews: [UUID: MediaPreview] = [:]
    /// Order previews were added, so the oldest can be dropped.
    private var previewOrder: [UUID] = []
    static let maxPreviews = 12

    init(model: (any CompanionModel)? = nil) {
        self.model = model ?? AppleCompanionModel()
        self.readiness = self.model.readiness
        self.currentSessionID = UserDefaults.standard.string(forKey: Self.currentKey).flatMap(UUID.init(uuidString:))
        // Previews never outlive the app: delete temp video copies on the way out.
        NotificationCenter.default.addObserver(forName: UIApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.clearPreviews() }
        }
    }

    /// Launch: move pre-history messages into one chat, check the saved chat still exists, apply the idle rule.
    func bootstrap(in context: ModelContext) {
        store = context
        MediaPreview.sweepLeftovers()
        migrateLooseMessages(in: context)
        if InlyStore.session(currentSessionID, in: context) == nil { currentSessionID = nil }
        startNewIfIdle(in: context)
    }

    /// Called when the chat comes on screen.
    func refresh(in context: ModelContext) {
        readiness = model.readiness
        if readiness == .ready { model.prewarm() }
        startNewIfIdle(in: context)
    }

    func startNewChat() {
        currentSessionID = nil
    }

    /// Clear chat: the current chat goes to History and a new one begins.
    func archiveCurrent() {
        currentSessionID = nil
    }

    func resume(_ chat: ChatSession) {
        currentSessionID = chat.id
    }

    func delete(_ chat: ChatSession, in context: ModelContext) {
        if chat.id == currentSessionID {
            task?.cancel()
            task = nil
            isReplying = false
            currentSessionID = nil
        }
        InlyStore.delete(chat, in: context)
    }

    private func startNewIfIdle(in context: ModelContext) {
        guard !isReplying, let current = InlyStore.session(currentSessionID, in: context) else { return }
        if Date.now.timeIntervalSince(current.lastAt) >= Self.idleLimit { currentSessionID = nil }
    }

    /// Lightweight migration: messages saved before sessions existed become one chat, with the old summary.
    private func migrateLooseMessages(in context: ModelContext) {
        let descriptor = FetchDescriptor<ChatMessage>(
            predicate: #Predicate { $0.sessionID == nil },
            sortBy: [SortDescriptor(\.date)]
        )
        let loose = (try? context.fetch(descriptor)) ?? []
        guard let first = loose.first, let last = loose.last else { return }
        let opener = loose.first(where: { $0.role == .me && !$0.notice })?.text ?? first.text
        let chat = ChatSession(
            startedAt: first.date,
            lastAt: last.date,
            title: ChatSession.title(from: opener),
            summary: InlyStore.legacySummary(in: context)
        )
        context.insert(chat)
        loose.forEach { $0.sessionID = chat.id }
        if currentSessionID == nil { currentSessionID = chat.id }
        try? context.save()
    }

    func currentOrNew(startingWith text: String, in context: ModelContext) -> ChatSession {
        if let current = InlyStore.session(currentSessionID, in: context) { return current }
        let fresh = ChatSession(title: ChatSession.title(from: text))
        context.insert(fresh)
        currentSessionID = fresh.id
        return fresh
    }

    /// `prompt` replaces what the model is asked (used for shared photos and videos); `raw` is what is saved and shown.
    @discardableResult
    func send(_ raw: String, prompt: String? = nil, in context: ModelContext) -> UUID? {
        let shown = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !shown.isEmpty, !isReplying else { return nil }
        let text = prompt ?? shown
        let chat = currentOrNew(startingWith: shown, in: context)
        let mine = ChatMessage(role: .me, text: shown, session: chat.id)
        context.insert(mine)
        chat.lastAt = mine.date
        readiness = model.readiness
        if case .unavailable(let why) = readiness {
            context.insert(ChatMessage(date: mine.date.addingTimeInterval(0.001), role: .inly, text: why, notice: true, session: chat.id))
            try? context.save()
            onReply?()
            return mine.id
        }
        let reply = ChatMessage(date: mine.date.addingTimeInterval(0.001), role: .inly, text: "", session: chat.id)
        context.insert(reply)
        try? context.save()
        isReplying = true
        let work = Task { [weak self] () -> Void in
            guard let self else { return }
            await self.run(text, skip: [mine.id, reply.id], reply: reply, chat: chat, in: context)
        }
        task = work
        // Watchdog: if nothing has arrived after 45 s, stop and say so instead of hanging.
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(45))
            guard let self, self.isReplying, reply.text.isEmpty, !work.isCancelled else { return }
            work.cancel()
            reply.notice = true
            reply.text = "No reply: the on-device model didn't answer within 45 seconds. Nothing was generated. Try again."
            self.isReplying = false
            try? context.save()
            self.onReply?()
        }
        return mine.id
    }

    func keep(_ message: ChatMessage, in context: ModelContext) {
        guard !message.kept, !message.notice else { return }
        let text = message.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        message.kept = true
        context.insert(JournalEntry(text: text, source: .chat, messageID: message.id))
        try? context.save()
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    private func run(_ text: String, skip: Set<UUID>, reply: ChatMessage, chat: ChatSession, in context: ModelContext) async {
        defer {
            if Task.isCancelled, reply.text.isEmpty { reply.notice = true }
            chat.lastAt = .now
            isReplying = false
            try? context.save()
            onReply?()
            learn(from: chat.id, minimum: Self.learnEvery)
        }
        var retried = false
        while !Task.isCancelled {
            let window = await prepareContext(for: text, skip: skip, chat: chat, in: context, squeeze: retried)
            do {
                for try await partial in model.reply(to: text, context: window) {
                    reply.text = partial
                }
                if reply.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    reply.notice = true
                    reply.text = "No reply: the on-device model returned an empty answer. Try again."
                }
                return
            } catch {
                if Task.isCancelled { return }
                let failure = model.classify(error)
                if failure == .contextFull, !retried {
                    retried = true
                    reply.text = ""
                    continue
                }
                if reply.text.isEmpty {
                    reply.notice = true
                    reply.text = failure == .declined
                        ? "No reply: Apple's on-device model declined this message (safety guardrail)."
                        : "No reply: the on-device model hit an error. Nothing was generated. Try again."
                }
                return
            }
        }
    }

    /// Keeps the prompt well inside the window: this chat's last `maxTurns` turns, folding older ones into its summary.
    private func prepareContext(for text: String, skip: Set<UUID>, chat: ChatSession, in context: ModelContext, squeeze: Bool) async -> CompanionContext {
        let memory = chat
        let sid: UUID? = chat.id
        let descriptor = FetchDescriptor<ChatMessage>(
            predicate: #Predicate { $0.sessionID == sid && $0.summarized == false && $0.notice == false },
            sortBy: [SortDescriptor(\.date)]
        )
        var live = ((try? context.fetch(descriptor)) ?? []).filter { !skip.contains($0.id) && !$0.text.isEmpty }
        // Leave room for instructions and the reply.
        let budget = max(600, Int(Double(model.contextTokens) * (squeeze ? 0.35 : 0.55)))

        func cost() async -> Int {
            let body = ([memory.summary, text] + live.map(\.text)).joined(separator: "\n")
            return await model.estimateTokens(body) + 220
        }

        var folds = 0
        while !live.isEmpty {
            let over = live.count > maxTurns
            let heavy = await cost() > budget
            guard over || heavy || squeeze && folds == 0 else { break }
            let count = over ? max(live.count - maxTurns, live.count / 2) : max(1, live.count / 2)
            let old = Array(live.prefix(count))
            if folds < 2, let next = try? await model.summarize(old.map(Self.turn), into: memory.summary), !next.isEmpty {
                memory.summary = next
            }
            old.forEach { $0.summarized = true }
            live.removeFirst(count)
            folds += 1
        }
        try? context.save()
        return CompanionContext(summary: memory.summary, recent: live.map(Self.turn), known: NoteKeeper.known(in: context))
    }

    private static func turn(_ m: ChatMessage) -> CompanionTurn {
        CompanionTurn(role: m.role, text: m.text)
    }
}

// MARK: Shared photos and videos

/// Progress for a photo or video being described.
struct MediaProgress: Equatable {
    var label: String
    var fraction: Double
}

extension CompanionSession {
    enum MediaSource {
        case photo(Data)
        /// `temporary` files are deleted once read.
        case video(URL, temporary: Bool)
    }

    /// From the attach button. Only the resulting text is saved.
    func attach(_ item: PhotosPickerItem, in context: ModelContext) {
        let isVideo = item.supportedContentTypes.contains { $0.conforms(to: .movie) || $0.conforms(to: .video) }
        start(label: isVideo ? "Opening your video…" : "Looking at your photo…", in: context) {
            if isVideo {
                guard let movie = try await item.loadTransferable(type: PickedMovie.self) else { throw MediaError.unreadable }
                return .video(movie.url, temporary: true)
            }
            guard let data = try await item.loadTransferable(type: Data.self) else { throw MediaError.unreadable }
            return .photo(data)
        }
    }

    #if DEBUG
    /// Simulator hook: describe a file on disk as if it had been picked.
    func attachFile(_ url: URL, in context: ModelContext) {
        let isVideo = (UTType(filenameExtension: url.pathExtension)?.conforms(to: .movie)) ?? false
        start(label: isVideo ? "Opening your video…" : "Looking at your photo…", in: context) {
            if isVideo { return .video(url, temporary: false) }
            return .photo(try Data(contentsOf: url))
        }
    }
    #endif

    func cancelMedia() {
        mediaTask?.cancel()
        mediaTask = nil
        media = nil
        MediaLog.write("cancelled")
    }

    private func start(label: String, in context: ModelContext, load: @escaping () async throws -> MediaSource) {
        guard media == nil, !isReplying else { return }
        media = MediaProgress(label: label, fraction: 0.02)
        mediaTask = Task { [weak self] in
            do {
                let source = try await load()
                // Display-only preview, built before describing; thrown away if anything fails.
                let preview = await MediaPreview.make(from: source)
                let result: MediaResult
                do {
                    result = try await Self.describe(source) { fraction, text in
                        guard let self, self.media != nil else { return }
                        self.media = MediaProgress(label: text, fraction: fraction)
                    }
                    try Task.checkCancellation()
                } catch {
                    preview?.discard()
                    if case .video(let url, true) = source { try? FileManager.default.removeItem(at: url) }
                    throw error
                }
                guard let self else { preview?.discard(); return }
                self.media = nil
                self.mediaTask = nil
                MediaLog.write("path: \(result.path.rawValue)\nmarker: \(result.marker)\ndescription: \(result.description)")
                let id = self.share(result, in: context)
                if let preview {
                    if let id { self.addPreview(preview, for: id) } else { preview.discard() }
                } else if case .video(let url, true) = source {
                    try? FileManager.default.removeItem(at: url)
                }
            } catch is CancellationError {
                self?.media = nil
            } catch {
                guard let self, !Task.isCancelled else { return }
                self.media = nil
                self.mediaTask = nil
                let why = (error as? LocalizedError)?.errorDescription ?? "Inly couldn't read that one. Try another photo or video."
                MediaLog.write("refused: \(why)")
                self.notice(why, in: context)
            }
        }
    }

    /// Photos are decoded straight to a small image held in memory; videos are read frame by frame.
    private static func describe(_ source: MediaSource, progress: @escaping (Double, String) -> Void) async throws -> MediaResult {
        switch source {
        case .photo(let data):
            guard let image = MediaDescriber.downsample(data) else { throw MediaError.unreadable }
            progress(0.5, "Looking at your photo…")
            return try await MediaDescriber.describePhoto(image)
        case .video(let url, _):
            // The temp copy stays while its preview is on screen; `MediaPreview.discard()` deletes it.
            return try await MediaDescriber.describeVideo(url, progress: progress)
        }
    }

    /// Saves the marker and description as Ry's message, then Inly answers it in its usual voice.
    @discardableResult
    private func share(_ result: MediaResult, in context: ModelContext) -> UUID? {
        let shown = result.marker + "\n" + result.description
        let what = result.isVideo ? "a video (\(result.marker.replacingOccurrences(of: "🎞 Video, ", with: "")) long)" : "a photo"
        let prompt = "Ry just shared \(what) with you. You can't see it yourself; this is what it shows:\n\(result.description)\n\nRespond to what he shared, as Inly."
        return send(shown, prompt: prompt, in: context)
    }

    private func addPreview(_ preview: MediaPreview, for id: UUID) {
        previews[id] = preview
        previewOrder.append(id)
        while previewOrder.count > Self.maxPreviews {
            let old = previewOrder.removeFirst()
            previews.removeValue(forKey: old)?.discard()
        }
        MediaLog.write("preview shown for \(id) (in memory: \(previews.count))")
    }

    /// Drops every preview and deletes any temp video copies.
    func clearPreviews() {
        guard !previews.isEmpty else { return }
        previews.values.forEach { $0.discard() }
        previews = [:]
        previewOrder = []
    }

    private func notice(_ text: String, in context: ModelContext) {
        let chat = currentOrNew(startingWith: "Shared media", in: context)
        context.insert(ChatMessage(role: .inly, text: text, notice: true, session: chat.id))
        chat.lastAt = .now
        try? context.save()
        onReply?()
    }
}

// MARK: Learning (on-device notes)

extension CompanionSession {
    /// Chat closed or app going to the background: learn from the chat on screen.
    func learnNow() {
        if let id = currentSessionID { learn(from: id) }
    }

    /// Distills notes from messages in a chat that haven't been learned from yet.
    /// `minimum` = how many new messages are needed (0 when the chat ended).
    func learn(from chatID: UUID, minimum: Int = 0) {
        guard let store, !isLearning, !NoteKeeper.isPaused else { return }
        var through = UserDefaults.standard.dictionary(forKey: Self.learnedKey) as? [String: Double] ?? [:]
        let since = Date(timeIntervalSince1970: through[chatID.uuidString] ?? 0)
        let sid: UUID? = chatID
        let descriptor = FetchDescriptor<ChatMessage>(
            predicate: #Predicate { $0.sessionID == sid && $0.notice == false && $0.date > since },
            sortBy: [SortDescriptor(\.date)]
        )
        let fresh = ((try? store.fetch(descriptor)) ?? []).filter { !$0.text.isEmpty }
        guard fresh.count >= max(1, minimum), fresh.contains(where: { $0.role == .me }), let last = fresh.last else { return }
        through[chatID.uuidString] = last.date.timeIntervalSince1970
        UserDefaults.standard.set(through, forKey: Self.learnedKey)
        let turns = fresh.map { CompanionTurn(role: $0.role, text: $0.text) }
        isLearning = true
        Task { [weak self] in
            await NoteKeeper.learn(from: turns, in: store)
            self?.isLearning = false
        }
    }
}
