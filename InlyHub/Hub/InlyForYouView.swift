// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// For you cards at the top of Home. One to three, each with a reason, dismissible.

import SwiftData
import SwiftUI

#if !INLY_ADMIN
/// 271059: the For you cards Home showed last, in memory only (never saved), so Home redraws them at once.
@MainActor enum ForYouCardCache { static var last: [ForYouCard] = [] }
#endif

struct ForYouSection: View {
    var date: Date = .now
    var onOpen: (ForYouCard) -> Void
    @Environment(\.modelContext) private var context
    #if INLY_ADMIN
    @State private var cards: [ForYouCard] = []
    #else
    // 271059 (Ry's recording: the cards jumped and resized in the first seconds): Home starts from the last cards it
    // showed, so switching back to Home or refreshing draws them on the first frame; a change swaps in place.
    @State private var cards: [ForYouCard] = ForYouCardCache.last
    #endif

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !cards.isEmpty {
                Text("For you")
                    .font(.inly(11, weight: .medium))
                    .tracking(2)
                    .textCase(.uppercase)
                    .foregroundStyle(HubTheme.muted)
                    .accessibilityAddTraits(.isHeader)
                ForEach(Array(cards.enumerated()), id: \.element.id) { index, card in
                    ForYouCardView(card: card, index: index, onOpen: { onOpen(card) }, onDismiss: { dismiss(card) })
                }
            }
        }
        .padding(.horizontal, cards.isEmpty ? 0 : 28)
        .padding(.top, cards.isEmpty ? 0 : 18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(cards.isEmpty ? "foryou.section.empty" : "foryou.section")
        #if INLY_ADMIN
        .onAppear { refresh() }
        #else
        .task { await Task.yield(); refresh() }   // after the first frame, never blocking Home from drawing
        #endif
        .onChange(of: date) { _, _ in refresh() }
        #if DEBUG && !INLY_ADMIN
        .onAppear { HomePerf.shown(cards.count) }
        #endif
    }

    private func refresh() {
        #if INLY_ADMIN
        cards = ForYouAccess.cards(in: context, now: date)
        #else
        let next = ForYouAccess.cards(in: context, now: date)
        ForYouCardCache.last = next
        // Same cards: no write, so nothing re-lays out. Different: one quiet cross-fade, no slide.
        guard next.map(\.id) != cards.map(\.id) || next.map(\.title) != cards.map(\.title) else { return }
        var t = Transaction(animation: cards.isEmpty ? nil : .easeInOut(duration: 0.25))
        t.disablesAnimations = cards.isEmpty
        withTransaction(t) { cards = next }
        #endif
    }

    private func dismiss(_ card: ForYouCard) {
        ForYouPrefs.dismiss(card, now: date)
        withAnimation(HubTheme.ease) {
            cards.removeAll { $0.id == card.id }
        }
    }
}

struct ForYouCardView: View {
    var card: ForYouCard
    var index: Int
    var onOpen: () -> Void
    var onDismiss: () -> Void

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Button(action: onOpen) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(kicker)
                        .font(.inly(11, weight: .semibold))
                        .tracking(1.6)
                        .textCase(.uppercase)
                        .foregroundStyle(DailyInk.accent)
                    Text(card.title)
                        .font(.inly(22, weight: .medium))
                        .foregroundStyle(HubTheme.fg)
                        // 18 Nov evening: was lineLimit(2) + minimumScaleFactor, which the audit reported as clipped.
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.trailing, 28)
                    Text(card.reason)
                        .font(.inly(15))
                        .foregroundStyle(HubTheme.muted)
                        .lineSpacing(3)
                        // 18 Nov 2026: was lineLimit(3), which clipped the reason at large Dynamic Type sizes (P5 audit).
                        .fixedSize(horizontal: false, vertical: true)
                    #if INLY_ADMIN
                    SourceTag(info: SourceTags.forYou(card))
                    #endif
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                #if INLY_ADMIN
                .hubGlass(.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous), interactive: true)
                #else
                // Ry, Dec 18 2026, 1:10 AM: "fix all harsh borders". Public Hub For You cards use soft glass,
                // with no #000000 fill and no hairline outline. Admin unchanged.
                .glassEffect(.regular.tint(Color.black.opacity(0.35)), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                #endif
                #if INLY_ADMIN
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .stroke(Color.white.opacity(0.10), lineWidth: 0.5)
                )
                #endif
                .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("foryou.card.\(index)")
            .accessibilityLabel("\(kicker). \(card.title). \(card.reason)")
            .accessibilityHint("Opens this in Inly SI, Calendar or Reminders")
            .accessibilityAddTraits(.isButton)

            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.inly(12, weight: .semibold))
                    .foregroundStyle(HubTheme.muted)
                    .frame(width: 36, height: 36)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dismiss")
            .accessibilityIdentifier("foryou.dismiss.\(index)")
            .padding(.top, 6)
            .padding(.trailing, 6)
        }
    }

    private var kicker: String {
        switch card.kind {
        case .calendar: return String(localized: "Calendar")
        case .reminder: return String(localized: "Reminder")
        case .leave: return String(localized: "Leave by")
        case .chat: return "Inly SI"
        }
    }
}

