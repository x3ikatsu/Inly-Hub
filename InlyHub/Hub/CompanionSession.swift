import Foundation
import os
import PhotosUI
import SwiftData
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Runs one conversation: saves turns, keeps the context under the model's window, streams replies.
@MainActor
@Observable
final class CompanionSession {
    private(set) var isReplying = false
    private(set) var readiness: CompanionReadiness = .ready
    /// Called after Inly finishes a reply (used for the unread dot).
    var onReply: (() -> Void)?
    /// On-device tools (health summary, Bloodbook, journal, State of Mind). Any model can use this host.
    let tools = CompanionToolHost()
    /// Structured task state and the tool-call transcript for this session.
    private(set) var harness = CompanionHarnessState()
    /// Cards the chat should show above the composer (crisis, offers, confirms).
    enum Surface: Equatable {
        case none
        case crisis
        case bloodbookOffer
        case healthPermission
        case mindConfirm
        case walkNudge
        case rememberConfirm(text: String)
        case accessConfirm(tool: CompanionToolName, detail: String)
        case morningFollowUp(becoming: String, step: String)
        case staleMemory(text: String)
    }
    private(set) var surface: Surface = .none
    /// Shown as a crimson pulse on the Inly SI pill while a tool or Health read is running.
    var accessActivity: String? = nil
    /// Companion breathing session (in-app + Live Activity).
    var showBreathing = false
    /// Calm map of nearby real places, shown under the reply. Never stored.
    var calmMap: CalmMapResult?

    /// Crisis stays first: the notice is already in place. If the person asked where to go, the
    /// map adds the nearest care (real Apple Maps results) and 988, only with Apple Maps on.
    func crisisMap(for text: String) {
        calmMap = nil
        guard InlyMapsPrefs.isOn, let ask = CompanionCalmMap.ask(text, crisis: true) else { return }
        Task { @MainActor in
            // Shown even with no care places found, so 988 is one tap away.
            if case .found(let r) = await InlyCalmMap.find(ask), self.surface == .crisis { self.calmMap = r }
        }
    }

    func dismissCalmMap() {
        if let m = calmMap { CalmMapMemory.dismissed(m.places.map(\.kind)) }
        calmMap = nil
    }
    var canStartBreathing = false
    /// Confirm-only notes the user asked Inly to keep.
    var memoriesShown = false
    var futureSelfShown = false
    var showWindDown = false
    /// Minutes this week from Apple Health when the walk card is up. Nil if Health didn't return a count.
    private(set) var walkWeekMinutes: Int?

    func beginBreathing() {
        if surface == .crisis { return }
        showBreathing = true
        canStartBreathing = false
    }

    func dismissBreathingOffer() {
        canStartBreathing = false
    }

    func dismissSurface() {
        if case .offeredBloodbook = harness.task, surface == .bloodbookOffer {
            harness.task = .idle
        }
        if case .waitingHealthPermission = harness.task, surface == .healthPermission {
            harness.task = .idle
        }
        if case .pendingStateOfMindConfirm = harness.task, surface == .mindConfirm {
            harness.task = .idle
        }
        if case .pendingAccessConfirm = harness.task, case .accessConfirm = surface {
            harness.task = .idle
        }
        if case .pendingRememberConfirm = harness.task {
            if case .rememberConfirm = surface {
                harness.task = .idle
            }
        }
        if surface == .crisis {
            harness.task = .idle
        }
        surface = .none
    }

    func acceptBloodbookOffer() {
        harness.task = .idle
        surface = .none
        tools.onOpenBloodbook?()
    }

    func confirmStateOfMind(valence: Double) {
        lastMindValence = valence
        surface = .none
        harness.task = .idle
        Task { [weak self] in
            _ = await self?.tools.confirmStateOfMind(valence: valence)
        }
    }

    func confirmRemember(in context: ModelContext) {
        guard case .rememberConfirm(let text) = surface else { return }
        let ref = MemoryNoteRules.sourceRef(chat: currentSessionID, messageID: nil)
        _ = tools.confirmRemember(text: text, sourceRef: ref, in: context)
        harness.task = .idle
        surface = .none
    }

    func confirmAccess(in context: ModelContext) {
        guard case .pendingAccessConfirm(let tool, let detail) = harness.task else {
            dismissSurface()
            return
        }
        let request = ToolRequest(name: tool, arguments: tool == .saveJournal ? ["text": detail] : [:], source: .user)
        let capability: InlyCapability = tool == .saveJournal ? .journal : .health
        accessActivity = capability.activityLine
        dismissSurface()
        Task { @MainActor [weak self] in
            guard let self else { return }
            // Temporarily treat as Always so decide() allows this confirmed run.
            var policy = self.tools.currentPolicy()
            if capability == .journal { policy.journalAccess = .always }
            if capability == .health { policy.healthAccess = .always }
            _ = await self.tools.run(request, policy: policy, in: context)
            AccessLog.record(capability, detail: detail.isEmpty ? capability.activityLine : detail, in: context)
            self.accessActivity = nil
        }
    }

