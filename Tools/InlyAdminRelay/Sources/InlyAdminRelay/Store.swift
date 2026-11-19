// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Relay state on the Mac. Secrets live in ~/Library/Application Support/InlyAdminRelay with 0600 permissions.
// Nothing here is ever printed: logs show only fingerprints.

import Foundation

struct Pairing: Codable {
    var deviceId: String
    var deviceName: String
    var key: Data
    var pairedAt: Date
}

struct PairWindow: Codable {
    var code: String
    var expires: Date
    var used: Bool
}

enum Store {
    static var dir: URL {
        let d = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/InlyAdminRelay", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        return d
    }
    static var pairingURL: URL { dir.appendingPathComponent("pairing.json") }
    static var windowURL: URL { dir.appendingPathComponent("pair-window.json") }
    static var relayIdURL: URL { dir.appendingPathComponent("relay-id") }

    static func writePrivate(_ data: Data, to url: URL) throws {
        let tmp = url.appendingPathExtension("tmp")
        FileManager.default.createFile(atPath: tmp.path, contents: nil, attributes: [.posixPermissions: 0o600])
        try data.write(to: tmp, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: tmp.path)
        if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
        try FileManager.default.moveItem(at: tmp, to: url)
    }

    static var relayId: String {
        if let s = try? String(contentsOf: relayIdURL, encoding: .utf8), !s.isEmpty { return s.trimmingCharacters(in: .whitespacesAndNewlines) }
        let id = "relay-" + AdminWire.random(8).map { String(format: "%02x", $0) }.joined()
        try? writePrivate(Data(id.utf8), to: relayIdURL)
        return id
    }

    static func loadPairing() -> Pairing? {
        guard let d = try? Data(contentsOf: pairingURL) else { return nil }
        return try? AdminCoding.decode(Pairing.self, d)
    }
    static func savePairing(_ p: Pairing) throws { try writePrivate(try AdminCoding.encode(p), to: pairingURL) }
    static func unpair() { try? FileManager.default.removeItem(at: pairingURL) }

    static func openWindow(minutes: Double = 5) throws -> PairWindow {
        var g = SystemRandomNumberGenerator()
        let code = String(format: "%06d", Int.random(in: 0...999_999, using: &g))
        let w = PairWindow(code: code, expires: Date().addingTimeInterval(minutes * 60), used: false)
        try writePrivate(try AdminCoding.encode(w), to: windowURL)
        return w
    }
    /// Takes the one-time code. A window can be used for exactly one attempt.
    static func consumeWindow() -> String? {
        guard let d = try? Data(contentsOf: windowURL), let w = try? AdminCoding.decode(PairWindow.self, d) else { return nil }
        try? FileManager.default.removeItem(at: windowURL)
        guard !w.used, w.expires > Date() else { return nil }
        return w.code
    }
}

func log(_ s: String) {
    let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd HH:mm:ss"
    FileHandle.standardError.write(Data("[\(f.string(from: Date()))] \(s)\n".utf8))
}
