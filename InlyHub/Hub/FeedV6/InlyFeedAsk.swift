// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
//
// Feed pill long-press menu (Ry, 17 Dec 2026).
// Ry, 11:23 PM ET: "Mind will not have one, you can just send text to him, talk, and see you history in the same
// menu as Zoey, properly labeled but no actual chat like Zoey".
// "Ask Zoey" opens Zoey's conversation. "Ask Mind" opens a small sheet to send text or talk to Mind, with no chat.
// What was sent to Mind is kept on this iPhone and listed as "Mind History" in the same Feed pill menu.
// Public Hub only. Inly Admin never compiles this file's views.

#if !INLY_ADMIN
import SwiftData
import SwiftUI

enum InlyFeedAskTarget: String, Identifiable {
    case mind, zoey
    var id: String { rawValue }
}

/// One piece of text sent to Mind, kept on this iPhone.
struct InlyMindHistoryEntry: Codable, Identifiable, Equatable {
    var id: UUID
    var text: String
    var sentAt: Date
    /// "text" when typed, "talk" when spoken.
    var via: String
}

@MainActor
@Observable
final class InlyMindHistory {
    static let shared = InlyMindHistory()
    private static let key = "inly.mind.history"
    private(set) var entries: [InlyMindHistoryEntry] = []

    /// Mind History lives in a file on this iPhone with complete file protection, kept out of backups.
    private var fileURL: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("inly-mind-history.json")
    }

    private init() {
        if let fileURL, let data = try? Data(contentsOf: fileURL),
           let saved = try? JSONDecoder().decode([InlyMindHistoryEntry].self, from: data) {
            entries = saved
        } else if let data = UserDefaults.standard.data(forKey: Self.key),
                  let saved = try? JSONDecoder().decode([InlyMindHistoryEntry].self, from: data) {
            // Move anything saved earlier in UserDefaults into the protected file.
            entries = saved
            if save() {
                UserDefaults.standard.removeObject(forKey: Self.key)
            }
        }
    }

    func add(_ raw: String, via: String) {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        entries.insert(InlyMindHistoryEntry(id: UUID(), text: text, sentAt: .now, via: via), at: 0)
        if entries.count > 100 { entries = Array(entries.prefix(100)) }
        save()
    }

    @discardableResult
    private func save() -> Bool {
        guard let fileURL, let data = try? JSONEncoder().encode(entries) else { return false }
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: fileURL, options: [.atomic, .completeFileProtection])
        } catch {
            return false
        }
        InlyFileProtection.apply(to: fileURL, untilFirstAuth: false)
        InlyFileProtection.excludeFromBackup(fileURL)
        return true
    }
}

/// "Mind History" rows for the Feed pill's long-press menu, the same menu that holds "Ask Zoey".
struct InlyMindHistoryMenu: View {
    var body: some View {
        let entries = InlyMindHistory.shared.entries
        Menu {
            if entries.isEmpty {
                Text("Nothing sent to Mind yet")
            } else {
                ForEach(entries.prefix(20)) { entry in
                    Text(entry.text)
                }
            }
        } label: {
            Label { Text("Mind History") } icon: { Image(uiImage: HubV6MenuIcon.mind) }
        }
    }
}

