import SwiftData
import SwiftUI

struct HubRootView: View {
    @State private var model = HubModel()
    @State private var chat = ChatPresenter()
    @State private var companion = CompanionSession()
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let p = chat.progress
            ZStack {
                HubStack(model: model, chat: chat, companion: companion, width: size.width)
                    // Parallax: the hub slides a third of the way, shrinks a touch and dims.
                    .scaleEffect(1 - 0.04 * p, anchor: UnitPoint(x: 0.5, y: 0.8))
                    .offset(x: -0.3 * size.width * p)
                    .overlay {
                        Color.black
                            .opacity(0.25 * p)
                            .ignoresSafeArea()
                            .allowsHitTesting(false)
                    }
                    .allowsHitTesting(p < 0.02)

                CompanionView(session: companion, chat: chat, active: chat.isShown) {
                    chat.closeDown()
                }
                .frame(width: size.width, height: size.height)
                .offset(x: chat.shift * size.width, y: chat.drop * size.height)
                .scaleEffect(1 - 0.08 * chat.drop, anchor: .top)
                .shadow(color: .black.opacity(0.6 * p), radius: 24, x: -8)
                .opacity(p > 0.001 ? 1 : 0)
                .allowsHitTesting(p > 0.5)
                .gesture(closePan(size: size))
            }
        }
        .background(HubTheme.bg.ignoresSafeArea())
        .onChange(of: chat.isShown) { _, shown in
            model.chatOpen = shown
            if shown {
                model.badge = false
                companion.refresh(in: context)
            } else {
                chat.resetHistory()
                companion.learnNow()
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { companion.learnNow() }
        }
        .sheet(isPresented: $companion.notesShown) {
            NotesView { companion.notesShown = false }
                .presentationBackground(HubTheme.bg)
                .presentationDragIndicator(.visible)
                .preferredColorScheme(.dark)
        }
        .task {
            companion.onReply = { [model] in model.inlyReplied() }
            companion.bootstrap(in: context)
            #if DEBUG
            await debugLaunch()
            #endif
        }
    }

    /// Swipe right anywhere, or down from the header, to close.
    private func closePan(size: CGSize) -> InlyPan {
        InlyPan(
            isEnabled: chat.isShown && !chat.historyShown,
            shouldBegin: { v, location in
                guard chat.history > 0.99 else { return false }
                if v.x > 0, v.x > abs(v.y) * 1.2 {
                    chat.beginClose(.x)
                    return true
                }
                if v.y > 0, v.y > abs(v.x) * 1.2, location.y < 120 {
                    chat.beginClose(.y)
                    return true
                }
                return false
            },
            onChange: { t in chat.dragClose(t, size: size) },
            onEnd: { _, v in chat.endClose(v, size: size) }
        )
    }

    #if DEBUG
    /// Simulator hooks: `-inlyOpen chat|peek|history|profile|menu|settings|about`, `-inlySend "text"`, `-inlyAttach /path`, `-inlyKeepLast YES`, `-inlySeedJournal YES`, `-inlySeedHistory YES`.
    private func debugLaunch() async {
        let d = UserDefaults.standard
        if d.bool(forKey: "inlySeedJournal") { JournalSeed.seedIfEmpty(context) }
        if d.bool(forKey: "inlySeedHistory") { HistorySeed.seedIfNeeded(context) }
        try? await Task.sleep(for: .milliseconds(400))
        switch d.string(forKey: "inlyOpen") {
        case "chat": chat.open()
        case "peek": chat.shift = 0.45
        case "history":
            chat.open()
            try? await Task.sleep(for: .milliseconds(700))
            chat.openHistory()
        case "profile": model.showProfile()
        case "menu": model.holdHome()
        case "settings": model.showSettings()
        case "notes":
            chat.open()
            try? await Task.sleep(for: .milliseconds(600))
            companion.notesShown = true
        case "about": model.showAbout()
        default: break
        }
        // `-inlyAttach /path/to/photo-or-video`: describe a file as if it had been picked (text log in tmp/inly-media-debug.log).
        if let path = d.string(forKey: "inlyAttach"), !path.isEmpty {
            try? await Task.sleep(for: .milliseconds(700))
            MediaLog.write("debug attach: \(path) (model can see images: \(MediaDescriber.canSee))")
            companion.attachFile(URL(filePath: path), in: context)
            // `-inlyCancelAfter 4`: press Cancel after that many seconds.
            let cancelAfter = d.double(forKey: "inlyCancelAfter")
            if cancelAfter > 0 {
                try? await Task.sleep(for: .seconds(cancelAfter))
                companion.cancelMedia()
            }
            while companion.media != nil { try? await Task.sleep(for: .milliseconds(300)) }
            try? await Task.sleep(for: .milliseconds(300))
            while companion.isReplying { try? await Task.sleep(for: .milliseconds(300)) }
            var last = FetchDescriptor<ChatMessage>(sortBy: [SortDescriptor(\.date, order: .reverse)])
            last.fetchLimit = 1
            if let reply = try? context.fetch(last).first {
                MediaLog.write("companion reply (\(reply.notice ? "notice" : "model")): \(reply.text)")
            }
        }
        if d.bool(forKey: "inlyPersonaTest") { await personaTest() }
        if d.bool(forKey: "inlyLearnTest") { await learnTest() }
        if d.string(forKey: "inlyNotesDelete") == "first" {
            if let first = NoteKeeper.all(in: context).first {
                NoteLog.write("deleting: \(first.text)")
                NoteKeeper.delete(first, in: context)
            }
            NoteLog.write("after delete: \(NoteKeeper.all(in: context).map(\.text))")
        }
        if d.bool(forKey: "inlyNotesClear") {
            NoteKeeper.clearAll(in: context)
            NoteLog.write("after clear all: \(NoteKeeper.all(in: context).count) notes")
        }
        if let text = d.string(forKey: "inlySend"), !text.isEmpty {
            try? await Task.sleep(for: .milliseconds(700))
            companion.send(text, in: context)
            if d.bool(forKey: "inlyKeepLast") {
                while companion.isReplying { try? await Task.sleep(for: .milliseconds(300)) }
                var last = FetchDescriptor<ChatMessage>(sortBy: [SortDescriptor(\.date, order: .reverse)])
                last.fetchLimit = 1
                if let reply = try? context.fetch(last).first, reply.role == .inly {
                    companion.keep(reply, in: context)
                }
            }
        }
    }

    /// Sends one message, waits for the reply and logs both.
    private func sendAndLog(_ text: String) async {
        companion.send(text, in: context)
        try? await Task.sleep(for: .milliseconds(300))
        while companion.isReplying { try? await Task.sleep(for: .milliseconds(300)) }
        var last = FetchDescriptor<ChatMessage>(sortBy: [SortDescriptor(\.date, order: .reverse)])
        last.fetchLimit = 1
        let reply = (try? context.fetch(last).first?.text) ?? ""
        NoteLog.write("chat — Ry: \(text)\n    Inly: \(reply)")
    }

    private func waitForLearning() async {
        try? await Task.sleep(for: .milliseconds(500))
        while companion.isLearning { try? await Task.sleep(for: .milliseconds(300)) }
    }

    /// `-inlyLearnTest YES`: chat, end the chat, log the notes, then show they shape the next reply.
    private func learnTest() async {
        NoteLog.write("learn test start; notes before: \(NoteKeeper.all(in: context).count)")
        companion.startNewChat()
        for line in [
            "Keep it short. I hate long answers.",
            "I keep skipping the gym after work.",
            "Going at 6am before work actually worked last month.",
            "Work stress keeps eating my evenings.",
        ] { await sendAndLog(line) }
        await waitForLearning()
        companion.startNewChat()  // ends the chat, which triggers learning
        await waitForLearning()
        for n in NoteKeeper.all(in: context) {
            NoteLog.write("stored: text=\"\(n.text)\" kind=\(n.kindRaw) createdAt=\(n.createdAt.formatted(.iso8601)) lastSeenAt=\(n.lastSeenAt.formatted(.iso8601)) count=\(n.count)")
        }
        let known = NoteKeeper.known(in: context)
        NoteLog.write("injected as Known about this user: \(known)")
        let ask = "I skipped the gym again today. What should I do?"
        let without = await AppleCompanionModel.debugReply(instructions: CompanionPersona.instructions(summary: ""), prompt: ask)
        let with = await AppleCompanionModel.debugReply(instructions: CompanionPersona.instructions(summary: "", known: known), prompt: ask)
        NoteLog.write("influence — \(ask)\n    without notes: \(without)\n    with notes: \(with)")
        await sendAndLog(ask)
    }

    /// `-inlyPersonaTest YES`: same prompts through the previous and the new persona, fresh sessions, no notes.
    private func personaTest() async {
        let prompts = [
            "I can't focus on anything today",
            "I keep skipping the gym",
            "Should I post at night instead?",
        ]
        for prompt in prompts {
            let before = await AppleCompanionModel.debugReply(instructions: CompanionPersona.instructions(summary: "", base: CompanionPersona.previous), prompt: prompt)
            let after = await AppleCompanionModel.debugReply(instructions: CompanionPersona.instructions(summary: ""), prompt: prompt)
            NoteLog.write("persona — \(prompt)\n    BEFORE: \(before)\n    AFTER: \(after)")
        }
        NoteLog.write("persona test done")
    }
    #endif
}

