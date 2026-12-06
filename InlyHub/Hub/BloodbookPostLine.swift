// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Bloodbook online (PLANNED, off): the thin Inly Red (#690008) Liquid Glass line that floats above the Hub nav
// while Bloodbook is open, where a Post would arrive. Drawn only when BloodbookOnline.enabled (never in public
// builds). Placed by BloodbookSkyView just above the dock, so no nav file changes.

#if !INLY_ADMIN
import SwiftUI

struct BloodbookPostLine: View {
    /// 0...1, how strong the incoming Post is (its reach). The line brightens with it.
    var strength: Double = 0.3
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            let float = reduceMotion ? 0 : 2 * sin(t * 1.1)
            Capsule()
                .fill(InlyCrimson.brand.opacity(0.55 + 0.45 * strength))
                .frame(height: 3)
                .padding(.horizontal, 56)
                .glassEffect(.regular.tint(InlyCrimson.brand.opacity(0.5)), in: .capsule)
                .shadow(color: InlyCrimson.brand.opacity(0.8 * strength), radius: 8)
                .offset(y: float)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
#endif
