// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
//
// Laser light treatment for any logo mask: a #690008-only core and falloff (no white)
// (the only red), a #690008 bloom, and small glints. This is the same live look
// used around the official Inly mark (core and mark are both #690008; InlyPalette.mark
// is #690008, plus the bloom layers in InlyNeonMark / InlyIntroMark).
//
// The view's own alpha is the letterform. Nothing here redraws, smooths, or
// swaps a font. Not wired into any screen — Ry must say yes before this is used.

import SwiftUI

/// View modifier that applies the Inly laser treatment to a logo mask.
struct InlyLaserTreatment: ViewModifier {
    /// 0...1 overall light strength. 1 is the full treatment.
    var glow: CGFloat = 1

    func body(content: Content) -> some View {
        let g = min(max(glow, 0), 1)
        let red = InlyCrimson.brand
        let core = InlyCrimson.brand // no white in Inly marks (Ry, Dec 1 2026)
        return ZStack {
            // Wide #690008 bloom.
            content
                .foregroundStyle(red.opacity(0.42 * g))
                .blur(radius: 8)
                .allowsHitTesting(false)
            // Tight inner glow, still #690008.
            content
                .foregroundStyle(red.opacity(0.70 * g))
                .blur(radius: 2.4)
                .allowsHitTesting(false)
            // Crisp body in #690008. The mask is the letterform, unsmoothed.
            content
                .foregroundStyle(red)
            // Thin #690008 filament, clipped to the same mask so the silhouette does not grow.
            // Scaled down slightly so the #690008 body still reads around the core.
            content
                .foregroundStyle(core.opacity(0.70 * g))
                .blur(radius: 0.45)
                .scaleEffect(0.72)
                .mask(content)
                .blendMode(.plusLighter)
                .allowsHitTesting(false)
            // Small glints: a tight plus-lighter sheen on the mask, not a redraw.
            content
                .foregroundStyle(core.opacity(0.22 * g))
                .blur(radius: 0.25)
                .scaleEffect(0.55)
                .mask(content)
                .blendMode(.plusLighter)
                .allowsHitTesting(false)
        }
        .compositingGroup()
        .accessibilityHidden(true)
    }
}

extension View {
    /// Applies the Inly laser treatment (#690008 core and falloff, bloom, glints)
    /// to this logo mask. Not wired in; Ry must say yes before use.
    func inlyLaserTreatment(glow: CGFloat = 1) -> some View {
        modifier(InlyLaserTreatment(glow: glow))
    }
}
