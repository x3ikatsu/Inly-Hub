// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Hold-to-confirm control: a #690008 fill grows while the finger is down, haptics tick with the fill,
// sliding off cancels, and there is no extra confirm step.

#if !INLY_ADMIN
import SwiftUI

struct InlyHoldConfirmButton: View {
    var title: String
    var style: Style = .filled
    var duration: Double = InlyHoldConfirmPolicy.duration
    var onConfirm: () -> Void

    enum Style { case filled, outline }

    @State private var downAt: Date?
    @State private var inside = false
    @State private var progress: Double = 0
    @State private var lastTick = 0
    @State private var confirmed = false
    @State private var size: CGSize = CGSize(width: 300, height: 52)

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: downAt == nil || confirmed)) { timeline in
            let fill = currentProgress(at: timeline.date)
            ZStack {
                Capsule()
                    .fill(style == .filled ? Color.white : Color.clear)
                if fill > 0 {
                    GeometryReader { geo in
                        Capsule()
                            .fill(InlyCrimson.brand)
                            .frame(width: max(0, geo.size.width * fill))
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    }
                    .clipShape(Capsule())
                    .allowsHitTesting(false)
                }
                if style == .outline {
                    Capsule().stroke(Color.white, lineWidth: 1.5)
                }
                Text(title)
                    .font(.inly(17, weight: .semibold))
                    .foregroundStyle(fill > 0.35 || style == .outline ? Color.white : Color.black)
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
            }
            .frame(height: 52)
            .contentShape(Capsule())
            .background(
                GeometryReader { geo in
                    Color.clear.preference(key: HoldConfirmSizeKey.self, value: geo.size)
                }
            )
            .onPreferenceChange(HoldConfirmSizeKey.self) { size = $0 }
            .gesture(drag)
            .onChange(of: fill) { _, next in
                let tick = InlyHoldConfirmPolicy.tickIndex(progress: next)
                if tick != lastTick, downAt != nil, inside {
                    lastTick = tick
                    if tick == 4 {
                        HubHaptics.play(.success)
                    } else if tick > 0 {
                        HubHaptics.play(.select)
                    }
                }
                if next >= 1, inside, !confirmed {
                    finishConfirm()
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityHint("Hold to confirm. Slide off to cancel.")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(named: "Confirm") { onConfirm() }
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .local)
            .onChanged { value in
                guard !confirmed else { return }
                if downAt == nil {
                    downAt = Date()
                    inside = true
                    progress = 0
                    lastTick = 0
                    HubHaptics.play(.press)
                }
                inside = isInside(value.location)
                if !inside {
                    cancelHold()
                }
            }
            .onEnded { value in
                guard !confirmed else { return }
                let still = isInside(value.location)
                let p = currentProgress(at: Date())
                switch InlyHoldConfirmPolicy.release(progress: p, stillInside: still) {
                case .confirm:
                    finishConfirm()
                case .cancel:
                    cancelHold()
                }
            }
    }

    private func isInside(_ point: CGPoint) -> Bool {
        let slop: CGFloat = 12
        return point.x >= -slop && point.x <= size.width + slop && point.y >= -slop && point.y <= size.height + slop
    }

    private func currentProgress(at date: Date) -> Double {
        guard let downAt, !confirmed else { return confirmed ? 1 : progress }
        let next = InlyHoldConfirmPolicy.progress(elapsed: date.timeIntervalSince(downAt), duration: duration)
        progress = next
        return next
    }

    private func finishConfirm() {
        guard !confirmed else { return }
        confirmed = true
        progress = 1
        downAt = nil
        inside = false
        onConfirm()
    }

    private func cancelHold() {
        downAt = nil
        inside = false
        progress = 0
        lastTick = 0
    }
}

private struct HoldConfirmSizeKey: PreferenceKey {
    static var defaultValue: CGSize = .zero
    static func reduce(value: inout CGSize, nextValue: () -> CGSize) { value = nextValue() }
}
#endif
