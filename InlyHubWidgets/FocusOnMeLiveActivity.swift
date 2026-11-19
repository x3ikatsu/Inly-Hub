// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Focus on me Live Activity and Dynamic Island. HIG: glanceable, system materials, SF Symbols.
// Only registered in Inly Admin (INLY_ADMIN). The public widget target compiles this file as empty.

import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

#if INLY_ADMIN

struct FocusOnMeLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: FocusOnMeAttributes.self) { context in
            FocusOnMeLockScreenView(context: context)
                .activityBackgroundTint(Color.black.opacity(0.38))
                .activitySystemActionForegroundColor(CalmTheme.crimson)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: "mic.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(CalmTheme.crimson)
                        .symbolRenderingMode(.monochrome)
                        .padding(.leading, 2)
                        .accessibilityHidden(true)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(timerInterval: context.state.startedAt...Date.distantFuture, countsDown: false)
                        .monospacedDigit()
                        .font(.system(size: 15, weight: .medium, design: .default))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.trailing)
                        .minimumScaleFactor(0.7)
                        .frame(maxWidth: 84, alignment: .trailing)
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(spacing: 4) {
                        Text("Focus on me")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.white)
                        Text(context.state.listening ? "Listening" : "Finishing")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(CalmTheme.crimson)
                            .textCase(.uppercase)
                            .tracking(0.8)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    Button(intent: EndFocusOnMeIntent()) {
                        Label("Stop", systemImage: "stop.fill")
                            .font(.system(size: 15, weight: .medium))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.white)
                    .padding(.vertical, 6)
                    .background(CalmTheme.crimson.opacity(0.9), in: Capsule())
                }
            } compactLeading: {
                Image(systemName: "mic.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(CalmTheme.crimson)
                    .symbolRenderingMode(.monochrome)
                    .accessibilityLabel("Focus on me")
            } compactTrailing: {
                Image(systemName: "waveform")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(CalmTheme.crimson)
                    .symbolRenderingMode(.monochrome)
                    .accessibilityLabel("Listening")
            } minimal: {
                Image(systemName: "mic.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(CalmTheme.crimson)
                    .symbolRenderingMode(.monochrome)
                    .accessibilityLabel("Focus on me")
            }
            .keylineTint(CalmTheme.crimson)
        }
    }
}

private struct FocusOnMeLockScreenView: View {
    let context: ActivityViewContext<FocusOnMeAttributes>
    private var state: FocusOnMeAttributes.ContentState { context.state }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: "mic.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(CalmTheme.crimson)
                    .frame(width: 26, height: 26)
                    .background(CalmTheme.crimson.opacity(0.18), in: Circle())
                Text("Focus on me")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                Spacer(minLength: 8)
                FocusStillWave(listening: state.listening)
                Button(intent: EndFocusOnMeIntent()) {
                    Image(systemName: "stop.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.85))
                        .frame(width: 28, height: 28)
                        .background(.white.opacity(0.12), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Stop")
            }
            Text(state.listening ? "Listening on this iPhone" : "Finishing")
                .font(.system(size: 17, weight: .regular))
                .foregroundStyle(.white.opacity(0.92))
                .lineLimit(1)
            HStack {
                Text(timerInterval: state.startedAt...Date.distantFuture, countsDown: false)
                    .monospacedDigit()
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.white.opacity(0.6))
                Spacer()
                Text("Inly SI")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.white.opacity(0.6))
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 16)
    }
}

/// Still waveform (Live Activities don't animate continuously).
private struct FocusStillWave: View {
    var listening: Bool
    var body: some View {
        HStack(spacing: 2.5) {
            ForEach(0..<7, id: \.self) { i in
                let h: [CGFloat] = [0.35, 0.6, 0.9, 1.0, 0.75, 0.5, 0.3]
                Capsule()
                    .fill(CalmTheme.crimson.opacity(listening ? 0.95 : 0.45))
                    .frame(width: 2.5, height: 4 + 12 * h[i] * (listening ? 1 : 0.55))
            }
        }
        .frame(height: 18)
        .accessibilityHidden(true)
    }
}

#endif
