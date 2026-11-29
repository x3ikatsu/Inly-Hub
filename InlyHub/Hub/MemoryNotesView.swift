// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).

import SwiftData
import SwiftUI

/// Settings: "What I remember". Confirm-only notes the companion keeps, with source and a 60-day stale flag.
struct MemoryNotesView: View {
    /// settings-native: pushed inside Settings (native back + title) instead of closing Settings for a sheet.
    var embedded: Bool = false
    var onClose: () -> Void
    @Environment(\.modelContext) private var context
    @State private var notes: [MemoryNote] = []
    @State private var editing: MemoryNote?
    @State private var draft = ""

    var body: some View {
        #if !INLY_ADMIN
        // 271059: one Memory screen in the public app (InlyMemoryView.swift).
        InlyMemoryView(embedded: embedded, onClose: onClose)
        #else
        adminBody
        #endif
    }

    @ViewBuilder
    private var adminBody: some View {
        if embedded {
            content
                .navigationTitle("What I remember")
                .navigationBarTitleDisplayMode(.large)
        } else {
            NavigationStack {
                content
                    .navigationTitle("What I remember")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .topBarLeading) {
                            Button(action: onClose) { Label("Close", systemImage: "xmark").labelStyle(.iconOnly) }
                                .accessibilityLabel("Close")
                        }
                    }
            }
            .preferredColorScheme(.dark)
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 0) {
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
                .listStyle(.insetGrouped)
                .scrollContentBackground(.hidden)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(InlySettingsView.page.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .onAppear { reload() }
        .alert("Edit note", isPresented: Binding(get: { editing != nil }, set: { if !$0 { editing = nil } })) {
            TextField("Note", text: $draft)
                        #if !INLY_ADMIN
                        .inlySensitiveInput()
                        #endif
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
                .accessibilityHint(InlyDataErase.forgetHint)
                Text(InlyDataErase.forgetHint)
                    .font(.inly(11))
                    .foregroundStyle(HubTheme.muted)
            }
            .font(.inly(13, weight: .medium))
            .foregroundStyle(HubTheme.fg)
            .buttonStyle(.plain)
        }
        .padding(.vertical, 8)
        .listRowBackground(InlySettingsView.card)
        .listRowSeparatorTint(InlySettingsView.divider)
    }

    private func reload() {
        notes = MemoryNoteStore.all(in: context)
    }
}
