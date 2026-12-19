// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// 271059 (Ry's recording, 22 Nov 2026): one feature had three names ("What I remember", "What Inly remembers",
// "What Inly SI remembers") and two screens. They are two stores of the same thing, what Inly SI knows about you,
// so the public app now has one screen with one name, Memory, everywhere it is opened from:
//   Saved                notes you confirmed (MemoryNote: edit, still true, delete)
//   Learned from chats   short notes Inly SI keeps after a chat (CompanionNote: learn toggle, delete, clear all)
// Both stores are unchanged on disk. Inly Admin keeps its own screens and names (MemoryName.pick).

import SwiftData
import SwiftUI

enum MemoryName {
    /// The single public name. Inly Admin keeps the name it already had at each place.
    static let title = String(localized: "Memory")
    static func pick(_ adminName: String) -> String {
        #if INLY_ADMIN
        return adminName
        #else
        return title
        #endif
    }
}

#if !INLY_ADMIN
struct InlyMemoryView: View {
    /// Pushed inside Settings (native back + large title) instead of a sheet.
    var embedded: Bool = false
    var onClose: () -> Void
    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<CompanionNote> { $0.forgottenAt == nil }, sort: \CompanionNote.lastSeenAt, order: .reverse) private var learned: [CompanionNote]
    @State private var saved: [MemoryNote] = []
    @State private var editing: MemoryNote?
    @State private var draft = ""
    @State private var learning = !NoteKeeper.isPaused
    @State private var confirmClear = false
    @State private var historyItems: [InlyHistoryItem] = []
    @State private var historyPDF: URL?
    @State private var historyImage: URL?

    var body: some View {
        if embedded {
            content
                .navigationTitle(MemoryName.title)
                .navigationBarTitleDisplayMode(.large)
        } else {
            NavigationStack {
                content
                    .navigationTitle(MemoryName.title)
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("Done", action: onClose)
                                .fontWeight(.semibold)
                                .accessibilityIdentifier("memory.done")
                        }
                    }
            }
            .preferredColorScheme(.dark)
        }
    }

    private var content: some View {
        List {
            if !historyItems.isEmpty {
                Section {
                    ForEach(historyItems) { item in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(item.kind.title)
                                .font(.inly(12, weight: .medium))
                                .foregroundStyle(HubTheme.muted)
                            Text(item.text)
                                .font(.inly(16))
                                .foregroundStyle(HubTheme.fg)
                            Text(item.date.formatted(date: .abbreviated, time: .shortened))
                                .font(.inly(12))
                                .foregroundStyle(HubTheme.muted)
                            Button("Restore") { restoreHistory(item) }
                                .font(.inly(14, weight: .medium))
                        }
                        .padding(.vertical, 4)
                        .listRowBackground(InlySettingsView.card)
                    }
                } header: {
                    HStack {
                        Text("History")
                        Spacer()
                        Menu {
                            if let historyPDF {
                                ShareLink(item: historyPDF) { Label("PDF", systemImage: "doc") }
                            }
                            if let historyImage {
                                ShareLink(item: historyImage) { Label("Image", systemImage: "photo") }
                            }
                        } label: {
                            Text("Export")
                        }
                        .accessibilityIdentifier("history.export")
                    }
                }
            }

            Section {
                if saved.isEmpty {
                    Text("Nothing saved yet. When something is worth keeping, Inly SI asks before it remembers it.")
                        .font(.inly(15))
                        .foregroundStyle(InlySettingsView.value)
                        .fixedSize(horizontal: false, vertical: true)
                        .listRowBackground(InlySettingsView.card)
                } else {
                    ForEach(saved, id: \.id) { savedRow($0) }
                }
            } header: {
                Text("Saved")
            } footer: {
                Text("Notes you confirmed. Inly SI uses them in every chat.")
            }

            Section {
                Toggle(isOn: $learning) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Learn from chats").font(.inly(16)).foregroundStyle(HubTheme.fg)
                        Text(learning ? "Inly SI adds short notes after a chat." : "Paused. No new notes are made.")
                            .font(.inly(13)).foregroundStyle(InlySettingsView.value)
                    }
                }
                .tint(HubTheme.mark)
                .onChange(of: learning) { _, on in NoteKeeper.isPaused = !on }
                .listRowBackground(InlySettingsView.card)
                .accessibilityIdentifier("memory.learnToggle")
                if learned.isEmpty {
                    Text("Nothing learned yet. After a few chats, short notes show here, like how you like answers or what helped.")
                        .font(.inly(15))
                        .foregroundStyle(InlySettingsView.value)
                        .fixedSize(horizontal: false, vertical: true)
                        .listRowBackground(InlySettingsView.card)
                } else {
                    ForEach(learned) { note in
                        learnedRow(note)
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                Button(role: .destructive) { delete(note) } label: { Label("Delete", systemImage: "trash") }
                            }
                    }
                    Button(role: .destructive) { confirmClear = true } label: {
                        Text("Clear learned notes").font(.inly(16))
                    }
                    .foregroundStyle(HubTheme.mark)
                    .listRowBackground(InlySettingsView.card)
                    .accessibilityIdentifier("memory.clearLearned")
                }
            } header: {
                Text("Learned from chats")
            } footer: {
                Text("Stored only on this iPhone. Never leaves your device.")
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(InlySettingsView.page.ignoresSafeArea())
        .accessibilityIdentifier("memory.list")
        .onAppear { reload(); learning = !NoteKeeper.isPaused; reloadHistory() }
        .alert("Edit note", isPresented: Binding(get: { editing != nil }, set: { if !$0 { editing = nil } })) {
            TextField("Note", text: $draft)
                        #if !INLY_ADMIN
                        .inlySensitiveInput()
                        #endif
            Button("Save") {
                if let note = editing { MemoryNoteStore.update(note, text: draft, in: context); reload(); reloadHistory() }
                editing = nil
            }
            Button("Cancel", role: .cancel) { editing = nil }
        } message: {
            Text("This stays on this iPhone.")
        }
        .confirmationDialog("Clear the notes Inly SI learned from chats?", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("Clear learned notes", role: .destructive) {
                HubHaptics.warning()
                withAnimation(HubTheme.ease) { NoteKeeper.clearAll(in: context) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Saved notes and your chats in History stay.")
        }
    }


    private func reloadHistory() {
        historyItems = InlyNoteHistory.timeline(in: context)
        let text = historyItems.map { "\($0.kind.title)\n\($0.text)" }.joined(separator: "\n\n")
        historyPDF = InlyNoteExport.pdfURL(text: text.isEmpty ? "History" : text)
        historyImage = InlyNoteExport.imageURL(text: text.isEmpty ? "History" : text)
    }

    private func restoreHistory(_ item: InlyHistoryItem) {
        InlyHistoryRestore.apply(item, in: context)
        reload()
        reloadHistory()
    }

    private func savedRow(_ note: MemoryNote) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(note.text)
                .font(.inly(16))
                .foregroundStyle(HubTheme.fg)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Text(note.sourceLabel)
                Text(JournalDate.string(note.lastConfirmedAt))
                if note.isStale { Text("Check this").foregroundStyle(HubTheme.fg) }
            }
            .font(.inly(12))
            .foregroundStyle(InlySettingsView.value)
            HStack(spacing: 18) {
                Button("Edit") { draft = note.text; editing = note }
                Button("Still true") { MemoryNoteStore.confirm(note, in: context); reload() }
                Button("Delete") { MemoryNoteStore.delete(note, in: context); reload(); reloadHistory() }
                    .foregroundStyle(HubTheme.mark)
                    .accessibilityHint(InlyDataErase.forgetHint)
                Text(InlyDataErase.forgetHint)
                    .font(.inly(12))
                    .foregroundStyle(HubTheme.muted)
            }
            .font(.inly(14, weight: .medium))
            .foregroundStyle(HubTheme.fg)
            .buttonStyle(.borderless)
            .padding(.top, 2)
        }
        .padding(.vertical, 6)
        .listRowBackground(InlySettingsView.card)
    }

    private func learnedRow(_ note: CompanionNote) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(note.text)
                .font(.inly(16))
                .foregroundStyle(HubTheme.fg)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Text(note.kind.label)
                Text(JournalDate.string(note.lastSeenAt))
                if note.count > 1 { Text("\(note.count) chats") }
            }
            .font(.inly(12))
            .foregroundStyle(InlySettingsView.value)
        }
        .padding(.vertical, 6)
        .listRowBackground(InlySettingsView.card)
        .accessibilityElement(children: .combine)
        .accessibilityAction(named: "Delete") { delete(note) }
    }

    private func reload() { saved = MemoryNoteStore.all(in: context) }

    private func delete(_ note: CompanionNote) {
        withAnimation(HubTheme.ease) { NoteKeeper.delete(note, in: context) }
    }
}
#endif
