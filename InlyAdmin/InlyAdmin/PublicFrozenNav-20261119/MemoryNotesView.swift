// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).

import SwiftData
import SwiftUI

/// Settings: "What I remember". Confirm-only notes the companion keeps, with source and a 60-day stale flag.
struct MemoryNotesView: View {
    var onClose: () -> Void
    @Environment(\.modelContext) private var context
    @State private var notes: [MemoryNote] = []
    @State private var editing: MemoryNote?
    @State private var draft = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            if notes.isEmpty {
                Text("Nothing here yet. When something is worth keeping, Inly will ask before it remembers it. Everything stays on this iPhone.")
                    .font(.inly(15))
                    .foregroundStyle(HubTheme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 28)
                    .padding(.top, 24)
                Spacer()
            } else {
                List {
                    ForEach(notes, id: \.id) { note in
                        row(note)
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
            }
        }
        .background(HubTheme.bg.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .onAppear { reload() }
        .alert("Edit note", isPresented: Binding(get: { editing != nil }, set: { if !$0 { editing = nil } })) {
            TextField("Note", text: $draft)
            Button("Save") {
                if let note = editing {
                    MemoryNoteStore.update(note, text: draft, in: context)
                    reload()
                }
                editing = nil
            }
            Button("Cancel", role: .cancel) { editing = nil }
        } message: {
            Text("This stays on this iPhone.")
        }
    }

    private var header: some View {
        ZStack {
            Text("What I remember")
                .font(.inly(13, weight: .semibold))
                .tracking(2)
                .textCase(.uppercase)
                .foregroundStyle(HubTheme.muted)
            HStack {
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.inly(16, weight: .medium))
                        .foregroundStyle(HubTheme.fg)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close")
                Spacer()
            }
        }
        .padding(.horizontal, 6)
        .padding(.top, 10)
        .padding(.bottom, 6)
    }

    private func row(_ note: MemoryNote) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(note.text)
                .font(.inly(16))
                .foregroundStyle(HubTheme.fg)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Text(note.sourceLabel)
                Text(JournalDate.string(note.lastConfirmedAt))
                if note.isStale {
                    Text("Check this")
                        .foregroundStyle(HubTheme.mark)
                }
            }
            .font(.inly(11))
            .tracking(0.4)
            .foregroundStyle(HubTheme.muted)
            HStack(spacing: 16) {
                Button("Edit") {
                    draft = note.text
                    editing = note
                }
                Button("Still true") {
                    MemoryNoteStore.confirm(note, in: context)
                    reload()
                }
                Button("Delete") {
                    MemoryNoteStore.delete(note, in: context)
                    reload()
                }
                .foregroundStyle(HubTheme.mark)
            }
            .font(.inly(13, weight: .medium))
            .foregroundStyle(HubTheme.fg)
            .buttonStyle(.plain)
        }
        .padding(.vertical, 8)
        .listRowInsets(EdgeInsets(top: 8, leading: 28, bottom: 8, trailing: 18))
        .listRowBackground(Color.clear)
        .listRowSeparatorTint(.white.opacity(0.08))
    }

    private func reload() {
        notes = MemoryNoteStore.all(in: context)
    }
}
