// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Wide in-app banner just under the Dynamic Island. Opaque, not a capsule, not a system notification.
// Tune InlyActivityBannerMetrics. The reference video's timing can move without touching the layout.

#if !INLY_ADMIN
import CoreGraphics
import SwiftUI
import UIKit

/// Slide, radius, ring, and spring. Change these to match a later pass of the reference.
enum InlyActivityBannerMetrics {
    static let cornerRadius: CGFloat = 28
    static let sidePadding: CGFloat = 16
    static let topGap: CGFloat = 8
    static let stackSpacing: CGFloat = 8
    static let ringSize: CGFloat = 34
    static let ringLineWidth: CGFloat = 1.5
    static let shadowRadius: CGFloat = 16
    static let shadowY: CGFloat = 8
    static let presentResponse: Double = 0.48
    static let presentDamping: Double = 0.84
    static let progressResponse: Double = 0.28
    static let progressDamping: Double = 0.92

    static let track = Color.white.opacity(0.28)
    static let progressStroke = Color.white

    static var present: Animation { .spring(response: presentResponse, dampingFraction: presentDamping) }
    static var progress: Animation { .spring(response: progressResponse, dampingFraction: progressDamping) }
    static var fade: Animation { HubMotion.fade }

    static func motion(_ reduceMotion: Bool, progressFill: Bool = false) -> Animation {
        if reduceMotion { return fade }
        return progressFill ? progress : present
    }
}

enum InlySuggestHaptics {
    /// Light impact as the banner arrives.
    static func bannerAppeared() { HubHaptics.enter() }
    /// Success when the ring completes, and again when the suggestion card arrives.
    static func completed() { HubHaptics.success() }
    static func cardAppeared() { HubHaptics.success() }
}

/// Nonisolated so it can satisfy EnvironmentKey under MainActor-by-default. The instance is still created on the main actor.
nonisolated private struct ActivityCenterKey: EnvironmentKey {
    static var defaultValue: ActivityCenter {
        MainActor.assumeIsolated { ActivityCenter() }
    }
}

extension EnvironmentValues {
    var activityCenter: ActivityCenter {
        get { self[ActivityCenterKey.self] }
        set { self[ActivityCenterKey.self] = newValue }
    }
}

extension View {
    /// Scene-level overlay. Stays under the island and out of the scroll view, including while the keyboard is up.
    func inlyActivityBanners() -> some View {
        overlay(alignment: .top) {
            InlyActivityBannerStack()
                .ignoresSafeArea(.keyboard)
        }
    }
}

/// The stack is in the app window, so system notifications still draw above it.
struct InlyActivityBannerStack: View {
    @Environment(\.activityCenter) private var center
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: InlyActivityBannerMetrics.stackSpacing) {
            ForEach(center.items) { item in
                InlyActivityBanner(item: item) {
                    center.dismiss(item.id)
                }
                .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
            }
        }
        .padding(.horizontal, InlyActivityBannerMetrics.sidePadding)
        .padding(.top, InlyActivityBannerMetrics.topGap)
        .frame(maxWidth: .infinity, alignment: .top)
        .animation(InlyActivityBannerMetrics.motion(reduceMotion), value: center.items.map(\.id))
        .onChange(of: center.announcementTick) { _, _ in
            guard UIAccessibility.isVoiceOverRunning, let text = center.announcement else { return }
            UIAccessibility.post(notification: .announcement, argument: text)
        }
        .task(id: center.doneStamp) {
            guard let dwell = center.autoDismissAfter else { return }
            guard center.items.contains(where: { $0.phase == .done }) else { return }
            try? await Task.sleep(for: dwell)
            guard !Task.isCancelled else { return }
            center.reap()
        }
    }
}

struct InlyActivityBanner: View {
    var item: ActivityBannerState
    var onDismiss: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            InlyActivityProgressMark(phase: item.phase, progress: item.progress)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                    .font(.inly(17, weight: .bold))
                    .foregroundStyle(HubTheme.fg)
                    .lineLimit(typeSize.isAccessibilitySize ? 4 : 2)
                    .fixedSize(horizontal: false, vertical: true)
                if !detail.isEmpty {
                    Text(detail)
                        .font(.inly(13, weight: .regular))
                        .foregroundStyle(HubTheme.muted)
                        .lineLimit(typeSize.isAccessibilitySize ? 4 : 2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(spoken)
            .accessibilityValue("")
            .accessibilityAddTraits(.updatesFrequently)

            if ActivityBannerDismiss.showsCheckmark(title: item.title, phase: item.phase) {
                Button(action: onDismiss) {
                    Image(systemName: "checkmark.circle")
                        .font(.inly(22, weight: .regular))
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .contentShape(Circle())
                }
                .buttonStyle(HubPressStyle())
                .accessibilityLabel("Dismiss")
                .accessibilityIdentifier("activityBanner.dismiss")
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, 6)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity)
        .background { fill }
        .clipShape(shape)
        .shadow(color: .black.opacity(0.42), radius: InlyActivityBannerMetrics.shadowRadius, y: InlyActivityBannerMetrics.shadowY)
        .accessibilityIdentifier("activityBanner")
        .onAppear {
            if item.phase == .done {
                InlySuggestHaptics.completed()
            } else {
                InlySuggestHaptics.bannerAppeared()
            }
        }
        .onChange(of: item.phase) { _, phase in
            if phase == .done {
                InlySuggestHaptics.completed()
            }
        }
    }

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: InlyActivityBannerMetrics.cornerRadius, style: .continuous)
    }

    /// Black under the near-solid token, so the card stays opaque over a scrolling transcript.
    private var fill: some View {
        ZStack {
            shape.fill(Color.black)
            shape.fill(InlySurface.nearSolidDark)
        }
    }

    /// Empty while an upload is running, so the banner is one line and VoiceOver says that line only.
    private var detail: String {
        item.subtitle.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var spoken: String {
        detail.isEmpty ? item.title : "\(item.title). \(detail)"
    }
}

struct InlyActivityProgressMark: View {
    var phase: ActivityPhase
    var progress: Double?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var done: Bool { phase == .done }

    private var fraction: Double {
        if done { return 1 }
        guard let progress else { return 0 }
        return min(1, max(0, progress))
    }

    var body: some View {
        ZStack {
            Circle()
                .stroke(InlyActivityBannerMetrics.track, lineWidth: InlyActivityBannerMetrics.ringLineWidth)
            Circle()
                .trim(from: 0, to: fraction)
                .stroke(
                    InlyActivityBannerMetrics.progressStroke,
                    style: StrokeStyle(lineWidth: InlyActivityBannerMetrics.ringLineWidth, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
            Image(systemName: done ? "checkmark" : "arrow.up")
                .font(.inly(13, weight: .bold))
                .foregroundStyle(.white)
                .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
        }
        .frame(width: InlyActivityBannerMetrics.ringSize, height: InlyActivityBannerMetrics.ringSize)
        .animation(InlyActivityBannerMetrics.motion(reduceMotion, progressFill: true), value: fraction)
        .animation(InlyActivityBannerMetrics.motion(reduceMotion, progressFill: true), value: done)
        .accessibilityHidden(true)
    }
}
#endif