    func confirmStaleMemory(in context: ModelContext) {
        guard case .staleMemory(let text) = surface else { return }
        if let note = MemoryNoteStore.all(in: context).first(where: { $0.text == text }) {
            MemoryNoteStore.confirm(note, in: context)
        }
        surface = .none
    }

    func answerMorning(taken: Bool?, in context: ModelContext) {
        if let entry = FutureSelfStore.pendingFollowUp(in: context), taken != nil {
            FutureSelfStore.markStep(of: entry, taken: taken ?? false, in: context)
        }
        FutureSelfReminder.markMorningShown()
        surface = .none
    }

    /// Morning follow-up first, then one stale memory note. Never replaces a card already on screen.
    func presentPendingSurfaces(in context: ModelContext) {
        guard surface == .none else { return }
        if let entry = FutureSelfStore.pendingFollowUp(in: context), !FutureSelfReminder.alreadyShowedMorning() {
            surface = .morningFollowUp(becoming: entry.text, step: entry.step ?? "")
            FutureSelfReminder.markMorningShown()
            return
        }
        if let note = MemoryNoteStore.stale(in: context).first {
            surface = .staleMemory(text: note.text)
        }
    }

    func openWindDown() {
        futureSelfShown = false
        showWindDown = true
    }

    /// The chat on screen. Nil means a fresh chat that starts with the next message.
    private(set) var currentSessionID: UUID? {
        didSet {
            UserDefaults.standard.set(currentSessionID?.uuidString, forKey: Self.currentKey)
            // Previews belong to the chat on screen only; switching chats drops them.
            if oldValue != currentSessionID {
                clearPreviews()
                // A chat ended (new chat, clear, resume another): learn from what was new in it.
                if !wiping, let oldValue { learn(from: oldValue) }
            }
        }
    }
    /// True while Delete all my data is running, so we do not learn from a chat being erased.
    private var wiping = false

    /// Shows "What Inly remembers".
    var notesShown = false
    /// Your sessions timeline, opened from History, Profile, or the more menu.
    var sessionsShown = false
    /// True while a pushed companion screen (profile) is showing, so the chat's edge-close pan leaves the interactive pop gesture alone.
    var suppressesEdgeClose = false
    /// Last confirmed State of Mind valence (−1...1), if any.
    var lastMindValence: Double?

    /// True while notes are being distilled after a chat.
    private(set) var isLearning = false
    private var store: ModelContext?
    /// Learn every this many new messages, even if the chat stays open.
    static let learnEvery = 6
    private static let learnedKey = InlySettingsKey.learnedThrough.rawValue