/// Settings for For you: the Home section, and the two opt-in sources that need iOS permission.
struct ForYouSettingsView: View {
    @State private var sectionOn = ForYouPrefs.sectionOn
    @State private var calendarOn = ForYouPrefs.calendarOn
    @State private var remindersOn = ForYouPrefs.remindersOn
    #if INLY_ADMIN
    static let basicLine = " It works in Basic mode."
    #else
    static let basicLine = ""   // 271059: no separate Basic mode to mention
    #endif
    @State private var calendarLine = ForYouAccess.calendarStatusLine
    @State private var remindersLine = ForYouAccess.remindersStatusLine

    var body: some View {
        Form {
            Section {
                Toggle("Show For you on Home", isOn: $sectionOn)
                    .tint(HubTheme.mark)
                    .accessibilityIdentifier("foryou.sectionOn")
            } footer: {
                Text("When it's on, Home can show one to three cards from things already on this iPhone, each with a short reason.\(Self.basicLine) Dismissals stay on this iPhone and are used to show those cards less often.")
            }
            Section {
                Toggle("Calendar", isOn: $calendarOn)
                    .tint(HubTheme.mark)
                    .accessibilityIdentifier("foryou.calendarOn")
                LabeledContent("Status", value: calendarLine)
                    .foregroundStyle(HubTheme.muted)
            } header: {
                Text("Allowed context")
            } footer: {
                Text("Off by default. Turning Calendar on asks iOS for access so For you can read upcoming events on this iPhone. Event names stay on this iPhone and are never sent away.")
            }
            Section {
                Toggle("Reminders", isOn: $remindersOn)
                    .tint(HubTheme.mark)
                    .accessibilityIdentifier("foryou.remindersOn")
                LabeledContent("Status", value: remindersLine)
                    .foregroundStyle(HubTheme.muted)
            } footer: {
                Text("Off by default. Turning Reminders on asks iOS for access so For you can read due reminders on this iPhone. Reminder titles stay on this iPhone and are never sent away.")
            }
            Section {
                Button("Clear For you memory") {
                    ForYouPrefs.saveMemory(ForYouMemory())
                }
                .foregroundStyle(HubTheme.fg)
                .accessibilityIdentifier("foryou.clearMemory")
            } footer: {
                Text("Removes the record of dismissed cards. Saved places, chats, Calendar and Reminders are not deleted.")
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .background(HubTheme.bg)
        .navigationTitle("For you")
        .navigationBarTitleDisplayMode(.large)
        .onChange(of: sectionOn) { _, on in ForYouPrefs.sectionOn = on }
        .onChange(of: calendarOn) { _, on in
            ForYouPrefs.calendarOn = on
            if on {
                Task { @MainActor in
                    let ok = await ForYouAccess.requestCalendar()
                    if !ok { calendarOn = false; ForYouPrefs.calendarOn = false }
                    calendarLine = ForYouAccess.calendarStatusLine
                }
            } else {
                calendarLine = ForYouAccess.calendarStatusLine
            }
        }
        .onChange(of: remindersOn) { _, on in
            ForYouPrefs.remindersOn = on
            if on {
                Task { @MainActor in
                    let ok = await ForYouAccess.requestReminders()
                    if !ok { remindersOn = false; ForYouPrefs.remindersOn = false }
                    remindersLine = ForYouAccess.remindersStatusLine
                }
            } else {
                remindersLine = ForYouAccess.remindersStatusLine
            }
        }
        .onAppear {
            calendarLine = ForYouAccess.calendarStatusLine
            remindersLine = ForYouAccess.remindersStatusLine
        }
    }
}

#if DEBUG && !INLY_ADMIN
/// 271059 #3 test hook (DEBUG only): Home-tab tap to For You section on screen, measured inside the app so the
/// UI-test's own tap latency on a loaded Mac isn't counted. Lines go to tmp/perf-home.log when -inlyPerfMarks is set.
enum HomePerf {
    nonisolated(unsafe) static var tapAt: CFTimeInterval?
    static func tap() { tapAt = CACurrentMediaTime() }
    static func shown(_ count: Int) {
        guard let t = tapAt, UserDefaults.standard.bool(forKey: InlySettingsKey.perfMarks.rawValue) else { return }
        tapAt = nil
        let line = Data(String(format: "home-shown %.1f ms cards=%d\n", (CACurrentMediaTime() - t) * 1000, count).utf8)
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("perf-home.log")
        if let h = try? FileHandle(forWritingTo: u) { h.seekToEndOfFile(); h.write(line); try? h.close() } else { try? line.write(to: u) }
    }
}
#endif
