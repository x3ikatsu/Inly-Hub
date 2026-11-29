import SwiftUI
import UIKit

/// Drives the full-screen chat: follows the finger, then settles on a velocity-aware spring.
/// `shift` is 1 when the chat is off to the right, 0 when it covers the screen.
/// `drop` is the swipe-down distance as a fraction of the height.
@MainActor
@Observable
final class ChatPresenter {
    enum Axis { case x, y }

    var shift: CGFloat = 1
    var drop: CGFloat = 0
    private(set) var dragging = false
    private var axis: Axis = .x

    /// 0 = closed, 1 = fully open.
    var progress: CGFloat { (1 - shift) * (1 - drop) }
    var isShown: Bool { progress > 0.5 }

    // Matches the web mockup: stiffness 360, damping ratio 0.93, flick at 650 pt/s.
    private static let stiffness: Double = 360
    private static let ratio: Double = 0.93
    private static let flick: CGFloat = 650

    private static func spring(_ velocity: CGFloat) -> Animation {
        .interpolatingSpring(
            mass: 1,
            stiffness: stiffness,
            damping: 2 * ratio * stiffness.squareRoot(),
            initialVelocity: Double(min(max(velocity, 0), 24))
        )
    }

    // MARK: Open from the feed (finger moves left)

    func dragOpen(_ dx: CGFloat, width: CGFloat) {
        dragging = true
        drop = 0
        shift = min(max(1 + dx / max(width, 1), 0), 1)
    }

    func endOpen(velocity vx: CGFloat, width: CGFloat) {
        dragging = false
        let projected = shift + vx / max(width, 1) * 0.18
        if vx < -Self.flick || (projected < 0.5 && vx < Self.flick) {
            open(velocity: -vx / max(width, 1))
        } else {
            settleShift(to: 1, velocity: vx / max(width, 1))
        }
    }

    func open(velocity: CGFloat = 0) {
        #if INLY_ADMIN
        UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.6)
        #endif
        settleShift(to: 0, velocity: velocity)
    }

    #if !INLY_ADMIN
    /// GB-49: one light tick when the companion comes to rest fully open, and one when it is fully closed again
    /// (the morph button lands on |<- or on its two level lines). A drag that springs back to where it started is silent.
    @ObservationIgnored private var restedOpen = false
    @ObservationIgnored private let tick = UIImpactFeedbackGenerator(style: .light)
    private func tickAtRest() {
        let p = progress
        if p > 0.999, !restedOpen { restedOpen = true; tick.impactOccurred(intensity: 0.7) }
        else if p < 0.001, restedOpen { restedOpen = false; tick.impactOccurred(intensity: 0.55) }
    }
    #endif

    func close(velocity: CGFloat = 0) {
        settleShift(to: 1, velocity: velocity)
    }


    // MARK: Close from the chat (finger moves right, or down from the header)

    func beginClose(_ axis: Axis) { self.axis = axis }

    func dragClose(_ t: CGPoint, size: CGSize) {
        dragging = true
        switch axis {
        case .x: shift = min(max(t.x / max(size.width, 1), 0), 1)
        case .y: drop = min(max(t.y / max(size.height, 1), 0), 1)
        }
    }

    func endClose(_ v: CGPoint, size: CGSize) {
        dragging = false
        switch axis {
        case .x:
            let projected = shift + v.x / max(size.width, 1) * 0.18
            if v.x > Self.flick || (projected > 0.5 && v.x > -Self.flick) {
                settleShift(to: 1, velocity: v.x / max(size.width, 1))
            } else {
                settleShift(to: 0, velocity: -v.x / max(size.width, 1))
            }
        case .y:
            let projected = drop + v.y / max(size.height, 1) * 0.18
            if v.y > Self.flick || (projected > 0.35 && v.y > -Self.flick) {
                closeDown(velocity: v.y / max(size.height, 1))
            } else {
                #if !INLY_ADMIN
                if UIAccessibility.isReduceMotionEnabled {
                    var t = Transaction()
                    t.disablesAnimations = true
                    withTransaction(t) { drop = 0 }
                    return
                }
                #endif
                let dist = max(drop, 0.001)
                withAnimation(Self.spring(-v.y / max(size.height, 1) / dist)) { drop = 0 }
            }
        }
    }

    /// The chevron and the logo close like a sheet going down.
    func closeDown(velocity: CGFloat = 0) {
        #if !INLY_ADMIN
        if UIAccessibility.isReduceMotionEnabled {
            snap(shift: 1, drop: 0)
            return
        }
        #endif
        let dist = max(1 - drop, 0.001)
        withAnimation(Self.spring(velocity / dist)) {
            drop = 1
        } completion: {
            // Park it off to the right again so the next left swipe pulls it in.
            var t = Transaction()
            t.disablesAnimations = true
            withTransaction(t) {
                self.shift = 1
                self.drop = 0
            }
            #if !INLY_ADMIN
            self.tickAtRest()
            #endif
        }
    }

    // MARK: History (slides in over the chat from the right)

    /// 1 when History is off to the right, 0 when it covers the chat.
    var history: CGFloat = 1
    var historyShown: Bool { history < 0.5 }

    func openHistory() {
        UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.5)
        #if !INLY_ADMIN
        if UIAccessibility.isReduceMotionEnabled {
            var t = Transaction()
            t.disablesAnimations = true
            withTransaction(t) { history = 0 }
            return
        }
        #endif
        withAnimation(Self.spring(0)) { history = 0 }
    }

    func closeHistory(velocity: CGFloat = 0) {
        #if !INLY_ADMIN
        if UIAccessibility.isReduceMotionEnabled {
            var t = Transaction()
            t.disablesAnimations = true
            withTransaction(t) { history = 1 }
            return
        }
        #endif
        let dist = max(1 - history, 0.001)
        withAnimation(Self.spring(velocity / dist)) { history = 1 }
    }

    func dragHistory(_ dx: CGFloat, width: CGFloat) {
        history = min(max(dx / max(width, 1), 0), 1)
    }

    func endHistory(velocity vx: CGFloat, width: CGFloat) {
        let projected = history + vx / max(width, 1) * 0.18
        if vx > Self.flick || (projected > 0.5 && vx > -Self.flick) {
            closeHistory(velocity: vx / max(width, 1))
        } else {
            withAnimation(Self.spring(-vx / max(width, 1) / max(history, 0.001))) { history = 0 }
        }
    }

    func resetHistory() {
        var t = Transaction()
        t.disablesAnimations = true
        withTransaction(t) { history = 1 }
    }

    #if !INLY_ADMIN
    private func snap(shift: CGFloat, drop: CGFloat) {
        var t = Transaction()
        t.disablesAnimations = true
        withTransaction(t) {
            self.shift = shift
            self.drop = drop
        }
        tickAtRest()
    }
    #endif

    private func settleShift(to target: CGFloat, velocity: CGFloat) {
        #if !INLY_ADMIN
        if UIAccessibility.isReduceMotionEnabled {
            snap(shift: target, drop: target == 0 ? 0 : drop)
            return
        }
        #endif
        let dist = max(abs(shift - target), 0.001)
        #if INLY_ADMIN
        withAnimation(Self.spring(velocity / dist)) {
            shift = target
            if target == 0 { drop = 0 }
        }
        #else
        tick.prepare()
        withAnimation(Self.spring(velocity / dist)) {
            shift = target
            if target == 0 { drop = 0 }
        } completion: {
            self.tickAtRest()
        }
        #endif
    }
}

