// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
//
// Home pull-to-refresh.
//
// The crossed Inly logo stays at the top of Home (HubRootView's top overlay). This file
// only drives how that mark changes while you pull:
//   idle        the crossed logo, at rest
//   pulling     the two strokes flatten toward one horizontal line, 0 to 1 with pull distance
//   armed       threshold crossed: light haptic; pulling back up past it cancels
//   refreshing  the line holds flat, pulses, and emits sparks (Reduce Motion: a simple fade)
//   ending      the line springs back into the crossed logo, pulse stops, then idle
// Reduce Motion: no flatten, no sparks, just a fade while the feed refreshes.

import SwiftUI

@MainActor
@Observable
final class HomePull {
    enum Phase: Equatable { case idle, pulling, armed, refreshing, ending }

    /// Points of overscroll past the top (0 at rest). Used only for flatten progress.
    private(set) var y: CGFloat = 0
    private(set) var phase: Phase = .idle
    /// Bumped each time the pull crosses the threshold (drives the light haptic).
    private(set) var thresholdTick = 0
    /// Feed date; bumped on each refresh so the Daily and For you cards re-pick.
    var refreshedAt = Date.now

    static let threshold: CGFloat = 72
    /// Pulling back above this (after arming) cancels, so a hesitant pull doesn't refresh.
    static let cancelBelow: CGFloat = 60
    static let minRefresh: Duration = .milliseconds(900)
    static let endDuration: Double = 0.55

    private var dragging = false
    private var task: Task<Void, Never>?

    var progress: CGFloat { min(1, max(0, y / Self.threshold)) }

    /// 0 at rest (crossed logo) through 1 (single horizontal line).
    var flat: CGFloat {
        switch phase {
        case .idle, .ending: 0
        case .pulling: progress
        case .armed, .refreshing: 1
        }
    }

    /// True while the finger is down so the flatten can track the pull with no lag.
    var live: Bool { dragging && (phase == .pulling || phase == .armed || phase == .idle) }

    var pulse: Bool { phase == .refreshing }
    var active: Bool { phase != .idle }

    func track(overscroll: CGFloat, enabled: Bool) {
        guard enabled else {
            if y != 0 || phase != .idle { reset() }
            return
        }
        let next = max(0, overscroll)
        if next != y { y = next }
        guard dragging else { return }
        switch phase {
        case .idle, .pulling:
            if next >= Self.threshold {
                phase = .armed
                thresholdTick &+= 1
            } else {
                phase = next > 0 ? .pulling : .idle
            }
        case .armed:
            if next < Self.cancelBelow { phase = .pulling }
        case .ending:
            // A new pull while the last refresh folds back starts fresh.
            if next > 0 {
                task?.cancel()
                task = nil
                phase = next >= Self.threshold ? .armed : .pulling
                if phase == .armed { thresholdTick &+= 1 }
            }
        case .refreshing:
            break // repeated pulls during a refresh are ignored
        }
    }

    func phase(interacting: Bool) {
        if interacting {
            dragging = true
            return
        }
        guard dragging else { return }
        dragging = false
        switch phase {
        case .armed: fire()
        case .pulling: phase = .idle
        default: break
        }
    }

    func reset() {
        task?.cancel()
        task = nil
        dragging = false
        phase = .idle
        y = 0
    }

    private func fire() {
        phase = .refreshing
        refreshedAt = .now
        task?.cancel()
        task = Task { @MainActor in
            try? await Task.sleep(for: Self.minRefresh)
            guard !Task.isCancelled, phase == .refreshing else { return }
            // Fold first, then clear. Pulse is already off once we leave .refreshing,
            // so the sparks cannot linger on the crossed logo.
            phase = .ending
            try? await Task.sleep(for: .milliseconds(Int(Self.endDuration * 1000) + 40))
            guard !Task.isCancelled, phase == .ending else { return }
            phase = .idle
            y = 0
        }
    }
}

/// Light haptic at the arm threshold. The mark itself stays in HubRootView's top overlay.
struct HomePullMark: ViewModifier {
    var pull: HomePull

    func body(content: Content) -> some View {
        content
            .sensoryFeedback(.impact(weight: .light), trigger: pull.thresholdTick)
    }
}
