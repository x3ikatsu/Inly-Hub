import Foundation

public nonisolated struct BBSISaved: Codable, Equatable, Sendable {
    public static let currentVersion = 1
    public var version: Int
    public var timeline: BBSITimeline
    /// Sub-step remainder so the resumed frame is the exact same frame.
    public var accumulator: Double
    public var audio: BBSIAudioState
    public var savedAt: Date
}

/// Stay persistence. One file, binary plist, in Application Support (not
/// backed up to iCloud, never leaves the device). Cleared when an Enough
/// completes, or from Settings via `BBSIStore.standard.clear()`.
public nonisolated struct BBSIStore: Sendable {
    public let url: URL

    public init(directory: URL) {
        url = directory.appendingPathComponent("bbsi-stay.plist")
    }

    public static var standard: BBSIStore {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return BBSIStore(directory: base.appendingPathComponent("BBSI", isDirectory: true))
    }

    public var hasStay: Bool { FileManager.default.fileExists(atPath: url.path) }

    public func save(_ s: BBSISaved) throws {
        let dir = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var d = dir
        try? d.setResourceValues(values)
        let enc = PropertyListEncoder()
        enc.outputFormat = .binary
        let data = try enc.encode(s)
        try data.write(to: url, options: [.atomic, .completeFileProtection])
    }

    public func load() -> BBSISaved? {
        // A save written before the switch to the strongest file lock keeps its old lock
        // until it is written again, so raise it to .complete as soon as it is read.
        if FileManager.default.fileExists(atPath: url.path) {
            try? FileManager.default.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: url.path)
        }
        guard let data = try? Data(contentsOf: url),
              let s = try? PropertyListDecoder().decode(BBSISaved.self, from: data),
              s.version == BBSISaved.currentVersion
        else { return nil }
        return s
    }

    public func clear() {
        try? FileManager.default.removeItem(at: url)
    }
}