/// Ask Mind: send text or talk to Mind. Not a chat.
struct InlyMindAskSheet: View {
    var initialText: String
    var onClose: () -> Void
    @State private var text = ""
    @State private var dictation = OnDeviceDictation()
    @State private var via = "text"
    @FocusState private var focused: Bool
    /// Ry, Dec 18 2026: Mind confirmation, like a relay on a vessel. Mind repeats the task word for word,
    /// and says it got what was said before it relays the task back.
    @State private var confirmed: String?

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 10) {
                    TextField("Send text to Mind", text: $text, axis: .vertical)
                        .font(.inly(17))
                        .foregroundStyle(Color.white)
                        .tint(Color.hubInlyRed)
                        .lineLimit(1...5)
                        .focused($focused)
                        .submitLabel(.send)
                        .onSubmit(send)
                    Button {
                        Task {
                            via = "talk"
                            await dictation.toggle()
                        }
                    } label: {
                        Image(systemName: dictation.isListening ? "stop.fill" : "mic")
                            .font(.inly(17, weight: .semibold))
                            .foregroundStyle(dictation.isListening ? Color.hubInlyRed : Color.white)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(dictation.isListening ? "Stop talking to Mind" : "Talk to Mind")
                    Button(action: send) {
                        Image(systemName: "arrow.up")
                            .font(.inly(15, weight: .bold))
                            .foregroundStyle(Color.white)
                            .frame(width: 36, height: 36)
                            .background(Circle().fill(Color.hubInlyRed))
                    }
                    .buttonStyle(.plain)
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityLabel("Send to Mind")
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Color.white.opacity(0.08)))

                if let confirmed {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("I got what you said:")
                            .font(.inly(14))
                            .foregroundStyle(Color.white.opacity(0.7))
                        Text(confirmed)
                            .font(.inly(17))
                            .foregroundStyle(Color.white)
                            .textSelection(.enabled)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 4)
                    .accessibilityElement(children: .combine)
                }

                if dictation.state == .unavailable {
                    Text("Talking to Mind isn't available on this iPhone right now. You can still send text.")
                        .font(.inly(14))
                        .foregroundStyle(Color.white.opacity(0.6))
                }

            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .background(Color.black.ignoresSafeArea())
            .navigationTitle("Ask Mind")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done", action: close)
                }
            }
        }
        .preferredColorScheme(.dark)
        .onAppear {
            text = initialText
            focused = true
        }
        .onChange(of: dictation.transcript) { _, spoken in
            if !spoken.isEmpty { text = spoken }
        }
        .onDisappear { dictation.stop() }
    }

    private func send() {
        let sent = text
        guard !sent.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        dictation.stop()
        InlyMindHistory.shared.add(sent, via: via)
        confirmed = sent
        text = ""
        via = "text"
    }

    private func close() {
        dictation.stop()
        onClose()
    }
}

/// Listens for the Feed's share notification (`inly.hub.send`) when it names Mind or Zoey.
struct InlyFeedAskHost: ViewModifier {
    var session: CompanionSession
    @State private var target: InlyFeedAskTarget?
    @State private var mindText = ""
    @State private var chat = ChatPresenter()
    @Environment(\.modelContext) private var context

    func body(content: Content) -> some View {
        content
            .onReceive(NotificationCenter.default.publisher(for: .inlyHubSend)) { note in
                guard let info = note.userInfo,
                      info["source"] as? String == "share",
                      let item = info["item"] as? String,
                      let picked = InlyFeedAskTarget(rawValue: item) else { return }
                if picked == .mind {
                    mindText = info["text"] as? String ?? ""
                } else {
                    session.bootstrap(in: context)
                    session.refreshReadiness()
                }
                target = picked
            }
            .sheet(isPresented: Binding(get: { target == .mind }, set: { if !$0 { target = nil } })) {
                InlyMindAskSheet(initialText: mindText, onClose: { target = nil })
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
            }
            .fullScreenCover(isPresented: Binding(get: { target == .zoey }, set: { if !$0 { target = nil } })) {
                CompanionView(session: session, chat: chat, active: true, onClose: { target = nil })
            }
    }
}
// MARK: - Zoey web lookups (WebPipe everywhere, Dec 18 2026)

/// "Ask Zoey" web hook: any web question from Zoey goes through InlyZoeyWebClient
/// (Zoey <-> Mind <-> ISS <-> Firewall <-> (Web)). Returns nil when the pipe refuses or fails.
enum InlyFeedAskWeb {
    static func zoeyWebAnswer(for question: String) async -> ZoeySearchResult? {
        await InlyHubZoeyWebQueries.search(question)
    }

    /// Data-only Feed update pushed by Zoey through ZoeyUpdateDispatcher.
    static func pushFeedUpdate(channel: String, content: ZoeyDataOnlyContent) async -> ZoeyUpdateReceipt? {
        await InlyHubZoeyWebQueries.pushUpdate(.feedUpdate(channel: channel, content: content))
    }
}
#endif
