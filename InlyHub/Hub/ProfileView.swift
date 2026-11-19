// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).

import AuthenticationServices
import PhotosUI
import SwiftData
import SwiftUI
import UIKit

/// Profile: who you are, and the journal that stays on this phone.
struct ProfileView: View {
    var username: String
    var handle: String
    var onNotes: () -> Void = {}
    var onClose: () -> Void = {}

    @Environment(\.modelContext) private var context
    @Query(sort: \JournalEntry.date, order: .reverse) private var entries: [JournalEntry]
    @State private var editing: JournalEntry?
    @State private var composing = false
    @State private var editingProfile = false
    @State private var name = IntroMemory.savedName
    @State private var bio = IntroMemory.bio
    @State private var photo = IntroMemory.loadPhoto()
    @State private var showSessions = false

    private var displayName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var empty: Bool { displayName.isEmpty }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    header
                    if !bio.isEmpty {
                        Text(bio)
                            .font(.inly(16))
                            .foregroundStyle(HubTheme.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Button(action: onNotes) {
                        HStack {
                            Label("What Inly SI remembers", systemImage: "text.book.closed")
                                .foregroundStyle(HubTheme.fg)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.inly(13, weight: .light))
                                .foregroundStyle(HubTheme.muted)
                        }
                        .font(.inly(16))
                        .padding(.vertical, 14)
                        .frame(minHeight: 50)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    Button { showSessions = true } label: {
                        HStack {
                            Label("Your sessions", systemImage: "point.3.connected.trianglepath.dotted")
                                .foregroundStyle(HubTheme.fg)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.inly(13, weight: .light))
                                .foregroundStyle(HubTheme.muted)
                        }
                        .font(.inly(16))
                        .padding(.vertical, 14)
                        .frame(minHeight: 50)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    journalSection
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 48)
            }
            .background(HubTheme.bg.ignoresSafeArea())
            .navigationTitle("Profile")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(action: onClose) {
                        Label("Close", systemImage: "xmark")
                            .labelStyle(.iconOnly)
                            .foregroundStyle(HubTheme.fg)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { editingProfile = true } label: {
                        Text("Edit")
                            // The bar caps toolbar text below the largest sizes ("partially unsupported").
                            .dynamicTypeSize(DynamicTypeSize.xSmall ... DynamicTypeSize.accessibility5)
                    }
                    .foregroundStyle(HubTheme.caret)
                    .accessibilityIdentifier("profile.edit")
                }
            }
        }
        .preferredColorScheme(.dark)
        .sheet(item: $editing) { entry in
            JournalEditor(entry: entry)
        }
        .sheet(isPresented: $composing) {
            JournalEditor(entry: nil)
        }
        .sheet(isPresented: $editingProfile) {
            ProfileEditSheet(name: $name, bio: $bio, photo: $photo)
        }
        .sheet(isPresented: $showSessions) {
            InlySessionsView(onClose: { showSessions = false })
                .hubSheetChrome()
        }
        .onAppear {
            name = IntroMemory.savedName
            bio = IntroMemory.bio
            photo = IntroMemory.loadPhoto()
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 16) {
            avatar
            VStack(alignment: .leading, spacing: 6) {
                if empty {
                    Text("Add your name.")
                        .font(.inly(28, weight: .semibold))
                        .foregroundStyle(HubTheme.fg)
                } else {
                    Text(displayName)
                        .font(.inly(28, weight: .semibold))
                        .foregroundStyle(HubTheme.fg)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.top, 8)
    }

    private var avatar: some View {
        ZStack {
            Circle()
                .fill(Color.white.opacity(0.06))
                .overlay(Circle().stroke(Color.white.opacity(0.22), lineWidth: 1))
            if let photo {
                Image(uiImage: photo)
                    .resizable()
                    .scaledToFill()
                    .clipShape(Circle())
            } else if empty {
                Image(systemName: "person")
                    .font(.system(size: 28, weight: .light))
                    .foregroundStyle(HubTheme.muted)
            } else {
                Text(IntroMemory.initials(from: displayName))
                    .font(.inly(22, weight: .semibold))
                    .foregroundStyle(HubTheme.fg)
            }
        }
        .frame(width: 88, height: 88)
        .hubGlass(.regular, in: Circle())
        .clipShape(Circle())
        .accessibilityLabel(photo != nil ? "Profile photo" : (empty ? "Profile photo, none yet" : "Profile initials"))
        .accessibilityIdentifier("profile.avatar")
    }

    private var journalSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Journal")
                    .font(.inly(13, weight: .semibold))
                    .tracking(1.6)
                    .textCase(.uppercase)
                    .foregroundStyle(HubTheme.muted)
                Spacer()
                Button {
                    composing = true
                } label: {
                    Image(systemName: "plus")
                        .font(.inly(18, weight: .light))
                        .foregroundStyle(HubTheme.fg)
                        .frame(width: 36, height: 36)
                        .hubGlass(.regular, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("New entry")
            }
            if entries.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("No journal entries yet.")
                        .font(.inly(16, weight: .medium))
                        .foregroundStyle(HubTheme.fg)
                    Text("Hold or double-tap a line in the chat to keep it here, or start a new one.")
                        .font(.inly(15))
                        .foregroundStyle(HubTheme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            } else {
                LazyVStack(alignment: .leading, spacing: 10) {
                    ForEach(entries) { entry in
                        row(entry)
                    }
                }
            }
        }
    }

    private func row(_ entry: JournalEntry) -> some View {
        Button {
            editing = entry
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                Text(entry.text.components(separatedBy: .newlines).first ?? entry.text)
                    .font(.inly(16))
                    .foregroundStyle(HubTheme.fg)
                    // Was lineLimit(3), clipped at large text (P5 audit). The preview is already the first line only.
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 10) {
                    Text(JournalDate.string(entry.date))
                    Text(entry.source == .chat ? "kept from chat" : "written")
                        .foregroundStyle(entry.source == .chat ? HubTheme.mark.opacity(0.9) : HubTheme.muted)
                }
                .font(.inly(12))
                .foregroundStyle(HubTheme.muted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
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

struct ProfileEditSheet: View {
    @Binding var name: String
    @Binding var bio: String
    @Binding var photo: UIImage?
    @Environment(\.dismiss) private var dismiss
    @State private var picked: PhotosPickerItem?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    PhotosPicker(selection: $picked, matching: .images) {
                        HStack {
                            Text("Photo")
                            Spacer()
                            Text(photo == nil ? "Choose" : "Change")
                                .foregroundStyle(HubTheme.muted)
                        }
                    }
                    .onChange(of: picked) { _, item in
                        Task {
                            if let item, let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                                IntroMemory.savePhoto(image)
                                photo = image
                            }
                        }
                    }
                    if photo != nil {
                        Button("Remove photo", role: .destructive) {
                            IntroMemory.clearPhoto()
                            photo = nil
                        }
                    }
                    TextField("Name", text: $name)
                        .tint(HubTheme.caret)
                    TextField("Bio, optional", text: $bio, axis: .vertical)
                        .tint(HubTheme.caret)
                }
                Section {
                    InlySignInWithAppleButton { signed in
                        if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !signed.isEmpty {
                            name = signed
                        }
                    }
                    .listRowBackground(Color.clear)
                } footer: {
                    Text("Sign in with Apple shares only your name, not your email. It stays on this iPhone.")
                }
            }
            .scrollContentBackground(.hidden)
            .background(HubTheme.bg)
            .navigationTitle("Edit profile")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel", action: dismiss.callAsFunction) }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        IntroMemory.saveName(name)
                        IntroMemory.saveBio(bio)
                        name = IntroMemory.savedName
                        bio = IntroMemory.bio
                        dismiss()
                    }
                    .tint(HubTheme.caret)
                }
            }
        }
        .hubSheetChrome()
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
                        .font(.inly(16))
                        .foregroundStyle(HubTheme.dim)
                        .padding(.top, 8)
                        .padding(.leading, 5)
                        .allowsHitTesting(false)
                }
                TextEditor(text: $text)
                    .font(.inly(16))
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
                        Button("Delete", role: .destructive) { HubHaptics.warning(); remove() }
                            .tint(HubTheme.mark)
                    }
                }
            }
        }
        .hubSheetChrome()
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