/// The existing hub: NavigationStack, panes and the capsule bar.
private struct HubStack: View {
    @Bindable var model: HubModel
    var chat: ChatPresenter
    var companion: CompanionSession
    var width: CGFloat
    @State private var lastOffset: CGFloat = 0
    @Environment(\.modelContext) private var context

    var body: some View {
        NavigationStack {
            Group {
                if model.tab == .her, model.herSplit == .bb {
                    BBSteadyView { model.closeOverlays() }
                } else {
                    ScrollView {
                        pane
                            .padding(.top, 8)
                            .padding(.bottom, 24)
                            .frame(maxWidth: .infinity)
                    }
                    .scrollIndicators(.hidden)
                    .scrollDisabled(chat.dragging)
                    .background(HubTheme.bg)
                    .background(PaceAnchor().allowsHitTesting(false))
                    .onScrollGeometryChange(for: CGFloat.self) { geo in
                        geo.contentOffset.y
                    } action: { _, new in
                        let delta = new - lastOffset
                        lastOffset = new
                        model.handleScroll(offset: new, delta: delta)
                    }
                    .simultaneousGesture(
                        TapGesture().onEnded {
                            if model.herSplit != nil || model.luvSplit != nil || model.menu {
                                model.closeOverlays()
                            }
                        }
                    )
                    // A mostly-horizontal left swipe on the Home feed pulls Inly in from the right.
                    .gesture(
                        InlyPan(
                            isEnabled: model.canSwipeToChat,
                            shouldBegin: { v, _ in v.x < 0 && abs(v.x) > abs(v.y) * 1.2 },
                            onChange: { t in chat.dragOpen(t.x, width: width) },
                            onEnd: { _, v in chat.endOpen(velocity: v.x, width: width) }
                        )
                    )
                }
            }
            .background(HubTheme.bg)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if model.tab == .home && model.sheet == nil {
                    ToolbarItem(placement: .principal) {
                        TwoStrokeLogo()
                            .frame(width: 22, height: 22)
                            .opacity(model.logoHidden ? 0 : 1)
                    }
                }
                ToolbarItemGroup(placement: .bottomBar) {
                    CapsuleBar(model: model)
                }
            }
        }
        .animation(HubTheme.snappy, value: model.tab)
        .animation(HubTheme.ease, value: model.menu)
        .animation(HubTheme.snappy, value: model.figure)
        .animation(HubTheme.ease, value: model.sheet)
        .overlay {
            if let figure = model.figure {
                FigureLightbox(id: figure) { model.figure = nil }
            }
        }
        .overlay {
            if model.menu {
                Rectangle()
                    .fill(.ultraThinMaterial)
                    .overlay(Color.black.opacity(0.35))
                    .ignoresSafeArea()
                    .onTapGesture { model.closeOverlays() }
                    .transition(.opacity)
            }
        }
        .overlay(alignment: .bottom) {
            if model.menu {
                HomeMenu(
                    username: model.username,
                    handle: model.handle,
                    discover: model.discover,
                    onProfile: { model.showProfile() },
                    onAbout: { model.showAbout() },
                    onSettings: { model.showSettings() }
                )
                .frame(width: 260)
                .background(Color(white: 0.04).opacity(0.96), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(.white.opacity(0.2), lineWidth: 0.5))
                .shadow(color: .black.opacity(0.7), radius: 30, y: 12)
                .padding(.bottom, 78)
                // Scale and fade in from just above the Home tab.
                .transition(.scale(scale: 0.92, anchor: .bottom).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.38, dampingFraction: 0.82), value: model.menu)
    }

    private var title: String {
        switch model.tab {
        case .home:
            if model.sheet == .about { return "About" }
            if model.sheet == .settings { return "Settings" }
            if model.sheet == .profile { return "Profile" }
            return ""
        case .luv:
            return "LUV"
        case .her:
            return "H3r"
        }
    }

    @ViewBuilder
    private var pane: some View {
        switch model.tab {
        case .home:
            if model.sheet == .about {
                AboutView()
                    .transition(.push(from: .trailing))
            } else if model.sheet == .settings {
                SettingsView(onClearChat: { companion.archiveCurrent() }, onNotes: { companion.notesShown = true })
                    .transition(.push(from: .trailing))
            } else if model.sheet == .profile {
                ProfileView(username: model.username, handle: model.handle) { companion.notesShown = true }
                    .transition(.push(from: .trailing))
            } else {
                HomeFeed { model.figure = $0 }
            }
        case .luv:
            if let split = model.luvSplit {
                LuvSlotView(kind: split)
            } else {
                LuvView()
            }
        case .her:
            if let split = model.herSplit {
                SplitView(pick: split)
            } else {
                HerView()
            }
        }
    }
}

#Preview {
    HubRootView()
        .preferredColorScheme(.dark)
        .modelContainer(InlyStore.container)
}