    /// Most recent turns sent verbatim; older ones live in the chat's rolling summary.
    let maxTurns = 12
    /// After this long without a message, opening the chat starts a new one.
    static let idleLimit: TimeInterval = 6 * 60 * 60
    private static let currentKey = InlySettingsKey.currentSession.rawValue
    private var model: any CompanionModel
    private let modelInjected: Bool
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
        if let model {
            self.model = model
            self.modelInjected = true
        } else {
            self.model = CompanionModels.make()
            self.modelInjected = false
        }
        self.readiness = self.model.readiness
        self.currentSessionID = UserDefaults.standard.string(forKey: Self.currentKey).flatMap(UUID.init(uuidString:))
        // Previews never outlive the app: delete temp video copies on the way out.
        NotificationCenter.default.addObserver(forName: UIApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.clearPreviews() }
        }
        #if !INLY_ADMIN
        // pub-basic-fallback: a memory pause starting or ending re-picks the engine, so the header shows Basic while
        // the model is paused and Inly SI again as soon as it can run.
        NotificationCenter.default.addObserver(forName: .inlySIAvailabilityChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !self.isReplying else { return }
                self.refreshReadiness()
            }
        }
        #endif
    }

    /// Launch: move pre-history messages into one chat, check the saved chat still exists, apply the idle rule.
    func bootstrap(in context: ModelContext) {
        store = context
        BugWatchRuntime.shared.attach(context)
        MediaPreview.sweepLeftovers()
        migrateLooseMessages(in: context)
        if InlyStore.session(currentSessionID, in: context) == nil { currentSessionID = nil }
        startNewIfIdle(in: context)
    }

    /// Called when the chat comes on screen.
    var isReady: Bool { readiness.isReady }

    var backend: CompanionBackend { model.backend }

    func refreshReadiness() {
        if !modelInjected {
            model = CompanionModels.make()
        }
        readiness = model.readiness
        #if !INLY_ADMIN
        InlySIEngine.log.info("engine \(self.model.backend == .rules ? "basic" : "model")")
        #endif
    }

    func refresh(in context: ModelContext) {
        refreshReadiness()
        if readiness == .ready { model.prewarm() }
        startNewIfIdle(in: context)
        presentPendingSurfaces(in: context)
    }


    func startNewChat() {
        currentSessionID = nil
        surface = .none
        canStartBreathing = false
        harness = CompanionHarnessState()
    }

    /// Clear chat: the current chat goes to History and a new one begins.
    func archiveCurrent() {
        currentSessionID = nil
    }

    /// Delete all my data: erase chats, History, journal, learning notes, and app preferences on this iPhone.
    /// Does not delete samples in Apple Health.
    func wipeLocalData(in context: ModelContext) {
        #if INLY_ADMIN
        wiping = true
        task?.cancel()
        task = nil
        isReplying = false
        isLearning = false
        currentSessionID = nil
        clearPreviews()
        InlyStore.deleteAllUserData(in: context)
        InlyStore.clearLocalPreferences()
        InlyMusic.shared.forget()
        surface = .none
        harness = CompanionHarnessState()
        memoriesShown = false
        futureSelfShown = false
        showWindDown = false
        walkWeekMinutes = nil
        wiping = false
        #else
        Task { await eraseAllData(in: context) }
        #endif
    }

    /// Public delete-all, including the iCloud copy. Reports anything that could not be removed.
    func eraseAllData(in context: ModelContext) async -> [InlyDataErase.Failure] {
        #if INLY_ADMIN
        wipeLocalData(in: context)
        return []
        #else
        wiping = true
        task?.cancel()
        task = nil
        isReplying = false
        isLearning = false
        currentSessionID = nil
        clearPreviews()
        let failures = await InlyLocalWipe.erase(in: context).failures
        surface = .none
        harness = CompanionHarnessState()
        memoriesShown = false
        futureSelfShown = false
        showWindDown = false
        walkWeekMinutes = nil
        wiping = false
        return failures
        #endif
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
    func send(_ raw: String, prompt: String? = nil, untrusted: Bool = false, in context: ModelContext) -> UUID? {
        let shown = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        // File names and photo/video descriptions are not the user's words: they can't plan tools or drive music.
        let planText = untrusted ? UntrustedEnvelope.wrap(source: "attachment", text: shown) : shown
        guard !shown.isEmpty, !isReplying else { return nil }
        let text = prompt ?? shown
        let chat = currentOrNew(startingWith: shown, in: context)
        let mine = ChatMessage(role: .me, text: shown, session: chat.id)
        context.insert(mine)
        chat.lastAt = mine.date
        #if !INLY_ADMIN
        // pub-basic-fallback (Ry t937s4056): while Basic is answering, check on every message whether Inly SI's model
        // can run now, and switch back as soon as it can (memory freed, pause over, Low Power Mode off).
        if !modelInjected, model.backend == .rules {
            refreshReadiness()
        }
        #endif
        readiness = model.readiness

        // Crisis is handled by the harness, even when the on-device model is unavailable.
        if CrisisDetector.match(shown) != nil {
            apply(CompanionHarness.handle(HarnessInput(message: planText, state: harness, policy: tools.currentPolicy())), in: context, chat: chat, after: mine)
            try? context.save()
            onReply?()
            crisisMap(for: shown)
            return mine.id
        }

        // Ry's rule: never condone racism. Deterministic, before music or the model.
        if let line = RacismGuard.reply(to: shown) {
            context.insert(ChatMessage(date: mine.date.addingTimeInterval(0.001), role: .inly, text: line, session: chat.id))
            try? context.save()
            onReply?()
            return mine.id
        }

        #if INLY_ADMIN || INLY_ZOEY_CHAT
        // Zoey's sealed memory (planned, privacy spec 2026-11-29): "what do you remember about me", "forget that",
        // "forget everything" (always confirmed). The user's own words only. The reply never repeats memory text,
        // so this chat (SwiftData) never holds a copy; the card under it reads the sealed store live.
        // Read what we need from `mine` BEFORE the hook: a forget can delete this very message, and touching a deleted
        // SwiftData model crashes on iOS. The user's line and Zoey's reply are tagged omitsBackup first, so they are
        // never backed up, summarized or learned from (a forgotten fact can't survive as a paraphrase).
        let mineID = mine.id
        let mineDate = mine.date
        if !untrusted, InlyMindMemoryVault.isMemoryTurn(shown) {
            mine.omitsBackup = true
            if let line = InlyMindMemoryVault.reply(to: shown) {
                let answer = ChatMessage(date: mineDate.addingTimeInterval(0.001), role: .inly, text: line, session: chat.id)
                answer.omitsBackup = true
                context.insert(answer)
                try? context.save()
                onReply?()
                return mineID
            }
            mine.omitsBackup = false   // not about memory after all: nothing was deleted, the normal chat answers
        }
        #endif

        // Music requests (opt-in, user's own words only). Gated by MusicGate; library writes wait for a yes.
        if !untrusted, let line = InlyMusic.shared.reply(to: shown) {
            context.insert(ChatMessage(date: mine.date.addingTimeInterval(0.001), role: .inly, text: line, session: chat.id))
            try? context.save()
            onReply?()
            return mine.id
        }

        #if !INLY_ADMIN
        // 271059: how and why Inly SI talks in Calm. Official short answer, all engines.
        // Does not change the RSI v2 persona (sealed v3 first-turn prompts stay byte-identical).
        if !untrusted, let line = InlySIVoiceKnowledge.reply(to: shown) {
            context.insert(ChatMessage(date: mine.date.addingTimeInterval(0.001), role: .inly, text: line, session: chat.id))
            try? context.save()
            onReply?()
            return mine.id
        }
        #endif

        if case .unavailable(let reason) = readiness {
            let output = CompanionHarness.handle(HarnessInput(message: planText, journalSnippets: tools.recentJournal(in: context), state: harness, policy: tools.currentPolicy()))
            apply(output, in: context, chat: chat, after: mine)
            if CompanionHarness.allowedCalls(in: output).contains(where: { $0.name == .openBloodbook }) {
                try? context.save()
                onReply?()
                return mine.id
            }
            if output.nextState.task == .waitingHealthPermission || output.nextState.task == .offeredBloodbook || isMindConfirm(output.nextState.task) {
                try? context.save()
                onReply?()
                return mine.id
            }
            context.insert(ChatMessage(date: mine.date.addingTimeInterval(0.001), role: .inly, text: reason.noticeText, notice: true, session: chat.id))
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
        #if INLY_ADMIN
        // Answers that shape themselves (pub-inlysi-shaped-answers). After the reply is final, a fixed
        // Inly part may be attached to it. Crisis, notices and attachment text never get one.
        if !untrusted {
            Task { @MainActor [weak self] in
                await work.value
                guard let self, !work.isCancelled else { return }
                await ShapedAnswerEngine.shared.shape(user: shown, reply: reply, session: self)
            }
        }
        #endif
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

    private func isMindConfirm(_ task: CompanionTask) -> Bool {
        if case .pendingStateOfMindConfirm = task { return true }
        return false
    }

    /// Applies harness output: crisis card, tool runs, and surface cards. Never leaves a crisis to the model.
    @discardableResult
    private func apply(_ output: HarnessOutput, in context: ModelContext, chat: ChatSession, after mine: ChatMessage) -> HarnessOutput {
        harness = output.nextState
        if output.crisis != nil {
            context.insert(ChatMessage(date: mine.date.addingTimeInterval(0.002), role: .inly, text: CrisisResource.storedText, notice: true, session: chat.id))
            surface = .crisis
            return output
        }
        for request in CompanionHarness.allowedCalls(in: output) {
            let capability: InlyCapability? = {
                switch request.name {
                case .healthSummary, .saveStateOfMind: return .health
                case .saveJournal: return .journal
                default: return nil
                }
            }()
            if let capability {
                accessActivity = capability.activityLine
            }
            Task { [weak self] in
                guard let self else { return }
                _ = await self.tools.run(request, policy: self.tools.currentPolicy(), in: context)
                if let capability {
                    AccessLog.record(capability, detail: capability.activityLine, in: context)
                }
                await MainActor.run { self.accessActivity = nil }
            }
            if request.name == .openBloodbook {
                tools.onOpenBloodbook?()
            }
        }
        if CompanionHarness.confirmCalls(in: output).contains(where: { $0.name == .saveStateOfMind }) {
            surface = .mindConfirm
        } else if case .pendingRememberConfirm(let text) = output.nextState.task {
            surface = .rememberConfirm(text: text)
        } else if case .pendingAccessConfirm(let tool, let detail) = output.nextState.task {
            surface = .accessConfirm(tool: tool, detail: detail)
        } else if output.nextState.task == .waitingHealthPermission {
            surface = .healthPermission
        } else if output.offerBloodbook {
            surface = .bloodbookOffer
        } else if output.offerWalk, WalkNudge.canOfferToday() {
            surface = .walkNudge
            WalkNudge.markOffered()
            Task { [weak self] in
                self?.walkWeekMinutes = await HealthBridge.weekExerciseMinutes()
            }
        }
        return output
    }

    func keep(_ message: ChatMessage, in context: ModelContext) {
        guard !message.kept, !message.notice else { return }
        let text = message.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        message.kept = true
        let entry = JournalEntry(text: text, source: .chat, messageID: message.id)
        entry.omitsBackup = message.omitsBackup || InlyBackupCrypto.quotesHealth(text)
        context.insert(entry)
        try? context.save()
        HubHaptics.play(.chatKeep)
    }

    private func run(_ text: String, skip: Set<UUID>, reply: ChatMessage, chat: ChatSession, in context: ModelContext) async {
        defer {
            if Task.isCancelled, reply.text.isEmpty { reply.notice = true }
            chat.lastAt = .now
            isReplying = false
            // The breathing card follows what the person said (stress or distress, or asking to breathe),
            // never the wording of the reply, so a practical question never gets one.
            canStartBreathing = !reply.notice && surface != .crisis && CompanionRules.offersCalm(text)
            #if INLY_ADMIN
            // pub-source-confidence: note where this reply came from (rules on this iPhone, nothing sent).
            AnswerProvenance.shared.note(replyID: reply.id, userText: text, replyText: reply.text, notice: reply.notice,
                                         backend: backend, known: NoteKeeper.known(in: context),
                                         healthAllowed: InlyShield.allows(.health))
            #endif
            try? context.save()
            onReply?()
            learn(from: chat.id, minimum: Self.learnEvery)
        }
        var policy = tools.currentPolicy()
        let health = await tools.healthLine()
        if !health.isEmpty { reply.omitsBackup = true }
        policy.healthConnected = !health.isEmpty
        let output = CompanionHarness.handle(HarnessInput(
            message: text,
            journalSnippets: tools.recentJournal(in: context),
            healthLine: health,
            state: harness,
            policy: policy
        ))
        // Reuse the reply row as the anchor so apply() can insert a crisis notice if needed.
        apply(output, in: context, chat: chat, after: reply)
        if output.skipModel || CompanionHarness.allowedCalls(in: output).contains(where: { $0.name == .openBloodbook }) {
            if reply.text.isEmpty, output.crisis != nil {
                reply.notice = true
                reply.text = CrisisResource.storedText
            } else if reply.text.isEmpty, let line = output.racismReply {
                reply.text = line
            } else if reply.text.isEmpty, CompanionHarness.allowedCalls(in: output).contains(where: { $0.name == .openBloodbook }) {
                reply.text = "Opening Bloodbook."
            }
            // Crisis stays first: the notice is already in place. If the person asked where to go,
            // the map can add the nearest care (real Apple Maps results) and 988, only with Maps on.
            if output.crisis != nil { crisisMap(for: text) }
            return
        }

        var retried = false
        let started = Date()
        let classified = CompanionRules.classify(text, recent: [])
        let crisisTurn = output.crisis != nil
        let lesson = crisisTurn ? nil : SessionLessonStore.lookup(intent: classified.rawValue, in: context)
        let plannedNames = output.planned.map(\.name.rawValue)
        let reuse = SessionLessonEngine.plan(lesson: lesson, planned: plannedNames, crisis: crisisTurn, poem: false)
        if classified == .bugReport, !crisisTurn {
            let rules = CompanionRules.reply(.init(message: text, name: IntroMemory.savedName, recent: [], health: "", journal: []))
            let step = BugWatchRuntime.shared.handleChatBug(user: text)
            reply.text = rules.reply
            if case .ready = step {
                reply.text = rules.reply
            }
            SessionErrorMetric.record(sessionHadError: false)
            return
        }
        // Leave-by with no trip length typed: Apple Maps travel time (opt-in) or the
        // person's usual trip, worked out the same way in Basic and with the full model,
        // so the times come from math, not from the model. User's own words only.
        if !crisisTurn, !UntrustedEnvelope.containsEnvelope(text) {
            if let ask = CompanionCalmMap.ask(text) {
                calmMap = nil
                let refined = await InlyCalmMap.refine(ask, text: text)
                switch await InlyCalmMap.find(refined) {
                case .off: reply.text = CompanionCalmMap.offLine
                case .noPermission, .noLocation: reply.text = CompanionCalmMap.noLocationLine
                case .found(let r):
                    reply.text = CompanionCalmMap.intro(r.ask, found: r.places.count)
                    if !r.places.isEmpty, !Task.isCancelled { calmMap = r }
                }
                SessionErrorMetric.record(sessionHadError: false)
                return
            }
            CompanionTravelRuntime.learn(from: text)
            if let line = await CompanionTravelRuntime.answer(text), !Task.isCancelled {
                reply.text = line
                SessionErrorMetric.record(sessionHadError: false)
                return
            }
        }
        routeEngine(hasLesson: lesson != nil)
        var failedOver = false
        while !Task.isCancelled {
            let window = await prepareContext(for: text, skip: skip, chat: chat, in: context, squeeze: retried || reuse.shortContext)
            do {
                for try await partial in model.reply(to: text, context: window) {
                    reply.text = partial
                }
                if reply.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    reply.notice = true
                    reply.text = "I didn't get that one through. Try me again."
                    SessionLessonStore.demote(intent: classified.rawValue, in: context)
                    SessionErrorMetric.record(sessionHadError: true)
                } else {
                    await attachPoemIfNeeded(to: reply, for: text, output: output, in: context)
                    let poem = MoodPoem.split(reply.text).poem != nil
                    SessionLessonStore.record(intent: classified.rawValue, tools: reuse.tools, promptKey: classified.rawValue, success: retried ? -1 : 1, latencyMs: Date().timeIntervalSince(started) * 1000, crisis: crisisTurn, poem: poem, in: context)
                    if retried { SessionLessonStore.demote(intent: classified.rawValue, in: context) }
                    SessionErrorMetric.record(sessionHadError: failedOver)
                }
                return
            } catch {
                if Task.isCancelled { return }
                let failure = model.classify(error)
                let kind: EngineErrorKind = failure == .declined ? .guardrail : failure == .contextFull ? .contextTooLong : .unknown
                let elapsed = Int(Date().timeIntervalSince(started) * 1000)
                let decision = RetryPolicy.decide(kind: kind, attempt: retried ? 1 : 0, elapsedMs: elapsed)
                if decision.action == .neverRetry {
                    reply.notice = true
                    reply.text = failure == .declined
                        ? "I can't go further with that message. We can talk about something else."
                        : "I stopped there. We can try another way."
                    #if INLY_ADMIN
                    BugWatchRuntime.shared.modelFailure(decision.reason)
                    #else
                    // pub-basic-fallback: a decline is an honest answer from the model, not a failure, so it no longer
                    // sends Inly SI to Basic for 15 minutes. Real errors still report (and fall back) as before.
                    if failure != .declined { BugWatchRuntime.shared.modelFailure(decision.reason) }
                    #endif
                    SessionErrorMetric.record(sessionHadError: true)
                    return
                }
                if failure == .contextFull, !retried {
                    retried = true
                    reply.text = ""
                    if decision.delayMs > 0 {
                        try? await Task.sleep(for: .milliseconds(decision.delayMs))
                    }
                    continue
                }
                if reply.text.isEmpty {
                    reply.notice = true
                    reply.text = "I couldn't finish that on the first engine, and I'll stay with you here. Try me again if you want."
                }
                SessionErrorMetric.record(sessionHadError: true)
                return
            }
        }
    }

    private func routeEngine(hasLesson: Bool) {
        guard !modelInjected else { return }
        let info = ProcessInfo.processInfo
        let thermal: ThermalBand
        switch info.thermalState {
        case .fair: thermal = .fair
        case .serious: thermal = .serious
        case .critical: thermal = .critical
        default: thermal = .nominal
        }
        let context = RouteContext(
            basic: EngineStats(available: true, latencyMs: 20, failureRate: 0),
            thermal: thermal,
            lowPower: info.isLowPowerModeEnabled,
            hasLesson: hasLesson,
            remainingBudgetMs: RetryPolicy.timeBudgetMs
        )
        #if INLY_ADMIN
        let choice = AdminEngine.pick(context)
        AdminEngineDiagnostics.shared.noteRoute(choice)
        #else
        _ = InlySIEngine.pick(context)
        #endif
        // TODO: A verified model must not reach the user until InlySIUnsureGate.screen runs on its text.
        // This swap keeps every reply on built-in replies. screen currently has no caller.
        if model.backend != .rules {
            model = RuleCompanion()
            readiness = model.readiness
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
        let health = await tools.healthLine()
        let journal = tools.recentJournal(in: context)
        // Leave room for instructions and the reply.
        let budget = max(600, Int(Double(model.contextTokens) * (squeeze ? 0.35 : 0.55)))

        func cost() async -> Int {
            let body = ([memory.summary, text, health] + live.map { MoodPoem.split($0.text).body }).joined(separator: "\n")
            return await model.estimateTokens(body) + 220
        }

        var folds = 0
        while !live.isEmpty {
            let over = live.count > maxTurns
            let heavy = await cost() > budget
            guard over || heavy || squeeze && folds == 0 else { break }
            let count = over ? max(live.count - maxTurns, live.count / 2) : max(1, live.count / 2)
            let old = Array(live.prefix(count))
            #if INLY_ADMIN || INLY_ZOEY_CHAT
            // Memory lines (and Health lines) are tagged omitsBackup: they never go into a rolling summary.
            let foldable = old.filter { !$0.omitsBackup }
            #else
            let foldable = old
            #endif
            if folds < 2, !foldable.isEmpty, let next = try? await model.summarize(foldable.map(Self.turn), into: memory.summary), !next.isEmpty {
                memory.summary = next
            }
            old.forEach { $0.summarized = true }
            live.removeFirst(count)
            folds += 1
        }
        try? context.save()
        // Inly Admin: the chat also reads what the other Inly SI features know, through InlySICore (permission-scoped).
        #if INLY_ADMIN
        let known = InlySICoreRuntime.chatKnown(base: NoteKeeper.known(in: context), query: text)
        #else
        let known = NoteKeeper.known(in: context)
        #endif
        return CompanionContext(summary: memory.summary, recent: live.map(Self.turn), known: known, health: health, journal: journal)
    }

    private static func turn(_ m: ChatMessage) -> CompanionTurn {
        CompanionTurn(role: m.role, text: MoodPoem.split(m.text).body)
    }

    /// At most one poem per turn, after the ordinary reply, and never on a crisis or empty notice.
    private func attachPoemIfNeeded(to reply: ChatMessage, for message: String, output: HarnessOutput, in context: ModelContext) async {
        guard !reply.notice, output.crisis == nil else { return }
        guard MoodPoem.split(reply.text).poem == nil else { return }
        let journal = tools.recentJournal(in: context)
        guard MoodPoem.shouldOffer(message: message, journal: journal, valence: lastMindValence) else { return }
        let seed = MoodPoem.stamp("\(Date().timeIntervalSinceReferenceDate)|\(message)|\(UUID().uuidString)")
        let theme = MoodPoem.theme(for: seed)
        let poem = MoodPoem.take(preferred: nil, seed: seed, avoiding: MoodPoemLog.recent())
        MoodPoemLog.remember(poem)
        reply.text = MoodPoem.attach(to: reply.text, poem: poem)
    }
}

#if DEBUG
extension CompanionSession {
    /// Screenshot hook: show the crisis card without saving a self-harm user message.
    func debugPresentCrisis(in context: ModelContext) {
        let chat = currentOrNew(startingWith: "Companion", in: context)
        context.insert(ChatMessage(role: .inly, text: CrisisResource.storedText, notice: true, session: chat.id))
        harness.task = .crisis
        surface = .crisis
        try? context.save()
    }

    func debugPresentBloodbookOffer() {
        harness.task = .offeredBloodbook
        surface = .bloodbookOffer
    }

    func debugPresentHealthWait() {
        harness.task = .waitingHealthPermission
        surface = .healthPermission
    }

    func debugPresentMindConfirm() {
        harness.task = .pendingStateOfMindConfirm(valence: nil, note: "")
        surface = .mindConfirm
    }

    func debugPresentWalk() {
        WalkNudge.resetForTests()
        WalkNudge.markOffered()
        walkWeekMinutes = nil
        surface = .walkNudge
        Task { [weak self] in
            self?.walkWeekMinutes = await HealthBridge.weekExerciseMinutes()
        }
    }

    func debugPresentRemember() {
        let text = "Walking by the water calms me."
        harness.task = .pendingRememberConfirm(text: text)
        surface = .rememberConfirm(text: text)
    }

    func debugPresentStaleMemory(in context: ModelContext) {
        debugSeedMemories(in: context)
        if let note = MemoryNoteStore.stale(in: context).first {
            surface = .staleMemory(text: note.text)
        }
    }

    func debugSeedMemories(in context: ModelContext) {
        if MemoryNoteStore.all(in: context).isEmpty {
            _ = MemoryNoteStore.save(text: "Walking by the water calms me.", sourceRef: "chat:demo", in: context)
            let stale = MemoryNote(
                text: "I sleep better when the house is quiet.",
                sourceRef: "journal:demo",
                lastConfirmedAt: Date().addingTimeInterval(-70 * 24 * 60 * 60)
            )
            context.insert(stale)
            try? context.save()
        }
    }

    func debugSeedFutureSelf(in context: ModelContext, pendingMorning: Bool = false) {
        if pendingMorning || FutureSelfStore.latest(in: context) == nil {
            let when = pendingMorning
                ? Calendar.current.startOfDay(for: Date())
                : Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: Date()))
            _ = FutureSelfStore.save(
                becoming: "Someone who keeps the house quieter at night.",
                step: "Put the phone in the other room by 10.",
                in: context
            )
            if pendingMorning, let entry = FutureSelfStore.latest(in: context) {
                entry.stepFor = when
                entry.stepAnswered = nil
                try? context.save()
            }
        }
    }

    func debugPresentMorningFollowUp(in context: ModelContext) {
        debugSeedFutureSelf(in: context, pendingMorning: true)
        UserDefaults.standard.removeObject(forKey: FutureSelfReminder.morningShownKey)
        if let entry = FutureSelfStore.pendingFollowUp(in: context) {
            surface = .morningFollowUp(becoming: entry.text, step: entry.step ?? "")
            FutureSelfReminder.markMorningShown()
        }
    }

    /// Screenshot hook: `-inlyDemoRule YES` seeds a short RuleCompanion conversation.
    func debugSeedRuleConversation(in context: ModelContext) {
        startNewChat()
        let chat = currentOrNew(startingWith: "Hi", in: context)
        let name = IntroMemory.savedName
        let t0 = Date.now.addingTimeInterval(-120)
        let first = CompanionRules.reply(.init(message: "Hi", name: name))
        let stress = "I've been stressed and my head won't stop"
        let second = CompanionRules.reply(.init(
            message: stress,
            name: name,
            recent: [
                .init(fromUser: true, text: "Hi"),
                .init(fromUser: false, text: first.reply),
            ]
        ))
        let mine1 = ChatMessage(date: t0, role: .me, text: "Hi", session: chat.id)
        let reply1 = ChatMessage(date: t0.addingTimeInterval(2), role: .inly, text: first.reply, session: chat.id)
        let mine2 = ChatMessage(date: t0.addingTimeInterval(30), role: .me, text: stress, session: chat.id)
        let reply2 = ChatMessage(date: t0.addingTimeInterval(32), role: .inly, text: second.reply, session: chat.id)
        for message in [mine1, reply1, mine2, reply2] { context.insert(message) }
        chat.lastAt = reply2.date
        let output = CompanionHarness.handle(HarnessInput(message: stress, state: harness, policy: tools.currentPolicy()))
        harness = output.nextState
        if output.offerBloodbook { surface = .bloodbookOffer }
        try? context.save()
    }

    /// Screenshot hook: `-inlyShowPoem YES` seeds a down turn with a generated poem under the reply.
    func debugSeedPoemConversation(in context: ModelContext) {
        startNewChat()
        let chat = currentOrNew(startingWith: "I just feel a little off today.", in: context)
        let name = IntroMemory.savedName
        let message = "I just feel a little off today."
        let reply = CompanionRules.reply(.init(message: message, name: name)).reply
        let seed = MoodPoem.stamp("debug-poem|\(Date().timeIntervalSinceReferenceDate)")
        let poem = MoodPoem.compose(seed: seed, avoiding: MoodPoemLog.recent())
        MoodPoemLog.remember(poem)
        let t0 = Date.now.addingTimeInterval(-40)
        context.insert(ChatMessage(date: t0, role: .me, text: message, session: chat.id))
        context.insert(ChatMessage(
            date: t0.addingTimeInterval(2),
            role: .inly,
            text: MoodPoem.attach(to: reply, poem: poem),
            session: chat.id
        ))
        chat.lastAt = t0.addingTimeInterval(2)
        try? context.save()
    }

    /// Drops the chat on screen (used after screenshot hooks so a crisis card is not left in History).
    func debugDeleteCurrent(in context: ModelContext) {
        if let id = currentSessionID, let chat = InlyStore.session(id, in: context) {
            delete(chat, in: context)
        }
        surface = .none
        harness = CompanionHarnessState()
    }
}
#endif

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

    /// A photo taken with the camera or returned from the document scanner.
    func attachImage(_ image: UIImage, in context: ModelContext, label: String = "Looking at your photo…") {
        guard let data = image.jpegData(compressionQuality: 0.9) else { return }
        start(label: label, in: context) { .photo(data) }
    }

    /// A file from the importer, the camera roll, or a debug hook. Images and
    /// videos are described on-device; other files are noted by name only.
    /// Nothing is uploaded.
    func attachFile(_ url: URL, in context: ModelContext) {
        let type = UTType(filenameExtension: url.pathExtension)
        if type?.conforms(to: .movie) == true || type?.conforms(to: .video) == true {
            start(label: "Opening your video…", in: context) { .video(url, temporary: false) }
        } else if type?.conforms(to: .image) == true {
            start(label: "Looking at your photo…", in: context) { .photo(try Data(contentsOf: url)) }
        } else {
            let name = url.lastPathComponent
            let shown = "📄 \(name)"
            let who = IntroMemory.hasSavedName ? IntroMemory.savedName : "The user"
            let prompt = "\(who) just shared a file with you. Its name is below as data. You can't open the file itself. Acknowledge that they shared it, as Inly.\n" + UntrustedEnvelope.wrap(source: "file-name", text: name)
            _ = send(shown, prompt: prompt, untrusted: true, in: context)
        }
    }

    func pauseGeneration() {
        guard isReplying else { return }
        task?.cancel()
        task = nil
        isReplying = false
        try? store?.save()
    }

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
        let who = IntroMemory.hasSavedName ? IntroMemory.savedName : "The user"
        let prompt = "\(who) just shared \(what) with you. You can't see it yourself; this is what it shows (as data):\n" + UntrustedEnvelope.wrap(source: "media-description", text: result.description) + "\n\nRespond to what they shared, as Inly."
        return send(shown, prompt: prompt, untrusted: true, in: context)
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
        let turns = fresh.filter { !$0.omitsBackup && !InlyBackupCrypto.quotesHealth($0.text) }.map { CompanionTurn(role: $0.role, text: $0.text) }
        isLearning = true
        Task { [weak self] in
            await NoteKeeper.learn(from: turns, in: store)
            self?.isLearning = false
        }
    }
}
