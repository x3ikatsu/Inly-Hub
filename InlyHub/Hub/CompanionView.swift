import AVKit
import PhotosUI
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// The private Inly SI chat. Public chrome is the material pill and grey bubbles in CompanionChatChrome.
struct CompanionView: View {
    var session: CompanionSession
    var chat: ChatPresenter
    var active: Bool
    var onOpenBloodbook: () -> Void = {}
    var onConnectHealth: () -> Void = {}
    var onOpenSettings: () -> Void = {}
    var onClose: () -> Void

    @Environment(\.modelContext) private var context
    @Query(sort: \ChatMessage.date) private var allMessages: [ChatMessage]
    @State private var draft = ""
    @State private var keepFor: UUID?
    @State private var flashed: UUID?
    @State private var picked: PhotosPickerItem?
    @State private var showPicker = false
    @State private var showCamera = false
    @State private var showScanner = false
    @State private var showFiles = false
    @State private var confirmArchive = false
    @State private var debugMenuShown = false
    @State private var path: [CompanionRoute] = []
    @State private var expandedMedia: UUID?
    @State private var dictation = OnDeviceDictation()
    @State private var dictationBase = ""
    @State private var trayOpen = false
    @State private var replyTo: ChatMessage?
    @State private var keyboardHeight: CGFloat = 0
    /// chat-float: the last keyboard height seen (never reset to 0), so the + tray takes the keyboard's exact place.
    @State private var lastKeyboardHeight: CGFloat = 0
    /// Inly SI's first-use page, once ever (InlySIIntroMemory).
    @State private var showFirstUse = CompanionView.firstUsePending()
    @FocusState private var focused: Bool
    #if !INLY_ADMIN
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    #endif
    @Namespace private var mediaSpace

    private var messages: [ChatMessage] {
        guard let id = session.currentSessionID else { return [] }
        return allMessages.filter { $0.sessionID == id }
    }

    private var docked: Bool { focused || dictation.isListening }

