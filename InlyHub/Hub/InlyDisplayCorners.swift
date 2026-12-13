// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// CONCEPT (liquid glass feed nav, Ry's direction relayed by Marketing, 13 Dec 2026): the nav floats as one glass
// panel whose bottom corners follow the iPhone display's own corner radius, so it stays concentric with the screen and
// keeps the same inset from every edge on every iPhone. Inner pills follow the same curve. Pure math only (no SwiftUI),
// so the Linux HubSuite checks it. Off unless the DEBUG launch flag -inlyConcentricNav YES is passed; frames go to Ry
// before it goes in.
//
//   panel bottom radius = display corner radius - inset        (never under minimumBottomRadius)
//   pill bottom radius  = panel bottom radius - innerPadding
//
// On the phone the panel itself is a ConcentricRectangle (iOS resolves the real display radius). This table is the
// fallback (-inlyConcentricFallback YES) and the source for the pills' bottom radius, so both land on the same curve.

import Foundation

nonisolated enum InlyDisplayCorners {
    /// Display corner radius in points, by hardware model identifier. Square-cornered iPhones (SE, Home button) are 0.
    /// Values are the screen's own continuous-corner radius as measured per model (17-series values to be confirmed on
    /// device against ConcentricRectangle with -inlyConcentricFallback).
    static let byModel: [String: Double] = [
        // Home button, square display
        "iPhone10,1": 0, "iPhone10,2": 0, "iPhone10,4": 0, "iPhone10,5": 0, "iPhone12,8": 0, "iPhone14,6": 0,
        // X, XS, XS Max, 11 Pro, 11 Pro Max
        "iPhone10,3": 39, "iPhone10,6": 39, "iPhone11,2": 39, "iPhone11,4": 39, "iPhone11,6": 39,
        "iPhone12,3": 39, "iPhone12,5": 39,
        // XR, 11
        "iPhone11,8": 41.5, "iPhone12,1": 41.5,
        // 12 mini, 13 mini
        "iPhone13,1": 44, "iPhone14,4": 44,
        // 12, 12 Pro, 13, 13 Pro, 14, 16e
        "iPhone13,2": 47.33, "iPhone13,3": 47.33, "iPhone14,5": 47.33, "iPhone14,2": 47.33, "iPhone14,7": 47.33,
        "iPhone17,5": 47.33,
        // 12 Pro Max, 13 Pro Max, 14 Plus
        "iPhone13,4": 53.33, "iPhone14,3": 53.33, "iPhone14,8": 53.33,
        // 14 Pro, 14 Pro Max, 15, 15 Plus, 15 Pro, 15 Pro Max, 16, 16 Plus
        "iPhone15,2": 55, "iPhone15,3": 55, "iPhone15,4": 55, "iPhone15,5": 55, "iPhone16,1": 55, "iPhone16,2": 55,
        "iPhone17,3": 55, "iPhone17,4": 55,
        // 16 Pro, 16 Pro Max, 17, 17 Pro, 17 Pro Max, Air
        "iPhone17,1": 62, "iPhone17,2": 62, "iPhone18,1": 62, "iPhone18,2": 62, "iPhone18,3": 62, "iPhone18,4": 62,
    ]

    /// Unknown model (a new iPhone): best guess from the screen's native height in pixels, else a Face ID default.
    static func radius(model: String, nativeHeightPixels: Double? = nil) -> Double {
        if let r = byModel[model] { return r }
        guard let h = nativeHeightPixels else { return 55 }
        switch h {
        case ..<1400: return 0          // 4.7" SE class
        case ..<2400: return 44         // mini
        case ..<2600: return 47.33
        case ..<2700: return 55
        default: return 62
        }
    }
}

nonisolated struct ConcentricNavGeometry: Equatable, Sendable {
    /// The same inset on the left, right and bottom edge of the screen (clear of the home indicator).
    static let inset: Double = 16
    static let height: Double = 76
    /// The top corners sit far from any screen corner, so they get a fixed radius.
    static let topRadius: Double = 22
    /// The gap between the panel and the pills inside it, on every side.
    static let innerPadding: Double = 6
    /// Square-cornered screens (SE): a small, sensible radius instead of a square panel.
    static let minimumBottomRadius: Double = 22

    var displayRadius: Double

    init(displayRadius: Double) { self.displayRadius = max(0, displayRadius) }

    var panelBottomRadius: Double {
        let r = max(displayRadius - Self.inset, Self.minimumBottomRadius)
        return min(r, Self.height - Self.topRadius)
    }
    var pillBottomRadius: Double { panelBottomRadius - Self.innerPadding }
    var pillTopRadius: Double { Self.topRadius - Self.innerPadding }
    var pillHeight: Double { Self.height - 2 * Self.innerPadding }
    /// true when the panel really follows the display curve (false on square screens, where the minimum is used).
    var followsDisplay: Bool { displayRadius - Self.inset >= Self.minimumBottomRadius }

    func panelWidth(screenWidth: Double) -> Double { screenWidth - 2 * Self.inset }
    func slotWidth(screenWidth: Double) -> Double { (panelWidth(screenWidth: screenWidth) - 2 * Self.innerPadding) / 3 }
    /// Which of the three slots (0 LUV, 1 Home, 2 H3r) a panel-local x falls in, clamped to the ends.
    func slot(atPanelX x: Double, screenWidth: Double) -> Int {
        let s = slotWidth(screenWidth: screenWidth)
        guard s > 0 else { return 1 }
        return min(2, max(0, Int(((x - Self.innerPadding) / s).rounded(.down))))
    }
    /// The panel's top edge, measured up from the screen's bottom edge.
    var topFromScreenBottom: Double { Self.inset + Self.height }
}
