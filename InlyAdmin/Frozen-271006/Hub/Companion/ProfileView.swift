import SwiftData
import SwiftUI

/// Profile: who you are, and the journal that stays on this phone.
struct ProfileView: View {
    var username: String
    var handle: String
    var onNotes: () -> Void = {}

    @Environment(\.modelContext) private var context
    @Query(sort: \JournalEntry.date, order: .reverse) private var entries: [JournalEntry]
    @State private var editing: JournalEntry?
    @State private var composing = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            FeedDate(text: "Profile")
            HStack(spacing: 14) {
                ZStack {
                    Circle()
                        .fill(.black)
                        .overlay(Circle().stroke(.white.opacity(0.28), lineWidth: 0.5))
                    TwoStrokeLogo()
                        .frame(width: 22, height: 22)
                }
                .frame(width: 52, height: 52)
                VStack(alignment: .leading, spacing: 3) {
                    Text(username)
                        .font(.system(size: 16, weight: .semibold))
                        .tracking(0.4)
                        .foregroundStyle(HubTheme.fg)
                    Text(handle)
                        .font(.system(size: 13))
                        .tracking(0.3)
                        .foregroundStyle(HubTheme.muted)
                }
            }
            .padding(.top, 4)
            .padding(.bottom, 18)

            Button(action: onNotes) {
                HStack {
                    Text("What Inly remembers")
                        .foregroundStyle(HubTheme.fg)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .light))
                        .foregroundStyle(HubTheme.muted)
                }
                .font(.system(size: 16))
                .padding(.vertical, 14)
                .overlay(alignment: .bottom) {
                    Rectangle().fill(.white.opacity(0.08)).frame(height: 1)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.bottom, 22)

            HStack {
                Text("Journal")
                    .font(.system(size: 11, weight: .medium))
                    .tracking(2)
                    .textCase(.uppercase)
                    .foregroundStyle(HubTheme.muted)
                Spacer()
                Button {
                    composing = true
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 18, weight: .light))
                        .foregroundStyle(HubTheme.fg)
                        .frame(width: 36, height: 36)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("New entry")
            }
            .padding(.bottom, 2)

            if entries.isEmpty {
                FeedBody(text: "No entries yet. Hold or double-tap a line in the chat to keep it here.")
                    .padding(.vertical, 16)
            } else {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(entries) { entry in
                        row(entry)
                            .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                }
                .animation(.timingCurve(0.32, 0.72, 0, 1, duration: 0.45), value: entries.count)
            }
        }
        .padding(.horizontal, 28)
        .sheet(item: $editing) { entry in
            JournalEditor(entry: entry)
        }
        .sheet(isPresented: $composing) {
            JournalEditor(entry: nil)
        }
    }

    private func row(_ entry: JournalEntry) -> some View {
        Button {
            editing = entry
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                Text(entry.text.components(separatedBy: .newlines).first ?? entry.text)
                    .font(.system(size: 16))
                    .foregroundStyle(HubTheme.fg)
                    .lineLimit(1)
                    .truncationMode(.tail)
                HStack(spacing: 10) {
                    Text(JournalDate.string(entry.date))
                    Text(entry.source == .chat ? "kept from chat" : "written")
                        .foregroundStyle(entry.source == .chat ? HubTheme.mark.opacity(0.9) : HubTheme.muted)
                }
                .font(.system(size: 11))
                .tracking(0.4)
                .foregroundStyle(HubTheme.muted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 14)
            .overlay(alignment: .bottom) {
                Rectangle().fill(.white.opacity(0.08)).frame(height: 1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("Edit", systemImage: "pencil") { editing = entry }
            Button("Delete", systemImage: "trash", role: .destructive) { delete(entry) }
        }
    }

    private func delete(_ entry: JournalEntry) {
        withAnimation(HubTheme.ease) {
            context.delete(entry)
            try? context.save()
        }
    }
}

/// Write or edit one entry.
struct JournalEditor: View {
    var entry: JournalEntry?

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            ZStack(alignment: .topLeading) {
                if text.isEmpty {
                    Text("Write something. It stays on this phone.")
                        .font(.system(size: 16))
                        .foregroundStyle(HubTheme.dim)
                        .padding(.top, 8)
                        .padding(.leading, 5)
                        .allowsHitTesting(false)
                }
                TextEditor(text: $text)
                    .font(.system(size: 16))
                    .lineSpacing(4)
                    .foregroundStyle(HubTheme.fg)
                    .tint(HubTheme.mark)
                    .scrollContentBackground(.hidden)
                    .focused($focused)
            }
            .padding(.horizontal, 23)
            .padding(.top, 8)
            .background(HubTheme.bg)
            .navigationTitle(entry.map { JournalDate.string($0.date) } ?? "New entry")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .tint(HubTheme.mark)
                        .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                if entry != nil {
                    ToolbarItem(placement: .bottomBar) {
                        Button("Delete", role: .destructive, action: remove)
                            .tint(HubTheme.mark)
                    }
                }
            }
        }
        .presentationBackground(HubTheme.bg)
        .presentationDragIndicator(.visible)
        .preferredColorScheme(.dark)
        .onAppear {
            text = entry?.text ?? ""
            focused = entry == nil
        }
    }

    private func save() {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        if let entry {
            entry.text = clean
        } else {
            context.insert(JournalEntry(text: clean, source: .manual))
        }
        try? context.save()
        dismiss()
    }

    private func remove() {
        if let entry { context.delete(entry) }
        try? context.save()
        dismiss()
    }
}
