// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// "What Inly SI knows": one screen to see everything InlySICore holds, what each feature may share, exactly what a
// feature's model would be given, and to delete any of it. Admin look: black field, thin glowing red line.

#if !INLY_ADMIN
#error("InlyAdmin/ code is admin-only: it must be built by the InlyAdmin target with INLY_ADMIN defined.")
#endif

import SwiftUI
import InlySICore

@MainActor
@Observable
final class InlySIKnowsModel {
    var snap: CoreSnapshot
    var previewFeature: CoreFeature = .chat
    var preview: CoreContext

    init() {
        let core = InlySICoreRuntime.shared
        snap = core.knows()
        preview = core.context(for: .chat)
    }

    func reload() {
        let core = InlySICoreRuntime.shared
        snap = core.knows()
        preview = core.context(for: previewFeature)
    }

    func refreshFromFeatures() {
        InlySICoreRuntime.harvest(force: true)
        reload()
    }

    func setShared(_ d: CoreDomain, _ on: Bool) { var p = snap.permissions; p.setShared(d, on); InlySICoreRuntime.shared.permissions = p; reload() }
    func setBridge(_ a: CoreDomain, _ b: CoreDomain, _ on: Bool) { var p = snap.permissions; p.setBridge(a, b, on); InlySICoreRuntime.shared.permissions = p; reload() }
    func setPaused(_ on: Bool) { var p = snap.permissions; p.paused = on; InlySICoreRuntime.shared.permissions = p; reload() }
    func setSync(_ on: Bool) { var p = snap.permissions; p.syncFacts = on; InlySICoreRuntime.shared.permissions = p; reload() }
    func setFeature(_ f: CoreFeature, learning on: Bool) {
        var p = snap.permissions
        if on { p.featureOff.remove(f) } else { p.featureOff.insert(f) }
        InlySICoreRuntime.shared.permissions = p
        reload()
    }

    func forgetFact(_ id: UUID) { InlySICoreRuntime.shared.forgetFact(id); reload() }
    func forgetEvent(_ id: UUID) { InlySICoreRuntime.shared.forgetEvent(id); reload() }
    func forget(feature: CoreFeature) { InlySICoreRuntime.shared.forget(feature: feature); reload() }
    func eraseAll() { InlySICoreRuntime.shared.eraseAll(); reload() }
    func tidy() { _ = try? InlySICoreRuntime.shared.tidy(); reload() }
    func restore() { _ = try? InlySICoreRuntime.shared.restoreLastTidy(); reload() }

    var headline: String {
        let features = Set(snap.facts.map(\.source.feature)).union(snap.eventCounts.keys.filter { $0 != .core }).count
        if snap.facts.isEmpty && snap.totalEvents == 0 {
            return "Inly SI doesn't know anything yet. As you use Inly, what each part learns lands here, on this iPhone."
        }
        return "Inly SI knows \(snap.facts.count) thing\(snap.facts.count == 1 ? "" : "s") and has noted \(snap.totalEvents) moment\(snap.totalEvents == 1 ? "" : "s") from \(features) part\(features == 1 ? "" : "s") of Inly. All of it stays on this iPhone."
    }
}

