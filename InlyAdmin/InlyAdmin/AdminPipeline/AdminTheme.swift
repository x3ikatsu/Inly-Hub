// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Inly Admin visual language. Admin-only: black field, thin glowing red cross (the Inly logo),
// restrained type, monospaced figures for builds and test counts. Not used by the public app.

import SwiftUI

enum AdminTheme {
    static let bg = Color.black
    static let fg = Color(red: 0.953, green: 0.953, blue: 0.953)
    static let muted = Color(red: 0.55, green: 0.55, blue: 0.55)
    static let dim = Color(red: 0.32, green: 0.32, blue: 0.32)
    static let line = Color(red: 139 / 255, green: 13 / 255, blue: 22 / 255)
    static let lineHot = Color(red: 199 / 255, green: 56 / 255, blue: 56 / 255)
    static let lineCore = Color(red: 255 / 255, green: 227 / 255, blue: 224 / 255)
    static let ease = Animation.timingCurve(0.16, 1, 0.3, 1, duration: 0.44)
    static let pulse = Animation.easeInOut(duration: 1.6).repeatForever(autoreverses: true)

    static func mono(_ size: CGFloat, weight: Font.Weight = .medium) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }
    static func text(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight)
    }
}

/// Faint vertical + diagonal red lines, like the Inly mark. Read-only decoration.
struct AdminCrossField: View {
    var intense: CGFloat = 0.16
    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            Path { p in
                p.move(to: CGPoint(x: w * 0.27, y: 0))
                p.addLine(to: CGPoint(x: w * 0.27, y: h))
            }
            .stroke(AdminTheme.line.opacity(intense), lineWidth: 0.6)
            .shadow(color: AdminTheme.lineHot.opacity(intense + 0.12), radius: 6)
            Path { p in
                p.move(to: CGPoint(x: 0, y: h * 0.18))
                p.addLine(to: CGPoint(x: w, y: h * 0.82))
            }
            .stroke(AdminTheme.line.opacity(intense * 0.85), lineWidth: 0.6)
            .shadow(color: AdminTheme.lineHot.opacity(intense), radius: 5)
        }
        .allowsHitTesting(false)
    }
}

enum AdminChipKind {
    case passed, held, failed, awaiting, confirmed, overnight, running, info

    var label: String {
        switch self {
        case .passed: return "Passed"
        case .held: return "Held"
        case .failed: return "Failed"
        case .awaiting: return "Awaiting Face ID"
        case .confirmed: return "Confirmed"
        case .overnight: return "Tonight"
        case .running: return "Running"
        case .info: return ""
        }
    }
    var color: Color {
        switch self {
        case .passed, .confirmed: return Color(red: 0.45, green: 0.75, blue: 0.52)
        case .held, .awaiting: return AdminTheme.lineHot
        case .failed: return AdminTheme.line
        case .overnight, .running, .info: return AdminTheme.muted
        }
    }
}

struct AdminChip: View {
    var kind: AdminChipKind
    var text: String? = nil
    var body: some View {
        Text((text ?? kind.label).uppercased())
            .font(AdminTheme.mono(9, weight: .semibold))
            .tracking(0.8)
            .foregroundStyle(kind.color)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .overlay(Capsule().stroke(kind.color.opacity(0.55), lineWidth: 0.6))
    }
}

enum AdminStateChip {
    static func kind(_ state: String) -> AdminChipKind {
        switch state {
        case "approved-local", "confirmed-for-public": return .confirmed
        case "preview-ready": return .awaiting
        case "held", "needs-ry", "needs-confirm", "blocked": return .held
        case "failed", "rejected": return .failed
        case "overnight", "queued": return .overnight
        case "verifying", "waiting-for-patch", "running": return .running
        default: return .info
        }
    }
}
