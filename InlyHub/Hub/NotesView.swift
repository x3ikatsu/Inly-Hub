// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).

import SwiftData
import SwiftUI

/// "What Inly remembers": every note, with its kind and date. Delete one, clear all, or pause learning.
struct NotesView: View {
    var onClose: () -> Void

    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<CompanionNote> { $0.forgottenAt == nil }, sort: \CompanionNote.lastSeenAt, order: .reverse) private var notes: [CompanionNote]
    @State private var learning = !NoteKeeper.isPaused
    @State private var confirmClear = false

    var body: some View {
        #if !INLY_ADMIN
        // 271059: one Memory screen in the public app (InlyMemoryView.swift).
        InlyMemoryView(onClose: onClose)
        #else
        adminBody
        #endif
    }

    private var adminBody: some View {
        VStack(spacing: 0) {
            header
            List {
                Section {
                    Toggle(isOn: $learning) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Learn from chats")
                                .font(.inly(16))
                                .foregroundStyle(HubTheme.fg)
                            Text(learning ? "Inly adds short notes after a chat." : "Paused. No new notes are made.")
                                .font(.inly(12))
                                .foregroundStyle(HubTheme.muted)
                        }
                    }
                    .tint(HubTheme.mark)
                    .onChange(of: learning) { _, on in NoteKeeper.isPaused = !on }
                    .listRowInsets(EdgeInsets(top: 10, leading: 28, bottom: 14, trailing: 28))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                }

                if notes.isEmpty {
                    Text("Nothing yet. After a few chats, Inly keeps short notes here, like how you like answers or what helped.")
                        .font(.inly(15))
                        .lineSpacing(3)
                        .foregroundStyle(HubTheme.muted)
                        .listRowInsets(EdgeInsets(top: 16, leading: 28, bottom: 16, trailing: 28))
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                } else {
                    Section {
                        ForEach(notes) { note in
                            row(note)
                                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                    Button(role: .destructive) {
                                        #if INLY_ADMIN
                                        delete(note)
                                        #else
                                        InlyUndo.shared.run("Note deleted") { delete(note) }
                                        #endif
                                    } label: {
                                        Label("Delete", systemImage: "trash")
                                    }
                                    .tint(HubTheme.mark)
                                }
                        }
                    }
                    Section {
                        Button {
                            #if INLY_ADMIN
                            confirmClear = true
                            #else
                            // whole-hub (Security): no confirm; 5 s undo toast, cleared only when it expires.
                            InlyUndo.shared.run("Everything Inly remembers is cleared") {
                                withAnimation(HubTheme.ease) { NoteKeeper.clearAll(in: context) }
                            }
                            #endif
                        } label: {
                            Text("Clear all")
                                .font(.inly(16))
                                .foregroundStyle(HubTheme.mark)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .buttonStyle(.plain)
                        .listRowInsets(EdgeInsets(top: 18, leading: 28, bottom: 8, trailing: 28))
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                    }
                }

                Text("Stored only on this iPhone. Never leaves your device.")
                    .font(.inly(12))
                    .tracking(0.3)
                    .foregroundStyle(HubTheme.dim)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .listRowInsets(EdgeInsets(top: 22, leading: 28, bottom: 30, trailing: 28))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .scrollIndicators(.hidden)
            .environment(\.defaultMinListRowHeight, 0)
        }
        .background(HubTheme.bg.ignoresSafeArea())
        .confirmationDialog("Clear everything Inly remembers?", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("Clear all notes", role: .destructive) {
                HubHaptics.warning()
                withAnimation(HubTheme.ease) { NoteKeeper.clearAll(in: context) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Your chats stay in History. Only these notes are removed.")
        }
        .onAppear { learning = !NoteKeeper.isPaused }
    }

    private var header: some View {
        ZStack {
            HStack {
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.inly(16, weight: .light))
                        .foregroundStyle(HubTheme.quiet)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close")
            }
            Text("What Inly remembers")
                .font(.inly(13, weight: .semibold))
                .tracking(2)
                .textCase(.uppercase)
                .foregroundStyle(HubTheme.muted)
        }
        .padding(.horizontal, 6)
        .padding(.top, 10)
        .padding(.bottom, 6)
    }

    private func row(_ note: CompanionNote) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                Text(note.text)
                    .font(.inly(16))
                    .foregroundStyle(HubTheme.fg)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 10) {
                    Text(note.kind.label)
                        .foregroundStyle(note.kind == .whatHelped ? HubTheme.mark.opacity(0.9) : HubTheme.muted)
                    Text(JournalDate.string(note.lastSeenAt))
                    if note.count > 1 { Text("\(note.count) chats") }
                    #if !INLY_ADMIN
                    Text(InlyDataErase.forgetHint)
                    #endif
                }
                .font(.inly(11))
                .tracking(0.4)
                .foregroundStyle(HubTheme.muted)
            }
            Spacer(minLength: 8)
            Button {
                delete(note)
            } label: {
                Image(systemName: "trash")
                    .font(.inly(15, weight: .light))
                    .foregroundStyle(HubTheme.quiet)
                    .frame(width: 36, height: 36)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Delete note")
            #if !INLY_ADMIN
            .accessibilityHint(InlyDataErase.forgetHint)
            #endif
        }
        .padding(.vertical, 8)
        .listRowInsets(EdgeInsets(top: 4, leading: 28, bottom: 4, trailing: 18))
        .listRowBackground(Color.clear)
        .listRowSeparatorTint(.white.opacity(0.08))
    }

    private func delete(_ note: CompanionNote) {
        withAnimation(HubTheme.ease) { NoteKeeper.delete(note, in: context) }
    }
}
