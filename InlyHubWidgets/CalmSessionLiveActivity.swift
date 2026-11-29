// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Calm Session Live Activity. HIG: glanceable, system materials, SF Symbols, timerInterval (no continuous animation).

import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

struct CalmSessionLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: CalmSessionAttributes.self) { context in
            Group {
                if context.attributes.kind == .weeklyCheckIn {
                    WeeklyCheckInLockScreenView(context: context)
                } else {
                    CalmLockScreenView(context: context)
                        .modifier(BreathingCalmLink(enabled: context.attributes.kind == .breathing))
                }
            }
                // Near-solid dark (Ry, 18 Nov 2026), shared with Inly Admin's card and the tab bar.
                // System actions use the island ink (white in the public app). #690008 on this black is about 1.6:1.
                .activityBackgroundTint(InlySurface.nearSolidDark)
                .activitySystemActionForegroundColor(IslandInk.color)
        } dynamicIsland: { context in
            if context.attributes.kind == .weeklyCheckIn {
                weeklyIsland(context)
            } else {
                calmIsland(context)
            }
        }
    }
}

private func weeklyIsland(_ context: ActivityViewContext<CalmSessionAttributes>) -> DynamicIsland {
    DynamicIsland {
        DynamicIslandExpandedRegion(.leading) {
            InlyAppLogo()
                .frame(width: 28, height: 28)
                .padding(.leading, 2)
        }
        DynamicIslandExpandedRegion(.trailing) {
            Image(systemName: "book.closed")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(CalmTheme.crimson)
                .symbolRenderingMode(.monochrome)
        }
        DynamicIslandExpandedRegion(.center) {
            Text(context.state.line ?? "This week's check-in")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(.white)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
        }
        DynamicIslandExpandedRegion(.bottom) {
            HStack(spacing: 8) {
                Button(intent: OpenWeeklyCheckInIntent()) {
                    Text("Open")
                        .font(.system(size: 15, weight: .medium))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.white)
                .padding(.vertical, 6)
                .background(CalmTheme.crimson.opacity(0.9), in: Capsule())
                Button(intent: DismissWeeklyCheckInIntent()) {
                    Text("Not this week")
                        .font(.system(size: 15, weight: .medium))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.white.opacity(0.9))
                .padding(.vertical, 6)
                .background(.white.opacity(0.12), in: Capsule())
            }
        }
    } compactLeading: {
        InlyAppLogo()
            .frame(width: 20, height: 20)
    } compactTrailing: {
        Image(systemName: "book.closed")
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(CalmTheme.crimson)
            .symbolRenderingMode(.monochrome)
            .accessibilityLabel("Bloodbook")
    } minimal: {
        Image(systemName: "book.closed")
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(CalmTheme.crimson)
            .symbolRenderingMode(.monochrome)
            .accessibilityLabel("Bloodbook")
    }
    .keylineTint(CalmTheme.crimson)
}

private func calmIsland(_ context: ActivityViewContext<CalmSessionAttributes>) -> DynamicIsland {
            let island = DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    InlyAppLogo()
                        .frame(width: 28, height: 28)
                        .padding(.leading, 2)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(timerInterval: context.state.sessionRange, countsDown: true)
                        .monospacedDigit()
                        .font(.system(size: 15, weight: .medium, design: .default))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.trailing)
                        .minimumScaleFactor(0.7)
                        .frame(maxWidth: 84, alignment: .trailing)
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(spacing: 6) {
                        // Phase label. White on the island's black is 21:1 (WCAG AAA). #690008 here was about 1.6:1.
                        Label(context.state.phase.label, systemImage: context.state.phase.symbol)
                            .font(.headline)
                            .foregroundStyle(IslandInk.color)
                            .labelStyle(.titleAndIcon)
                            .textCase(.uppercase)
                            .tracking(0.8)
                            .symbolRenderingMode(.monochrome)
                        ProgressView(timerInterval: context.state.phaseRange, countsDown: false)
                            .tint(IslandInk.color)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    Button(intent: EndCalmSessionIntent()) {
                        Label("End", systemImage: "xmark")
                            .font(.system(size: 15, weight: .medium))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.white)
                    .padding(.vertical, 6)
                    .background(CalmTheme.crimson.opacity(0.9), in: Capsule())
                }
            } compactLeading: {
                InlyAppLogo()
                    .frame(width: 20, height: 20)
            } compactTrailing: {
                Image(systemName: context.state.phase.symbol)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(IslandInk.color)
                    .symbolRenderingMode(.monochrome)
                    .accessibilityLabel(context.state.phase.label)
            } minimal: {
                Image(systemName: context.state.phase.symbol)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(IslandInk.color)
                    .symbolRenderingMode(.monochrome)
                    .accessibilityLabel(context.state.phase.label)
            }
            .keylineTint(CalmTheme.crimson)
    #if !INLY_ADMIN
    // Breathing only. A Bloodbook Live Activity tap must not open Calm. Admin has no inly://calm link.
    if context.attributes.kind == .breathing {
        return island.widgetURL(URL(string: "inly://calm"))
    }
    #endif
    return island
}

