// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Bloodbook intro tape (H3r production, 30 s). v1 and v2 are both bundled; the shipped default is v1.
// Flip `BloodbookTapeVersion.current` to `.v2` only when Ry says v2 replaces v1. In DEBUG, `-inlyBloodbookTape v2`
// selects v2 without changing that default. Pure Foundation, so the Linux HubSuite can run it.
//
// Delivery is the already-muxed HEVC/AAC .mov from /workspace/inly/brand (hvc1, 1290x2796, 30 fps, AAC LC 48 kHz).
// The brand masters are copied as-is, never re-encoded.

import Foundation

nonisolated enum BloodbookTapeVersion: String, Equatable, Sendable {
    case v1
    case v2

    /// Shipped default. The one-line change that would make v2 the default is: `= .v2`.
    static let current: BloodbookTapeVersion = .v1

    /// DEBUG launch argument (`-inlyBloodbookTape v1|v2`). Same string as `InlySettingsKey.bloodbookTape`.
    static let launchArgumentKey = "inlyBloodbookTape"

    static let fileExtension = "mov"
    /// Both approved masters are 30.000 s.
    static let duration: TimeInterval = 30

    /// Bundle resource name, no extension.
    var resourceName: String {
        switch self {
        case .v1: "h3r-tape-bb"
        case .v2: "h3r-tape-bb-v2"
        }
    }

    /// Repo-relative path of the bundled master.
    var relativePath: String { "InlyHub/H3rTape/\(resourceName).\(Self.fileExtension)" }

    func url(in bundle: Bundle = .main) -> URL? {
        bundle.url(forResource: resourceName, withExtension: Self.fileExtension)
    }

    /// The version the player should use. `launchValue` is for tests; the app passes `nil` and, in DEBUG only,
    /// reads `-inlyBloodbookTape`. Release builds always use `current`.
    static func resolved(launchValue: String? = nil) -> BloodbookTapeVersion {
        let raw: String?
        if let launchValue {
            raw = launchValue
        } else {
            #if DEBUG
            raw = UserDefaults.standard.string(forKey: launchArgumentKey)
            #else
            raw = nil
            #endif
        }
        if let raw, let version = BloodbookTapeVersion(rawValue: raw) { return version }
        return current
    }
}
