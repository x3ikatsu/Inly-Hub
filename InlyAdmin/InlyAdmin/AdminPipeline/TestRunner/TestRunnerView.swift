// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// admin-inlysi-test-runner. Inly SI · Admin › Tests: the latest rigorous run per review item, every test's
// step-by-step trace (action, target, expected vs actual, screenshot, timing, logs, Inly SI prompts and answers,
// memory, network), searchable and filterable, plus the live feed. On this iPhone only.

#if !INLY_ADMIN
#error("InlyAdmin/ code is admin-only: it must be built by the InlyAdmin target with INLY_ADMIN defined.")
#endif

import SwiftUI

/// Dashboard card. Shows the headline of the latest run and opens the Tests screen.
struct TestRunnerSection: View {
    @State private var store = TestRunnerStore.shared
    @State private var open = TestRunnerSection.openAtLaunch

    var body: some View {
        Button { open = true } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("TESTS").font(AdminTheme.mono(10, weight: .semibold)).tracking(1.2).foregroundStyle(AdminTheme.muted)
                    Spacer()
                    if store.isLive { AdminChip(kind: .running, text: "Live") }
                }
                Text(headline).font(AdminTheme.text(15, weight: .medium)).foregroundStyle(AdminTheme.fg)
                    .multilineTextAlignment(.leading)
                if let r = store.report {
                    let t = r.tally
                    Text("\(t.pass) passed · \(t.fail) failed · \(t.pending) pending · run \(r.runId)")
                        .font(AdminTheme.mono(11)).foregroundStyle(t.fail > 0 ? AdminTheme.lineHot : AdminTheme.muted)
                }
                Rectangle().fill(AdminTheme.line).frame(height: 0.6).shadow(color: AdminTheme.lineHot.opacity(0.6), radius: 3)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("tests.entry")
        .accessibilityHint("Opens every test's results and the live feed")
        // Keeps the run's Live Activity and finish notification current while Inly Admin is open.
        .onAppear { TestRunLiveController.shared.start() }
        .fullScreenCover(isPresented: $open) { TestRunnerView() }
    }

    private var headline: String {
        if store.isLive { return "A full run is going now. Watch it live." }
        guard let r = store.report else { return "No rigorous run saved on this iPhone yet. The live feed shows one as it runs on your Mac." }
        let t = r.tally
        return t.fail == 0 ? "The last full run passed everything it checked. \(t.pending) item\(t.pending == 1 ? " is" : "s are") still pending."
                           : "The last full run found \(t.fail) failing test\(t.fail == 1 ? "" : "s"). They need a look before the push."
    }

    private static var openAtLaunch: Bool {
        #if DEBUG && targetEnvironment(simulator)
        UserDefaults.standard.bool(forKey: "inlyAdminTests")
        #else
        false
        #endif
    }
}