/// Text and icons on the Dynamic Island. White clears WCAG AA on black. Admin keeps crimson.
private enum IslandInk {
    static var color: Color {
        #if INLY_ADMIN
        CalmTheme.crimson
        #else
        Color.white
        #endif
    }
}

private struct WeeklyCheckInLockScreenView: View {
    let context: ActivityViewContext<CalmSessionAttributes>

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                InlyAppLogo()
                    .frame(width: 26, height: 26)
                Text("Bloodbook")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                Spacer(minLength: 8)
                Button(intent: DismissWeeklyCheckInIntent()) {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.85))
                        .frame(width: 28, height: 28)
                        .background(.white.opacity(0.12), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Not this week")
            }
            Text(context.state.line ?? "A short check-in for this week. Take a minute when you're ready.")
                .font(.system(size: 17, weight: .regular))
                .foregroundStyle(.white.opacity(0.92))
                .lineLimit(2)
                .minimumScaleFactor(0.85)
            Text(context.state.ambience ?? "Your time is yours.")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.white.opacity(0.6))
                .lineLimit(1)
            Button(intent: OpenWeeklyCheckInIntent()) {
                Text("Open")
                    .font(.system(size: 15, weight: .semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.white)
            .background(CalmTheme.crimson.opacity(0.92), in: Capsule())
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 16)
    }
}


private struct CalmLockScreenView: View {
    let context: ActivityViewContext<CalmSessionAttributes>

    private var state: CalmSessionAttributes.ContentState { context.state }

    /// "Rain · soft thunder · 2 min left", or the phase when no ambience is set (Bloodbook).
    private var detail: String {
        let left = state.minutesLeft.map { $0 <= 1 ? "1 min left" : "\($0) min left" }
        return [state.ambience ?? context.attributes.kind.title, left].compactMap { $0 }.joined(separator: " · ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                InlyAppLogo()
                    .frame(width: 26, height: 26)
                Text("Inly SI")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                Spacer(minLength: 8)
                CalmStillWave(speaking: state.speaking ?? false)
                Button(intent: EndCalmSessionIntent()) {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.85))
                        .frame(width: 28, height: 28)
                        .background(.white.opacity(0.12), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("End")
            }
            Text(state.line ?? state.phase.label)
                .font(.body)
                .foregroundStyle(.white.opacity(0.92))
                .lineLimit(2)
                .minimumScaleFactor(0.85)
            Text(detail)
                .font(.footnote.weight(.medium))
                .foregroundStyle(.white.opacity(0.6))
                .lineLimit(1)
            ProgressView(timerInterval: state.sessionRange, countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() }
                .progressViewStyle(.linear)
                .tint(CalmTheme.crimson)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 16)
    }
}

/// Public breathing Live Activity only. Bloodbook and Admin get no Calm URL.
private struct BreathingCalmLink: ViewModifier {
    var enabled: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        #if !INLY_ADMIN
        if enabled, let url = URL(string: "inly://calm") {
            content.widgetURL(url)
        } else {
            content
        }
        #else
        content
        #endif
    }
}

/// A still voice waveform (Live Activities don't animate continuously).
private struct CalmStillWave: View {
    var speaking: Bool

    var body: some View {
        HStack(spacing: 2.5) {
            ForEach(0..<7, id: \.self) { i in
                let h: [CGFloat] = [0.35, 0.6, 0.9, 1.0, 0.75, 0.5, 0.3]
                Capsule()
                    .fill(CalmTheme.crimson.opacity(speaking ? 0.95 : 0.45))
                    .frame(width: 2.5, height: 4 + 12 * h[i] * (speaking ? 1 : 0.55))
            }
        }
        .frame(height: 18)
        .accessibilityHidden(true)
    }
}


/// The public app's logo: the same artwork as InlyHub's app icon (Ry, 18 Nov 2026: "Inly's new logo is the public
/// app's logo"), copied into the widget's own asset catalog (WidgetAssets.xcassets/InlyAppIcon), not a redrawn mark.
struct InlyAppLogo: View {
    var body: some View {
        GeometryReader { g in
            Image("InlyAppIcon")
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .clipShape(RoundedRectangle(cornerRadius: min(g.size.width, g.size.height) * 0.225, style: .continuous))
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }
}
