// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Rigorous test run Live Activity: lock screen + Dynamic Island. Dense on purpose (Ry: "a lot more informative,
// no matter how cluttered"). Admin only (INLY_ADMIN); the public widget target compiles this file as empty.

import ActivityKit
import SwiftUI
import WidgetKit

#if INLY_ADMIN

private enum RunLook {
    static let red = Color(red: 0.86, green: 0.08, blue: 0.16)
    static let green = Color(red: 0.32, green: 0.80, blue: 0.48)
    static let amber = Color(red: 0.95, green: 0.70, blue: 0.25)
    static let muted = Color.white.opacity(0.62)
}

struct TestRunLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: TestRunAttributes.self) { context in
            TestRunLockScreenView(attributes: context.attributes, state: context.state)
                .activityBackgroundTint(InlySurface.nearSolidDark)
                .activitySystemActionForegroundColor(RunLook.red)
        } dynamicIsland: { context in
            let s = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(s.phase).font(.system(.headline, design: .monospaced)).foregroundStyle(RunLook.red)
                        Text("\(s.classesDone)/\(s.classesTotal)").font(.caption2.monospacedDigit()).foregroundStyle(RunLook.muted)
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    VStack(alignment: .trailing, spacing: 2) {
                        if s.ended { Text("Done").font(.headline) }
                        else { Text(timerInterval: Date()...max(Date(), s.finishAt), countsDown: true).font(.headline.monospacedDigit()).multilineTextAlignment(.trailing) }
                        Text(s.ended ? "finished" : "est. \(s.finishText)").font(.caption2).foregroundStyle(RunLook.muted)
                    }
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(s.phaseTitle).font(.caption).lineLimit(1)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 4) {
                        ProgressView(value: s.progress).tint(RunLook.red)
                        HStack(spacing: 10) {
                            Label("\(s.pass)", systemImage: "checkmark.circle.fill").foregroundStyle(RunLook.green)
                            Label("\(s.fail)", systemImage: "xmark.circle.fill").foregroundStyle(RunLook.red)
                            Label("\(s.pending)", systemImage: "clock").foregroundStyle(RunLook.amber)
                            Spacer()
                            Text(s.memFreePct >= 0 ? "mem \(s.memFreePct)%" : "mem –").foregroundStyle(RunLook.muted)
                            Text(String(format: "disk %.1f GB", s.diskFreeGB)).foregroundStyle(RunLook.muted)
                        }
                        .font(.caption2.monospacedDigit())
                        if !s.current.isEmpty { Text("Now: \(s.current)").font(.caption2).lineLimit(1).foregroundStyle(RunLook.muted) }
                        if !s.lastFailure.isEmpty { Text("Last fail: \(s.lastFailure)").font(.caption2).lineLimit(1).foregroundStyle(RunLook.red) }
                    }
                }
            } compactLeading: {
                Text(s.phase).font(.caption.monospaced().weight(.semibold)).foregroundStyle(RunLook.red)
            } compactTrailing: {
                if s.ended { Text("\(s.pass)✓ \(s.fail)✗").font(.caption2.monospacedDigit()) }
                else { Text(timerInterval: Date()...max(Date(), s.finishAt), countsDown: true).font(.caption2.monospacedDigit()).frame(maxWidth: 44) }
            } minimal: {
                Text(s.fail > 0 ? "\(s.fail)" : s.phase).font(.caption2.monospaced()).foregroundStyle(RunLook.red)
            }
            .keylineTint(RunLook.red)
        }
    }
}

struct TestRunLockScreenView: View {
    var attributes: TestRunAttributes
    var state: TestRunAttributes.ContentState

    var body: some View {
        let s = state
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text("INLY ADMIN · \(attributes.job.uppercased())").font(.caption2.monospaced().weight(.semibold)).foregroundStyle(RunLook.red)
                Spacer()
                Text("run \(attributes.runId)").font(.caption2.monospaced()).foregroundStyle(RunLook.muted)
            }
            HStack(alignment: .firstTextBaseline) {
                Text("\(s.phase) · \(s.phaseTitle)").font(.headline).lineLimit(1)
                Spacer()
                if s.ended {
                    Text("Finished").font(.headline)
                } else {
                    Text(timerInterval: Date()...max(Date(), s.finishAt), countsDown: true)
                        .font(.headline.monospacedDigit()).multilineTextAlignment(.trailing).frame(maxWidth: 90, alignment: .trailing)
                }
            }
            ProgressView(value: s.progress) {
                EmptyView()
            } currentValueLabel: {
                Text("\(s.classesDone) of \(s.classesTotal) classes · \(Int(s.progress * 100))%")
            }
            .tint(RunLook.red).font(.caption2.monospacedDigit())
            HStack(spacing: 12) {
                Label("\(s.pass) pass", systemImage: "checkmark.circle.fill").foregroundStyle(RunLook.green)
                Label("\(s.fail) fail", systemImage: "xmark.circle.fill").foregroundStyle(RunLook.red)
                Label("\(s.pending) pending", systemImage: "clock").foregroundStyle(RunLook.amber)
            }
            .font(.caption.monospacedDigit())
            HStack {
                Text(s.ended ? "Ended \(s.finishText)" : "Estimate: done \(s.finishText) (\(s.finishRange))")
                Spacer()
                Text(s.memFreePct >= 0 ? "mem \(s.memFreePct)% free" : "mem –")
                Text(String(format: "· %.1f GB disk", s.diskFreeGB))
            }
            .font(.caption2.monospacedDigit()).foregroundStyle(RunLook.muted)
            if !s.current.isEmpty && !s.ended {
                Text("Now: \(s.current)").font(.caption2).lineLimit(1).foregroundStyle(.white.opacity(0.85))
            }
            if !s.lastFailure.isEmpty {
                Text("Last fail: \(s.lastFailure)").font(.caption2).lineLimit(1).foregroundStyle(RunLook.red)
            }
        }
        .padding(14)
        .foregroundStyle(.white)
    }
}

#endif
