// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Files on this device only. Data Protection on every file (encrypted at rest by iOS, readable after first unlock so
// the nightly tidy can run while charging), excluded from iCloud and device backups, never sent anywhere.

import Foundation

public struct CoreStorage: Sendable {
    public let directory: URL
    public let protection: FileProtectionType

    public init(directory: URL, protection: FileProtectionType = .completeUntilFirstUserAuthentication) {
        self.directory = directory
        self.protection = protection
    }

    /// Application Support/InlySICore (Admin today; the public app gets the same path when it adopts the core).
    public static func standardDirectory() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return base.appendingPathComponent("InlySICore", isDirectory: true)
    }

    public var eventsURL: URL { directory.appendingPathComponent("events.v1.jsonl") }
    public var factsURL: URL { directory.appendingPathComponent("facts.v1.json") }
    public var permissionsURL: URL { directory.appendingPathComponent("permissions.v1.json") }
    public var tidyBackupURL: URL { directory.appendingPathComponent("tidy-backup.v1.json") }
    public var networkURL: URL { directory.appendingPathComponent("network.v1.jsonl") }

    func prepare() throws {
        let fm = FileManager.default
        if !fm.fileExists(atPath: directory.path) {
            try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        var d = directory
        var v = URLResourceValues()
        v.isExcludedFromBackup = true
        try? d.setResourceValues(v)
        #if os(iOS)
        try? fm.setAttributes([.protectionKey: protection], ofItemAtPath: directory.path)
        #endif
    }

    func writeAtomic(_ data: Data, to url: URL) throws {
        try prepare()
        var opts: Data.WritingOptions = [.atomic]
        #if os(iOS)
        switch protection {
        case .complete: opts.insert(.completeFileProtection)
        case .completeUnlessOpen: opts.insert(.completeFileProtectionUnlessOpen)
        default: opts.insert(.completeFileProtectionUntilFirstUserAuthentication)
        }
        #endif
        try data.write(to: url, options: opts)
    }

    func append(line: Data, to url: URL) throws {
        try prepare()
        let fm = FileManager.default
        if !fm.fileExists(atPath: url.path) {
            try writeAtomic(line, to: url)
            return
        }
        let h = try FileHandle(forWritingTo: url)
        defer { try? h.close() }
        try h.seekToEnd()
        try h.write(contentsOf: line)
    }

    func read(_ url: URL) -> Data? { try? Data(contentsOf: url) }

    func remove(_ url: URL) { try? FileManager.default.removeItem(at: url) }

    func bytes() -> Int {
        [eventsURL, factsURL, permissionsURL, tidyBackupURL, networkURL].reduce(0) { sum, u in
            sum + ((try? FileManager.default.attributesOfItem(atPath: u.path)[.size] as? Int) ?? 0)
        }
    }

    func protectionOf(_ url: URL) -> FileProtectionType? {
        (try? FileManager.default.attributesOfItem(atPath: url.path))?[.protectionKey] as? FileProtectionType
    }
}

enum CoreJSON {
    static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.sortedKeys]
        return e
    }()
    static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()
}
