// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Inly SI scorecard (Ry, 18 Nov 2026: "send it to Inly Admin also", "it needs a 86% average to pass, always, no
// excuses", "i need to see when it fails too ... you need to explain it's mistakes", certification t731u).
// Read-only, fetched from the Mac over the authenticated relay link. Nothing here is sample data: with no cases
// it says so. Admin look: black field, thin red line.

#if !INLY_ADMIN
#error("InlyAdmin/ code is admin-only: it must be built by the InlyAdmin target with INLY_ADMIN defined.")
#endif

import SwiftUI

struct InlySIScorecardView: View {
    var onClose: () -> Void
    @State private var store = InlySITeachingStore.shared

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                header
                if let b = store.teaching {
                    everyday(b)
                    certification(b)
                    failures(b)
                    allCases(b)
                    lessons(b)
                } else {
                    empty(store.waitingTeaching ? "Asking your Mac…" : "Nothing from your Mac yet. Open Inly Admin while it's linked to your Mac, then pull to refresh.")
                }
                Text("Everyday checks pass only at an average of 86% or more, with no rounding, no dropped cases, and a 0 when Inly SI can't answer. Certification needs 3 of 4 exams passed at 90% or more, and 90% or more across the passed exams. Every quiz is blind: Inly SI answers before it sees the fix.")
                    .font(AdminTheme.text(12.5)).foregroundStyle(AdminTheme.muted).fixedSize(horizontal: false, vertical: true)
            }
            .padding(16).padding(.bottom, 30)
        }
        .refreshable { store.askTeaching() }
        .background(AdminTheme.bg.ignoresSafeArea())
        .background(AdminCrossField(intense: 0.1).ignoresSafeArea())
        .scrollIndicators(.hidden)
        .preferredColorScheme(.dark)
        .accessibilityIdentifier("admin.scorecard")
        .onAppear { store.askTeaching() }
    }

    private var header: some View {
        HStack {
            Text("INLY SI SCORECARD · MAC – INLY ADMIN NETWORK").font(AdminTheme.text(11, weight: .semibold)).tracking(1.2).foregroundStyle(AdminTheme.lineHot)
            Spacer()
            Button(action: onClose) {
                Image(systemName: "xmark").font(.system(size: 14, weight: .semibold)).foregroundStyle(AdminTheme.fg)
                    .frame(width: 32, height: 32).background(Circle().stroke(AdminTheme.line.opacity(0.7), lineWidth: 0.6))
            }
            .accessibilityLabel("Close").accessibilityIdentifier("admin.scorecard.close")
        }
    }

    private func card<C: View>(@ViewBuilder _ c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 8, content: c)
            .frame(maxWidth: .infinity, alignment: .leading).padding(14)
            .background(RoundedRectangle(cornerRadius: 12).stroke(AdminTheme.line.opacity(0.7), lineWidth: 0.6))
    }

    private func label(_ s: String) -> some View {
        Text(s).font(AdminTheme.text(11, weight: .semibold)).tracking(1.2).foregroundStyle(AdminTheme.muted)
    }

    private func empty(_ s: String) -> some View {
        card { Text(s).font(AdminTheme.text(13)).foregroundStyle(AdminTheme.muted).fixedSize(horizontal: false, vertical: true) }
            .accessibilityIdentifier("admin.scorecard.empty")
    }

    private func everyday(_ b: TeachingBundle) -> some View {
        let r = TeachingRules.everyday(b.cases)
        let contaminated = b.cases.filter { $0.contaminated == true }.count
        let blind = b.cases.filter { $0.blind == true && $0.contaminated != true }.count
        return card {
            label("EVERYDAY · PASS MARK 86%")
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(r.verdict.rawValue).font(AdminTheme.mono(34, weight: .bold))
                    .foregroundStyle(r.verdict == .pass ? AdminTheme.lineCore : AdminTheme.lineHot)
                    .accessibilityIdentifier("admin.scorecard.verdict")
                Text(r.average == nil ? "No scored cases yet" : "average \(TeachingRules.percent(r.average))")
                    .font(AdminTheme.mono(15)).foregroundStyle(AdminTheme.fg)
                    .accessibilityIdentifier("admin.scorecard.average")
            }
            Text("\(b.cases.count) cases · \(r.scored) scored · \(blind) blind · \(contaminated) contaminated (listed, not scored)")
                .font(AdminTheme.text(12.5)).foregroundStyle(AdminTheme.muted)
        }
    }

    private func certification(_ b: TeachingBundle) -> some View {
        let c = TeachingRules.certification(b.exam_results)
        return card {
            label("CERTIFICATION · 3 OF 4 EXAMS AT 90%")
            if c.taken == 0 {
                Text("Not certified. No exams taken yet.").font(AdminTheme.text(13)).foregroundStyle(AdminTheme.fg)
            } else {
                Text(c.certified ? "CERTIFIED" : "NOT CERTIFIED").font(AdminTheme.mono(18, weight: .bold))
                    .foregroundStyle(c.certified ? AdminTheme.lineCore : AdminTheme.lineHot)
                Text("\(c.passed) of \(TeachingRules.examsTotal) passed · overall across passed \(TeachingRules.percent(c.overallPassed))")
                    .font(AdminTheme.text(12.5)).foregroundStyle(AdminTheme.muted)
                ForEach(c.latest, id: \.exam_id) { e in
                    HStack {
                        Text(e.title ?? e.exam_id).font(AdminTheme.text(13)).foregroundStyle(AdminTheme.fg)
                        Spacer()
                        Text("\(TeachingRules.percent(e.score)) \(e.score >= TeachingRules.quizThreshold ? "pass" : "fail")")
                            .font(AdminTheme.mono(12)).foregroundStyle(e.score >= TeachingRules.quizThreshold ? AdminTheme.fg : AdminTheme.lineHot)
                    }
                }
            }
        }
        .accessibilityIdentifier("admin.scorecard.certification")
    }

    private func failures(_ b: TeachingBundle) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            label("FAILURES")
            if b.failures.isEmpty {
                Text("No failed cases.").font(AdminTheme.text(13)).foregroundStyle(AdminTheme.muted)
            }
            ForEach(b.failures) { c in
                card {
                    Text("\(c.case_id ?? "case") · \(TeachingRules.percent(c.value))").font(AdminTheme.mono(12)).foregroundStyle(AdminTheme.lineHot)
                    row("Inly SI said", c.student_blind_answer)
                    row("Why it went wrong (Inly SI)", c.student_self_explanation)
                    row("The mistake, explained", c.mistake_explanation ?? c.problem)
                    row("Lesson", c.lesson.map { "\($0) (\(c.lesson_status ?? "proposed"))" })
                    row("Retest", c.retest_passed.map { $0 ? "passed" : "failed" } ?? "not yet")
                }
            }
        }
        .accessibilityIdentifier("admin.scorecard.failures")
    }

    private func allCases(_ b: TeachingBundle) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            label("ALL CASES")
            if b.cases.isEmpty { Text("No cases logged yet.").font(AdminTheme.text(13)).foregroundStyle(AdminTheme.muted) }
            ForEach(b.cases) { c in
                HStack {
                    Text(c.case_id ?? "case").font(AdminTheme.mono(12)).foregroundStyle(AdminTheme.fg)
                    Spacer()
                    Text(c.contaminated == true ? "contaminated" : (c.blind == true ? "blind" : "not blind"))
                        .font(AdminTheme.text(12)).foregroundStyle(AdminTheme.muted)
                    Text(TeachingRules.percent(c.value)).font(AdminTheme.mono(12)).foregroundStyle(AdminTheme.fg)
                }
            }
        }
    }

    private func lessons(_ b: TeachingBundle) -> some View {
        let l = b.lessonCounts
        return card {
            label("LESSONS")
            Text("\(l.accepted) accepted · \(l.rejected) rejected · \(l.proposed) waiting for Ry").font(AdminTheme.text(13)).foregroundStyle(AdminTheme.fg)
        }
    }

    @ViewBuilder private func row(_ k: String, _ v: String?) -> some View {
        if let v, !v.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                Text(k).font(AdminTheme.text(11, weight: .semibold)).foregroundStyle(AdminTheme.muted)
                Text(v).font(AdminTheme.text(13)).foregroundStyle(AdminTheme.fg).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