    private func openProfile() {
        focused = false
        hideKeep()
        path.append(.profile)
    }

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let hp = 1 - chat.history
            ZStack {
                NavigationStack(path: $path) {
                    chatPage
                        .navigationBarTitleDisplayMode(.inline)
                        .navigationBarBackButtonHidden(true)
                        .toolbar { chatToolbar }
                        // Dark system bar. hub-si-header-fix (Ry 29 Nov, "grey bar"): public used to force a visible
                        // .ultraThinMaterial here, which over the chat's true black renders as a flat grey band. It now
                        // uses the system bar like the rest of Hub (CompanionProfileView, Profile, Settings): clear on
                        // black, with the system Liquid Glass scroll-edge blur once the transcript scrolls under it.
                        .toolbarColorScheme(.dark, for: .navigationBar)
                        #if !INLY_ADMIN
                        .toolbarBackground(.automatic, for: .navigationBar)
                        #endif
                        .navigationDestination(for: CompanionRoute.self) { route in
                            switch route {
                            case .profile:
                                CompanionProfileView(
                                    session: session,
                                    onHistory: {
                                        path.removeAll()
                                        chat.openHistory()
                                    }
                                )
                            }
                        }
                }
                .background(CompanionPopGesture())
                .background(Color.black.ignoresSafeArea())
                #if INLY_ADMIN
                // Live picture board (pub-inlysi-live-picture). Admin preview only.
                .modifier(LivePictureHost())
                #endif
                #if DEBUG
                .onAppear {
                    if UserDefaults.standard.string(forKey: InlySettingsKey.openRoute.rawValue) == "companionProfile" {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) {
                            if path.isEmpty { path.append(.profile) }
                        }
                    }
                    // DEBUG screenshot hook (pub-nav-back-header): `-inlyShowHistory YES` opens History over the chat.
                    if UserDefaults.standard.bool(forKey: InlySettingsKey.showHistory.rawValue) {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { chat.openHistory() }
                    }
                    if UserDefaults.standard.bool(forKey: InlySettingsKey.showCompanionMenu.rawValue) {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                            debugMenuShown = true
                        }
                    }
                }
                #endif
                .offset(x: -0.3 * w * hp)
                .overlay {
                    Color.black.opacity(0.35 * hp).ignoresSafeArea().allowsHitTesting(false)
                }
                .allowsHitTesting(hp < 0.02)
                .onChange(of: path) { _, new in
                    session.suppressesEdgeClose = !new.isEmpty
                }

                HistoryView(session: session, onBack: { chat.closeHistory() }) {
                    chat.closeHistory()
                }
                .frame(width: w, height: geo.size.height)
                .offset(x: chat.history * w)
                .shadow(color: .black.opacity(0.6 * hp), radius: 24, x: -8)
                .opacity(hp > 0.001 ? 1 : 0)
                .allowsHitTesting(hp > 0.5)
                .gesture(
                    InlyPan(
                        isEnabled: chat.historyShown,
                        shouldBegin: { v, _ in v.x > 0 && v.x > abs(v.y) * 1.2 },
                        onChange: { t in chat.dragHistory(t.x, width: w) },
                        onEnd: { _, v in chat.endHistory(velocity: v.x, width: w) }
                    )
                )

                if showFirstUse {
                    InlySIFirstUseView(onStart: {
                        InlySIIntroMemory.markShown()
                        withAnimation(HubTheme.ease) { showFirstUse = false }
                    })
                    .transition(.opacity)
                    .zIndex(2)
                }
            }
            .clipped()
        }
        .background(Color.black.ignoresSafeArea())
        // Marked as seen once it has actually been on screen for a moment (or Get Started is tapped),
        // so it never comes back even if they swipe away. Marking it the instant the view became
        // active let a launch-time active/inactive flicker hide it before anyone saw it.
        .task(id: active && showFirstUse) {
            guard active, showFirstUse else { return }
            try? await Task.sleep(for: .seconds(1.5))
            if !Task.isCancelled, active, showFirstUse { InlySIIntroMemory.markShown() }
        }
        .onChange(of: active) { _, isActive in
            if !isActive, showFirstUse, !InlySIIntroMemory.shouldShow() { showFirstUse = false }
            if !isActive {
                focused = false
                keepFor = nil
                dictation.stop()
                path.removeAll()
                session.suppressesEdgeClose = false
            }
        }
        .photosPicker(isPresented: $showPicker, selection: $picked, matching: .any(of: [.images, .videos]), preferredItemEncoding: .current)
        .onChange(of: picked) { _, item in
            guard let item else { return }
            picked = nil
            hideKeep()
            focused = false
            session.attach(item, in: context)
        }
        .fullScreenCover(isPresented: $showCamera) {
            CameraPicker(
                onImage: { image in
                    showCamera = false
                    session.attachImage(image, in: context)
                },
                onCancel: { showCamera = false }
            )
            .ignoresSafeArea()
        }
        .fullScreenCover(isPresented: $showScanner) {
            DocumentScanner(
                onPages: { pages in
                    showScanner = false
                    if let first = pages.first {
                        session.attachImage(first, in: context, label: pages.count > 1 ? "Looking at your scan…" : "Looking at your photo…")
                    }
                },
                onCancel: { showScanner = false }
            )
            .ignoresSafeArea()
        }
        .fileImporter(isPresented: $showFiles, allowedContentTypes: [.item], allowsMultipleSelection: false) { result in
            guard case .success(let urls) = result, let url = urls.first else { return }
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            session.attachFile(url, in: context)
        }
        .onChange(of: dictation.transcript) { _, text in
            guard dictation.isListening else { return }
            let base = dictationBase
            draft = base.isEmpty ? text : base + (base.hasSuffix(" ") ? "" : " ") + text
        }
        .confirmationDialog("This chat stays in History.", isPresented: $confirmArchive, titleVisibility: .visible) {
            Button("Start a new chat") { session.startNewChat() }
            Button("Cancel", role: .cancel) {}
        }
        .overlay {
            if let id = expandedMedia, let preview = session.previews[id] {
                MediaLightbox(preview: preview, namespace: mediaSpace, id: id) {
                    withAnimation(.spring(response: 0.38, dampingFraction: 0.86)) { expandedMedia = nil }
                }
            }
        }
    }

    @ToolbarContentBuilder
    private var chatToolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            // pub-nav-back-header: the shared native back button (system glass, no inner glass circle).
            #if INLY_ADMIN
            InlyBackButton {
                focused = false
                hideKeep()
                onClose()
            }
            #else
            // GB-49: the open/close button morphs with the companion (CompanionMorphButton.swift).
            CompanionMorphButton(chat: chat) {
                focused = false
                hideKeep()
                onClose()
            }
            #endif
        }
        ToolbarItem(placement: .principal) {
            Button {
                openProfile()
            } label: {
                CompanionTitlePill(backend: session.backend, activity: session.accessActivity, onTap: openProfile)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Inly SI, \(session.backend.label). Open profile.")
            .accessibilityIdentifier("inlysi.titlePill")
            // Toolbar content is capped below the largest sizes by default; the audit reported the pill's
            // "Inly SI" and "On-device" as partially unsupported. Allow the whole range.
            .dynamicTypeSize(DynamicTypeSize.xSmall ... DynamicTypeSize.accessibility5)
        }
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                companionMoreButtons
            } label: {
                // A titled Label, so the system bar button that wraps this Menu has a spoken
                // name. An image-only label left that wrapper unlabelled for VoiceOver.
                InlyNavIcon(systemName: "ellipsis", label: String(localized: "More"))
            }
            .accessibilityLabel("More")
            .accessibilityIdentifier("inlysi.more")
            #if DEBUG
            .popover(isPresented: $debugMenuShown, arrowEdge: .top) {
                companionMorePopover
                    .presentationCompactAdaptation(.popover)
            }
            #endif
        }
    }

    private var chatPage: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(messages) { message in
                            #if !INLY_ADMIN
                            if CompanionChatStyle.showsTimestamp(previous: previousDate(of: message), current: message.date) {
                                CompanionTimestamp(text: message.date.formatted(date: .omitted, time: .shortened))
                            }
                            #endif
                            row(message)
                                .id(message.id)
                            #if INLY_ADMIN || INLY_ZOEY_CHAT
                            // Zoey's sealed memory (planned): live card under the newest list / choice / confirm line only.
                            if message.role == .inly, message.id == messages.last(where: { $0.role == .inly })?.id {
                                if InlyMindMemoryCard.shows(message.text) {
                                    InlyMindMemoryCard(line: message.text)
                                        .padding(.top, 6)
                                } else if InlyMindMemoryOutcome.isForgetAllQuestion(message.text) {
                                    InlyMindMemoryForgetAllConfirm()
                                        .padding(.top, 6)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                            }
                            #endif
                        }
                        if session.isReplying || session.media != nil {
                            thinkingRow
                                .id("status")
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 28)
                    .padding(.bottom, 12)
                    .frame(maxWidth: .infinity)
                }
                .scrollIndicators(.hidden)
                .scrollEdgeEffectStyle(.automatic, for: .top)
                .scrollDismissesKeyboard(.interactively)
                .defaultScrollAnchor(.bottom)
                .onChange(of: messages.count) { _, _ in scrollToEnd(proxy, animated: true) }
                .onChange(of: messages.last?.text) { _, _ in scrollToEnd(proxy, animated: false) }
                .onChange(of: session.isReplying) { _, _ in scrollToEnd(proxy, animated: true) }
                #if INLY_ADMIN
                .simultaneousGesture(
                    TapGesture().onEnded { hideKeep() },
                    including: keepFor != nil ? .gesture : .none
                )
                #else
                .simultaneousGesture(
                    TapGesture().onEnded {
                        hideKeep()
                        if trayOpen {
                            withAnimation(reduceMotion ? .easeOut(duration: 0.2) : .spring(response: 0.32, dampingFraction: 0.86)) {
                                trayOpen = false
                            }
                        }
                    },
                    including: (keepFor != nil || trayOpen) ? .gesture : .none
                )
                #endif
            }
            if messages.isEmpty, session.surface == .none, !session.isReplying {
                empty.allowsHitTesting(false)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 0) {
                surfaceCard
                if let map = session.calmMap {
                    CalmMapCard(result: map, onDismiss: { session.dismissCalmMap() })
                        .padding(.horizontal, 16)
                        .padding(.bottom, 8)
                        .transition(.opacity)
                }
                if session.surface != .crisis {
                    MusicChatCards(session: session)
                }
                if showsSuggestions {
                    InlySISuggestionList(chips: suggestionChips) { chip in
                        sendSuggestion(chip)
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 14)
                    .transition(.opacity)
                }
                if messages.isEmpty, session.surface != .crisis {
                    InlySIOnDeviceCaption()
                        .padding(.bottom, 2)
                }
                if session.canStartBreathing, session.surface != .crisis {
                    BreathingOfferCard(
                        onBegin: { session.beginBreathing() },
                        onDismiss: { session.dismissBreathingOffer() }
                    )
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
                }
                composer
            }
        }
        .background(Color.black.ignoresSafeArea())
        .id(session.currentSessionID)
        // A container, so the escape action belongs to the chat as a whole. Without it SwiftUI copied the
        // action onto every child, which made plain text ("Does this still hold?", the on-device caption)
        // actionable and the audit reported "Hit area is too small" on them.
        .accessibilityElement(children: .contain)
        .accessibilityAction(.escape) { onClose() }
    }

    private var thinkingRow: some View {
        #if INLY_ADMIN
        HStack(alignment: .center, spacing: 8) {
            TwoStrokeLogo()
                .frame(width: 16, height: 16)
            Text(session.media?.label ?? "Thinking")
                .font(.inly(13))
                .foregroundStyle(Color.white.opacity(0.45))
            Spacer(minLength: 0)
        }
        .padding(.top, 10)
        .accessibilityElement(children: .combine)
        #else
        CompanionStatusLine(text: session.media?.label ?? "Thinking", showsMark: true)
            .padding(.top, 4)
        #endif
    }

    private var empty: some View {
        VStack(spacing: 18) {
            Text("What's on your mind?")
                .font(.inly(22, weight: .regular))
                .foregroundStyle(Color(white: 0.72))
                .multilineTextAlignment(.center)
            if case .unavailable(let reason) = session.readiness {
                VStack(spacing: 8) {
                    Text(reason.cardTitle)
                        .font(.inly(16, weight: .medium))
                        .foregroundStyle(Color.white)
                    Text(reason.cardBody)
                        .font(.inly(14))
                        .foregroundStyle(HubTheme.muted)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 22)
                .padding(.vertical, 18)
                .frame(maxWidth: 320)
                .hubGlass(.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        .padding(.horizontal, 32)
    }

    @ViewBuilder
    private var surfaceCard: some View {
        switch session.surface {
        case .none, .crisis:
            EmptyView()
        case .bloodbookOffer:
            BloodbookOfferCard(onOpen: {
                session.acceptBloodbookOffer()
                onOpenBloodbook()
            }, onDismiss: { session.dismissSurface() })
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
        case .healthPermission:
            HealthPermissionCard(onConnect: {
                session.dismissSurface()
                onConnectHealth()
            }, onDismiss: { session.dismissSurface() })
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
        case .mindConfirm:
            StateOfMindConfirmCard(onConfirm: { valence in
                session.confirmStateOfMind(valence: valence)
            }, onDismiss: { session.dismissSurface() })
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
        case .walkNudge:
            WalkNudgeCard(weekMinutes: session.walkWeekMinutes, onDismiss: { session.dismissSurface() })
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
        case .rememberConfirm(let text):
            RememberConfirmCard(text: text, onConfirm: {
                session.confirmRemember(in: context)
            }, onDismiss: { session.dismissSurface() })
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
        case .accessConfirm(let tool, let detail):
            AccessConfirmCard(tool: tool, detail: detail, onConfirm: {
                session.confirmAccess(in: context)
            }, onCancel: { session.dismissSurface() })
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
        case .morningFollowUp(let becoming, let step):
            MorningFollowUpCard(becoming: becoming, step: step, onYes: {
                session.answerMorning(taken: true, in: context)
            }, onNotYet: {
                session.answerMorning(taken: false, in: context)
            }, onSkip: {
                session.answerMorning(taken: nil, in: context)
            })
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
        case .staleMemory(let text):
            StaleMemoryCard(text: text, onStillTrue: {
                session.confirmStaleMemory(in: context)
            }, onDismiss: { session.dismissSurface() })
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
        }
    }

    private func row(_ message: ChatMessage) -> some View {
        if message.notice, CrisisResource.isCrisisMessage(message.text) {
            return AnyView(CrisisResourceCard().padding(.vertical, 8))
        }
        #if !INLY_ADMIN
        if message.notice {
            return AnyView(CompanionStatusLine(text: message.text).padding(.vertical, 2))
        }
        #endif
        let mine = message.role == .me
        #if INLY_ADMIN
        // Answers that shape themselves (pub-inlysi-shaped-answers): a validated spec draws Inly's own parts.
        if !mine, !message.notice, let spec = ShapedAnswerStore.shared.spec(for: message.id) {
            return AnyView(
                ShapedAnswerRow(messageID: message.id, words: MoodPoem.split(message.text).body, spec: spec,
                                canSay: !session.isReplying, onSay: { session.send($0, in: context) })
                    .padding(.vertical, 6)
                    .transition(.opacity)
            )
        }
        #endif
        return AnyView(
            HStack(spacing: 0) {
                if mine { Spacer(minLength: 8) }
                messageText(message, mine: mine)
                    #if INLY_ADMIN
                    // Source and confidence under replies that leaned on context or were unsure (pub-source-confidence).
                    .modifier(AnswerSourceFootnote(message: message, mine: mine))
                    #endif
                    #if INLY_ADMIN
                    .frame(maxWidth: mine ? 320 : .infinity, alignment: mine ? .trailing : .leading)
                    #else
                    .frame(maxWidth: mine ? 320 : nil as CGFloat?, alignment: mine ? .trailing : .leading)
                    #endif
                    .overlay(alignment: .bottom) {
                        Rectangle()
                            .fill(HubTheme.caret)
                            .frame(height: 1)
                            .shadow(color: HubTheme.caret, radius: 4)
                            .scaleEffect(x: flashed == message.id ? 1 : 0, anchor: .center)
                            .opacity(flashed == message.id ? 1 : 0)
                    }
                    .overlay(alignment: mine ? .topTrailing : .topLeading) {
                        if keepFor == message.id {
                            keepButton(message)
                                .offset(y: -40)
                                .transition(.scale(scale: 0.88, anchor: .bottom).combined(with: .opacity))
                        }
                    }
                    .contentShape(Rectangle())
                    .onTapGesture(count: 2) { showKeep(message) }
                    .onLongPressGesture(minimumDuration: HubTheme.holdDuration) { showKeep(message) }
                    .accessibilityAction(named: "Keep") { keep(message) }
                #if INLY_ADMIN
                if !mine { Spacer(minLength: 24) }
                #else
                if !mine { Spacer(minLength: CompanionChatStyle.inlyRightMargin) }
                #endif
            }
            .padding(.vertical, 6)
        )
    }

    @ViewBuilder
    private func messageText(_ message: ChatMessage, mine: Bool) -> some View {
        let media = mine ? Self.mediaParts(message.text) : nil
        if let media {
            VStack(alignment: .trailing, spacing: 8) {
                if let preview = session.previews[message.id] {
                    MediaBubble(preview: preview)
                        .matchedGeometryEffect(id: message.id, in: mediaSpace, isSource: expandedMedia != message.id)
                        .onTapGesture {
                            withAnimation(.spring(response: 0.38, dampingFraction: 0.86)) { expandedMedia = message.id }
                        }
                }
                Text(media.marker)
                    .font(.inly(13))
                    .foregroundStyle(Color.white.opacity(0.72))
                Text(media.description)
                    .font(.inly(15))
                    .lineSpacing(3)
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.trailing)
            }
            .padding(.vertical, 12)
            .padding(.horizontal, 16)
            .background(HubTheme.caret, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .frame(maxWidth: .infinity, alignment: .trailing)
        } else if mine {
            Text(message.text.isEmpty ? " " : message.text)
                .font(.inly(17))
                .lineSpacing(3)
                .foregroundStyle(.white)
                .padding(.vertical, 12)
                .padding(.horizontal, 16)
                .background(HubTheme.caret, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .frame(maxWidth: .infinity, alignment: .trailing)
        } else {
            let parts = MoodPoem.split(message.text)
            #if INLY_ADMIN
            VStack(alignment: .leading, spacing: 12) {
                Text(parts.body.isEmpty ? " " : parts.body)
                    .font(.inly(17))
                    .lineSpacing(4)
                    .foregroundStyle(message.notice ? Color.white.opacity(0.4) : Color(red: 242 / 255, green: 242 / 255, blue: 247 / 255))
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let poem = parts.poem, !message.notice {
                    poemBlock(poem)
                }
            }
            .padding(.vertical, 4)
            #else
            CompanionInlyBubble(reaction: reactionMark(for: message)) {
                Self.answerBody(parts.body, notice: message.notice, hugs: true)
                if let poem = parts.poem, !message.notice {
                    poemBlock(poem, hug: true)
                }
            }
            #endif
        }
    }

    #if !INLY_ADMIN
    private func reactionMark(for message: ChatMessage) -> String? {
        let latest = messages.last(where: { $0.role == .inly && !$0.notice })?.id
        return CompanionChatStyle.reactionMark(
            isInly: message.role == .inly,
            isNotice: message.notice,
            isLatestInly: message.id == latest,
            override: UserDefaults.standard.string(forKey: CompanionChatStyle.reactionKey)
        )
    }

    private func previousDate(of message: ChatMessage) -> Date? {
        messages.last(where: { $0.date < message.date })?.date
    }
    #endif

    #if !INLY_ADMIN
    /// Big push 271057 (RSI v2 answers): a reply can be several lines of brief work ending in "Final answer: ...". Every line
    /// keeps its own line (blank runs collapse to one gap), long lines wrap, nothing is cut, and the final-answer line is set
    /// apart and a step brighter so it reads as the answer. Plain replies render exactly as before. Text stays selectable.
    @ViewBuilder
    static func answerBody(_ body: String, notice: Bool, hugs: Bool = false) -> some View {
        let colour = notice ? Color.white.opacity(0.4) : Color(red: 242 / 255, green: 242 / 255, blue: 247 / 255)
        let split = Self.finalAnswerSplit(body)
        VStack(alignment: .leading, spacing: 10) {
            if !split.work.isEmpty || split.final == nil {
                // Ry, 1 Dec 2026: LUV and H3r in Zoey's words are the red logos.
                InlyBrand.text(split.work.isEmpty ? " " : split.work, size: 17)
                    .font(.inly(17))
                    .lineSpacing(4)
                    .foregroundStyle(colour)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .layoutPriority(hugs ? 1 : 0)
                    .frame(maxWidth: hugs ? nil as CGFloat? : .infinity, alignment: .leading)
            }
            if let final = split.final {
                InlyBrand.text(final, size: 17)
                    .font(.inly(17, weight: .semibold))
                    .lineSpacing(4)
                    .foregroundStyle(notice ? colour : .white)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .layoutPriority(hugs ? 1 : 0)
                    .frame(maxWidth: hugs ? nil as CGFloat? : .infinity, alignment: .leading)
                    .accessibilityAddTraits(.isHeader)
            }
        }
        .layoutPriority(hugs ? 1 : 0)
        #if INLY_ADMIN
        .textSelection(.enabled)
        #else
        .contextMenu {
            Button { InlySecurePasteboard.copy(body) } label: { Label("Copy", systemImage: "doc.on.doc") }
        }
        #endif
    }

    /// Splits off the last "Final answer:" line (the RSI v2 format). Work lines are trimmed, blank runs become one blank line.
    static func finalAnswerSplit(_ body: String) -> (work: String, final: String?) {
        var lines = body.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        var final: String?
        if let i = lines.lastIndex(where: { $0.range(of: #"^\**\s*final\s+answer\s*\**\s*[:\-–—]"#, options: [.regularExpression, .caseInsensitive]) != nil }) {
            final = lines[i].replacingOccurrences(of: "**", with: "")
            lines.remove(at: i)
        }
        var out: [String] = []
        for l in lines {
            if l.isEmpty { if let last = out.last, !last.isEmpty { out.append("") } } else { out.append(l) }
        }
        while out.last == "" { out.removeLast() }
        return (out.joined(separator: "\n"), final)
    }
    #endif

    private func poemBlock(_ poem: String, hug: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Rectangle()
                .fill(HubTheme.caret.opacity(0.7))
                .frame(width: 28, height: 1)
            Text(poem)
                .font(.inly(16).italic())
                .lineSpacing(6)
                .foregroundStyle(Color.white.opacity(0.7))
                .multilineTextAlignment(.leading)
                .layoutPriority(hug ? 1 : 0)
                .frame(maxWidth: hug ? nil as CGFloat? : .infinity, alignment: .leading)
        }
        .padding(.top, 4)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Poem. " + poem.replacingOccurrences(of: "\n", with: " "))
    }

    static func mediaParts(_ text: String) -> (marker: String, description: String)? {
        guard text.hasPrefix("📷 Photo") || text.hasPrefix("🎞 Video") || text.hasPrefix("📄 "),
              let cut = text.firstIndex(of: "\n") else {
            if text.hasPrefix("📄 ") { return (text, "") }
            return nil
        }
        return (String(text[..<cut]), String(text[text.index(after: cut)...]))
    }

    private func keepButton(_ message: ChatMessage) -> some View {
        HStack(spacing: 8) {
            Button {
                keep(message)
            } label: {
                Text(message.kept ? "Kept" : "Keep")
                    .font(.inly(14))
                    .foregroundStyle(Color.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Inly.Color.pfpBlack, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(.white.opacity(0.2), lineWidth: 0.5))
            }
            .buttonStyle(.plain)
            if !message.notice {
                Button {
                    hideKeep()
                    replyTo = message
                    trayOpen = false
                    focused = true
                } label: {
                    Text("Reply")
                        .font(.inly(14))
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(Inly.Color.pfpBlack, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(.white.opacity(0.2), lineWidth: 0.5))
                }
                .buttonStyle(.plain)
            }
        }
        .fixedSize()
    }

    @ViewBuilder
    private var mediaStrip: some View {
        if let media = session.media {
            HStack(spacing: 12) {
                Text(media.label)
                    .font(.inly(13))
                    .foregroundStyle(HubTheme.muted)
                    .contentTransition(.numericText())
                Spacer(minLength: 8)
                Button("Cancel") { session.cancelMedia() }
                    .font(.inly(13))
                    .foregroundStyle(Color.white.opacity(0.7))
                    .buttonStyle(.plain)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 8)
            .transition(.opacity)
        }
    }

    private var composer: some View {
        VStack(spacing: 0) {
            if let replyTo {
                replyCard(replyTo)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
            }
            mediaStrip
                .padding(.horizontal, 16)
            #if INLY_ADMIN
            composerRow
                // The bar floats 17 pt above the keyboard, the home indicator, or the tray.
                .padding(.bottom, 17)
            if trayOpen {
                attachmentTray
                    .frame(height: trayHeight)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            #else
            CompanionPublicComposer(
                draft: $draft,
                focused: $focused,
                menuOpen: $trayOpen,
                canAttach: canAttach,
                canSend: canSend,
                listening: dictation.isListening,
                cameraAvailable: CameraPicker.isAvailable,
                onSend: send,
                onDictate: { Task { await toggleDictation() } },
                onCamera: { showCamera = true },
                onPhotos: { showPicker = true },
                onFiles: { showFiles = true },
                onPrepareMenu: {
                    focused = false
                    dictation.stop()
                }
            )
            #endif
        }
        // Admin keeps separate glass shapes and the attachment tray. Public uses one material pill.
        .padding(.top, 8)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("chat.composerBar")
        .animation(.spring(response: 0.32, dampingFraction: 0.9), value: trayOpen)
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)) { note in
            if let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect {
                let height = max(0, UIScreen.main.bounds.height - frame.minY)
                keyboardHeight = height
                if height > 0 { lastKeyboardHeight = height }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .inlyResetComposer)) { _ in
            trayOpen = false
            replyTo = nil
        }
    }

    private func replyCard(_ message: ChatMessage) -> some View {
        HStack(alignment: .top, spacing: 10) {
            RoundedRectangle(cornerRadius: 1)
                .fill(HubTheme.caret)
                .frame(width: 2)
            VStack(alignment: .leading, spacing: 2) {
                Text("Reply")
                    .font(.inly(12, weight: .medium))
                    .foregroundStyle(HubTheme.caret)
                Text(MoodPoem.split(message.text).body)
                    .font(.inly(14))
                    .foregroundStyle(HubTheme.fg)
                    .lineLimit(2)
            }
            Spacer(minLength: 8)
            Button {
                withAnimation(.spring(response: 0.28, dampingFraction: 0.9)) { replyTo = nil }
            } label: {
                Image(systemName: "xmark")
                    .font(.inly(12, weight: .semibold))
                    .foregroundStyle(HubTheme.muted)
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Cancel reply")
        }
        .padding(10)
        .hubGlass(.regular, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    #if INLY_ADMIN
    /// The + tray takes the keyboard's place exactly (keyboard height above the home-indicator inset), so
    /// opening it from the keyboard swaps one for the other and the bar does not move. The old tray used the LIVE
    /// keyboard height (keyboard still up while the tray grew), so the bar jumped to the top over an empty panel
    /// before settling.
    private var trayHeight: CGFloat {
        let bottomInset = (UIApplication.shared.connectedScenes.first as? UIWindowScene)?.keyWindow?.safeAreaInsets.bottom ?? 34
        return max(lastKeyboardHeight - bottomInset, 246)
    }

    private var composerRow: some View {
        // chat-float, measured from Ry's @3x Messages screenshot (390 pt): + is a 40 pt glass circle 16 pt from the
        // left, 13 pt gap, then the glass capsule field (40 pt tall) running to 17 pt from the right edge.
        HStack(alignment: .bottom, spacing: 13) {
            Button {
                toggleTray()
            } label: {
                Image(systemName: "plus")
                    .font(.inly(18, weight: .semibold))
                    .foregroundStyle(canAttach || trayOpen ? Color.white : Color.white.opacity(0.4))
                    .rotationEffect(.degrees(trayOpen ? 45 : 0))
                    .frame(width: 40, height: 40)
                    .hubGlass(.regular, in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .disabled(!canAttach && !trayOpen)
            .accessibilityLabel(trayOpen ? "Close attachments" : "Attach")
            .animation(.spring(response: 0.32, dampingFraction: 0.72), value: trayOpen)

            HStack(spacing: 8) {
                TextField("", text: $draft, prompt: Text("Ask Inly SI").foregroundStyle(Color.white.opacity(0.35)), axis: .vertical)
                    .font(.inly(17))
                    .foregroundStyle(Color.white)
                    .tint(HubTheme.caret)
                    .focused($focused)
                    .lineLimit(1...5)
                    .submitLabel(.send)
                    .onSubmit(send)
                    .accessibilityIdentifier("chat.composer")
                    .onTapGesture {
                        if trayOpen {
                            withAnimation(.spring(response: 0.32, dampingFraction: 0.9)) { trayOpen = false }
                            focused = true
                        }
                    }

                if canSend {
                    Button(action: send) {
                        Image(systemName: "arrow.up")
                            .font(.inly(14, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 32, height: 32)
                            .background(HubTheme.caret, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Send")
                    .transition(.scale.combined(with: .opacity))
                } else {
                    if CameraPicker.isAvailable {
                        Button {
                            showCamera = true
                        } label: {
                            Image(systemName: "camera")
                                .font(.inly(16, weight: .medium))
                                .foregroundStyle(Color.white.opacity(0.85))
                                .frame(width: 28, height: 28)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(!canAttach)
                        .accessibilityLabel("Camera")
                    }
                    Button {
                        Task { await toggleDictation() }
                    } label: {
                        Image(systemName: dictation.isListening ? "mic.fill" : "mic")
                            .font(.inly(16, weight: .medium))
                            .foregroundStyle(dictation.isListening ? HubTheme.caret : Color.white.opacity(0.85))
                            .frame(width: 28, height: 28)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(dictation.isListening ? "Stop dictation" : "Dictate")
                }
            }
            .padding(.leading, 16)
            .padding(.trailing, 6)
            .padding(.vertical, 6)
            .frame(minHeight: 40)
            .background {
                Capsule()
                    .fill(Color.black.opacity(0.01))
                    .hubGlass(.regular, in: Capsule())
            }
        }
        .padding(.leading, 16)
        .padding(.trailing, 17)
        .animation(.spring(response: 0.28, dampingFraction: 0.86), value: canSend)
    }

    private var attachmentTray: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Add")
                .font(.inly(13, weight: .semibold))
                .tracking(1.2)
                .textCase(.uppercase)
                .foregroundStyle(HubTheme.muted)
                .padding(.horizontal, 20)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 14) {
                    #if INLY_ADMIN
                    trayAction("Focus on me", system: "mic.fill") { startFocusOnMe() }
                    #endif
                    trayAction("Photos", system: "photo.on.rectangle") { showPicker = true }
                    if CameraPicker.isAvailable {
                        trayAction("Camera", system: "camera") { showCamera = true }
                    }
                    if DocumentScanner.isAvailable {
                        trayAction("Scan", system: "doc.viewfinder") { showScanner = true }
                    }
                    trayAction("File", system: "folder") { showFiles = true }
                }
                .padding(.horizontal, 20)
            }
            Spacer(minLength: 0)
        }
        .padding(.top, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color.black.opacity(0.001))
    }

    private func trayAction(_ title: String, system: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: system)
                    .font(.inly(20, weight: .medium))
                    .foregroundStyle(HubTheme.fg)
                    .frame(width: 56, height: 56)
                    .hubGlass(.regular, in: Circle())
                Text(title)
                    .font(.inly(12, weight: .medium))
                    .foregroundStyle(HubTheme.muted)
            }
            .frame(width: 72)
        }
        .buttonStyle(.plain)
        .disabled(!canAttach)
    }

    private func toggleTray() {
        if trayOpen {
            withAnimation(.spring(response: 0.32, dampingFraction: 0.9)) { trayOpen = false }
            focused = true
        } else {
            focused = false
            dictation.stop()
            withAnimation(.spring(response: 0.32, dampingFraction: 0.9)) { trayOpen = true }
        }
        HubHaptics.select()
    }
    #endif

    private var canAttach: Bool {
        !session.isReplying && session.media == nil
    }

    private var canSend: Bool {
        !session.isReplying && session.media == nil && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    #if INLY_ADMIN
    private func startFocusOnMe() {
        focused = false
        hideKeep()
        dictation.stop()
        withAnimation(.spring(response: 0.32, dampingFraction: 0.9)) { trayOpen = false }
        Task { await FocusOnMeSession.shared.requestStart() }
    }
    #endif

    @ViewBuilder
    private var companionMoreButtons: some View {
        #if INLY_ADMIN
        Button("Focus on me", systemImage: "mic.fill") { startFocusOnMe() }
        #endif
        Button("Your sessions", systemImage: "point.3.connected.trianglepath.dotted") {
            focused = false
            hideKeep()
            session.sessionsShown = true
        }
        Button("History", systemImage: "clock.arrow.circlepath") {
            focused = false
            chat.openHistory()
        }
        Button(MemoryName.pick("What I remember"), systemImage: "brain") {
            focused = false
            session.memoriesShown = true
        }
        #if INLY_ADMIN
        Button("What Inly remembers", systemImage: "text.book.closed") {
            focused = false
            session.notesShown = true
        }
        #endif
        #if INLY_ADMIN
        Button("Live picture", systemImage: "waveform.path.ecg") {
            focused = false
            hideKeep()
            LivePictureRouter.shared.shown = true
        }
        #endif
        Divider()
        Button("New chat", systemImage: "square.and.pencil") {
            confirmArchive = true
        }
        Button("Settings", systemImage: "gearshape") {
            onOpenSettings()
        }
    }

    #if DEBUG
    private var companionMorePopover: some View {
        VStack(alignment: .leading, spacing: 0) {
            #if INLY_ADMIN
            popoverRow("Focus on me", system: "mic.fill") {
                debugMenuShown = false
                startFocusOnMe()
            }
            #endif
            popoverRow("Your sessions", system: "point.3.connected.trianglepath.dotted") {
                debugMenuShown = false
                focused = false
                session.sessionsShown = true
            }
            popoverRow("History", system: "clock.arrow.circlepath") {
                debugMenuShown = false
                focused = false
                chat.openHistory()
            }
            popoverRow(MemoryName.pick("What I remember"), system: "brain") {
                debugMenuShown = false
                focused = false
                session.memoriesShown = true
            }
            #if INLY_ADMIN
            popoverRow("What Inly remembers", system: "text.book.closed") {
                debugMenuShown = false
                focused = false
                session.notesShown = true
            }
            #endif
            #if INLY_ADMIN
            popoverRow("Live picture", system: "waveform.path.ecg") {
                debugMenuShown = false
                focused = false
                LivePictureRouter.shared.shown = true
            }
            #endif
            Rectangle().fill(Color.white.opacity(0.12)).frame(height: 0.5).padding(.vertical, 4)
            popoverRow("New chat", system: "square.and.pencil") {
                debugMenuShown = false
                confirmArchive = true
            }
            popoverRow("Settings", system: "gearshape") {
                debugMenuShown = false
                onOpenSettings()
            }
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 4)
        .frame(width: 260)
        .preferredColorScheme(.dark)
    }

    private func popoverRow(_ title: String, system: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Text(title)
                    .font(.inly(17, weight: .regular))
                    .foregroundStyle(.white)
                Spacer()
                Image(systemName: system)
                    .font(.inly(15, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.85))
                    .frame(width: 22)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
    #endif

    private func scrollToEnd(_ proxy: ScrollViewProxy, animated: Bool) {
        let scroll = {
            if session.isReplying || session.media != nil {
                proxy.scrollTo("status", anchor: .bottom)
            } else if let last = messages.last?.id {
                proxy.scrollTo(last, anchor: .bottom)
            }
        }
        if animated {
            withAnimation(.spring(response: 0.38, dampingFraction: 0.9), scroll)
        } else {
            scroll()
        }
    }

    /// Empty state of every new chat: suggestions until they type, attach or the tray opens.
    private var showsSuggestions: Bool {
        messages.isEmpty && session.surface == .none && !session.isReplying && session.media == nil
            && !trayOpen && draft.isEmpty && !showFirstUse
    }

    private var suggestionChips: [InlySISuggestions.Chip] {
        let health = InlyShield.tool(ToolRequest(name: .healthSummary, arguments: [:], source: .user), policy: session.tools.currentPolicy())
        let available: Bool
        switch health {
        case .allow, .confirm: available = true
        case .deny: available = false
        }
        return InlySISuggestions.chips(healthSummaryAvailable: available)
    }

    /// Tapping a chip fills the field with it and sends it.
    private func sendSuggestion(_ chip: InlySISuggestions.Chip) {
        HubHaptics.select()
        draft = chip.title
        send()
    }

    static func firstUsePending() -> Bool {
        #if DEBUG
        // Simulator hooks: `-inlySIFirstUse YES` forces it, `-inlySIFirstUse reset` clears the flag.
        switch UserDefaults.standard.string(forKey: InlySettingsKey.siFirstUse.rawValue) {
        case "YES", "1", "true": return true
        case "reset": UserDefaults.standard.removeObject(forKey: InlySIIntroMemory.seenKey)
        case "NO", "0", "false": return false
        default: break
        }
        #endif
        return InlySIIntroMemory.shouldShow()
    }

    private func send() {
        guard canSend else { return }
        HubHaptics.press()   // important button: send
        let text = draft
        draft = ""
        hideKeep()
        dictation.stop()
        trayOpen = false
        let quoted = replyTo
        replyTo = nil
        if let quoted {
            session.send(text, prompt: "The user is replying to this earlier line:\n\(MoodPoem.split(quoted.text).body)\n\nTheir reply: \(text)", in: context)
        } else {
            session.send(text, in: context)
        }
    }

    private func crimsonAction() {
        if canSend {
            send()
        } else {
            HubHaptics.play(.chatNudge)
        }
    }

    private func toggleDictation() async {
        if dictation.isListening {
            HubHaptics.press()   // mic stops
            dictation.stop()
            return
        }
        if dictation.state == .unavailable {
            HubHaptics.warning()   // mic unavailable
            return
        }
        dictationBase = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        HubHaptics.press()   // mic starts
        await dictation.toggle()
        if dictation.state == .unavailable {
            HubHaptics.warning()   // mic unavailable
        }
    }

    private func showKeep(_ message: ChatMessage) {
        guard !message.notice, !message.text.isEmpty else { return }
        HubHaptics.play(.chatKeep)
        withAnimation(.spring(response: 0.32, dampingFraction: 0.78)) { keepFor = message.id }
    }

    private func hideKeep() {
        guard keepFor != nil else { return }
        withAnimation(.spring(response: 0.22, dampingFraction: 0.95)) { keepFor = nil }
    }

    private func keep(_ message: ChatMessage) {
        session.keep(message, in: context)
        withAnimation(.spring(response: 0.4, dampingFraction: 0.86)) { flashed = message.id }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(650))
            hideKeep()
            withAnimation(.easeOut(duration: 0.4)) { flashed = nil }
        }
    }
}

private enum CompanionRoute: Hashable {
    case profile
}

/// Combined mark + name + mode, in one Liquid Glass capsule.
struct CompanionTitlePill: View {
    var backend: CompanionBackend
    var activity: String? = nil
    var onTap: (() -> Void)? = nil
    @State private var showActivity = false

    /// Explanation behind the Basic label. Built-in replies, on this iPhone.
    static var basicExplainer: String { InlyModelCopy.line }

    /// Same fact as the explainer. Nothing here is waiting on a model.
    static var basicReason: String { "Inly SI uses its built-in replies." }

    /// Basic is the public reply path. Admin still distinguishes its own engines.
    private var isFull: Bool {
        #if INLY_ADMIN
        backend != .rules
        #else
        backend != .rules && InlySIEngineCoreState.loaded
        #endif
    }
    private var statusColor: Color {
        #if INLY_ADMIN
        isFull ? Color(red: 0.35, green: 0.85, blue: 0.38) : Color(red: 0.95, green: 0.72, blue: 0.28)
        #else
        // hub-si-header-fix: no yellow or green outside the palette. The dot takes the status line's own grey.
        HubTheme.descriptionGrey
        #endif
    }

    var body: some View {
        // pub-nav-back-header (Ry t919u/t920u): mark and text evenly spaced and centred on one line of sight;
        // the status line is caption size with a dot and (i) scaled to it, so the pill stays compact.
        HStack(alignment: .center, spacing: InlyTitlePillMetrics.gap) {
            InlySIGlyph()
                .frame(width: InlyTitlePillMetrics.glyph, height: InlyTitlePillMetrics.glyph)
            VStack(alignment: .leading, spacing: 0) {
                Text("Inly SI")
                    .font(.inly(17, weight: .semibold))
                    .foregroundStyle(.white)
                    .fixedSize()
                HStack(alignment: .center, spacing: 4) {
                    if let activity, !activity.isEmpty {
                        Circle()
                            .fill(HubTheme.mark)
                            .frame(width: 6, height: 6)
                            .overlay(
                                Circle().stroke(HubTheme.mark.opacity(0.7), lineWidth: 1.5).scaleEffect(showActivity ? 1.8 : 1).opacity(showActivity ? 0 : 0.9)
                            )
                            .accessibilityLabel(activity)
                    } else {
                        Circle()
                            .fill(statusColor)
                            .frame(width: 6, height: 6)
                            .accessibilityHidden(true)
                    }
                    Text(backend.shortMode)
                        .fixedSize()
                    if !isFull {
                        Image(systemName: "info.circle")
                            .font(.inly(10, weight: .regular))
                            .accessibilityHidden(true)
                    }
                }
                .font(.inly(12, weight: .regular))
                .foregroundStyle(Color.white.opacity(0.55))
            }
        }
        .padding(.leading, InlyTitlePillMetrics.leading)
        .padding(.trailing, InlyTitlePillMetrics.trailing)
        .frame(minHeight: 44)
        .hubGlass(.regular, in: Capsule())
        // The pill's own tap wins over the enclosing toolbar Button, so it
        // forwards to onTap (open profile, where Basic ⓘ is explained) unless
        // an activity popover is showing.
        .onTapGesture {
            if activity != nil { showActivity.toggle() } else { onTap?() }
        }
        .popover(isPresented: $showActivity, arrowEdge: .top) {
            Text(activity ?? "")
                .font(.inly(14))
                .foregroundStyle(HubTheme.fg)
                .padding(14)
                .presentationCompactAdaptation(.popover)
        }
        .onChange(of: activity) { _, new in
            if new != nil { showActivity = false }
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 1.1).repeatForever(autoreverses: true)) {
                if activity != nil { showActivity = false }
            }
        }
    }
}

/// Pill geometry. The glyph's ink is drawn edge to edge in its frame, so the gaps below are the real visible gaps.
enum InlyTitlePillMetrics {
    static let glyph: CGFloat = 20
    static let gap: CGFloat = 8
    static let leading: CGFloat = 12
    static let trailing: CGFloat = 16
}

/// The Inly mark in the title pill. hub-si-header-fix (Ry 29 Nov, "logo"): this used to be a hand-drawn Canvas stand-in
/// (two tapered paths plus a blur layer at 55%), which read dim and muddy at 20 pt. It is now the official logo asset.
struct InlySIGlyph: View {
    var body: some View {
        InlyBrandLogo()
    }
}

/// The official InlyLogo asset, never redrawn, drawn in #690008, the only red. The asset's own pixels are a brighter
/// red (rgb 255, 55, 40) with soft faded ends; as a template image it keeps exactly that shape and those faded ends,
/// and takes #690008 as its colour. Inly Admin keeps its own logo as it is.
struct InlyBrandLogo: View {
    var body: some View {
        #if INLY_ADMIN
        InlyAppLogo()
        #else
        Image(InlyAppLogo.assetName)
            .resizable()
            .renderingMode(.template)
            .interpolation(.high)
            .antialiased(true)
            .scaledToFit()
            .foregroundStyle(InlyCrimson.brand)
            .accessibilityHidden(true)
        #endif
    }
}

/// Companion profile, pushed from the title pill. Content scrolls under a
/// system bar that stays clear at the top and gains material as you scroll.
struct CompanionProfileView: View {
    // hub-si-header-fix (Ry 29 Nov, paragraph printed twice): in public Hub the engine line above is InlyModelCopy.line,
    // and the Basic explainer is CompanionTitlePill.basicExplainer, which is the same InlyModelCopy.line, so the page
    // printed it twice. Public shows it once; Inly Admin's engine line is different, so Admin keeps both.
    static var showsBasicExplainer: Bool {
        #if INLY_ADMIN
        true
        #else
        false
        #endif
    }
    var session: CompanionSession
    var onHistory: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollViewReader { proxy in
        ScrollView {
            VStack(spacing: 22) {
                // hub-si-header-fix: the official asset in #690008 (InlyBrandLogo), not the brighter red glow.
                InlyBrandLogo()
                    .frame(width: 88, height: 88)
                    .padding(.top, 28)
                VStack(spacing: 6) {
                    Text("Inly SI")
                        .font(.inly(28, weight: .semibold))
                        .foregroundStyle(.white)
                        .id("profile-name")
                    // pub-nav-back-header (Ry t921u): honest engine line. Public never uses Apple's model for Inly SI.
                    #if INLY_ADMIN
                    Text(session.backend == .rules ? "Basic mode, a fallback on this iPhone" : "Inly SI model, on this iPhone")
                        .font(.inly(14, weight: .medium))
                        .foregroundStyle(HubTheme.descriptionGrey)
                    #else
                    Text(InlyModelCopy.line)
                        .font(.inly(14, weight: .medium))
                        .foregroundStyle(HubTheme.descriptionGrey)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 28)
                    #endif
                    if Self.showsBasicExplainer, session.backend == .rules {
                        // Tapping the "Basic ⓘ" pill lands here: a plain, calm explanation.
                        Text(CompanionTitlePill.basicExplainer)
                            .font(.inly(13))
                            .foregroundStyle(HubTheme.descriptionGrey)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.horizontal, 32)
                            .padding(.top, 6)
                            .accessibilityIdentifier("inlysi.basicExplainer")
                    }
                }
                // Ry t931u: the credit is just "Inly, Inc. by Ry" (same founder-line grey). The full name stays in the
                // Privacy Policy (legal text) and in code headers only.
                Text(InlyMotto.credit)
                    .font(.inly(15))
                    .foregroundStyle(HubTheme.founderGrey)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 28)
                    .padding(.top, 4)
                    .id("profile-about")

                VStack(spacing: 0) {
                    profileLink(MemoryName.pick("What I remember"), system: "brain") { session.memoriesShown = true }
                    divider
                    profileLink(String(localized: "History"), system: "clock.arrow.circlepath", action: onHistory)
                    divider
                    profileLink(String(localized: "Your sessions"), system: "point.3.connected.trianglepath.dotted") { session.sessionsShown = true }
                    divider
                    profileLink(String(localized: "Future Self"), system: "sun.horizon") { session.futureSelfShown = true }
                }
                .hubGlass(.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .padding(.horizontal, 20)
                .padding(.top, 12)

                InlyMapsToggle()
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                    .hubGlass(.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .padding(.horizontal, 20)

                // pub-nav-back-header (Ry t926u "why is there so much blank space"): a 520 pt clear spacer used to sit
                // here so the page could always scroll under the bar for a screenshot. It made ~520 pt of empty black
                // scroll after the last card. Removed; the 40 pt bottom padding below is the only end space now.
                Color.clear.frame(height: 0).id("profile-bottom")
            }
            .frame(maxWidth: .infinity)
            .padding(.bottom, 40)
        }
        #if DEBUG
        .onAppear {
            if UserDefaults.standard.bool(forKey: InlySettingsKey.scrollCompanionProfile.rawValue) {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                    withAnimation(.easeInOut(duration: 0.4)) {
                        // Park the name just under the nav so the about line
                        // and links stay in view and the bar can pick up material.
                        proxy.scrollTo("profile-about", anchor: .top)
                    }
                }
            }
        }
        #endif
        }
        .background(Color.black.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                InlyBackButton { dismiss() }
            }
        }
        .toolbarBackground(.automatic, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .tint(.white)
        .background(CompanionPopGesture())
    }

    private var divider: some View {
        Rectangle().fill(Color.white.opacity(0.08)).frame(height: 0.5).padding(.leading, 52)
    }

    private func profileLink(_ title: String, system: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: system)
                    .font(.inly(16, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.8))
                    .frame(width: 28)
                Text(title)
                    .font(.inly(16))
                    .foregroundStyle(.white)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.inly(13, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.28))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Re-enables the interactive pop gesture when a custom or hidden back button
/// would otherwise disable it.
private struct CompanionPopGesture: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Controller { Controller() }
    func updateUIViewController(_ uiViewController: Controller, context: Context) {}

    final class Controller: UIViewController, UIGestureRecognizerDelegate {
        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            hook()
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            hook()
        }

        private func hook() {
            guard let nav = findNav(), let pop = nav.interactivePopGestureRecognizer else { return }
            pop.isEnabled = true
            pop.delegate = self
        }

        private func findNav() -> UINavigationController? {
            var current: UIViewController? = self
            while let c = current {
                if let nav = c as? UINavigationController { return nav }
                if let nav = c.navigationController { return nav }
                current = c.parent
            }
            var view: UIView? = self.view
            while let v = view {
                if let nav = v.next as? UINavigationController { return nav }
                view = v.superview
            }
            return self.view.window?.rootViewController?.inlyFirstNav()
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            (navigationController?.viewControllers.count ?? 0) > 1
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            false
        }
    }
}

