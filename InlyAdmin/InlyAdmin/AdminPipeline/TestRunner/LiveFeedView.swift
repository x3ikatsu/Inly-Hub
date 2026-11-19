// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// admin-inlysi-test-runner. Live feed: a rigorous run streaming from the Mac over the paired same-subnet relay.
// Current phase and test, each step as it happens, the latest simulator frame, a running tally, elapsed and
// remaining time against the ~90-minute plan, failures highlighted the moment they land, Inly SI narrating.
// With no live run it falls back to the latest saved report. Local only.

#if !INLY_ADMIN
#error("InlyAdmin/ code is admin-only: it must be built by the InlyAdmin target with INLY_ADMIN defined.")
#endif

import SwiftUI

struct LiveFeedView: View {
    @State private var store = TestRunnerStore.shared
    @State private var flash = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        if store.isLive || !store.feed.isEmpty { live(proxy) } else { fallback }
                    }
                    .padding(16)
                }
            }
        }
        .background(AdminTheme.bg.ignoresSafeArea())
        .navigationTitle(store.isLive ? "Live run" : "Live feed")
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityElement(children: .contain) // keep the ids inside reachable
        .accessibilityIdentifier("tests.live.screen")
        .onAppear {
            #if DEBUG && targetEnvironment(simulator)
            store.startSimulatorTail()
            #endif
        }
        .onDisappear {
            #if DEBUG && targetEnvironment(simulator)
            store.stopSimulatorTail()
            #endif
        }
        .onChange(of: store.liveTally.failedSteps) { _, _ in
            guard !reduceMotion else { return }
            withAnimation(.easeOut(duration: 0.2)) { flash = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { withAnimation(.easeOut(duration: 0.6)) { flash = false } }
        }
    }

    @ViewBuilder private func live(_ proxy: ScrollViewProxy) -> some View {
        let t = store.liveTally
        let elapsed = store.elapsed, planned = store.plannedSeconds
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Circle().fill(store.isLive ? AdminTheme.lineHot : AdminTheme.dim).frame(width: 8, height: 8)
                    .shadow(color: AdminTheme.lineHot.opacity(store.isLive ? 0.8 : 0), radius: 4)
                Text(store.isLive ? "LIVE · run \(store.liveRunId ?? "")" : "LAST RUN · \(store.liveRunId ?? "")")
                    .font(AdminTheme.mono(11, weight: .semibold)).foregroundStyle(AdminTheme.fg)
                Spacer()
            }
            Text(store.currentPhase.map { "\($0) · \(RigorousPlan.title($0))" } ?? "Getting ready")
                .font(AdminTheme.text(17, weight: .semibold)).foregroundStyle(AdminTheme.fg)
                .accessibilityIdentifier("tests.live.phase")
            if let cur = store.currentTest {
                Text("Now: " + TestRunnerStore.pretty(cur)).font(AdminTheme.text(14)).foregroundStyle(AdminTheme.muted)
            }
            if let st = store.status, st.runId == store.liveRunId || store.liveRunId == nil {
                RunETACard(status: st)
            } else {
                ProgressView(value: min(elapsed, planned), total: max(planned, 1)).tint(AdminTheme.lineHot)
                Text("\(Self.mmss(elapsed)) elapsed · about \(Self.mmss(max(planned - elapsed, 0))) left of \(Int(planned / 60)) min (plan, not an estimate yet)")
                    .font(AdminTheme.mono(10)).foregroundStyle(AdminTheme.muted)
            }
            HStack(spacing: 8) {
                AdminChip(kind: .confirmed, text: "\(t.pass) pass")
                AdminChip(kind: t.fail > 0 ? .failed : .info, text: "\(t.fail) fail")
                AdminChip(kind: .awaiting, text: "\(t.pending) pending")
                AdminChip(kind: .info, text: "\(t.steps) steps")
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("tests.live.tally")
        }
        .padding(12)
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(flash ? AdminTheme.lineHot : AdminTheme.line.opacity(0.5), lineWidth: flash ? 2 : 0.6))

        if let d = store.liveFrame, let img = UIImage(data: d) {
            Image(uiImage: img).resizable().scaledToFit().frame(maxHeight: 360).frame(maxWidth: .infinity)
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(AdminTheme.line.opacity(0.6), lineWidth: 0.6))
                .accessibilityLabel("Latest simulator frame")
                .accessibilityIdentifier("tests.live.frame")
        }

        if let lastStep = store.feed.last(where: { $0.type == "step" }) {
            VStack(alignment: .leading, spacing: 4) {
                Text("\(lastStep["action"].uppercased()) · \(lastStep["target"])").font(AdminTheme.mono(11, weight: .semibold))
                    .foregroundStyle(lastStep["ok"] == "1" ? AdminTheme.fg : AdminTheme.lineHot)
                if !lastStep["expected"].isEmpty { Text("Expected: \(lastStep["expected"])").font(AdminTheme.text(12)).foregroundStyle(AdminTheme.muted) }
                Text("Actual: \(lastStep["actual"])").font(AdminTheme.text(12)).foregroundStyle(lastStep["ok"] == "1" ? AdminTheme.muted : AdminTheme.lineHot)
            }
            .accessibilityElement(children: .combine)
        }

        let fails = store.feed.filter { $0.type == "failure" || ($0.type == "test-end" && $0["status"] == "fail") }
        if !fails.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text("FAILURES SO FAR").font(AdminTheme.mono(10, weight: .semibold)).foregroundStyle(AdminTheme.lineHot)
                ForEach(fails.suffix(12)) { e in
                    Text("\(TestRunnerStore.pretty(e["test"])): \(e["reason"])").font(AdminTheme.text(12)).foregroundStyle(AdminTheme.fg)
                }
            }
            .padding(10).overlay(RoundedRectangle(cornerRadius: 6).stroke(AdminTheme.lineHot.opacity(0.6), lineWidth: 0.8))
        }

        VStack(alignment: .leading, spacing: 8) {
            Text("INLY SI, AS IT HAPPENS").font(AdminTheme.mono(10, weight: .semibold)).tracking(1.2).foregroundStyle(AdminTheme.muted)
            ForEach(store.feed.suffix(80).reversed()) { e in
                let bad = e.type == "failure" || (e.type == "step" && e["ok"] == "0") || (e.type == "test-end" && e["status"] == "fail")
                HStack(alignment: .top, spacing: 8) {
                    Text(e.at.formatted(date: .omitted, time: .standard)).font(AdminTheme.mono(9)).foregroundStyle(AdminTheme.dim).frame(width: 62, alignment: .leading)
                    Text(store.narrate(e)).font(AdminTheme.text(12)).foregroundStyle(bad ? AdminTheme.lineHot : (e.type == "phase" ? AdminTheme.fg : AdminTheme.muted))
                }
                .accessibilityElement(children: .combine)
            }
        }
        .accessibilityIdentifier("tests.live.narration")
    }

    @ViewBuilder private var fallback: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("No run is going right now.").font(AdminTheme.text(17, weight: .semibold)).foregroundStyle(AdminTheme.fg)
            Text("When a run starts on your Mac, it streams here over your local network. Here's the latest saved one.")
                .font(AdminTheme.text(13)).foregroundStyle(AdminTheme.muted)
            if let r = store.report {
                let t = r.tally
                Text("Run \(r.runId): \(t.pass) passed, \(t.fail) failed, \(t.pending) pending.").font(AdminTheme.text(14)).foregroundStyle(AdminTheme.fg)
                ForEach(r.tests.filter { $0.status == "fail" }.prefix(10)) { f in
                    Text("\(f.shortName): \(f.failure?.plain ?? "failed")").font(AdminTheme.text(12)).foregroundStyle(AdminTheme.lineHot)
                }
                SourceTag(info: store.provenance(nil, report: r))
            } else {
                Text("No saved run on this iPhone yet.").font(AdminTheme.text(13)).foregroundStyle(AdminTheme.dim)
            }
        }
        .accessibilityIdentifier("tests.live.fallback")
    }

    static func mmss(_ s: TimeInterval) -> String { String(format: "%d:%02d", Int(s) / 60, Int(s) % 60) }
}
