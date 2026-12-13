// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Inly SI · Admin control room. Dashboard first: tonight's queue, goals, last run,
// relay health and phone install, then a consistent review screen. Admin-only.
// Pairing and every gate are unchanged. The public app does not include this.

import SwiftUI

struct AdminPipelineView: View {
    @State private var link = AdminLink()
    @State private var updates = PublicUpdateStore()
    private var push: PublicPushStore { PublicPushStore.shared }
    @State private var draft = ""
    @State private var asGoal = false
    @State private var addToTonight = true
    @State private var code = ""
    @State private var serverAddress = AdminRelaySettings.display
    @State private var showPair = false
    @State private var rejectId: String?
    @State private var rejectUpdateId: String?
    @State private var editingGoal: Goal?
    @State private var doneDraft = ""
    @State private var path = NavigationPath()
    @State private var budgetDraft = "3"
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        NavigationStack(path: $path) {
            dashboard
                .background(AdminTheme.bg.ignoresSafeArea().overlay(AdminCrossField(intense: 0.08)))
                .navigationTitle("Inly SI · Admin")
                .navigationBarTitleDisplayMode(.inline)
                .toolbarBackground(AdminTheme.bg, for: .navigationBar)
                .toolbarColorScheme(.dark, for: .navigationBar)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Done") { dismiss() }
                            .font(AdminTheme.text(15, weight: .medium))
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu {
                            Button(link.isPaired ? "Pair again" : "Pair with Inly SI Mind") { showPair = true }
                            if link.isPaired { Button("Forget this server", role: .destructive) { link.forgetPairing() } }
                            Button("Run tonight") { link.runTonight() }
                        } label: { Image(systemName: "ellipsis") }
                    }
                }
                .navigationDestination(for: Preview.self) { p in
                    review(preview: p)
                }
                .navigationDestination(for: PublicUpdateItem.self) { item in
                    publicReview(item)
                }
                .navigationDestination(for: Goal.self) { goal in
                    goalDetail(goal)
                }
                .sheet(isPresented: $showPair) { pairSheet }
                .sheet(item: $editingGoal) { g in goalEditSheet(g) }
                .confirmationDialog("Reject this change?", isPresented: Binding(get: { rejectId != nil }, set: { if !$0 { rejectId = nil } }),
                                    titleVisibility: .visible) {
                    Button("Reject and discard", role: .destructive) {
                        if let id = rejectId { link.decide(id, approve: false) }
                        rejectId = nil
                    }
                } message: { Text("The working copy on the Mac is thrown away. The project isn't touched.") }
                .confirmationDialog("Hold this update back?", isPresented: Binding(get: { rejectUpdateId != nil }, set: { if !$0 { rejectUpdateId = nil } }),
                                    titleVisibility: .visible) {
                    Button("Hold back from the public app", role: .destructive) {
                        if let id = rejectUpdateId { updates.hold(id, reason: "You held this back from the public app.") }
                        rejectUpdateId = nil
                    }
                } message: { Text("It stays out of the public app until you confirm a later item.") }
        }
        .preferredColorScheme(.dark)
        .task {
            link.autoPairIfAsked()
            link.seedDemoIfAsked()
            link.seedProactiveIfAsked()
            CheckInTracker.shared.seedDemoIfAsked()
            MemoryTidyStore.shared.seedDemoIfAsked()
            #if DEBUG
            MindFlagStore.shared.loadSample() // CONCEPT: sample flags only, no networking
            #endif
            #if DEBUG && targetEnvironment(simulator)
            if let id = UserDefaults.standard.string(forKey: "inlyAdminOpenUpdate"),
               let item = updates.items.first(where: { $0.id == id }) {
                path.append(item)
            } else if UserDefaults.standard.bool(forKey: "inlyAdminOpenReview"), let first = updates.items.first {
                path.append(first)
            } else if UserDefaults.standard.bool(forKey: "inlyAdminOpenGoal"), let g = link.goals.first {
                path.append(g)
            }
            #endif
        }
        .onChange(of: scenePhase) { _, p in
            if p == .active { link.connect(); link.sendHealth() }
            if p == .background { MemoryTidyStore.schedule() }
        }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("InlyDoctor.requestMac"))) { _ in
            link.requestDoctor()
        }
        .onReceive(NotificationCenter.default.publisher(for: InlySITeachingStore.requestTeaching)) { _ in
            link.requestTeaching()
        }
        .onReceive(NotificationCenter.default.publisher(for: InlySITeachingStore.requestWellbeing)) { _ in
            link.requestWellbeing()
        }
    }

    // MARK: dashboard

    private var dashboard: some View {
        ScrollView {
            ScrollViewReader { proxy in
            VStack(alignment: .leading, spacing: 28) {
                connectionBar
                healthRow
                MindFlagsEntry().id("admin-mind-flags")
                #if DEBUG
                if RecordsSearchFlag.isOn { RecordsSearchEntry().id("admin-records-search") } // CONCEPT, off by default
                #endif
                InlyDoctorSection()
                GoalsMorningReportView(report: GoalsMorningReport.make(goals: link.goals, queue: link.queue, lastRun: link.health?.lastRun))
                CheckInTrackingSection()
                publicUpdatesSection.id("admin-public")
                TestRunnerSection()
                queueSection
                goalsSection
                MemoryTidySection().id("admin-tidy")
                InlySICoreEntry(goals: link.goals, queue: link.queue)
                lastRunSection
                AdminEngineSection().id("admin-engine")
                composer
            }
            .padding(16)
            .padding(.bottom, 20)
            .onAppear {
                #if DEBUG && targetEnvironment(simulator)
                if let focus = UserDefaults.standard.string(forKey: "inlyAdminFocus") {
                    let target = focus == "tidy" ? "admin-tidy" : (focus == "engine" ? "admin-engine" : (focus == "public" ? "admin-public" : nil))
                    if let target {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                            proxy.scrollTo(target, anchor: .top)
                        }
                    }
                }
                #endif
            }
            } // ScrollViewReader
        }
    }

    private var connectionBar: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(link.phase == .connected ? Color(red: 0.45, green: 0.75, blue: 0.52) : (link.phase.isFailed ? AdminTheme.line : AdminTheme.muted))
                .frame(width: 7, height: 7)
            Text(phaseText)
                .font(AdminTheme.text(12, weight: .medium))
                .foregroundStyle(AdminTheme.muted)
                .lineLimit(2)
            Spacer()
            if !link.isPaired {
                Button { showPair = true } label: {
                    Text("Pair with Mac").frame(minHeight: 44).contentShape(Rectangle())
                }
                    .font(AdminTheme.text(12, weight: .semibold))
            } else if link.phase != .connected {
                Button { link.connect() } label: {
                    Text("Connect").frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                }
                    .font(AdminTheme.text(12, weight: .semibold))
            }
        }
    }

    private var healthRow: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionLabel("Status")
            HStack(alignment: .top, spacing: 10) {
                statusTile("Relay", link.health?.listening == true || link.phase == .connected ? "Listening" : (link.isPaired ? "Paired, not connected" : "Not paired"),
                           chip: (link.health?.listening == true || link.phase == .connected) ? .passed : .held)
                statusTile("Bind", link.health?.bind ?? "Local and private addresses only", chip: .info)
            }
            HStack(alignment: .top, spacing: 10) {
                let phone = link.health?.phoneBuild ?? updatesPhoneLine
                statusTile("Phone install", phone, chip: phone.contains("not installed") ? .held : .info)
                statusTile("Fingerprint", link.fingerprint ?? "—", chip: .info)
            }
        }
    }

    private var updatesPhoneLine: String {
        "This Admin build · confirm items below before anything goes public"
    }

    private func statusTile(_ title: String, _ value: String, chip: AdminChipKind) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title.uppercased())
                .font(AdminTheme.mono(9, weight: .semibold))
                .tracking(0.8)
                .foregroundStyle(AdminTheme.dim)
            Text(value)
                .font(title == "Fingerprint" || title == "Phone install" ? AdminTheme.mono(12) : AdminTheme.text(13))
                .foregroundStyle(AdminTheme.fg)
                .fixedSize(horizontal: false, vertical: true)
            if chip != .info { AdminChip(kind: chip) }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(Rectangle().stroke(AdminTheme.line.opacity(0.25), lineWidth: 0.5))
    }

    private var publicUpdatesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionLabel("Confirm for the public app")
            Text("Every finished public-app update waits here. Nothing moves to the public app until you confirm that item with Face ID. Then your Mac installs that build on this iPhone over your own connection.")
                .font(AdminTheme.text(12))
                .foregroundStyle(AdminTheme.muted)
            let pending = sortedUpdates.filter { $0.state == "awaiting-confirm" }
            let pushed = sortedUpdates.filter { $0.state != "awaiting-confirm" && push.status(for: $0.id) != nil }
                .sorted { (push.status(for: $0.id)?.updatedAt ?? .distantPast) > (push.status(for: $1.id)?.updatedAt ?? .distantPast) }
            let rest = sortedUpdates.filter { $0.state != "awaiting-confirm" && push.status(for: $0.id) == nil }
            if pending.isEmpty {
                Text("Nothing waiting for Face ID.")
                    .font(AdminTheme.text(12))
                    .foregroundStyle(AdminTheme.muted)
            } else {
                ForEach(pending) { item in
                    NavigationLink(value: item) {
                        row(title: item.title, detail: "Public build \(item.publicBuild)", state: "preview-ready")
                    }
                    .buttonStyle(.plain)
                }
            }
            ForEach(pushed) { item in
                NavigationLink(value: item) {
                    VStack(alignment: .leading, spacing: 0) {
                        row(title: item.title, detail: "Public build \(item.publicBuild)", state: item.state)
                        if let st = push.status(for: item.id) {
                            PublicPushLine(status: st)
                                .padding(.bottom, 10)
                                .transition(.opacity)
                        }
                    }
                }
                .buttonStyle(.plain)
            }
            if !rest.isEmpty {
                DisclosureGroup {
                    ForEach(rest) { item in
                        NavigationLink(value: item) {
                            row(title: item.title, detail: "Public build \(item.publicBuild)", state: item.state)
                        }
                        .buttonStyle(.plain)
                    }
                } label: {
                    Text("Already reviewed (\(rest.count))")
                        .font(AdminTheme.text(13, weight: .semibold))
                        .foregroundStyle(AdminTheme.muted)
                }
                .tint(AdminTheme.muted)
            }
        }
    }

    private var queueSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                sectionLabel("Tonight's queue")
                Spacer()
                Button("Run tonight") { link.runTonight() }
                    .font(AdminTheme.text(12, weight: .semibold))
                    .disabled(!link.isPaired)
            }
            let q = link.queue
            if q.isEmpty && link.previews.isEmpty {
                Text("No steps queued for tonight. Add a change or a goal below.")
                    .font(AdminTheme.text(13))
                    .foregroundStyle(AdminTheme.dim)
            }
            ForEach(q) { e in
                if let p = link.preview(for: e.id) {
                    NavigationLink(value: p) {
                        row(title: e.text, detail: e.goalId.map { "Goal \($0)" } ?? e.id, state: e.state)
                    }
                    .buttonStyle(.plain)
                } else {
                    row(title: e.text, detail: e.id, state: e.state)
                }
            }
            ForEach(link.previews.filter { p in !q.contains(where: { $0.id == p.id }) }, id: \.id) { p in
                NavigationLink(value: p) {
                    row(title: p.summary, detail: p.id, state: p.held ? "held" : "preview-ready")
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var goalsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionLabel("Goals")
            if link.goals.isEmpty {
                Text("A goal — for example, get Inly Hub ready for the App Store — is broken into steps for tonight's run.")
                    .font(AdminTheme.text(13))
                    .foregroundStyle(AdminTheme.dim)
            }
            ForEach(link.goals) { g in
                NavigationLink(value: g) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(g.text)
                            .font(AdminTheme.text(14, weight: .medium))
                            .foregroundStyle(AdminTheme.fg)
                        HStack(spacing: 6) {
                            let done = g.items.filter { $0.state == "done" }.count
                            let held = g.items.filter { $0.state == "held" || $0.state == "blocked" }.count
                            let next = g.items.filter { $0.state == "next" || $0.state == "running" }.count
                            Text("\(done) done")
                                .font(AdminTheme.mono(11))
                                .foregroundStyle(AdminTheme.muted)
                            Text("\(held) held")
                                .font(AdminTheme.mono(11))
                                .foregroundStyle(held > 0 ? AdminTheme.lineHot : AdminTheme.muted)
                            Text("\(next) next")
                                .font(AdminTheme.mono(11))
                                .foregroundStyle(AdminTheme.muted)
                            Text("budget \(g.stepBudget)/night")
                                .font(AdminTheme.mono(11))
                                .foregroundStyle(AdminTheme.dim)
                        }
                        if let r = g.blockedReason, !r.isEmpty {
                            AdminChip(kind: .held, text: "Stopped · asking you")
                        }
                    }
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var lastRunSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            sectionLabel("Last run")
            Text(link.health?.lastRun ?? "No overnight run yet.")
                .font(AdminTheme.mono(12))
                .foregroundStyle(AdminTheme.muted)
        }
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionLabel("New item")
            Picker("Kind", selection: $asGoal) {
                Text("Change").tag(false)
                Text("Goal").tag(true)
            }
            .pickerStyle(.segmented)
            TextField(asGoal ? "Describe a goal…" : "Describe a change…", text: $draft, axis: .vertical)
                .lineLimit(2...5)
                .font(AdminTheme.text(15))
                .padding(10)
                .overlay(Rectangle().stroke(AdminTheme.line.opacity(0.35), lineWidth: 0.6))
            Toggle("Add to tonight's queue", isOn: $addToTonight)
                .font(AdminTheme.text(13))
                .tint(AdminTheme.line)
                .disabled(asGoal) // goals always queue for tonight
            Button {
                let t = draft.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !t.isEmpty else { return }
                if asGoal || GoalPlannerHint.isGoal(t) {
                    link.sendGoal(t)
                } else if addToTonight {
                    link.enqueue(t)
                } else {
                    link.send(request: t)
                }
                draft = ""
            } label: {
                Text(asGoal ? "Queue goal" : (addToTonight ? "Add to tonight" : "Send now"))
                    .font(AdminTheme.text(15, weight: .semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 11)
            }
            .buttonStyle(.borderedProminent)
            .tint(AdminTheme.line)
            .disabled(!link.isPaired || draft.trimmingCharacters(in: .whitespaces).isEmpty)
        }
    }

    private func row(title: String, detail: String, state: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(AdminTheme.text(14, weight: .medium))
                    .foregroundStyle(AdminTheme.fg)
                    .lineLimit(3)
                Text(detail)
                    .font(AdminTheme.mono(10))
                    .foregroundStyle(AdminTheme.dim)
            }
            Spacer(minLength: 8)
            AdminChip(kind: AdminStateChip.kind(state), text: state == "awaiting-confirm" || state == "preview-ready" ? nil : AdminStateChip.kind(state).label)
        }
        .padding(.vertical, 8)
        .overlay(alignment: .bottom) { Rectangle().fill(AdminTheme.line.opacity(0.18)).frame(height: 0.5) }
    }

    // MARK: destinations

    private func review(preview p: Preview) -> some View {
        let shots: [(name: String, image: UIImage)] = p.screenshots.compactMap { s in
            guard let img = UIImage(data: s.jpeg) else { return nil }
            return (s.name, img)
        }
        let state = p.held ? "held" : (link.states[p.id]?.state ?? "preview-ready")
        let family = p.goalId.map { "goal:\($0)" } ?? "queue-preview"
        return AdminReviewView(
            title: "Review",
            headline: AdminCheckInHeadline.forPreview(p, state: state),
            needsRy: AdminCheckInHeadline.needsRy(preview: p, state: state),
            summary: p.summary,
            state: state,
            holdReason: p.holdReason,
            architecture: p.architecture,
            screenshotPairs: shots,
            buildPassed: p.buildPassed,
            evalPassed: p.evalPassed,
            smokePassed: p.smokePassed,
            launchEvalPassed: p.launchEvalPassed,
            uiTestsPassed: p.uiTestsPassed,
            testsLine: p.evalSummary,
            buildNumber: link.states[p.id]?.buildNumber.map { "build \($0)" },
            canApprove: !p.held && (link.states[p.id]?.state ?? "preview-ready") == "preview-ready" && !link.decided.contains(p.id),
            approveLabel: "Approve",
            onReject: {
                CheckInTracker.shared.record(id: p.id, kind: "queue-preview", family: family, action: .rejected)
                rejectId = p.id
            },
            onApprove: {
                CheckInTracker.shared.record(id: p.id, kind: "queue-preview", family: family, action: .approved)
                link.decide(p.id, approve: true)
            }
        )
        .onAppear { CheckInTracker.shared.record(id: p.id, kind: "queue-preview", family: family, action: .opened) }
        .onDisappear { CheckInTracker.shared.markIgnoredIfNoAction(id: p.id, kind: "queue-preview", family: family) }
    }

    /// Review screenshots shipped inside Admin for a public-update item (queue only; nothing is fetched).
    static func bundledShots(_ item: PublicUpdateItem) -> [(name: String, image: UIImage)] {
        (item.screenshots ?? []).compactMap { file in
            let base = (file as NSString).deletingPathExtension, ext = (file as NSString).pathExtension
            guard let url = Bundle.main.url(forResource: base, withExtension: ext.isEmpty ? "jpg" : ext),
                  let img = UIImage(contentsOfFile: url.path) else { return nil }
            let label = base.replacingOccurrences(of: "review-bigpush-", with: "").split(separator: "-").dropFirst().joined(separator: " ")
            return (label, img)
        }
    }

    private func publicReview(_ item: PublicUpdateItem) -> some View {
        AdminReviewView(
            title: item.title,
            headline: item.headline,
            needsRy: item.needsRy,
            summary: item.summary,
            state: item.state == "awaiting-confirm" ? "preview-ready" : item.state,
            holdReason: item.holdReason,
            architecture: item.architecture,
            screenshotPairs: Self.bundledShots(item),
            testsLine: item.testsLine,
            buildNumber: "public \(item.publicBuild)",
            canApprove: item.state == "awaiting-confirm",
            approveLabel: "Confirm for public",
            onReject: {
                CheckInTracker.shared.record(id: item.id, kind: "public-update", family: item.trackingFamily, action: .rejected)
                rejectUpdateId = item.id
            },
            onApprove: {
                CheckInTracker.shared.record(id: item.id, kind: "public-update", family: item.trackingFamily, action: .approved)
                updates.confirm(item.id)
                // Ry's flow: this Face ID confirm is what pushes the build. One signed confirm for this one item.
                if let c = push.confirmSigned(itemId: item.id, publicBuild: item.publicBuild) { link.pushToPublic(c) }
            },
            approveNote: "Face ID confirms this item only. Your Mac then installs public build \(item.publicBuild) on this iPhone over your own connection. Nothing is uploaded to TestFlight or the App Store.",
            footer: AnyView(PublicPushPanel(item: item) { c in link.pushToPublic(c) })
        )
        .onAppear { CheckInTracker.shared.record(id: item.id, kind: "public-update", family: item.trackingFamily, action: .opened) }
        .onDisappear { CheckInTracker.shared.markIgnoredIfNoAction(id: item.id, kind: "public-update", family: item.trackingFamily) }
    }

    private func goalDetail(_ goal: Goal) -> some View {
        let live = link.goals.first(where: { $0.id == goal.id }) ?? goal
        return ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                AdminHeadlineCard(headline: AdminCheckInHeadline.forGoal(live), needsAttention: AdminCheckInHeadline.needsRy(live), detailsTitle: "Goal") {
                    VStack(alignment: .leading, spacing: 16) {
                        HStack(spacing: 8) {
                            let done = live.items.filter { $0.state == "done" }.count
                            let held = live.items.filter { $0.state == "held" || $0.state == "blocked" }.count
                            let next = live.items.filter { $0.state == "next" || $0.state == "running" }.count
                            Text("\(done) done · \(held) held · \(next) next")
                                .font(AdminTheme.mono(12))
                                .foregroundStyle(AdminTheme.muted)
                            Text("budget \(live.stepBudget)/night")
                                .font(AdminTheme.mono(12))
                                .foregroundStyle(AdminTheme.dim)
                        }
                        if let r = live.blockedReason, !r.isEmpty {
                            Text(r)
                                .font(AdminTheme.text(13))
                                .foregroundStyle(AdminTheme.lineHot)
                        }
                        VStack(alignment: .leading, spacing: 6) {
                            sectionLabel("Definition of done")
                            Text(live.definitionOfDone)
                                .font(AdminTheme.text(14))
                                .foregroundStyle(AdminTheme.fg)
                            Button("Edit") {
                                doneDraft = live.definitionOfDone
                                budgetDraft = String(live.stepBudget)
                                editingGoal = live
                            }
                            .font(AdminTheme.text(13, weight: .semibold))
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 8) {
                    sectionLabel("Steps")
                    ForEach(live.items) { step in
                        if let p = link.preview(for: step.id) {
                            NavigationLink(value: p) {
                                row(title: step.text, detail: step.holdReason ?? step.id, state: step.state)
                            }
                            .buttonStyle(.plain)
                        } else {
                            row(title: step.text, detail: step.holdReason ?? step.id, state: step.state)
                        }
                    }
                }
            }
            .padding(16)
        }
        .onAppear { CheckInTracker.shared.record(id: live.id, kind: "goal", family: "goal", action: .opened) }
        .onDisappear { CheckInTracker.shared.markIgnoredIfNoAction(id: live.id, kind: "goal", family: "goal") }
        .background(AdminTheme.bg.ignoresSafeArea().overlay(AdminCrossField(intense: 0.07)))
        .navigationTitle("Goal")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func goalEditSheet(_ g: Goal) -> some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                Text("Definition of done")
                    .font(AdminTheme.text(13, weight: .semibold))
                    .foregroundStyle(AdminTheme.muted)
                TextEditor(text: $doneDraft)
                    .font(AdminTheme.text(15))
                    .scrollContentBackground(.hidden)
                    .frame(minHeight: 120)
                    .overlay(Rectangle().stroke(AdminTheme.line.opacity(0.35), lineWidth: 0.6))
                Text("Steps per night")
                    .font(AdminTheme.text(13, weight: .semibold))
                    .foregroundStyle(AdminTheme.muted)
                TextField("3", text: $budgetDraft)
                    .keyboardType(.numberPad)
                    .font(AdminTheme.mono(16))
                    .padding(8)
                    .overlay(Rectangle().stroke(AdminTheme.line.opacity(0.35), lineWidth: 0.6))
                Spacer()
            }
            .padding(16)
            .background(AdminTheme.bg)
            .navigationTitle("Edit goal")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        var next = g
                        next.definitionOfDone = doneDraft
                        next.stepBudget = Int(budgetDraft) ?? g.stepBudget
                        link.editGoal(next)
                        editingGoal = nil
                    }
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { editingGoal = nil }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .hubSheetChrome()
    }

    private var pairSheet: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                Text("Inly SI Mind server address (host or host:port). Default port is 8710. Nothing is hardcoded.")
                    .font(AdminTheme.text(14))
                    .foregroundStyle(AdminTheme.muted)
                TextField("mind.example.com:8710", text: $serverAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .font(AdminTheme.mono(14))
                    .padding(12)
                    .overlay(Rectangle().stroke(AdminTheme.line.opacity(0.4), lineWidth: 0.6))
                    .onAppear { if serverAddress.isEmpty { serverAddress = AdminRelaySettings.display } }
                Text("On Inly SI Mind, run:")
                    .font(AdminTheme.text(14))
                    .foregroundStyle(AdminTheme.muted)
                Text("python -m inly_admin_relay pair")
                    .font(AdminTheme.mono(14))
                    .foregroundStyle(AdminTheme.fg)
                Text("Type the 6-digit code it shows. It works once and expires after 5 minutes.")
                    .font(AdminTheme.text(14))
                    .foregroundStyle(AdminTheme.muted)
                TextField("000000", text: $code)
                    .keyboardType(.numberPad)
                    .textContentType(.oneTimeCode)
                    .font(AdminTheme.mono(30, weight: .medium))
                    .padding(12)
                    .overlay(Rectangle().stroke(AdminTheme.line.opacity(0.4), lineWidth: 0.6))
                Button {
                    if let parsed = AdminRelaySettings.parse(serverAddress) {
                        AdminRelaySettings.save(host: parsed.host, port: parsed.port)
                        serverAddress = AdminRelaySettings.display
                        link.pair(code: code); code = ""; showPair = false
                    }
                } label: {
                    Text("Pair").frame(maxWidth: .infinity).padding(.vertical, 10)
                }
                .buttonStyle(.borderedProminent)
                .tint(AdminTheme.line)
                .disabled(code.filter(\.isNumber).count != 6 || AdminRelaySettings.parse(serverAddress) == nil)
                Spacer()
            }
            .padding(20)
            .background(AdminTheme.bg)
            .navigationTitle("Pair with Inly SI Mind")
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium, .large])
        .hubSheetChrome()
    }

    private var phaseText: String {
        switch link.phase {
        case .idle:
            if !AdminRelaySettings.isConfigured { return "Set the Inly SI Mind server address to connect." }
            return link.isPaired ? "Paired · \(link.fingerprint ?? "")" : "Not paired with Inly SI Mind"
        case .searching: return "Connecting to Inly SI Mind…"
        case .connecting: return "Connecting to Inly SI Mind…"
        case .pairing(let n): return "Pairing… \(n)/6"
        case .connected: return "Connected · encrypted · \(link.fingerprint ?? "")"
        case .failed(let s): return s
        }
    }

    private var sortedUpdates: [PublicUpdateItem] {
        let tracker = CheckInTracker.shared
        func rank(_ item: PublicUpdateItem) -> (Int, Double, String) {
            let stateRank: Int
            switch item.state {
            case "awaiting-confirm": stateRank = 0
            case "held": stateRank = 1
            default: stateRank = 2
            }
            let sink = tracker.priority(family: item.trackingFamily, kind: "public-update")
            return (stateRank, sink, item.title)
        }
        return updates.items.sorted { a, b in
            let ra = rank(a), rb = rank(b)
            if ra.0 != rb.0 { return ra.0 < rb.0 }
            if ra.1 != rb.1 { return ra.1 < rb.1 }
            return ra.2 < rb.2
        }
    }

    private func sectionLabel(_ s: String) -> some View {
        Text(s.uppercased())
            .font(AdminTheme.text(11, weight: .semibold))
            .tracking(1.2)
            .foregroundStyle(AdminTheme.lineHot)
    }
}

