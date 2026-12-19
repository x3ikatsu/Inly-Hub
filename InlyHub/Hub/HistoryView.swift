import SwiftData
import SwiftUI

/// Past chats, newest first, grouped by day. Tap to resume; swipe or hold to delete.
struct HistoryView: View {
    var session: CompanionSession
    var onBack: () -> Void
    var onOpen: () -> Void

    @Environment(\.modelContext) private var context
    @Query(sort: \ChatSession.lastAt, order: .reverse) private var chats: [ChatSession]

    var body: some View {
        #if INLY_ADMIN
        legacyBody
        #else
        nativeBody
        #endif
    }

    #if !INLY_ADMIN
    // pub-nav-back-header (Ry t932u): History in the Nov 19 theme. Inline nav (shared glass back button, centred
    // "History", the sessions + compose actions in one glass capsule like Apple's grouped bar buttons) over an
    // inset-grouped list with system grays. Same data, same actions: resume, swipe/hold to delete, sessions, new chat.
    private var nativeBody: some View {
        VStack(spacing: 0) {
            nativeHeader
            if chats.isEmpty && InlyMindHistory.shared.entries.isEmpty {
                Text("No past chats yet.")
                    .font(.inly(17))
                    .foregroundStyle(InlySettingsView.value)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(days, id: \.day) { group in
                        Section(label(for: group.day)) {
                            ForEach(group.chats) { chat in
                                nativeRow(chat)
                            }
                        }
                    }
                    // Ry, Dec 17 2026: "Mind history in the same place where users see Zoeys".
                    if !InlyMindHistory.shared.entries.isEmpty {
                        Section {
                            ForEach(InlyMindHistory.shared.entries) { entry in
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(entry.text)
                                        .font(.inly(17))
                                        .foregroundStyle(.white)
                                    Text(entry.sentAt.formatted(date: .abbreviated, time: .shortened))
                                        .font(.inly(13))
                                        .foregroundStyle(InlySettingsView.value)
                                }
                                .padding(.vertical, 4)
                                .listRowBackground(InlySettingsView.card)
                                .listRowSeparatorTint(InlySettingsView.divider)
                            }
                        } header: {
                            Text("Mind History")
                        }
                    }
                }
                .listStyle(.insetGrouped)
                .scrollContentBackground(.hidden)
                .listSectionSpacing(20)
                .environment(\.defaultMinListRowHeight, 52)
                .accessibilityIdentifier("history.list")
            }
        }
        .background(InlySettingsView.page.ignoresSafeArea())
        .preferredColorScheme(.dark)
    }

    private var nativeHeader: some View {
        ZStack {
            Text("History")
                .font(.inly(17, weight: .semibold))
                .foregroundStyle(.white)
                .accessibilityAddTraits(.isHeader)
            HStack {
                InlyBackButton(label: String(localized: "Back to chat"), placement: .floating, action: onBack)
                Spacer()
                HStack(spacing: 0) {
                    Button {
                        session.sessionsShown = true
                    } label: {
                        InlyNavIcon(systemName: "point.3.connected.trianglepath.dotted", label: String(localized: "Your sessions"))
                            .frame(width: 44, height: InlyNavMetrics.circle)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Your sessions")
                    Button {
                        session.startNewChat()
                        onOpen()
                    } label: {
                        InlyNavIcon(systemName: "square.and.pencil", label: String(localized: "New chat"))
                            .frame(width: 44, height: InlyNavMetrics.circle)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("New chat")
                }
                .padding(.horizontal, 4)
                .inlyBlackSurface(in: Capsule()) { $0.glassEffect(.regular.interactive(), in: Capsule()) }
            }
        }
        .padding(.horizontal, InlyNavMetrics.edge)
        .padding(.top, 6)
        .padding(.bottom, 8)
    }

    private func nativeRow(_ chat: ChatSession) -> some View {
        let current = chat.id == session.currentSessionID
        return Button {
            session.resume(chat)
            onOpen()
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(chat.title.isEmpty ? "Untitled" : chat.title)
                        .font(.inly(17))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Text(chat.lastAt.formatted(date: .omitted, time: .shortened))
                        .font(.inly(13))
                        .foregroundStyle(InlySettingsView.value)
                }
                Spacer(minLength: 8)
                if current {
                    Text("Current")
                        .font(.inly(15))
                        .foregroundStyle(InlySettingsView.value)
                }
                Image(systemName: "chevron.forward")
                    .font(.inlyText(13, weight: .semibold, admin: .system(size: 13, weight: .semibold)))
                    .foregroundStyle(InlySettingsView.chevron)
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(InlySettingsView.card)
        .listRowSeparatorTint(InlySettingsView.divider)
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button(role: .destructive) {
                delete(chat)
            } label: {
                Label("Delete", systemImage: "trash")
            }
        }
        .contextMenu {
            Button("Open", systemImage: "arrow.uturn.backward") {
                session.resume(chat)
                onOpen()
            }
            Button("Delete", systemImage: "trash", role: .destructive) { delete(chat) }
        }
    }
    #endif

    private var legacyBody: some View {
        VStack(spacing: 0) {
            header
            if chats.isEmpty {
                Text("No past chats yet.")
                    .font(.inly(16))
                    .foregroundStyle(HubTheme.muted)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(days, id: \.day) { group in
                        Section {
                            ForEach(group.chats) { chat in
                                row(chat)
                            }
                        } header: {
                            Text(label(for: group.day))
                                .font(.inly(11, weight: .medium))
                                .tracking(2)
                                .textCase(.uppercase)
                                .foregroundStyle(HubTheme.muted)
                                .padding(.top, 14)
                                .padding(.bottom, 4)
                                .listRowInsets(EdgeInsets(top: 0, leading: 28, bottom: 0, trailing: 28))
                        }
                        .listSectionSeparator(.hidden)
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .scrollIndicators(.hidden)
                .environment(\.defaultMinListRowHeight, 0)
            }
        }
        .background(HubTheme.bg.ignoresSafeArea())
    }

    private var header: some View {
        ZStack {
            HStack {
                #if INLY_ADMIN
                Button(action: onBack) {
                    Image(systemName: "chevron.left")
                        .font(.inly(17, weight: .regular))
                        .foregroundStyle(HubTheme.quiet)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Back to chat")
                #else
                // pub-nav-back-header (Ry t921u): the one shared native back button, same as every public screen.
                InlyBackButton(label: String(localized: "Back to chat"), placement: .floating, action: onBack)
                #endif
                Spacer()
                Button {
                    session.sessionsShown = true
                } label: {
                    Image(systemName: "point.3.connected.trianglepath.dotted")
                        .font(.inly(17, weight: .regular))
                        .foregroundStyle(HubTheme.quiet)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Your sessions")
                Button {
                    session.startNewChat()
                    onOpen()
                } label: {
                    Image(systemName: "square.and.pencil")
                        .font(.inly(19, weight: .light))
                        .foregroundStyle(HubTheme.quiet)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("New chat")
            }
            Text("History")
                .font(.inly(13, weight: .semibold))
                .tracking(2)
                .textCase(.uppercase)
                .foregroundStyle(HubTheme.muted)
        }
        #if INLY_ADMIN
        .padding(.horizontal, 6)
        #else
        .padding(.leading, InlyNavMetrics.edge)
        .padding(.trailing, 6)
        #endif
        .padding(.top, 6)
        .padding(.bottom, 10)
    }

    private func row(_ chat: ChatSession) -> some View {
        let current = chat.id == session.currentSessionID
        return Button {
            session.resume(chat)
            onOpen()
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                Text(chat.title.isEmpty ? "Untitled" : chat.title)
                    .font(.inly(16))
                    .foregroundStyle(HubTheme.fg)
                    .lineLimit(1)
                    .truncationMode(.tail)
                HStack(spacing: 10) {
                    Text(chat.lastAt.formatted(date: .omitted, time: .shortened))
                    if current {
                        Text("current").foregroundStyle(HubTheme.mark.opacity(0.9))
                    }
                }
                .font(.inly(11))
                .tracking(0.4)
                .foregroundStyle(HubTheme.muted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(HubTheme.bg)
        .listRowSeparatorTint(.white.opacity(0.08))
        .listRowInsets(EdgeInsets(top: 0, leading: 28, bottom: 0, trailing: 28))
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button(role: .destructive) {
                delete(chat)
            } label: {
                Label("Delete", systemImage: "trash")
            }
        }
        .contextMenu {
            Button("Open", systemImage: "arrow.uturn.backward") {
                session.resume(chat)
                onOpen()
            }
            Button("Delete", systemImage: "trash", role: .destructive) { delete(chat) }
        }
    }

    private struct Day {
        var day: Date
        var chats: [ChatSession]
    }

    private var days: [Day] {
        let cal = Calendar.current
        var out: [Day] = []
        for chat in chats {
            let day = cal.startOfDay(for: chat.lastAt)
            if out.last?.day == day {
                out[out.count - 1].chats.append(chat)
            } else {
                out.append(Day(day: day, chats: [chat]))
            }
        }
        return out
    }

    private func label(for day: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(day) { return "Today" }
        if cal.isDateInYesterday(day) { return "Yesterday" }
        return JournalDate.string(day)
    }

    private func delete(_ chat: ChatSession) {
        withAnimation(HubTheme.ease) {
            session.delete(chat, in: context)
        }
    }
}
