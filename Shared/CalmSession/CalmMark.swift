// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Lightweight neon cross for Live Activities. Same geometry as the in-app mark; no Metal.

import SwiftUI

struct CalmMark: View {
    var body: some View {
        Canvas { context, size in
            let w = min(size.width, size.height)
            let origin = CGPoint(x: (size.width - w) / 2, y: (size.height - w) / 2)
            func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                CGPoint(x: origin.x + x * w, y: origin.y + y * w)
            }
            // Full-span, centered: vertical (0.50, 0) -> (0.50, 1);
            // diagonal corner to corner (0, 1) -> (1, 0). No edge fade.
            var vertical = Path()
            vertical.move(to: pt(0.50, 0.00))
            vertical.addLine(to: pt(0.50, 1.00))
            var diagonal = Path()
            diagonal.move(to: pt(0.00, 1.00))
            diagonal.addLine(to: pt(1.00, 0.00))
            let width = max(1.8, w * 0.11)
            let bloom = width * 3.2
            let inner = width * 1.7
            context.stroke(vertical, with: .color(CalmTheme.crimson.opacity(0.32)), style: StrokeStyle(lineWidth: bloom, lineCap: .round))
            context.stroke(diagonal, with: .color(CalmTheme.crimson.opacity(0.32)), style: StrokeStyle(lineWidth: bloom, lineCap: .round))
            context.stroke(vertical, with: .color(CalmTheme.crimson.opacity(0.7)), style: StrokeStyle(lineWidth: inner, lineCap: .round))
            context.stroke(diagonal, with: .color(CalmTheme.crimson.opacity(0.7)), style: StrokeStyle(lineWidth: inner, lineCap: .round))
            context.stroke(vertical, with: .color(CalmTheme.crimson), style: StrokeStyle(lineWidth: width, lineCap: .round))
            context.stroke(diagonal, with: .color(CalmTheme.crimson), style: StrokeStyle(lineWidth: width, lineCap: .round))
            // App-icon v3.1 look: a red line core (icon line colour), no white core or crossing dot.
            let core = max(0.7, width * 0.42)
            let line = Color(red: 213 / 255, green: 46 / 255, blue: 33 / 255)
            context.stroke(vertical, with: .color(line), style: StrokeStyle(lineWidth: core, lineCap: .round))
            context.stroke(diagonal, with: .color(line), style: StrokeStyle(lineWidth: core, lineCap: .round))
        }
        .accessibilityHidden(true)
    }
}

/// One surface color for every app, widget and Live Activity (Ry, 18 Nov 2026: "Near-solid dark", then "make that
/// near-soild dark the liquid glasses nav's permeant color theme"). Live Activity cards, the Liquid Glass tab bar and
/// the Home hold menu all use it, so it reads the same whatever scrolls behind.
enum InlySurface {
    #if INLY_ADMIN
    static let nearSolidDark = Color(red: 16 / 255, green: 16 / 255, blue: 18 / 255).opacity(0.94)
    #else
    /// whole-hub (Ry, 29 Nov 2026): #000000 everywhere in the public app (was #101012 at 94%).
    static let nearSolidDark = Color(.sRGB, red: 0, green: 0, blue: 0, opacity: 1)
    #endif
}