private extension AdminLink.Phase {
    var isFailed: Bool {
        if case .failed = self { return true }
        return false
    }
}

/// Tiny client-side hint so the composer can treat a long outcome as a goal
/// even if the Mac planner isn't in this target. The Mac still does the real split.
enum GoalPlannerHint {
    static func isGoal(_ text: String) -> Bool {
        let l = text.lowercased()
        if l.hasPrefix("goal:") || l.hasPrefix("goal ") { return true }
        if l.contains("app store ready") || l.contains("feel like") { return true }
        return false
    }
}

/// Entry chip, shown only in Inly Admin.
struct AdminPipelineEntry: View {
    @State private var shown = AdminPipelineEntry.openAtLaunch
    var body: some View {
        Button { shown = true } label: {
            Text("ADMIN")
                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                .tracking(1.2)
                .foregroundStyle(Color(red: 0.953, green: 0.953, blue: 0.953).opacity(0.9))
                .padding(.horizontal, 9).padding(.vertical, 5)
                .overlay(Rectangle().stroke(Color(red: 139 / 255, green: 13 / 255, blue: 22 / 255).opacity(0.7), lineWidth: 0.6))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Open Inly SI Admin")
        .fullScreenCover(isPresented: $shown) { AdminPipelineView() }
    }

    /// Ry (6 Dec 2026): open the SI · Admin dashboard at launch, not HomeFeed.
    /// The old DEBUG `-inlyAdminPipe` simulator hook is no longer the gate; the policy is always on.
    private static var openAtLaunch: Bool {
        AdminNavPolicy.launchOpensDashboard
    }
}
