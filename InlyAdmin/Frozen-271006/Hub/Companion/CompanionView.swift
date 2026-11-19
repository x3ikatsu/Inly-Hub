import AVKit
import PhotosUI
import SwiftData
import SwiftUI

/// The private chat. No bubbles: Ry's words right-aligned in white, Inly's left in dim grey.
struct CompanionView: View {
    var session: CompanionSession
    var chat: ChatPresenter
    var active: Bool
    var onClose: () -> Void

    @Environment(\.modelContext) private var context
    @Query(sort: \ChatMessage.date) private var allMessages: [ChatMessage]
    @State private var draft = ""
    @State private var keepFor: UUID?
    @State private var flashed: UUID?
    @State private var picked: PhotosPickerItem?
    @FocusState private var focused: Bool

    /// Only the chat on screen.
    private var messages: [ChatMessage] {
        guard let id = session.currentSessionID else { return [] }
        return allMessages.filter { $0.sessionID == id }
    }

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let hp = 1 - chat.history
            ZStack {
                column
                    // Same parallax as the feed: the chat slides back a third and dims as History comes in.
                    .offset(x: -0.3 * w * hp)
                    .overlay {
                        Color.black.opacity(0.35 * hp).ignoresSafeArea().allowsHitTesting(false)
                    }
                    .allowsHitTesting(hp < 0.02)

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
            }
        }
        .background(HubTheme.bg.ignoresSafeArea())
        .onChange(of: active) { _, isActive in
            if !isActive {
                focused = false
                keepFor = nil
            }
        }
    }

    private var column: some View {
        VStack(spacing: 0) {
            header
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(messages) { message in
                            row(message)
                                .id(message.id)
                        }
                    }
                    .padding(.horizontal, 22)
                    .padding(.vertical, 8)
                }
                .scrollIndicators(.hidden)
                .scrollDismissesKeyboard(.interactively)
                .defaultScrollAnchor(.bottom)
                .overlay(alignment: .top) {
                    if messages.isEmpty { empty.allowsHitTesting(false) }
                }
                .onChange(of: messages.count) { _, _ in scrollToEnd(proxy, animated: true) }
                .onChange(of: messages.last?.text) { _, _ in scrollToEnd(proxy, animated: false) }
                .simultaneousGesture(TapGesture().onEnded { hideKeep() })
            }
            composer
        }
        .background(HubTheme.bg.ignoresSafeArea())
        .id(session.currentSessionID)
    }

    // MARK: Pieces

    private var header: some View {
        ZStack {
            HStack {
                Button(action: onClose) {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 17, weight: .regular))
                        .foregroundStyle(HubTheme.quiet)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close")
                Spacer()
                // What Inly remembers: same thin glyph style as History.
                Button {
                    focused = false
                    hideKeep()
                    session.notesShown = true
                } label: {
                    Image(systemName: "brain")
                        .font(.system(size: 19, weight: .light))
                        .foregroundStyle(HubTheme.quiet)
                        .frame(width: 40, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("What Inly remembers")
                // X-style top-bar icon: thin monochrome glyph, no label, no fill, 44 pt target.
                Button {
                    focused = false
                    hideKeep()
                    chat.openHistory()
                } label: {
                    Image(systemName: "clock.arrow.circlepath")
                        .font(.system(size: 20, weight: .light))
                        .foregroundStyle(HubTheme.quiet)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("History")
            }
            VStack(spacing: 4) {
                logo
                    .frame(width: 22, height: 22)
                    .onTapGesture(perform: onClose)
                Text("on device")
                    .font(.system(size: 11))
                    .tracking(0.6)
                    .foregroundStyle(HubTheme.dim)
            }
        }
        .padding(.horizontal, 6)
        .padding(.top, 6)
        .padding(.bottom, 10)
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private var logo: some View {
        if session.isReplying || session.media != nil {
            TwoStrokeLogo()
                .phaseAnimator([1.0, 0.42]) { view, phase in
                    view.opacity(phase)
                } animation: { _ in
                    .easeInOut(duration: 0.58)
                }
        } else {
            TwoStrokeLogo()
        }
    }

    private var empty: some View {
        VStack(spacing: 14) {
            Text("What's on your mind?")
                .font(.system(size: 16))
                .foregroundStyle(Color(white: 0.54))
            if case .unavailable(let why) = session.readiness {
                Text(why)
                    .font(.system(size: 13))
                    .foregroundStyle(HubTheme.dim)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 20)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 40)
    }

    private func row(_ message: ChatMessage) -> some View {
        let mine = message.role == .me
        return HStack(spacing: 0) {
            if mine { Spacer(minLength: 44) }
            messageText(message, mine: mine)
                .padding(.bottom, 4)
                .overlay(alignment: .bottom) {
                    Rectangle()
                        .fill(HubTheme.mark)
                        .frame(height: 1)
                        .shadow(color: HubTheme.mark, radius: 4)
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
            if !mine { Spacer(minLength: 44) }
        }
        .padding(.vertical, 10)
    }

    /// Shared photos and videos are saved as text: a marker line ("📷 Photo", "🎞 Video, 3:42") over the description.
    @ViewBuilder
    private func messageText(_ message: ChatMessage, mine: Bool) -> some View {
        let media = mine ? Self.mediaParts(message.text) : nil
        if let media {
            VStack(alignment: .trailing, spacing: 6) {
                // This run only: the picture or video itself, above the saved text. Never stored.
                if let preview = session.previews[message.id] {
                    MediaBubble(preview: preview)
                        .padding(.bottom, 4)
                        .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .bottomTrailing)))
                }
                Text(media.marker)
                    .font(.system(size: 13))
                    .tracking(0.3)
                    .foregroundStyle(HubTheme.quiet)
                Text(media.description)
                    .font(.system(size: 15))
                    .lineSpacing(4)
                    .foregroundStyle(Color(white: 0.82))
                    .multilineTextAlignment(.trailing)
            }
        } else {
            Text(message.text.isEmpty ? " " : message.text)
                .font(.system(size: 16))
                .lineSpacing(4)
                .foregroundStyle(mine ? Color.white : Color(white: message.notice ? 0.36 : 0.54))
                .multilineTextAlignment(mine ? .trailing : .leading)
        }
    }

    static func mediaParts(_ text: String) -> (marker: String, description: String)? {
        guard text.hasPrefix("📷 Photo") || text.hasPrefix("🎞 Video"),
              let cut = text.firstIndex(of: "\n") else { return nil }
        return (String(text[..<cut]), String(text[text.index(after: cut)...]))
    }

    private func keepButton(_ message: ChatMessage) -> some View {
        Button {
            keep(message)
        } label: {
            Text(message.kept ? "Kept" : "Keep")
                .font(.system(size: 14))
                .tracking(0.3)
                .foregroundStyle(HubTheme.fg)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(Color(white: 0.067), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(.white.opacity(0.2), lineWidth: 0.5))
                .shadow(color: .black, radius: 12, y: 8)
                .fixedSize()
        }
        .buttonStyle(.plain)
    }

    /// Shown while a photo or video is being described. Cancel stops it and nothing is saved.
    @ViewBuilder
    private var mediaStrip: some View {
        if let media = session.media {
            HStack(spacing: 12) {
                Text(media.label)
                    .font(.system(size: 13))
                    .foregroundStyle(HubTheme.muted)
                    .contentTransition(.numericText())
                Spacer(minLength: 8)
                Button("Cancel") { session.cancelMedia() }
                    .font(.system(size: 13))
                    .foregroundStyle(HubTheme.quiet)
                    .buttonStyle(.plain)
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 8)
            .overlay(alignment: .bottomLeading) {
                GeometryReader { g in
                    Rectangle()
                        .fill(HubTheme.mark)
                        .frame(width: g.size.width * media.fraction, height: 1)
                        .animation(.easeOut(duration: 0.25), value: media.fraction)
                }
                .frame(height: 1)
            }
            .transition(.opacity)
        }
    }

    private var composer: some View {
        VStack(spacing: 0) {
            mediaStrip
            composerRow
        }
        .animation(.easeOut(duration: 0.2), value: session.media != nil)
    }

    private var composerRow: some View {
        HStack(spacing: 10) {
            // Thin attach glyph, same weight as the History icon. Only the description is ever saved.
            let tint = HubTheme.quiet
            let glyphOpacity = canAttach ? 1.0 : 0.45
            PhotosPicker(selection: $picked, matching: .any(of: [.images, .videos]), preferredItemEncoding: .current) {
                Image(systemName: "photo")
                    .font(.system(size: 19, weight: .light))
                    .foregroundStyle(tint)
                    .frame(width: 36, height: 36)
                    .contentShape(Rectangle())
                    .opacity(glyphOpacity)
            }
            .buttonStyle(.plain)
            .disabled(!canAttach)
            .accessibilityLabel("Share a photo or video")
            .onChange(of: picked) { _, item in
                guard let item else { return }
                picked = nil
                hideKeep()
                focused = false
                session.attach(item, in: context)
            }
            TextField("", text: $draft, prompt: Text("What's on your mind?").foregroundStyle(HubTheme.dim))
                .font(.system(size: 16))
                .foregroundStyle(HubTheme.fg)
                .tint(HubTheme.mark)
                .focused($focused)
                .submitLabel(.send)
                .onSubmit(send)
                .frame(height: 36)
            Button(action: send) {
                SendMark()
                    .stroke(HubTheme.mark, style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
                    .frame(width: 18, height: 18)
                    .frame(width: 36, height: 36)
                    .opacity(canSend ? 1 : 0.45)
            }
            .buttonStyle(.plain)
            .disabled(!canSend)
            .accessibilityLabel("Send")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .overlay(alignment: .top) {
            Rectangle().fill(.white.opacity(0.12)).frame(height: 0.5)
        }
    }

    private var canAttach: Bool {
        !session.isReplying && session.media == nil
    }

    private var canSend: Bool {
        !session.isReplying && session.media == nil && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    // MARK: Actions

    private func scrollToEnd(_ proxy: ScrollViewProxy, animated: Bool) {
        guard let last = messages.last?.id else { return }
        if animated {
            withAnimation(.timingCurve(0.32, 0.72, 0, 1, duration: 0.45)) { proxy.scrollTo(last, anchor: .bottom) }
        } else {
            proxy.scrollTo(last, anchor: .bottom)
        }
    }

    private func send() {
        guard canSend else { return }
        let text = draft
        draft = ""
        hideKeep()
        session.send(text, in: context)
    }

    private func showKeep(_ message: ChatMessage) {
        guard !message.notice, !message.text.isEmpty else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        withAnimation(.spring(response: 0.32, dampingFraction: 0.78)) { keepFor = message.id }
    }

    private func hideKeep() {
        guard keepFor != nil else { return }
        withAnimation(.timingCurve(0.4, 0, 1, 1, duration: 0.16)) { keepFor = nil }
    }

    private func keep(_ message: ChatMessage) {
        session.keep(message, in: context)
        withAnimation(.timingCurve(0.32, 0.72, 0, 1, duration: 0.5)) { flashed = message.id }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(650))
            hideKeep()
            withAnimation(.easeOut(duration: 0.4)) { flashed = nil }
        }
    }
}

/// The red send mark from the mockup: a short shaft and an open arrowhead.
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

/// iMessage-style attachment on Ry's side: the photo, or a video poster with a thin play button.
/// Display-only. Videos play inline; the player's own control goes fullscreen.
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
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        ZStack {
            if let player {
                VideoPlayer(player: player)
            } else if let image = preview.image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Color(white: 0.07)
            }
            if let url = videoURL, player == nil {
                Button {
                    let p = AVPlayer(url: url)
                    player = p
                    p.play()
                } label: {
                    ZStack {
                        Circle().fill(.black.opacity(0.55))
                        Circle().stroke(HubTheme.mark, lineWidth: 1)
                        Image(systemName: "play.fill")
                            .font(.system(size: 16, weight: .light))
                            .foregroundStyle(.white)
                            .offset(x: 1.5)
                    }
                    .frame(width: 46, height: 46)
                    .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Play video")
            }
        }
        .frame(width: size.width, height: size.height)
        .clipShape(shape)
        .overlay(shape.stroke(.white.opacity(0.14), lineWidth: 0.5))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(videoURL == nil ? "Shared photo" : "Shared video")
        .onDisappear {
            player?.pause()
            player = nil
        }
    }
}
