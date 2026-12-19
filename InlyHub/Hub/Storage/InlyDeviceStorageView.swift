// Inly Hub — customizable on-device Storage Manager (screen).
// Ry, Dec 18 2026 8:13 AM ET: "this is how Inly Hub should free up space on-device too" + "coustomizable too".
#if canImport(SwiftUI) && os(iOS) && !INLY_ADMIN
import SwiftUI

@MainActor
@Observable
final class InlyDeviceStorageModel {
    let roots: InlyStorageContainerRoots
    let manager: InlyDeviceStorageManager
    let store: InlyStoragePreferencesStore

    var preferences: InlyStorageCleanupPreferences
    var scan: InlyStorageScan?
    var isScanning = false
    var plan: InlyStorageCleanupPlan?
    var lastResult: InlyStorageCleanupResult?
    var errorText: String?

    init(roots: InlyStorageContainerRoots = .live()) {
        self.roots = roots
        self.manager = InlyDeviceStorageManager(roots: roots)
        self.store = InlyStoragePreferencesStore(roots: roots)
        self.preferences = store.load()
    }

    func rescan() async {
        isScanning = true
        let m = manager
        let p = preferences
        let s = await Task.detached(priority: .utility) { m.scan(preferences: p) }.value
        scan = s
        isScanning = false
    }

    func update(_ change: (inout InlyStorageCleanupPreferences) -> Void) {
        var p = preferences
        change(&p)
        preferences = p.normalized()
        do { try store.save(preferences) } catch { errorText = "Couldn't save your storage rules." }
        Task { await rescan() }
    }

    /// Builds the exact list for review. Nothing is deleted here.
    func review(categories: Set<InlyStorageCategory>? = nil) async {
        let m = manager
        let p = preferences
        plan = await Task.detached(priority: .utility) { m.buildCleanupPlan(preferences: p, categories: categories) }.value
    }

    /// Runs only after the user approves the reviewed list.
    func deleteApproved(categories: Set<InlyStorageCategory>) async {
        guard let plan else { return }
        let m = manager
        let p = preferences
        let r = await Task.detached(priority: .utility) { m.executeApprovedPlan(plan, approvedCategories: categories, preferences: p) }.value
        lastResult = r
        self.plan = nil
        await rescan()
    }
}

struct InlyDeviceStorageView: View {
    @State private var model = InlyDeviceStorageModel()
    @State private var showReview = false
    @State private var newProtectedPath = ""
    @State private var expanded: Set<InlyStorageCategory> = []

    /// #690008 Inly Red — the only red.
    static let inlyRed = InlyCrimson.brand