nonisolated struct SendMark: Shape {
    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 18
        var p = Path()
        p.move(to: CGPoint(x: 3 * s, y: 9 * s))
        p.addLine(to: CGPoint(x: 14 * s, y: 9 * s))
        p.move(to: CGPoint(x: 10 * s, y: 4.5 * s))
        p.addLine(to: CGPoint(x: 14.5 * s, y: 9 * s))
        p.addLine(to: CGPoint(x: 10 * s, y: 13.5 * s))
        return p.offsetBy(dx: rect.minX, dy: rect.minY)
    }
}

/// Photo or video in the thread. 12 pt corners; tap opens a fullscreen viewer.
struct MediaBubble: View {
    let preview: MediaPreview
    @State private var player: AVPlayer?

    private var size: CGSize {
        let aspect = max(0.4, min(2.4, preview.aspect))
        let width = min(240, 300 * aspect)
        return CGSize(width: width, height: width / aspect)
    }

    private var videoURL: URL? {
        if case .video(let url) = preview.kind { return url }
        return nil
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        ZStack {
            if let player {
                VideoPlayer(player: player)
            } else if let image = preview.image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Inly.Color.pfpBlack  // whole-hub: was white 0.07 (#121212)
            }
            if let url = videoURL, player == nil {
                ZStack {
                    Circle().fill(.black.opacity(0.55))
                    Image(systemName: "play.fill")
                        .font(.inly(16, weight: .light))
                        .foregroundStyle(.white)
                        .offset(x: 1.5)
                }
                .frame(width: 46, height: 46)
                .allowsHitTesting(false)
            }
        }
        .frame(width: size.width, height: size.height)
        .clipShape(shape)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(videoURL == nil ? "Shared photo" : "Shared video")
        .onDisappear {
            player?.pause()
            player = nil
        }
    }
}