struct TestRunnerView: View {
    @State private var store = TestRunnerStore.shared
    @State private var query = ""
    @State private var status = "all"
    @State private var phase = "all"
    @State private var item = "all"
    @State private var showLive = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    liveBanner
                    if let st = store.status { RunETACard(status: st) }
                    if let r = store.report {
                        header(r)
                        itemsSection(r)
                        filters(r)
                        testsSection(r)
                        limits(r)
                    } else {
                        Text("No saved run yet. Start one on your Mac with TESTING/run-rigorous.sh; it streams here over your local network and is saved when it ends.")
                            .font(AdminTheme.text(14)).foregroundStyle(AdminTheme.muted)
                    }
                }
                .padding(16)
            }
            .background(AdminTheme.bg.ignoresSafeArea())
            .navigationTitle("Tests")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(AdminTheme.bg, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search steps, items, answers")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Done") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showLive = true } label: { Label("Live feed", systemImage: "dot.radiowaves.left.and.right") }
                        .accessibilityIdentifier("tests.live")
                }
            }
            .navigationDestination(for: RigorousTest.self) { t in
                TestDetailView(test: t)
            }
            .navigationDestination(isPresented: $showLive) { LiveFeedView() }
        }
        .preferredColorScheme(.dark)
        .accessibilityElement(children: .contain) // keep the ids inside reachable
        .accessibilityIdentifier("tests.screen")
        .onAppear {
            TestRunLiveController.shared.start()
            #if DEBUG && targetEnvironment(simulator)
            store.loadFromMacIfSimulator()
            store.refreshStatusFromMac()
            #endif
        }
    }

    @ViewBuilder private var liveBanner: some View {
        if store.isLive {
            Button { showLive = true } label: {
                HStack {
                    Circle().fill(AdminTheme.lineHot).frame(width: 7, height: 7)
                    Text("Live: \(store.currentPhase.map { RigorousPlan.title($0) } ?? "starting")").font(AdminTheme.text(14, weight: .medium))
                    Spacer()
                    Image(systemName: "chevron.right").foregroundStyle(AdminTheme.muted)
                }.foregroundStyle(AdminTheme.fg)
            }.buttonStyle(.plain)
        }
    }

    private func header(_ r: RigorousReport) -> some View {
        let t = r.tally
        return VStack(alignment: .leading, spacing: 8) {
            Text(t.fail == 0 ? "Inly SI: everything I could check passed." : "Inly SI: \(t.fail) test\(t.fail == 1 ? "" : "s") failed. Each one shows the exact step and why.")
                .font(AdminTheme.text(17, weight: .semibold)).foregroundStyle(AdminTheme.fg)
            Text("Run \(r.runId) · \(Int((r.duration ?? 0) / 60)) of about \(r.plannedMinutes ?? 90) min · simulator only")
                .font(AdminTheme.mono(11)).foregroundStyle(AdminTheme.muted)
            HStack(spacing: 8) {
                AdminChip(kind: .confirmed, text: "\(t.pass) pass")
                AdminChip(kind: t.fail > 0 ? .failed : .info, text: "\(t.fail) fail")
                AdminChip(kind: .awaiting, text: "\(t.pending) pending")
                if t.other > 0 { AdminChip(kind: .info, text: "\(t.other) other") }
            }
            SourceTag(info: store.provenance(nil, report: r))
        }
    }

    private func itemsSection(_ r: RigorousReport) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("BY REVIEW ITEM").font(AdminTheme.mono(10, weight: .semibold)).tracking(1.2).foregroundStyle(AdminTheme.muted)
            ForEach(r.items ?? []) { i in
                Button { item = (item == i.id ? "all" : i.id) } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(i.id).font(AdminTheme.mono(12, weight: .semibold)).foregroundStyle(AdminTheme.fg)
                            Spacer()
                            AdminChip(kind: chip(i.status), text: i.status)
                        }
                        Text(store.itemSentence(i, report: r)).font(AdminTheme.text(13)).foregroundStyle(i.status == "fail" ? AdminTheme.lineHot : AdminTheme.muted)
                            .multilineTextAlignment(.leading)
                    }
                    .padding(.vertical, 6)
                    .overlay(alignment: .leading) { if item == i.id { Rectangle().fill(AdminTheme.lineHot).frame(width: 2).offset(x: -10) } }
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("tests.item.\(i.id)")
            }
        }
    }

    private func filters(_ r: RigorousReport) -> some View {
        let phases = ["all"] + Array(Set(r.tests.map(\.phase))).sorted()
        let items = ["all"] + (r.items ?? []).map(\.id)
        return HStack(spacing: 8) {
            Menu { Picker("Result", selection: $status) { ForEach(["all", "fail", "pass", "pending", "skipped", "measured", "not-measured"], id: \.self) { Text($0).tag($0) } } }
                label: { filterLabel("Result", status) }.accessibilityIdentifier("tests.filter.status")
            Menu { Picker("Phase", selection: $phase) { ForEach(phases, id: \.self) { Text($0 == "all" ? "all" : "\($0) \(RigorousPlan.title($0))").tag($0) } } }
                label: { filterLabel("Phase", phase) }.accessibilityIdentifier("tests.filter.phase")
            Menu { Picker("Item", selection: $item) { ForEach(items, id: \.self) { Text($0).tag($0) } } }
                label: { filterLabel("Item", item) }.accessibilityIdentifier("tests.filter.item")
        }
    }

    private func filterLabel(_ name: String, _ v: String) -> some View {
        Text("\(name): \(v)").font(AdminTheme.mono(11)).foregroundStyle(v == "all" ? AdminTheme.muted : AdminTheme.fg)
            .padding(.horizontal, 8).padding(.vertical, 5)
            .overlay(Capsule().stroke(AdminTheme.line.opacity(0.7), lineWidth: 0.6))
    }

    private func filtered(_ r: RigorousReport) -> [RigorousTest] {
        let q = query.lowercased().trimmingCharacters(in: .whitespaces)
        return r.tests.filter { t in
            (status == "all" || t.status == status) && (phase == "all" || t.phase == phase)
                && (item == "all" || (t.items ?? []).contains(item)) && (q.isEmpty || t.haystack.contains(q))
        }
        .sorted { ($0.status == "fail" ? 0 : 1, $0.phase, $0.name) < ($1.status == "fail" ? 0 : 1, $1.phase, $1.name) }
    }

    private func testsSection(_ r: RigorousReport) -> some View {
        let list = filtered(r)
        return VStack(alignment: .leading, spacing: 4) {
            Text("TESTS · \(list.count)").font(AdminTheme.mono(10, weight: .semibold)).tracking(1.2).foregroundStyle(AdminTheme.muted)
            ForEach(list) { t in
                NavigationLink(value: t) {
                    HStack(alignment: .top, spacing: 10) {
                        Circle().fill(dot(t.status)).frame(width: 7, height: 7).padding(.top, 6)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(t.shortName).font(AdminTheme.text(14, weight: .medium)).foregroundStyle(AdminTheme.fg).multilineTextAlignment(.leading)
                            Text("\(t.phase) · \(t.steps?.count ?? 0) steps · \(String(format: "%.1f", t.seconds)) s\((t.items ?? []).isEmpty ? "" : " · " + (t.items ?? []).joined(separator: ", "))")
                                .font(AdminTheme.mono(10)).foregroundStyle(AdminTheme.muted).multilineTextAlignment(.leading)
                            if let f = t.failure?.plain { Text(f).font(AdminTheme.text(12)).foregroundStyle(AdminTheme.lineHot).lineLimit(3).multilineTextAlignment(.leading) }
                        }
                        Spacer()
                        rowThumb(t)
                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(AdminTheme.dim)
                    }
                    .padding(.vertical, 8)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("tests.row.\(t.id)")
            }
        }
    }

    /// The screenshot next to each test: the failure screen when it failed, otherwise its last step.
    @ViewBuilder
    private func rowThumb(_ t: RigorousTest) -> some View {
        let path = t.failure?.shot ?? t.steps?.last(where: { $0.shot != nil })?.shot
        if let img = store.image(path) {
            Image(uiImage: img)
                .resizable().scaledToFill()
                .frame(width: 40, height: 80)
                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .stroke(t.status == "fail" ? AdminTheme.lineHot : AdminTheme.line.opacity(0.6), lineWidth: 0.6))
                .accessibilityLabel(t.status == "fail" ? "Failure screenshot" : "Last step screenshot")
                .accessibilityIdentifier("tests.thumb")
        }
    }

    private func limits(_ r: RigorousReport) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(r.limits ?? [], id: \.self) { Text("· " + $0).font(AdminTheme.text(11)).foregroundStyle(AdminTheme.dim) }
        }
    }

    private func chip(_ s: String) -> AdminChipKind {
        switch s { case "pass": return .confirmed; case "fail": return .failed; case "pending": return .awaiting; default: return .info }
    }
    private func dot(_ s: String) -> Color {
        switch s { case "pass": return AdminTheme.fg.opacity(0.8); case "fail": return AdminTheme.lineHot; case "pending": return AdminTheme.muted; default: return AdminTheme.dim }
    }
}