    var body: some View {
        List {
            freeSpaceSection
            categoriesSection
            protectedSection
            rulesSection
            reviewSection
            if let r = model.lastResult { resultSection(r) }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(HubTheme.bg)
        .navigationTitle("On-Device Storage")
        .navigationBarTitleDisplayMode(.large)
        .task { await model.rescan() }
        .refreshable { await model.rescan() }
        .sheet(isPresented: $showReview) {
            if let plan = model.plan {
                InlyStorageReviewSheet(plan: plan) { approved in
                    showReview = false
                    Task { await model.deleteApproved(categories: approved) }
                } onCancel: {
                    showReview = false
                    model.plan = nil
                }
            }
        }
        .alert("Storage", isPresented: Binding(get: { model.errorText != nil }, set: { if !$0 { model.errorText = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.errorText ?? "")
        }
    }

    // MARK: Free space

    private var freeSpaceSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Free on this iPhone").font(.subheadline).foregroundStyle(.secondary)
                        Text(model.scan?.freeSpaceBytes.map { InlyStorageFormat.bytes($0) } ?? "Measuring…")
                            .font(.system(.largeTitle, design: .rounded).weight(.semibold))
                            .contentTransition(.numericText())
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("Your floor").font(.subheadline).foregroundStyle(.secondary)
                        Text(String(format: "%.1f GB", model.preferences.freeSpaceFloorGB))
                            .font(.system(.title3, design: .rounded).weight(.medium))
                    }
                }
                if let free = model.scan?.freeSpaceBytes {
                    let floor = Double(model.preferences.freeSpaceFloorGB) * Double(InlyDeviceStorageManager.bytesPerGB)
                    ProgressView(value: min(Double(free) / max(floor, 1), 1))
                        .tint(Double(free) < floor ? Self.inlyRed : Color.primary)
                    Text(Double(free) < floor
                         ? "Below your floor. Review what's safe to clear below."
                         : "Above your floor.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 6)
        }
        .listRowBackground(glassRow)
    }

    // MARK: Categories

    private var categoriesSection: some View {
        Section {
            if let scan = model.scan {
                ForEach(scan.categories) { cat in
                    categoryRow(cat)
                }
            } else {
                HStack { ProgressView(); Text("Scanning…").foregroundStyle(.secondary) }
            }
        } header: {
            Text("Safe to clear")
        } footer: {
            Text("Sizes are measured live. Turn a group off to keep it out of every cleanup.")
        }
    }

    private func categoryRow(_ cat: InlyStorageCategoryScan) -> some View {
        let binding = Binding<Bool>(
            get: { model.preferences.enabledCategories.contains(cat.category) },
            set: { on in model.update { p in if on { p.enabledCategories.insert(cat.category) } else { p.enabledCategories.remove(cat.category) } } }
        )
        return VStack(alignment: .leading, spacing: 6) {
            Toggle(isOn: binding) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(cat.category.title)
                        Text(cat.category.detail).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(InlyStorageFormat.bytes(cat.allBytes)).monospacedDigit()
                        Text("\(cat.allItems.count) file\(cat.allItems.count == 1 ? "" : "s")")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            if cat.enabled && !cat.allItems.isEmpty {
                Button {
                    withAnimation(.snappy) {
                        if expanded.contains(cat.category) { expanded.remove(cat.category) } else { expanded.insert(cat.category) }
                    }
                } label: {
                    HStack {
                        Text("Ready to clear: \(cat.eligibleItems.count) · \(InlyStorageFormat.bytes(cat.eligibleBytes))")
                        Spacer()
                        Image(systemName: expanded.contains(cat.category) ? "chevron.up" : "chevron.down")
                    }
                    .font(.footnote)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                if expanded.contains(cat.category) {
                    ForEach(cat.eligibleItems) { item in
                        HStack {
                            Text(item.relativePath).lineLimit(1).truncationMode(.middle)
                            Spacer()
                            Text(InlyStorageFormat.bytes(item.bytes)).monospacedDigit()
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .padding(.vertical, 2)
    }

    // MARK: Protected

    private var protectedSection: some View {
        Section {
            if let scan = model.scan {
                LabeledContent("Kept untouched", value: InlyStorageFormat.bytes(scan.protectedBytes))
                ForEach(scan.protectedAreas) { area in
                    HStack {
                        Image(systemName: "lock.fill").foregroundStyle(.secondary).font(.footnote)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(area.title)
                            Text(area.relativePath).font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        } header: {
            Text("Always Protected (Untouched)")
        } footer: {
            Text("Your encrypted captures, Mind memory, notes, Bloodbook saves and keys are never part of a cleanup.")
        }
    }

    // MARK: Rules

    private var rulesSection: some View {
        Section {
            VStack(alignment: .leading) {
                LabeledContent("Free-space floor", value: String(format: "%.1f GB", model.preferences.freeSpaceFloorGB))
                Slider(value: Binding(get: { model.preferences.freeSpaceFloorGB },
                                      set: { v in model.update { $0.freeSpaceFloorGB = (v * 2).rounded() / 2 } }),
                       in: InlyStorageCleanupPreferences.floorRangeGB, step: 0.5)
            }
            Stepper(value: Binding(get: { model.preferences.maxCacheCapMB },
                                   set: { v in model.update { $0.maxCacheCapMB = v } }),
                    in: InlyStorageCleanupPreferences.cacheCapRangeMB, step: 64) {
                LabeledContent("Feed cache cap", value: "\(model.preferences.maxCacheCapMB) MB")
            }
            Stepper(value: Binding(get: { model.preferences.retentionDays },
                                   set: { v in model.update { $0.retentionDays = v } }),
                    in: InlyStorageCleanupPreferences.retentionRangeDays, step: 1) {
                LabeledContent("Keep files newer than", value: "\(model.preferences.retentionDays) day\(model.preferences.retentionDays == 1 ? "" : "s")")
            }
            Picker("Cleanup approval", selection: Binding(get: { model.preferences.autoCleanMode },
                                                          set: { v in model.update { $0.autoCleanMode = v } })) {
                Text("Always ask me first").tag(InlyStorageAutoCleanMode.manualConfirmOnly)
                Text("Auto-clear safe caches below floor").tag(InlyStorageAutoCleanMode.autoSafeCachesOnly)
            }
            ForEach(model.preferences.customProtectedPaths, id: \.self) { path in
                HStack {
                    Image(systemName: "lock.fill").foregroundStyle(.secondary).font(.footnote)
                    Text(path).lineLimit(1).truncationMode(.middle)
                }
            }
            .onDelete { idx in
                let paths = idx.map { model.preferences.customProtectedPaths[$0] }
                model.update { $0.customProtectedPaths.removeAll { paths.contains($0) } }
            }
            HStack {
                TextField("Folder to always keep (e.g. Library/Caches/Keep)", text: $newProtectedPath)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button("Add") {
                    let p = newProtectedPath
                    newProtectedPath = ""
                    model.update { $0.customProtectedPaths.append(p) }
                }
                .disabled(InlyStorageProtectionPolicy.normalizeRelative(newProtectedPath) == nil)
            }
        } header: {
            Text("Rules")
        } footer: {
            Text(model.preferences.autoCleanMode == .manualConfirmOnly
                 ? "Nothing is deleted until you review the exact list and approve it."
                 : "When free space drops below your floor, only temporary files and the Feed media cache can be cleared automatically. Protected items are never touched.")
        }
    }

    // MARK: Review

    private var reviewSection: some View {
        Section {
            Button {
                Task {
                    await model.review()
                    if (model.plan?.totalFileCount ?? 0) > 0 { showReview = true }
                }
            } label: {
                HStack {
                    Spacer()
                    Text("Review & Free Up Space").fontWeight(.semibold)
                    Spacer()
                }
            }
            .disabled(model.isScanning)
        } footer: {
            if let scan = model.scan {
                let n = scan.categories.filter(\.enabled).reduce(0) { $0 + $1.eligibleItems.count }
                let b = scan.categories.filter(\.enabled).reduce(Int64(0)) { $0 + $1.eligibleBytes }
                Text(n == 0 ? "Nothing is ready to clear with your current rules." : "\(n) file\(n == 1 ? "" : "s") · \(InlyStorageFormat.bytes(b)) ready to clear.")
            }
        }
    }

    private func resultSection(_ r: InlyStorageCleanupResult) -> some View {
        Section("Last cleanup") {
            LabeledContent("Freed", value: InlyStorageFormat.bytes(r.bytesFreed))
            LabeledContent("Files deleted", value: "\(r.deletedCount)")
            if r.skippedCount > 0 { LabeledContent("Skipped (changed or not approved)", value: "\(r.skippedCount)") }
            if r.blockedProtectedCount > 0 { LabeledContent("Protected, kept", value: "\(r.blockedProtectedCount)") }
            if let free = r.freeSpaceAfterBytes { LabeledContent("Free now", value: InlyStorageFormat.bytes(free)) }
        }
    }

    private var glassRow: some View {
        RoundedRectangle(cornerRadius: 20, style: .continuous)
            .fill(.clear)
            .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

/// Exact list + sizes, shown before anything is deleted.
struct InlyStorageReviewSheet: View {
    let plan: InlyStorageCleanupPlan
    let onApprove: (Set<InlyStorageCategory>) -> Void
    let onCancel: () -> Void

    @State private var approved: Set<InlyStorageCategory> = []

    private var approvedBytes: Int64 { plan.categories.filter { approved.contains($0.category) }.reduce(0) { $0 + $1.bytes } }
    private var approvedCount: Int { plan.categories.filter { approved.contains($0.category) }.reduce(0) { $0 + $1.fileCount } }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    LabeledContent("Will free", value: InlyStorageFormat.bytes(approvedBytes))
                    LabeledContent("Files", value: "\(approvedCount)")
                    if let free = plan.freeSpaceBeforeBytes {
                        LabeledContent("Free now", value: InlyStorageFormat.bytes(free))
                    }
                }
                ForEach(plan.categories) { group in
                    Section {
                        Toggle(isOn: Binding(get: { approved.contains(group.category) },
                                             set: { on in if on { approved.insert(group.category) } else { approved.remove(group.category) } })) {
                            HStack {
                                Text(group.category.title).fontWeight(.semibold)
                                Spacer()
                                Text("\(group.fileCount) · \(InlyStorageFormat.bytes(group.bytes))").monospacedDigit()
                            }
                        }
                        ForEach(group.items) { item in
                            HStack {
                                Text(item.relativePath).lineLimit(1).truncationMode(.middle)
                                Spacer()
                                Text(InlyStorageFormat.bytes(item.bytes)).monospacedDigit()
                            }
                            .font(.caption)
                            .foregroundStyle(approved.contains(group.category) ? .primary : .secondary)
                        }
                    }
                }
                Section {
                    ForEach(plan.protectedAreas) { area in
                        Label(area.title, systemImage: "lock.fill").font(.footnote)
                    }
                } header: {
                    Text("Stays untouched")
                }
            }
            .navigationTitle("Review Cleanup")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", action: onCancel)
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button {
                    onApprove(approved)
                } label: {
                    Text(approvedCount == 0 ? "Nothing Selected" : "Delete \(approvedCount) File\(approvedCount == 1 ? "" : "s") · Free \(InlyStorageFormat.bytes(approvedBytes))")
                        .fontWeight(.semibold)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                }
                .buttonStyle(.glassProminent)
                .tint(InlyDeviceStorageView.inlyRed)
                .disabled(approvedCount == 0)
                .padding()
            }
        }
        .onAppear { approved = Set(plan.categories.map(\.category)) }
        .presentationDetents([.large])
    }
}
#endif
