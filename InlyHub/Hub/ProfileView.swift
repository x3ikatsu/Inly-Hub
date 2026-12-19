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
    #if !INLY_ADMIN
    /// Shows the native back arrow when Profile was opened from Settings, so it returns to Settings.
    var showsBackToSettings = false
    #endif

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
    /// Ry, Dec 17 2026: search the posts on a profile (journal entries + Feed marks).
    @State private var profileSearch = ""
    private var shownEntries: [JournalEntry] {
        let q = profileSearch.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return entries }
        return entries.filter { $0.text.localizedCaseInsensitiveContains(q) }
    }
    private var shownMarks: [InlyFeedMark] {
        let all = InlyFeedMarkStore.shared.marks.sorted { $0.date > $1.date }
        let q = profileSearch.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return all }
        return all.filter { $0.text.localizedCaseInsensitiveContains(q) }
    }
    #endif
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
    // MARK: - Public profile (native iOS Contact profile, Ry Dec 18 2026): #690008 accents, Inly branding, contact cards.

    private var profileHandleLine: String {
        let raw = handle.trimmingCharacters(in: .whitespacesAndNewlines)
        if !raw.isEmpty { return raw }
        let n = displayName.lowercased().replacingOccurrences(of: " ", with: "")
        return n.isEmpty ? "@inly" : "@\(n)"
    }

    private var nativeBody: some View {
        NavigationStack {
            List {
                // Native iOS Contact Poster header with #690008 Inly Red background accent & Inly branding.
                Section {
                    VStack(spacing: 16) {
                        nativeHeader
                        nativeQuickActions
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 8)
                    .padding(.bottom, 10)
                    .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 8, trailing: 16))
                    .listRowBackground(Color.clear)
                }

                // Native iOS Contact Cards section.
                Section {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("inly")
                            .font(.inlyText(12, weight: .semibold, admin: .caption))
                            .foregroundStyle(InlyCrimson.brand)
                        Text(empty ? "Inly Hub member" : displayName)
                            .font(.inlyText(17, admin: .body))
                            .foregroundStyle(Color(uiColor: .label))
                    }
                    .padding(.vertical, 4)

                    if !bio.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("notes")
                                .font(.inlyText(12, weight: .semibold, admin: .caption))
                                .foregroundStyle(InlyCrimson.brand)
                            Text(bio)
                                .font(.inlyText(15, admin: .subheadline))
                                .foregroundStyle(Color(uiColor: .label))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.vertical, 4)
                    }

                    SettingsNavRow(
                        title: MemoryName.pick("What Inly SI remembers"),
                        symbol: "brain.head.profile",
                        tint: InlySettingsView.tintRed
                    ) { nativeSheet = .memory }
                        .accessibilityIdentifier("profile.memories")
                } header: {
                    Text("Contact Card")
                }
                .listRowBackground(InlySettingsView.card)
                .listRowSeparatorTint(InlySettingsView.divider)

                // Posts & Journal section (searchable via "Search posts").
                Section {
                    if !shownMarks.isEmpty {
                        ForEach(shownMarks) { mark in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(mark.text)
                                    .font(.inlyText(16, admin: .body))
                                    .foregroundStyle(Color(uiColor: .label))
                                    .fixedSize(horizontal: false, vertical: true)
                                HStack(spacing: 6) {
                                    Text(JournalDate.string(mark.date))
                                    Text("·")
                                    Text("Feed Mark")
                                }
                                .font(.inlyText(13, admin: .footnote))
                                .foregroundStyle(Color(uiColor: .secondaryLabel))
                            }
                            .padding(.vertical, 4)
                        }
                    }

                    if entries.isEmpty && shownMarks.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("No posts or journal entries yet")
                                .font(.inlyText(17, weight: .medium, admin: .body.weight(.medium)))
                                .foregroundStyle(Color(uiColor: .label))
                            Text("Start a new entry or make a Mark in the Feed.")
                                .font(.inlyText(15, admin: .subheadline))
                                .foregroundStyle(Color(uiColor: .secondaryLabel))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.vertical, 6)
                        .accessibilityElement(children: .combine)
                    } else if shownEntries.isEmpty && shownMarks.isEmpty {
                        Text("No results for “\(profileSearch)”")
                            .font(.inlyText(15, admin: .subheadline))
                            .foregroundStyle(Color(uiColor: .secondaryLabel))
                    } else {
                        ForEach(shownEntries) { entry in
                            nativeRow(entry)
                        }
                        .onDelete { offsets in
                            for i in offsets { delete(shownEntries[i]) }
                        }
                    }

                    Button { nativeSheet = .compose } label: {
                        SettingsLabel(title: String(localized: "New entry"), symbol: "square.and.pencil", tint: InlySettingsView.tintRed)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("New entry")
                    .accessibilityIdentifier("profile.journal.new")
                } header: {
                    Text("Posts & Journal")
                } footer: {
                    Text("Your posts and journal stay on this iPhone.")
                }
                .listRowBackground(InlySettingsView.card)
                .listRowSeparatorTint(InlySettingsView.divider)
            }
            .listStyle(.insetGrouped)
            .inlyDefaultFont()
            .environment(\.defaultMinListRowHeight, 52)
            .scrollContentBackground(.hidden)
            .background {
                ZStack(alignment: .top) {
                    InlySettingsView.page.ignoresSafeArea()
                    // #690008 Inly Red top contact-poster accent wash (only red used).
                    LinearGradient(
                        colors: [
                            InlyCrimson.brand.opacity(0.82),
                            InlyCrimson.brand.opacity(0.32),
                            InlySettingsView.page.opacity(0)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(height: 360)
                    .ignoresSafeArea(edges: .top)
                }
            }
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $profileSearch, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search posts")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if showsBackToSettings {
                        // Ry, Dec 18 2026: back arrow returns to the first page of Settings instead of closing Settings.
                        Button(action: onClose) {
                            HStack(spacing: 4) {
                                Image(systemName: "chevron.left")
                                    .font(.system(size: 16, weight: .semibold))
                                Text("Settings")
                            }
                            .foregroundStyle(Color(uiColor: .label))
                        }
                        .accessibilityLabel("Back to Settings")
                        .accessibilityIdentifier("profile.backToSettings")
                    } else {
                        InlyCloseButton(action: onClose)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Edit") { nativeSheet = .profile }
                        .foregroundStyle(Color(uiColor: .label))
                        .dynamicTypeSize(DynamicTypeSize.xSmall ... DynamicTypeSize.accessibility5)
                        .accessibilityIdentifier("profile.edit")
                }
            }
        }
        .preferredColorScheme(.dark)
        .sheet(item: $nativeSheet) { sheet in
            switch sheet {
            case .compose:
                JournalEditor(entry: nil)
            case .edit(let entry):
                JournalEditor(entry: entry)
            case .profile:
                ProfileEditSheet(name: $name, bio: $bio, photo: $photo)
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

    /// Native iOS Contact Poster header: centered photo, bold display name, handle/bio.
    private var nativeHeader: some View {
        VStack(spacing: 12) {
            nativeAvatar
            VStack(spacing: 4) {
                Text(empty ? "Add your name" : displayName)
                    .font(.inlyText(28, weight: .bold, admin: .system(size: 28, weight: .bold)))
                    .foregroundStyle(Color.white)
                    .multilineTextAlignment(.center)
                Text(bio.isEmpty ? profileHandleLine : bio)
                    .font(.inlyText(15, admin: .subheadline))
                    .foregroundStyle(Color.white.opacity(0.75))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// Native iOS Contacts quick-action tile row (glass cards).
    private var nativeQuickActions: some View {
        HStack(spacing: 10) {
            InlyContactActionTile(title: "New", symbol: "square.and.pencil") {
                nativeSheet = .compose
            }
            InlyContactActionTile(title: "Memory", symbol: "brain.head.profile") {
                nativeSheet = .memory
            }
            InlyContactActionTile(title: "Edit", symbol: "person.crop.circle") {
                nativeSheet = .profile
            }
            ShareLink(item: empty ? "Inly Hub" : "\(displayName) on Inly") {
                InlyContactActionTileLabel(title: "Share", symbol: "square.and.arrow.up")
            }
            .buttonStyle(.plain)
        }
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
                    LinearGradient(
                        colors: [InlyCrimson.brand, Color.black.opacity(0.85)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    if empty {
                        Image(systemName: "person.fill")
                            .font(.inlyText(42, weight: .regular, admin: .system(size: 42, weight: .regular)))
                            .foregroundStyle(.white)
                    } else {
                        Text(IntroMemory.initials(from: displayName))
                            .font(.inlyText(38, weight: .semibold, admin: .system(size: 38, weight: .semibold)))
                            .foregroundStyle(.white)
                    }
                }
            }
        }
        .frame(width: 104, height: 104)
        .clipShape(Circle())
        .shadow(color: Color.black.opacity(0.45), radius: 14, y: 6)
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
        let photoLabel = displayedPhoto == nil ? String(localized: "Choose") : String(localized: "Change")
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
            InlyNoteHistory.recordJournal(entryID: entry.id, previousText: entry.text, newText: clean)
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
    case memory

    var id: String {
        switch self {
        case .compose: "compose"
        case .edit(let entry): "edit-\(entry.id.uuidString)"
        case .profile: "profile"
        case .memory: "memory"
        }
    }
}
#endif

#if !INLY_ADMIN
// MARK: - Native iOS Contact Profile Components & Feed Author Profile

struct InlyContactActionTileLabel: View {
    var title: String
    var symbol: String

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(Color.white)
            Text(title)
                .font(.inlyText(11, weight: .medium, admin: .caption2))
                .foregroundStyle(Color.white.opacity(0.9))
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 62)
        .glassEffect(.regular.interactive(), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

struct InlyContactActionTile: View {
    var title: String
    var symbol: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            InlyContactActionTileLabel(title: title, symbol: symbol)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }
}

struct InlyFeedProfilePost: Identifiable, Hashable {
    var id: String
    var title: String
    var body: String
    var meta: String
}

struct InlyFeedAuthorProfile: Identifiable, Hashable {
    var id: String
    var name: String
    var handle: String
    var bio: String
    var label: String
    var posts: [InlyFeedProfilePost]

    static func from(person: PersonOfTheDayEntry) -> InlyFeedAuthorProfile {
        let slug = person.name.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted).joined()
        var items: [InlyFeedProfilePost] = [
            InlyFeedProfilePost(id: "\(person.id)-who", title: person.name, body: person.who, meta: person.years),
            InlyFeedProfilePost(id: "\(person.id)-story", title: "Story", body: person.story, meta: "Person of the Day")
        ]
        if let quote = person.quote, !quote.isEmpty {
            items.append(InlyFeedProfilePost(id: "\(person.id)-quote", title: "Quote", body: "“\(quote)”", meta: "Attributed"))
        }
        return InlyFeedAuthorProfile(
            id: person.id,
            name: person.name,
            handle: "@\(slug)",
            bio: person.who,
            label: person.years,
            posts: items
        )
    }

    static var sampleInlyEditor: InlyFeedAuthorProfile {
        InlyFeedAuthorProfile(
            id: "inly-daily-profile",
            name: "Katherine Johnson",
            handle: "@katherinejohnson",
            bio: "NASA mathematician whose orbital mechanics calculations made human spaceflight possible.",
            label: "1918–2020",
            posts: [
                InlyFeedProfilePost(id: "kj-1", title: "Orbital Trajectories", body: "Calculated the trajectory for Alan Shepard's flight and verified John Glenn's Friendship 7 orbit.", meta: "Person of the Day"),
                InlyFeedProfilePost(id: "kj-2", title: "Apollo Navigation", body: "Synchronized Project Apollo's Lunar Module with the lunar-orbiting Command and Service Module.", meta: "Archive")
            ]
        )
    }
}

/// Another user's profile opened in the Feed: native iOS Contact profile layout with #690008 accents,
/// Inly branding, contact cards, and native "Search posts" field.
struct InlyFeedProfileView: View {
    var profile: InlyFeedAuthorProfile
    var onClose: () -> Void
    @State private var profileSearch = ""

    private var shownPosts: [InlyFeedProfilePost] {
        let q = profileSearch.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return profile.posts }
        return profile.posts.filter {
            $0.title.localizedCaseInsensitiveContains(q) || $0.body.localizedCaseInsensitiveContains(q)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(spacing: 16) {
                        VStack(spacing: 12) {
                            ZStack {
                                LinearGradient(
                                    colors: [InlyCrimson.brand, Color.black.opacity(0.85)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                                Text(IntroMemory.initials(from: profile.name))
                                    .font(.inlyText(38, weight: .semibold, admin: .system(size: 38, weight: .semibold)))
                                    .foregroundStyle(.white)
                            }
                            .frame(width: 104, height: 104)
                            .clipShape(Circle())
                            .shadow(color: Color.black.opacity(0.45), radius: 14, y: 6)

                            VStack(spacing: 4) {
                                Text(profile.name)
                                    .font(.inlyText(28, weight: .bold, admin: .system(size: 28, weight: .bold)))
                                    .foregroundStyle(Color.white)
                                    .multilineTextAlignment(.center)
                                Text(profile.handle)
                                    .font(.inlyText(15, admin: .subheadline))
                                    .foregroundStyle(Color.white.opacity(0.75))
                            }
                        }

                        HStack(spacing: 10) {
                            InlyContactActionTile(title: "Mark", symbol: "bubble.left") {
                                onClose()
                                HubV6FeedState.shared.typing = true
                            }
                            InlyContactActionTile(title: "Pin", symbol: "pin") {
                                if let first = profile.posts.first {
                                    HubV6FeedState.shared.pinnedBottom = HubV6PinnedItem(
                                        title: first.body,
                                        subtitle: "\(profile.name) · Pinned to Feed",
                                        kind: .text
                                    )
                                }
                                onClose()
                            }
                            ShareLink(item: "\(profile.name) (\(profile.handle)) on Inly") {
                                InlyContactActionTileLabel(title: "Share", symbol: "square.and.arrow.up")
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 8)
                    .padding(.bottom, 10)
                    .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 8, trailing: 16))
                    .listRowBackground(Color.clear)
                }

                Section {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("inly")
                            .font(.inlyText(12, weight: .semibold, admin: .caption))
                            .foregroundStyle(InlyCrimson.brand)
                        Text(profile.handle)
                            .font(.inlyText(17, admin: .body))
                            .foregroundStyle(Color(uiColor: .label))
                    }
                    .padding(.vertical, 4)

                    VStack(alignment: .leading, spacing: 3) {
                        Text("about")
                            .font(.inlyText(12, weight: .semibold, admin: .caption))
                            .foregroundStyle(InlyCrimson.brand)
                        Text(profile.bio)
                            .font(.inlyText(15, admin: .subheadline))
                            .foregroundStyle(Color(uiColor: .label))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.vertical, 4)
                } header: {
                    Text("Contact Card")
                }
                .listRowBackground(InlySettingsView.card)
                .listRowSeparatorTint(InlySettingsView.divider)

                Section {
                    if shownPosts.isEmpty {
                        Text("No results for “\(profileSearch)”")
                            .font(.inlyText(15, admin: .subheadline))
                            .foregroundStyle(Color(uiColor: .secondaryLabel))
                    } else {
                        ForEach(shownPosts) { post in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(post.title)
                                    .font(.inlyText(16, weight: .semibold, admin: .headline))
                                    .foregroundStyle(Color(uiColor: .label))
                                Text(post.body)
                                    .font(.inlyText(15, admin: .subheadline))
                                    .foregroundStyle(Color(uiColor: .secondaryLabel))
                                    .fixedSize(horizontal: false, vertical: true)
                                Text(post.meta)
                                    .font(.inlyText(12, admin: .caption))
                                    .foregroundStyle(Color(uiColor: .tertiaryLabel))
                            }
                            .padding(.vertical, 4)
                        }
                    }
                } header: {
                    Text("Posts")
                }
                .listRowBackground(InlySettingsView.card)
                .listRowSeparatorTint(InlySettingsView.divider)
            }
            .listStyle(.insetGrouped)
            .inlyDefaultFont()
            .environment(\.defaultMinListRowHeight, 52)
            .scrollContentBackground(.hidden)
            .background {
                ZStack(alignment: .top) {
                    InlySettingsView.page.ignoresSafeArea()
                    LinearGradient(
                        colors: [
                            InlyCrimson.brand.opacity(0.82),
                            InlyCrimson.brand.opacity(0.32),
                            InlySettingsView.page.opacity(0)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(height: 360)
                    .ignoresSafeArea(edges: .top)
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $profileSearch, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search posts")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    InlyCloseButton(action: onClose)
                }
            }
        }
        .preferredColorScheme(.dark)
        .accessibilityIdentifier("feed.authorProfile")
    }
}
#endif