private struct MediaLightbox: View {
    let preview: MediaPreview
    var namespace: Namespace.ID
    var id: UUID
    var onClose: () -> Void
    @State private var drag: CGFloat = 0

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.black.opacity(max(0, 1 - abs(drag) / 420))
                .ignoresSafeArea()
                .onTapGesture(perform: onClose)
            Group {
                if let image = preview.image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .matchedGeometryEffect(id: id, in: namespace)
                        .padding(16)
                        .offset(y: drag)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.inly(14, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .hubGlass(.regular, in: Circle())
            }
            .buttonStyle(.plain)
            .padding(.leading, 16)
            .padding(.top, 56)
            .accessibilityLabel("Close")
        }
        .gesture(
            DragGesture()
                .onChanged { drag = $0.translation.height }
                .onEnded { value in
                    if value.translation.height > 80 { onClose() }
                    else { withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) { drag = 0 } }
                }
        )
    }
}


private extension UIViewController {
    func inlyFirstNav() -> UINavigationController? {
        if let nav = self as? UINavigationController { return nav }
        if let nav = navigationController { return nav }
        for child in children {
            if let nav = child.inlyFirstNav() { return nav }
        }
        if let presented = presentedViewController {
            return presented.inlyFirstNav()
        }
        return nil
    }
}