/// Every step of one test, disgustingly detailed.
struct TestDetailView: View {
    var test: RigorousTest
    @State private var store = TestRunnerStore.shared
    @State private var zoom: String?
    @State private var onlyFailed = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(test.shortName).font(AdminTheme.text(18, weight: .semibold)).foregroundStyle(AdminTheme.fg)
                    Text("\(test.phase) \(RigorousPlan.title(test.phase)) · \(test.app ?? "") · \(String(format: "%.1f", test.seconds)) s · \(test.status.uppercased())")
                        .font(AdminTheme.mono(11)).foregroundStyle(test.status == "fail" ? AdminTheme.lineHot : AdminTheme.muted)
                    if let r = store.report { SourceTag(info: store.provenance(test, report: r)) }
                }
                if let f = test.failure {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Why it failed").font(AdminTheme.mono(10, weight: .semibold)).foregroundStyle(AdminTheme.lineHot)
                        Text(f.plain ?? f.reason ?? "").font(AdminTheme.text(14)).foregroundStyle(AdminTheme.fg)
                        if let file = f.file { Text("\(file):\(f.line ?? 0)").font(AdminTheme.mono(10)).foregroundStyle(AdminTheme.muted) }
                        if let raw = f.reason, raw != f.plain { Text(raw).font(AdminTheme.mono(10)).foregroundStyle(AdminTheme.dim).textSelection(.enabled) }
                        shot(f.shot, label: "Failure screenshot")
                    }
                    .padding(12).overlay(RoundedRectangle(cornerRadius: 6).stroke(AdminTheme.lineHot.opacity(0.7), lineWidth: 0.8))
                }
                readings
                if let conv = test.conversation, !conv.isEmpty { conversation(conv) }
                if let notes = test.notes, !notes.isEmpty {
                    VStack(alignment: .leading, spacing: 4) { ForEach(notes, id: \.self) { Text("· " + $0).font(AdminTheme.text(12)).foregroundStyle(AdminTheme.muted) } }
                }
                Toggle("Only failed steps", isOn: $onlyFailed).font(AdminTheme.text(13)).tint(AdminTheme.lineHot)
                VStack(alignment: .leading, spacing: 12) {
                    Text("STEPS · \(test.steps?.count ?? 0)").font(AdminTheme.mono(10, weight: .semibold)).tracking(1.2).foregroundStyle(AdminTheme.muted)
                    ForEach((test.steps ?? []).filter { !onlyFailed || !$0.ok }) { s in stepRow(s) }
                }
                .accessibilityElement(children: .contain) // keep the ids inside reachable
                .accessibilityIdentifier("tests.trace")
                if let c = test.console, !c.isEmpty {
                    DisclosureGroup("Console and logs (\(c.split(separator: "\n").count) lines)") {
                        Text(c).font(AdminTheme.mono(9)).foregroundStyle(AdminTheme.muted).textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .font(AdminTheme.text(13)).tint(AdminTheme.fg)
                }
            }
            .padding(16)
        }
        .background(AdminTheme.bg.ignoresSafeArea())
        .navigationTitle(test.status == "fail" ? "Failed test" : "Test")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: Binding(get: { zoom.map { ZoomShot(path: $0) } }, set: { zoom = $0?.path })) { z in
            ScrollView([.horizontal, .vertical]) {
                if let img = store.image(z.path) { Image(uiImage: img).resizable().scaledToFit().frame(maxWidth: .infinity) }
            }
            .background(Color.black)
            .presentationDragIndicator(.visible)
        }
    }

    private var readings: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let m = test.metrics {
                Text("Memory peak \(m.peakMB ?? 0) MB · average \(String(format: "%.0f", m.avgMB ?? 0)) MB · CPU peak \(String(format: "%.0f", m.peakCPU ?? 0))% · \(m.samples ?? 0) samples")
                    .font(AdminTheme.mono(10)).foregroundStyle(AdminTheme.muted)
            } else {
                Text("Memory: not sampled during this test").font(AdminTheme.mono(10)).foregroundStyle(AdminTheme.dim)
            }
            if let n = test.network {
                let bad = n.unexpected ?? []
                Text(bad.isEmpty ? "Network: \(n.sockets ?? 0) socket reading(s), none outside this Mac" :
                        "Network: unexpected \(bad.compactMap(\.addr).joined(separator: ", "))")
                    .font(AdminTheme.mono(10)).foregroundStyle(bad.isEmpty ? AdminTheme.muted : AdminTheme.lineHot)
            }
        }
    }

    private func conversation(_ conv: [RigorousTurn]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("INLY SI PROMPTS AND FULL ANSWERS").font(AdminTheme.mono(10, weight: .semibold)).tracking(1.2).foregroundStyle(AdminTheme.muted)
            ForEach(Array(conv.enumerated()), id: \.offset) { _, c in
                VStack(alignment: .leading, spacing: 6) {
                    Text("You: " + c.prompt).font(AdminTheme.text(13, weight: .medium)).foregroundStyle(AdminTheme.fg).textSelection(.enabled)
                    Text("Inly SI: " + (c.response.isEmpty ? "(no answer read)" : c.response)).font(AdminTheme.text(13)).foregroundStyle(AdminTheme.muted).textSelection(.enabled)
                    ForEach(c.checks ?? [], id: \.self) { k in
                        Text("\(k.ok ? "✓" : "✗") \(k.name): \(k.detail)").font(AdminTheme.mono(10)).foregroundStyle(k.ok ? AdminTheme.muted : AdminTheme.lineHot)
                    }
                }
                .padding(10).overlay(RoundedRectangle(cornerRadius: 6).stroke(AdminTheme.line.opacity(0.5), lineWidth: 0.6))
            }
        }
    }

    private func stepRow(_ s: RigorousStep) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text("\(s.i)").font(AdminTheme.mono(10)).foregroundStyle(AdminTheme.dim).frame(width: 22, alignment: .trailing)
            VStack(alignment: .leading, spacing: 4) {
                Text("\(s.action.uppercased()) · \(s.target)").font(AdminTheme.mono(11, weight: .semibold)).foregroundStyle(s.ok ? AdminTheme.fg : AdminTheme.lineHot)
                    .textSelection(.enabled)
                if !s.expected.isEmpty { Text("Expected: \(s.expected)").font(AdminTheme.text(12)).foregroundStyle(AdminTheme.muted) }
                Text("Actual: \(s.actual)").font(AdminTheme.text(12)).foregroundStyle(s.ok ? AdminTheme.muted : AdminTheme.lineHot).textSelection(.enabled)
                Text(String(format: "at +%.2f s · took %.2f s", s.t, s.dur)).font(AdminTheme.mono(9)).foregroundStyle(AdminTheme.dim)
                shot(s.shot, label: "Step \(s.i) screenshot")
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("tests.step.\(s.i)")
    }

    @ViewBuilder private func shot(_ path: String?, label: String) -> some View {
        if let p = path, let img = store.image(p) {
            Button { zoom = p } label: {
                Image(uiImage: img).resizable().scaledToFit().frame(maxHeight: 220)
                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(AdminTheme.line.opacity(0.5), lineWidth: 0.5))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(label)
            .accessibilityHint("Opens the screenshot full size")
        } else if path != nil {
            Text("Screenshot saved on the Mac; it arrives with the next relay sync.").font(AdminTheme.mono(9)).foregroundStyle(AdminTheme.dim)
        }
    }
}

private struct ZoomShot: Identifiable { var path: String; var id: String { path } }