struct WhatInlySIKnowsView: View {
    var onClose: () -> Void
    @State private var model = InlySIKnowsModel()
    @State private var confirmErase = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                header
                factsSection
                momentsSection
                sharingSection
                featuresSection
                previewSection
                careSection
            }
            .padding(16)
            .padding(.bottom, 30)
        }
        .background(AdminTheme.bg.ignoresSafeArea())
        .background(AdminCrossField(intense: 0.1).ignoresSafeArea())
        .scrollIndicators(.hidden)
        .preferredColorScheme(.dark)
        .onAppear { model.refreshFromFeatures() }
        .confirmationDialog("Erase everything Inly SI Core knows?", isPresented: $confirmErase, titleVisibility: .visible) {
            Button("Erase", role: .destructive) { model.eraseAll() }
        } message: {
            Text("This clears the core on this iPhone. Your chats, notes and journal stay in their own places.")
        }
        .accessibilityIdentifier("admin.whatInlySIKnows")
    }

    // MARK: sections

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                label("WHAT INLY SI KNOWS")
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark").font(.system(size: 14, weight: .semibold)).foregroundStyle(AdminTheme.fg)
                        .frame(width: 32, height: 32).background(Circle().stroke(AdminTheme.line.opacity(0.7), lineWidth: 0.6))
                }
                .accessibilityLabel("Close")
            }
            Text(model.headline)
                .font(AdminTheme.text(17, weight: .semibold))
                .foregroundStyle(AdminTheme.fg)
                .fixedSize(horizontal: false, vertical: true)
            Text("Encrypted on this iPhone · \(ByteCountFormatter.string(fromByteCount: Int64(model.snap.bytes), countStyle: .file)) · not in backups · nothing sent anywhere")
                .font(AdminTheme.mono(11))
                .foregroundStyle(AdminTheme.muted)
            redRule
        }
    }

    private var factsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            label("WHAT IT BELIEVES")
            if model.snap.facts.isEmpty {
                quiet("Nothing yet.")
            }
            ForEach(groupedFacts, id: \.0) { domain, facts in
                VStack(alignment: .leading, spacing: 8) {
                    Text(domain.label + (domain.sensitive ? " · private by default" : ""))
                        .font(AdminTheme.text(12, weight: .semibold))
                        .foregroundStyle(AdminTheme.muted)
                    ForEach(facts) { f in
                        HStack(alignment: .top, spacing: 10) {
                            confidenceMark(f.confidence)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(f.text).font(AdminTheme.text(14)).foregroundStyle(AdminTheme.fg)
                                    .fixedSize(horizontal: false, vertical: true)
                                Text("from \(InlySICoreText.sourceName(f.source.feature)) · \(f.confidenceWord) · \(Int((f.confidence * 100).rounded()))%" + (f.userConfirmed ? " · you confirmed" : "") + (f.expiresAt != nil ? " · ends \(Self.day(f.expiresAt!))" : ""))
                                    .font(AdminTheme.mono(10.5))
                                    .foregroundStyle(AdminTheme.dim)
                            }
                            Spacer(minLength: 6)
                            forgetButton { model.forgetFact(f.id) }
                        }
                    }
                }
            }
        }
    }

    private var momentsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            label("RECENT MOMENTS")
            let shown = model.snap.recentEvents.filter { $0.summary != nil }.prefix(10)
            if shown.isEmpty { quiet("Nothing yet.") }
            ForEach(Array(shown)) { e in
                HStack(alignment: .top, spacing: 10) {
                    Text(Self.time(e.at)).font(AdminTheme.mono(10.5)).foregroundStyle(AdminTheme.dim).frame(width: 64, alignment: .leading)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(e.summary ?? "").font(AdminTheme.text(13.5)).foregroundStyle(AdminTheme.fg)
                        Text(InlySICoreText.sourceName(e.feature)).font(AdminTheme.mono(10.5)).foregroundStyle(AdminTheme.dim)
                    }
                    Spacer(minLength: 6)
                    forgetButton { model.forgetEvent(e.id) }
                }
            }
        }
    }

    private var sharingSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            label("WHAT PARTS OF INLY MAY SHARE")
            quiet("Each part always sees what it learned itself. These choose what flows between them.")
            ForEach(CoreDomain.allCases, id: \.self) { d in
                toggleRow(d.label, on: model.snap.permissions.isShared(d)) { model.setShared(d, $0) }
            }
            redRule
            toggleRow("Let Bloodbook and RR choices inform your wellbeing picture", on: model.snap.permissions.bridges.contains(CorePermissions.bridge(.story, .wellbeing))) {
                model.setBridge(.story, .wellbeing, $0)
            }
            toggleRow("Let wellbeing shape Bloodbook and RR", on: model.snap.permissions.bridges.contains(CorePermissions.bridge(.wellbeing, .story))) {
                model.setBridge(.wellbeing, .story, $0)
            }
            toggleRow("Copy confirmed notes to my paired devices", on: model.snap.permissions.syncFacts) { model.setSync($0) }
            toggleRow("Pause learning", on: model.snap.permissions.paused) { model.setPaused($0) }
        }
    }

    private var featuresSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            label("HOW THE PARTS CONNECT")
            let caps = model.snap.capabilities.filter { $0.feature != .core }
            let wired = caps.filter { $0.wiring != .pending }.count
            quiet("\(wired) of \(caps.count) parts feed the core today. The rest are declared and plug in as they land.")
            ForEach(caps) { c in
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Circle().fill(c.wiring == .wired ? AdminTheme.lineHot : c.wiring == .partial ? AdminTheme.line : AdminTheme.dim)
                            .frame(width: 6, height: 6)
                            .shadow(color: AdminTheme.lineHot.opacity(c.wiring == .wired ? 0.8 : 0), radius: 4)
                        Text(c.title).font(AdminTheme.text(13.5, weight: .medium)).foregroundStyle(AdminTheme.fg)
                        Spacer()
                        Text("\(model.snap.eventCounts[c.feature] ?? 0)").font(AdminTheme.mono(11)).foregroundStyle(AdminTheme.muted)
                    }
                    Text(flowLine(c)).font(AdminTheme.mono(10.5)).foregroundStyle(AdminTheme.dim)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 14) {
                        Button(model.snap.permissions.featureOff.contains(c.feature) ? "Let it learn" : "Stop learning from this") {
                            model.setFeature(c.feature, learning: model.snap.permissions.featureOff.contains(c.feature))
                        }
                        Button("Forget all from this") { model.forget(feature: c.feature) }
                    }
                    .font(AdminTheme.text(11.5, weight: .semibold))
                    .buttonStyle(.plain)
                    .foregroundStyle(AdminTheme.lineHot)
                }
                .padding(.vertical, 4)
            }
        }
    }

    private var previewSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            label("WHAT A PART WOULD BE TOLD")
            Picker("Part", selection: Binding(get: { model.previewFeature }, set: { model.previewFeature = $0; model.reload() })) {
                ForEach([CoreFeature.chat, .livePicture, .forYou, .shapedAnswers, .livingWorlds, .bloodbook, .focusOnMe], id: \.self) { f in
                    Text(InlySICoreText.sourceName(f)).tag(f)
                }
            }
            .pickerStyle(.menu)
            .tint(AdminTheme.lineHot)
            if model.preview.lines.isEmpty { quiet("Nothing would be shared with this part right now.") }
            ForEach(model.preview.lines, id: \.self) { l in
                Text("• \(l.text)  ·  \(InlySICoreText.sourceName(l.source))")
                    .font(AdminTheme.text(12.5)).foregroundStyle(AdminTheme.fg)
                    .fixedSize(horizontal: false, vertical: true)
            }
            let held = model.preview.withheld.filter { $0.key != "notDeclared" }.values.reduce(0, +)
            if held > 0 {
                Text("\(held) held back by your sharing choices.").font(AdminTheme.mono(10.5)).foregroundStyle(AdminTheme.muted)
            }
        }
    }

    private var careSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            label("CARE")
            if let t = model.snap.lastTidy { quiet(t.line) } else { quiet("Tidies once a day: past dates go, unconfirmed things fade, repeats merge. Reversible.") }
            HStack(spacing: 16) {
                Button("Tidy now") { model.tidy() }
                Button("Undo last tidy") { model.restore() }
                Button("Erase everything") { confirmErase = true }
            }
            .font(AdminTheme.text(13, weight: .semibold))
            .buttonStyle(.plain)
            .foregroundStyle(AdminTheme.lineHot)
            Text("Inly SI \(InlySIVersion) · Schema v\(InlySICoreSchema.version) · API \(InlySICoreSchema.api) · \(model.snap.protection)")
                .font(AdminTheme.mono(10)).foregroundStyle(AdminTheme.dim)
        }
    }

    // MARK: pieces

    private var groupedFacts: [(CoreDomain, [CoreFact])] {
        Dictionary(grouping: model.snap.facts, by: \.domain).map { ($0.key, $0.value) }.sorted { $0.0.rawValue < $1.0.rawValue }
    }

    private func flowLine(_ c: CoreCapability) -> String {
        let gives = Set(c.produces.map(\.domain)).sorted().map(\.label)
        let reads = c.consumes.map(\.label)
        var s = "gives: " + (gives.isEmpty ? "—" : gives.joined(separator: ", "))
        s += "  ·  reads: " + (reads.isEmpty ? "only its own" : reads.joined(separator: ", "))
        return s + "  ·  " + c.wiring.rawValue
    }

    private func label(_ t: String) -> some View {
        Text(t).font(AdminTheme.text(11, weight: .semibold)).tracking(1.2).foregroundStyle(AdminTheme.lineHot)
    }

    private func quiet(_ t: String) -> some View {
        Text(t).font(AdminTheme.text(12.5)).foregroundStyle(AdminTheme.muted).fixedSize(horizontal: false, vertical: true)
    }

    private var redRule: some View {
        Rectangle().fill(AdminTheme.line).frame(height: 0.6).shadow(color: AdminTheme.lineHot.opacity(0.7), radius: 3)
    }

    private func confidenceMark(_ c: Double) -> some View {
        Capsule().fill(AdminTheme.lineHot.opacity(0.25 + 0.75 * c)).frame(width: 2, height: 30)
            .shadow(color: AdminTheme.lineHot.opacity(c), radius: 3)
    }

    private func forgetButton(_ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: "trash").font(.system(size: 12)).foregroundStyle(AdminTheme.muted)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Forget")
    }

    private func toggleRow(_ title: String, on: Bool, set: @escaping (Bool) -> Void) -> some View {
        Toggle(isOn: Binding(get: { on }, set: set)) {
            Text(title).font(AdminTheme.text(13.5)).foregroundStyle(AdminTheme.fg)
        }
        .tint(AdminTheme.line)
    }

    private static func time(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US")
        f.timeZone = TimeZone(identifier: "America/New_York")
        f.dateFormat = Calendar.current.isDateInToday(d) ? "h:mm a" : "MMM d"
        return f.string(from: d)
    }

    private static func day(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US")
        f.dateFormat = "MMM d"
        return f.string(from: d)
    }
}

