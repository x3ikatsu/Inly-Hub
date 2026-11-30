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
    #if !INLY_ADMIN
    /// hub-si-header-fix: the public Profile presents every sheet from this one route (see `nativeBody`).
    @State private var nativeSheet: ProfileNativeSheet?
    #endif

    private var displayName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var empty: Bool { displayName.isEmpty }

    var body: some View {
        #if INLY_ADMIN
        legacyBody
        #else
        nativeBody
        #endif
    }

    /// Inly Admin keeps this layout unchanged (frozen for Admin; public uses `nativeBody`).
    private var legacyBody: some View {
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
                            Label(MemoryName.pick("What Inly SI remembers"), systemImage: "text.book.closed")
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
                .fill(Inly.Color.surface(admin: Color.white.opacity(0.06)))
                .overlay(Circle().stroke(Color.white.opacity(0.22), lineWidth: 1))
            if let photo {
                Image(uiImage: photo)
                    .resizable()
                    .scaledToFill()
                    .clipShape(Circle())
            } else if empty {
                Image(systemName: "person")
                    .font(.inlyText(28, weight: .light, admin: .system(size: 28, weight: .light)))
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
                .background(Inly.Color.surface(admin: Color.white.opacity(0.04)), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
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
            .background(Inly.Color.surface(admin: Color.white.opacity(0.04)), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("Edit", systemImage: "pencil") { editing = entry }
            Button("Delete", systemImage: "trash", role: .destructive) { delete(entry) }
        }
    }

    #if !INLY_ADMIN
    // MARK: - Public profile (pub-nav-back-header, Ry t922u): Nov 19 theme, Apple Settings style.

    /// Apple Account-style header, inset grouped rows with SF Symbol tiles, a real Journal section, the shared
    /// native close button and a readable native Edit button. #690008 is the only red.
    private var nativeBody: some View {
        NavigationStack {
            List {
                Section {
                    nativeHeader
                        .frame(maxWidth: .infinity)
                        .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 12, trailing: 16))
                        .listRowBackground(Color.clear)
                }

                Section {
                    // hub-si-header-fix (Ry 29 Nov, "the other two dont"): Memory called `onNotes`, which HubRootView
                    // never passes to ProfileView, so the default `{}` ran and the tap went nowhere. It now opens the
                    // same Memory screen Settings and the profile card open (MemoryNotesView), from this sheet.
                    SettingsNavRow(title: MemoryName.pick("What Inly SI remembers"), symbol: "brain.head.profile", tint: InlySettingsView.tintSlate) { nativeSheet = .memory }
                        .accessibilityIdentifier("profile.memories")
                    SettingsNavRow(title: "Your sessions", symbol: "point.3.connected.trianglepath.dotted", tint: InlySettingsView.tintInk) { nativeSheet = .sessions }
                        .accessibilityIdentifier("profile.sessions")
                }
                .listRowBackground(InlySettingsView.card)
                .listRowSeparatorTint(InlySettingsView.divider)

                Section {
                    if entries.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("No journal entries yet")
                                .font(.inlyText(17, weight: .medium, admin: .body.weight(.medium)))
                                .foregroundStyle(Color(uiColor: .label))
                            Text("Start a new entry.")
                                .font(.inlyText(15, admin: .subheadline))
                                .foregroundStyle(Color(uiColor: .secondaryLabel))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.vertical, 6)
                        .accessibilityElement(children: .combine)
                    } else {
                        ForEach(entries) { entry in
                            nativeRow(entry)
                        }
                        .onDelete { offsets in
                            for i in offsets { delete(entries[i]) }
                        }
                    }
                    Button { nativeSheet = .compose } label: {
                        SettingsLabel(title: "New entry", symbol: "square.and.pencil", tint: InlySettingsView.tintGray)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("New entry")
                    .accessibilityIdentifier("profile.journal.new")
                } header: {
                    Text("Journal")
                } footer: {
                    Text("Your journal stays on this iPhone.")
                }
                .listRowBackground(InlySettingsView.card)
                .listRowSeparatorTint(InlySettingsView.divider)
            }
            .listStyle(.insetGrouped)
            .inlyDefaultFont()
            .environment(\.defaultMinListRowHeight, 52)
            .scrollContentBackground(.hidden)
            .background(InlySettingsView.page.ignoresSafeArea())
            .navigationTitle("Profile")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    InlyCloseButton(action: onClose)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    // Native text bar button in the system glass, in the label colour (white on black) so it reads.
                    // It was #690008 on glass (1.6:1), nearly invisible (Ry t922u).
                    Button("Edit") { nativeSheet = .profile }
                        .foregroundStyle(Color(uiColor: .label))
                        .dynamicTypeSize(DynamicTypeSize.xSmall ... DynamicTypeSize.accessibility5)
                        .accessibilityIdentifier("profile.edit")
                }
            }
        }
        .preferredColorScheme(.dark)
        // hub-si-header-fix (Ry 29 Nov, New entry closing itself): four sibling .sheet modifiers on one view inside a
        // sheet. Any re-render of Profile (the keyboard coming up, the first keystroke) re-evaluated all four, and the
        // presenter could drop the editor. One item-driven sheet means one presentation owner with a stable identity.
        .sheet(item: $nativeSheet) { sheet in
            switch sheet {
            case .compose:
                JournalEditor(entry: nil)
            case .edit(let entry):
                JournalEditor(entry: entry)
            case .profile:
                ProfileEditSheet(name: $name, bio: $bio, photo: $photo)
            case .sessions:
                InlySessionsView(onClose: { nativeSheet = nil })
                    .hubSheetChrome()
            case .memory:
                MemoryNotesView { nativeSheet = nil }
                    .hubSheetChrome()
            }
        }
        .onAppear {
            name = IntroMemory.savedName
            bio = IntroMemory.bio
            photo = IntroMemory.loadPhoto()
        }
    }

    /// Apple Account header: centred photo, name, then the bio as a secondary line.
    private var nativeHeader: some View {
        VStack(spacing: 10) {
            nativeAvatar
            VStack(spacing: 3) {
                Text(empty ? "Add your name" : displayName)
                    .font(.inlyText(24, weight: .semibold, admin: .system(size: 24, weight: .semibold)))
                    .foregroundStyle(Color(uiColor: .label))
                    .multilineTextAlignment(.center)
                if !bio.isEmpty {
                    Text(bio)
                        .font(.inlyText(15, admin: .subheadline))
                        .foregroundStyle(Color(uiColor: .secondaryLabel))
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var nativeAvatar: some View {
        Group {
            if let photo {
                Image(uiImage: photo)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFill()
            } else {
                ZStack {
                    Color(uiColor: .systemGray2)
                    if empty {
                        Image(systemName: "person.fill")
                            .font(.inlyText(40, weight: .regular, admin: .system(size: 40, weight: .regular)))
                            .foregroundStyle(.white)
                    } else {
                        Text(IntroMemory.initials(from: displayName))
                            .font(.inlyText(36, weight: .semibold, admin: .system(size: 36, weight: .semibold)))
                            .foregroundStyle(.white)
                    }
                }
            }
        }
        .frame(width: 96, height: 96)
        .clipShape(Circle())
        .accessibilityLabel(photo != nil ? "Profile photo" : (empty ? "Profile photo, none yet" : "Profile initials"))
        .accessibilityIdentifier("profile.avatar")
    }

    private func nativeRow(_ entry: JournalEntry) -> some View {
        Button { nativeSheet = .edit(entry) } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(entry.text.components(separatedBy: .newlines).first ?? entry.text)
                        .foregroundStyle(Color(uiColor: .label))
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 6) {
                        Text(JournalDate.string(entry.date))
                        Text("·")
                        Text(entry.source == .chat ? "Kept from chat" : "Written")
                    }
                    .font(.inlyText(13, admin: .footnote))
                    .foregroundStyle(Color(uiColor: .secondaryLabel))
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.inlyText(14, weight: .semibold, admin: .system(size: 14, weight: .semibold)))
                    .foregroundStyle(Color(uiColor: .tertiaryLabel))
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("Edit", systemImage: "pencil") { nativeSheet = .edit(entry) }
            Button("Delete", systemImage: "trash", role: .destructive) { delete(entry) }
        }
    }
    #endif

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
    @State private var photoDraft: ProfilePhotoDraft = .unchanged

    private var displayedPhoto: UIImage? { photoDraft.displayed(current: photo) }

    var body: some View {
        let photoLabel = displayedPhoto == nil ? "Choose" : "Change"
        let photoMuted = HubTheme.muted
        NavigationStack {
            Form {
                Section {
                    PhotosPicker(selection: $picked, matching: .images) {
                        HStack {
                            Text("Photo")
                            Spacer()
                            Text(photoLabel)
                                .foregroundStyle(photoMuted)
                        }
                    }
                    .onChange(of: picked) { _, item in
                        Task {
                            if let item, let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                                photoDraft = .picking(image)
                            }
                        }
                    }
                    if displayedPhoto != nil {
                        Button("Remove photo", role: .destructive) {
                            photoDraft = .removed
                        }
                    }
                    TextField("Name", text: $name)
                        .tint(HubTheme.caret)
                    TextField("Bio, optional", text: $bio, axis: .vertical)
                        .tint(HubTheme.caret)
                }
                .inlyBlackRows()  // whole-hub: #000000 rows (was the system grouped #1C1C1E)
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
            .inlyDefaultFont()  // whole-hub: Inter Tight for the form's labels and fields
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
                        switch photoDraft.commit(
                            save: { image in
                                IntroMemory.savePhoto(image)
                                return IntroMemory.loadPhoto() ?? image
                            },
                            clear: { IntroMemory.clearPhoto() }
                        ) {
                        case .leaveUnchanged:
                            break
                        case .set(let saved):
                            photo = saved
                        }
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
                        #if !INLY_ADMIN
                        .inlySensitiveInput()
                        #endif
                    .font(.inly(16))
                    .lineSpacing(4)
                    .foregroundStyle(HubTheme.fg)
                    #if INLY_ADMIN
                    .tint(HubTheme.mark)
                    #else
                    // hub-si-header-fix (Ry 29 Nov): typed text showed in #690008 (about 1.6:1 on black). Text and caret
                    // take Hub's control white, like every other public text field.
                    .tint(HubTheme.control)
                    #endif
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
                        #if INLY_ADMIN
                        .tint(HubTheme.mark)
                        #else
                        // Same readable white as Profile's Edit button (#690008 on glass was unreadable, Ry t922u).
                        .tint(HubTheme.control)
                        #endif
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
        #if INLY_ADMIN
        .hubSheetChrome()
        #else
        // hub-si-header-fix: this editor is a sheet on top of the Profile sheet. It no longer registers with the
        // full-screen sheet backdrop (InlySheetBackdrop), whose background interaction and tap-to-dismiss-top belong
        // to sheets presented from Hub itself; Profile's own registration already draws the backdrop.
        .presentationDragIndicator(.visible)
        .preferredColorScheme(.dark)
        #endif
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

#if !INLY_ADMIN
/// hub-si-header-fix: every sheet the public Profile can show, presented by one `.sheet(item:)`.
enum ProfileNativeSheet: Identifiable {
    case compose
    case edit(JournalEntry)
    case profile
    case sessions
    case memory

    var id: String {
        switch self {
        case .compose: "compose"
        case .edit(let entry): "edit-\(entry.id.uuidString)"
        case .profile: "profile"
        case .sessions: "sessions"
        case .memory: "memory"
        }
    }
}
#endif
