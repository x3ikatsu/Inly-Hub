// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// GB-49 (Ry, 26 Nov 2026: "the icon morph is for the inly si companion"): the Inly SI companion's open/close button.
// Two 2.25 pt round-cap #690008 lines. Closed (progress 0) they are two level lines; as the companion comes in they
// morph into a collapse arrow |<- while turning -180 degrees. The morph is bound 1:1 to the companion's own progress
// (ChatPresenter.progress), so it follows the finger while you drag the companion in or out and, on release, rides the
// same velocity spring the companion settles with. ChatPresenter plays a light tick when it comes to rest fully open
// and fully closed. No drawer anywhere (Ry rejected the drawer).

import SwiftUI

#if !INLY_ADMIN
struct CompanionMorphIcon: View, Animatable {
    /// 0 = companion closed, 1 = fully open.
    var progress: CGFloat
    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    /// Drawing area. The toolbar's own glass makes the 44 pt circle around it (InlyNavMetrics.circle), as it does
    /// for the system glyphs; a 44 pt canvas here would stretch that circle into a pill.
    static let side: CGFloat = 28
    static let lineWidth: CGFloat = 2.25

    var body: some View {
        Canvas { ctx, size in
            let p = min(max(progress, -0.15), 1.15)          // the spring may overshoot a little
            let t = min(max(p, 0), 1)
            let ease = t * t * (3 - 2 * t)
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            func lerp(_ a: CGPoint, _ b: CGPoint, _ k: CGFloat) -> CGPoint {
                CGPoint(x: a.x + (b.x - a.x) * k, y: a.y + (b.y - a.y) * k)
            }
            func pt(_ dx: CGFloat, _ dy: CGFloat) -> CGPoint { CGPoint(x: c.x + dx, y: c.y + dy) }
            // Drawn as "->|" and turned -180 degrees with progress, so it lands as "|<-".
            // Line 1: upper level line -> the bar.
            let a0 = lerp(pt(-8, -3.5), pt(7, -7), ease)
            let a1 = lerp(pt(8, -3.5), pt(7, 7), ease)
            // Line 2: lower level line -> the arrow (shaft, then its head grows from the tip).
            let tail = lerp(pt(-8, 3.5), pt(-8, 0), ease)
            let tip = lerp(pt(8, 3.5), pt(4, 0), ease)
            var bar = Path(); bar.move(to: a0); bar.addLine(to: a1)
            var arrow = Path(); arrow.move(to: tail); arrow.addLine(to: tip)
            let head = 5.5 * ease
            if head > 0.2 {
                arrow.move(to: CGPoint(x: tip.x - head, y: tip.y - head)); arrow.addLine(to: tip)
                arrow.addLine(to: CGPoint(x: tip.x - head, y: tip.y + head))
            }
            ctx.translateBy(x: c.x, y: c.y)
            ctx.rotate(by: .radians(-Double.pi * Double(p)))
            ctx.translateBy(x: -c.x, y: -c.y)
            let style = StrokeStyle(lineWidth: Self.lineWidth, lineCap: .round, lineJoin: .round)
            let red = GraphicsContext.Shading.color(InlyCrimson.brand)   // #690008, the only red
            ctx.stroke(bar, with: red, style: style)
            ctx.stroke(arrow, with: red, style: style)
        }
        .frame(width: Self.side, height: Self.side)
        .accessibilityHidden(true)
    }
}

/// The 44 pt circle button in the companion's top bar (replaces the plain back chevron there).
struct CompanionMorphButton: View {
    var chat: ChatPresenter
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            CompanionMorphIcon(progress: chat.progress)
                .contentShape(Circle())
        }
        .accessibilityLabel("Close Inly SI")
        .accessibilityIdentifier("inly.nav.back")
    }
}
#endif