/// Dashboard entry: one line about the core and the way into "What Inly SI knows".
struct InlySICoreEntry: View {
    var goals: [Goal] = []
    var queue: [QueueEntry] = []
    @State private var open = false
    @State private var openBrains = false
    @State private var openWhosAsking = false
    @State private var openScorecard = false
    @State private var openWellbeing = false
    @State private var openBlindTest = false
    @State private var line = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("INLY SI CORE")
                .font(AdminTheme.text(11, weight: .semibold))
                .tracking(1.2)
                .foregroundStyle(AdminTheme.lineHot)
            Text(line).font(AdminTheme.text(13)).foregroundStyle(AdminTheme.fg).fixedSize(horizontal: false, vertical: true)
            // Blind test (Ry, 19 Nov 2026: "I should be able to do this myself in Inly Admin"): first and full width.
            Button { openBlindTest = true } label: {
                Text("Ask Inly SI (blind test)").font(AdminTheme.text(14, weight: .semibold))
                    .frame(maxWidth: .infinity).padding(.vertical, 9)
            }
            .buttonStyle(.plain)
            .foregroundStyle(AdminTheme.fg)
            .background(Capsule().stroke(AdminTheme.lineHot, lineWidth: 0.8))
            .accessibilityIdentifier("admin.blindTest.open")
            HStack(spacing: 18) {
                Button { open = true } label: {
                    Text("What Inly SI knows").font(AdminTheme.text(13, weight: .semibold))
                }
                .buttonStyle(.plain)
                .foregroundStyle(AdminTheme.lineHot)
                // Three brains (Ry, 18 Nov 2026): Inly SI's draft, Core's two votes, and what went out.
                Button { openBrains = true } label: {
                    Text("Three brains").font(AdminTheme.text(13, weight: .semibold))
                }
                .buttonStyle(.plain)
                .foregroundStyle(AdminTheme.lineHot)
                .accessibilityIdentifier("admin.threeBrains.open")
                // Who's asking (Ry, 18 Nov 2026): Brain B's requester checks and the encrypted decision log, read-only.
                Button { openWhosAsking = true } label: {
                    Text("Who's asking").font(AdminTheme.text(13, weight: .semibold))
                }
                .buttonStyle(.plain)
                .foregroundStyle(AdminTheme.lineHot)
                .accessibilityIdentifier("admin.whosAsking.open")
            }
            // Second row so the first never wraps on a small phone.
            HStack(spacing: 18) {
                // Inly SI's scorecard as a student (Ry, 18 Nov 2026), from the Mac over the relay.
                Button { openScorecard = true } label: {
                    Text("Scorecard").font(AdminTheme.text(13, weight: .semibold))
                }
                .buttonStyle(.plain)
                .foregroundStyle(AdminTheme.lineHot)
                .accessibilityIdentifier("admin.scorecard.open")
                // Private behaviour check (Ry, 18 Nov 2026). Admin-only; never shown to Inly SI.
                Button { openWellbeing = true } label: {
                    Text("Behaviour check").font(AdminTheme.text(13, weight: .semibold))
                }
                .buttonStyle(.plain)
                .foregroundStyle(AdminTheme.lineHot)
                .accessibilityIdentifier("admin.wellbeing.open")
            }
        }
        .accessibilityIdentifier("admin.inlySICore")
        .onAppear {
            InlySICoreRuntime.install()
            InlySICoreRuntime.goals = goals
            InlySICoreRuntime.queue = queue
            InlySICoreRuntime.harvest()
            refreshLine()
            #if DEBUG && targetEnvironment(simulator)
            if UserDefaults.standard.bool(forKey: "inlyAdminOpenCore") { open = true }
            if UserDefaults.standard.bool(forKey: "inlyAdminOpenThreeBrains") { openBrains = true }
            if UserDefaults.standard.bool(forKey: "inlyAdminOpenWhosAsking") { openWhosAsking = true }
            if UserDefaults.standard.bool(forKey: "inlyAdminOpenScorecard") { openScorecard = true }
            if UserDefaults.standard.bool(forKey: "inlyAdminOpenWellbeing") { openWellbeing = true }
            if UserDefaults.standard.bool(forKey: "inlyAdminOpenBlindTest") { openBlindTest = true }
            #endif
        }
        .onChange(of: goals) { _, g in InlySICoreRuntime.goals = g }
        .onChange(of: queue) { _, q in InlySICoreRuntime.queue = q }
        .fullScreenCover(isPresented: $open, onDismiss: refreshLine) {
            WhatInlySIKnowsView { open = false }
        }
        .fullScreenCover(isPresented: $openBrains) {
            ThreeBrainsView { openBrains = false }
        }
        .fullScreenCover(isPresented: $openWhosAsking) {
            WhosAskingView { openWhosAsking = false }
        }
        .fullScreenCover(isPresented: $openScorecard) {
            InlySIScorecardView { openScorecard = false }
        }
        .fullScreenCover(isPresented: $openWellbeing) {
            InlySIBehaviourCheckView { openWellbeing = false }
        }
        .fullScreenCover(isPresented: $openBlindTest) {
            BlindTestView { openBlindTest = false }
        }
    }

    private func refreshLine() {
        let s = InlySICoreRuntime.shared.knows(recent: 0)
        let wired = s.capabilities.filter { $0.feature != .core && $0.wiring != .pending }.count
        line = "One shared memory on this iPhone: \(s.facts.count) things known, \(s.totalEvents) moments, \(wired) parts connected."
    }
}
