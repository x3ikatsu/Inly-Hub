// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Bloodbook online (PLANNED, off): synced lightning for people in the same area, and Posts whose reach grows the
// closer you were. Client scaffolding only, behind BloodbookOnline.enabled, which is false in every public build.
// No networking, location or nearby radio is wired. Design (Inly Security, 30 Nov 2026): the phone rounds its
// location to a few-km square and sends only that square plus a random ID that changes each session; the server
// fires the same strike to everyone in a square at the same moment; "right next to each other" is confirmed only
// by Apple short-range radio between the two phones, never by the server; squares and IDs are wiped within
// minutes; Posts are anonymous with block and report. Note: /workspace/inly/hub/bb-online-design.md.

#if !INLY_ADMIN
import Foundation

enum BloodbookOnline {
    /// DEBUG-only runtime switch, `-inlyBBOnline YES`. Compile-time switch: INLY_BB_ONLINE. Both off by default.
    static let debugKey = "inlyBBOnline"

    /// False in every public build. True only in a DEBUG build compiled with INLY_BB_ONLINE and launched with
    /// `-inlyBBOnline YES`, so nothing online is visible or reachable until Security has tested it.
    static var enabled: Bool {
        #if INLY_BB_ONLINE && DEBUG
        return UserDefaults.standard.bool(forKey: debugKey)
        #else
        return false
        #endif
    }
}

/// A few-km square. Only this (never a coordinate) would leave the phone.
nonisolated struct BBOnlineSquare: Hashable, Codable, Sendable {
    var x: Int
    var y: Int
    /// Side of a square, km.
    static let sideKm = 3.0
    private static let kmPerDegree = 111.32

    /// Rounds a location down to its square on the phone. Rows are fixed bands of latitude; columns use the
    /// row's own centre latitude, so every point in a square maps to the same pair.
    static func from(latitude: Double, longitude: Double) -> BBOnlineSquare {
        let lat = min(max(latitude, -89.9), 89.9)
        let y = Int(floor(lat * kmPerDegree / sideKm))
        let centreLat = (Double(y) + 0.5) * sideKm / kmPerDegree
        let kmPerLon = max(kmPerDegree * cos(centreLat * .pi / 180), 0.001)
        var lon = longitude.truncatingRemainder(dividingBy: 360)
        if lon < -180 { lon += 360 }
        if lon >= 180 { lon -= 360 }
        let x = Int(floor(lon * kmPerLon / sideKm))
        return BBOnlineSquare(x: x, y: y)
    }

    /// Squares within `rings` of this one (rings 0 = only this square).
    func neighbourhood(rings: Int) -> [BBOnlineSquare] {
        let r = max(rings, 0)
        return (-r...r).flatMap { dy in (-r...r).map { dx in BBOnlineSquare(x: x + dx, y: y + dy) } }
    }
}

/// Random, per session, never stored, never tied to the person or the phone.
nonisolated struct BBOnlineSessionID: Hashable, Codable, Sendable {
    var raw: String
    static func fresh() -> BBOnlineSessionID {
        BBOnlineSessionID(raw: (0..<16).map { _ in String(format: "%02x", UInt8.random(in: 0...255)) }.joined())
    }
}

/// The only thing the phone would send to say where it is: the square and the session ID.
nonisolated struct BBOnlineHello: Codable, Equatable, Sendable {
    var square: BBOnlineSquare
    var session: BBOnlineSessionID
}

/// A strike the server fires to a whole square: same moment, same seed, so every sky shows the same bolt.
nonisolated struct BBOnlineStrike: Codable, Equatable, Sendable {
    var square: BBOnlineSquare
    /// Server time (s since 1970) the bolt lands.
    var fireAt: Double
    var seed: UInt64
    var power: Float

    /// Local time to fire, given the measured server clock offset (server - local).
    func localFireTime(clockOffset: Double) -> Double { fireAt - clockOffset }
}

/// How near the other phone is, as the phones themselves measured it over Apple's short-range radio.
nonisolated enum BBNearby: Equatable, Sendable {
    /// No radio confirmation: only the shared square.
    case sameSquare
    /// Confirmed by the two phones, distance in metres.
    case confirmed(metres: Double)
}

/// Post reach: the closer you were, the further it travels (rings of squares around yours).
nonisolated enum BBPostReach {
    static func rings(for nearby: BBNearby) -> Int {
        switch nearby {
        case .sameSquare: return 0
        case .confirmed(let m) where m <= 1: return 3
        case .confirmed(let m) where m <= 3: return 2
        case .confirmed(let m) where m <= 10: return 1
        case .confirmed: return 0
        }
    }
}

/// An anonymous Post. No name, no account, no coordinate.
nonisolated struct BBOnlinePost: Codable, Equatable, Sendable {
    var id: String
    var square: BBOnlineSquare
    var rings: Int
    var text: String
}

/// What a transport would do. The only implementation is `Off`, which does nothing.
protocol BBOnlineTransport: AnyObject {
    func hello(_ h: BBOnlineHello)
    func send(_ post: BBOnlinePost)
    func block(postID: String)
    func report(postID: String)
    var onStrike: ((BBOnlineStrike) -> Void)? { get set }
    var onPost: ((BBOnlinePost) -> Void)? { get set }
}

final class BBOnlineOffTransport: BBOnlineTransport {
    func hello(_ h: BBOnlineHello) {}
    func send(_ post: BBOnlinePost) {}
    func block(postID: String) {}
    func report(postID: String) {}
    var onStrike: ((BBOnlineStrike) -> Void)?
    var onPost: ((BBOnlinePost) -> Void)?
}
#endif
