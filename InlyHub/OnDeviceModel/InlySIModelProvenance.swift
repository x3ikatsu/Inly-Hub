// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Which on-device model this launch actually used. Internal only. Nothing here is shown in the app.

import CryptoKit
import Foundation
import os

nonisolated enum InlySIModelProvenance {
    /// v2r2 LoRA file `lora/adapters.safetensors`.
    static let v2r2SHA256 = "0467417c6e5c45ed10c9df42ac1b3e833d22ed70c1deeda1d852dd0ed44c60a8"
    /// Known digest of the base Granite weights. Not computed at launch.
    static let knownBaseSHA256 = "30a8de03e7aef1bf97e0be9e926fdf27860e750e835ce14bba4e38c9ac0d2692"
    static let baseSHA256Prefix = String(knownBaseSHA256.prefix(12))

    nonisolated static let log = Logger(subsystem: "com.inly.hub", category: "model")

    enum Reason: String, Equatable, Sendable {
        case missing, mismatch, error
    }

    enum Loaded: Equatable, Sendable {
        case v2r2(adapterSHA256: String)
        case base(reason: Reason, baseSHA256Prefix: String?)
    }

    /// Set once the launch has accepted v2r2 or stayed on base Granite. Nil before that decision.
    static var loaded: Loaded? { store.loaded }

    /// Streamed SHA-256, off the main thread, cached for this launch.
    /// A match is the only result that means the adapter may be applied.
    static func consider(adapter url: URL, expectedSHA256: String = v2r2SHA256, chunkBytes: Int = 1_048_576) async -> Loaded {
        if let hit = store.cached(url.path) { return hit }
        let expected = expectedSHA256.lowercased()
        let chunk = max(1, chunkBytes)
        let outcome = await Task.detached(priority: .utility) {
            evaluate(url: url, expected: expected, chunkBytes: chunk)
        }.value
        store.remember(path: url.path, outcome: outcome)
        return outcome
    }

    static func resetForTests() { store.reset() }

    private static func evaluate(url: URL, expected: String, chunkBytes: Int) -> Loaded {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), !isDir.boolValue else {
            return .base(reason: .missing, baseSHA256Prefix: baseSHA256Prefix)
        }
        do {
            let hex = try sha256Hex(url, chunkBytes: chunkBytes)
            if hex == expected { return .v2r2(adapterSHA256: hex) }
            return .base(reason: .mismatch, baseSHA256Prefix: baseSHA256Prefix)
        } catch {
            return .base(reason: .error, baseSHA256Prefix: baseSHA256Prefix)
        }
    }

    private static func sha256Hex(_ url: URL, chunkBytes: Int) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while true {
            guard let chunk = try handle.read(upToCount: chunkBytes) else { break }
            if chunk.isEmpty { break }
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private static let store = Store()

    private final class Store: @unchecked Sendable {
        private let lock = NSLock()
        private var byPath: [String: Loaded] = [:]
        private var value: Loaded?
        private var logged = false

        var loaded: Loaded? {
            lock.lock()
            defer { lock.unlock() }
            return value
        }

        func cached(_ path: String) -> Loaded? {
            lock.lock()
            defer { lock.unlock() }
            return byPath[path]
        }

        func remember(path: String, outcome: Loaded) {
            lock.lock()
            byPath[path] = outcome
            let shouldLog = !logged
            if shouldLog {
                value = outcome
                logged = true
            }
            lock.unlock()
            guard shouldLog else { return }
            switch outcome {
            case .v2r2(let sha):
                log.info("model=v2r2 adapter_sha256=\(sha, privacy: .public)")
            case .base(let reason, let prefix):
                if let prefix {
                    log.info("model=base reason=\(reason.rawValue, privacy: .public) base_sha256=\(prefix, privacy: .public)")
                } else {
                    log.info("model=base reason=\(reason.rawValue, privacy: .public)")
                }
            }
        }

        func reset() {
            lock.lock()
            byPath.removeAll()
            value = nil
            logged = false
            lock.unlock()
        }
    }
}
