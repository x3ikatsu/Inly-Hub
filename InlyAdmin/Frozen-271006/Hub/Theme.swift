import SwiftUI

enum HubTheme {
    static let bg = Color.black
    static let fg = Color(red: 0.953, green: 0.953, blue: 0.953)
    static let muted = Color(red: 0.486, green: 0.486, blue: 0.486)
    static let dim = Color(red: 0.29, green: 0.29, blue: 0.29)
    static let mark = Color(red: 0.757, green: 0.071, blue: 0.122)
    static let quiet = Color.white.opacity(0.52)

    static let ease = Animation.timingCurve(0.16, 1, 0.3, 1, duration: 0.44)
    static let snappy = Animation.timingCurve(0.22, 1, 0.36, 1, duration: 0.28)
    static let holdDuration: Double = 0.42
}

enum HubTab: String, CaseIterable, Identifiable {
    case luv, home, her
    var id: String { rawValue }
    var islandX: CGFloat {
        switch self {
        case .luv: 8
        case .home: 80
        case .her: 152
        }
    }
}

enum HerPick: String, CaseIterable, Identifiable {
    case bb, rr
    var id: String { rawValue }
    var islandX: CGFloat { self == .bb ? 8 : 100 }
}

enum LuvPick: String, CaseIterable, Identifiable {
    case a, b, c
    var id: String { rawValue }
    var islandX: CGFloat {
        switch self {
        case .a: 8
        case .b: 80
        case .c: 152
        }
    }
}

enum HubSheet: String, Identifiable {
    case about, settings, profile
    var id: String { rawValue }
}

enum HubOverlay: Equatable {
    case none
    case menu
    case about
    case settings
    case profile
    case her(HerPick)
    case luv(LuvPick)
}

enum FigureID: String, Identifiable {
    case road, wet
    var id: String { rawValue }
}