/// A UIKit pan that only begins when `shouldBegin` says so, so the feed keeps scrolling vertically.
struct InlyPan: UIGestureRecognizerRepresentable {
    var isEnabled = true
    var shouldBegin: (_ velocity: CGPoint, _ location: CGPoint) -> Bool
    var onChange: (_ translation: CGPoint) -> Void
    var onEnd: (_ translation: CGPoint, _ velocity: CGPoint) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.maximumNumberOfTouches = 1
        pan.delegate = context.coordinator
        // Default delaysTouchesEnded = true makes every button inside the
        // shared hub ScrollView wait on this pan, so taps feel missed.
        pan.cancelsTouchesInView = false
        pan.delaysTouchesBegan = false
        pan.delaysTouchesEnded = false
        return pan
    }

    func updateUIGestureRecognizer(_ recognizer: UIPanGestureRecognizer, context: Context) {
        recognizer.isEnabled = isEnabled
        context.coordinator.shouldBegin = shouldBegin
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        let t = recognizer.translation(in: recognizer.view)
        switch recognizer.state {
        case .began, .changed:
            onChange(t)
        case .ended:
            onEnd(t, recognizer.velocity(in: recognizer.view))
        case .cancelled, .failed:
            onEnd(t, .zero)
        default:
            break
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var shouldBegin: ((CGPoint, CGPoint) -> Bool)?

        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let pan = recognizer as? UIPanGestureRecognizer else { return true }
            return shouldBegin?(pan.velocity(in: pan.view), pan.location(in: pan.view)) ?? true
        }

        func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            // Never fight the navigation edge-swipe. Share only with the
            // scroll view's pan so vertical scrolling still works.
            if other is UIScreenEdgePanGestureRecognizer { return false }
            return other is UIPanGestureRecognizer
        }

        func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldRequireFailureOf other: UIGestureRecognizer) -> Bool {
            other is UIScreenEdgePanGestureRecognizer
        }
    }
}
