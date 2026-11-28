// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Which on-device model this launch actually used. Internal only. Nothing here is shown in the app.

import CryptoKit
import Foundation
import os

nonisolated enum InlySIModelProvenance {
    /// v2r2 LoRA file `lora/adapters.safetensors`.
    static let v2r2SHA256 = "0467417c6e5c45ed10c9df42ac1b3e833d22ed70c1deeda1d852dd0ed44c60a8"
    /// Known digest of the base weights. Not hashed at launch. Logs say `base_sha256=expected`.
    static let knownBaseSHA256 = "30a8de03e7aef1bf97e0be9e926fdf27860e750e835ce14bba4e38c9ac0d2692"

    nonisolated static let log = Logger(subsystem: "com.inly.hub", category: "model")

    /// The weights in use, and the adapter beside them. This build never applies the adapter.
    struct Loaded: Equatable, Sendable {
        var model: String
        var adapter: Adapter
        /// "expected" until a launch hashes the base file. This build does not.
        var baseSHA256: String

        static func base(_ adapter: Adapter) -> Loaded {
            Loaded(model: "base", adapter: adapter, baseSHA256: "expected")
        }
    }

    /// Why the weights will not load this launch. Nil when a device load may still run.
    static func loadSkipReason(simulator: Bool, bundled: Bool, lowPower: Bool, memoryTight: Bool) -> String? {
        if simulator { return "simulator" }
        if !bundled { return "not-bundled" }
        if lowPower { return "low-power" }
        if memoryTight { return "memory" }
        return nil
    }

    static func noteModelDidNotLoad(_ reason: String) {
        store.noteSkip(reason)
    }

    enum Adapter: Equatable, Sendable {
        case verifiedNotApplied(adapterSHA256: String)
        case missing
        case mismatch
        case error

        var logToken: String {
            switch self {
            case .verifiedNotApplied: "verified-not-applied"
            case .missing: "missing"
            case .mismatch: "mismatch"
            case .error: "error"
            }
        }
    }

    /// Base weights, plus whether the adapter file matched. Nil until this launch has checked.
    static var loaded: Loaded? { store.loaded }

    /// Streamed SHA-256, off the main thread, cached for this launch.
    /// A match is recorded as verified and not applied. Nothing here loads LoRA weights.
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
            return .base(.missing)
        }
        do {
            let hex = try sha256Hex(url, chunkBytes: chunkBytes)
            if hex == expected { return .base(.verifiedNotApplied(adapterSHA256: hex)) }
            return .base(.mismatch)
        } catch {
            return .base(.error)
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
        private var loggedSkip = false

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
            let marker = outcome.baseSHA256
            switch outcome.adapter {
            case .verifiedNotApplied(let sha):
                log.info("model=base adapter=verified-not-applied adapter_sha256=\(sha, privacy: .public) base_sha256=\(marker, privacy: .public)")
            case .missing, .mismatch, .error:
                let token = outcome.adapter.logToken
                log.info("model=base adapter=\(token, privacy: .public) base_sha256=\(marker, privacy: .public)")
            }
        }

        func noteSkip(_ reason: String) {
            lock.lock()
            let first = !loggedSkip
            loggedSkip = true
            lock.unlock()
            guard first else { return }
            log.info("model=base load=\(reason, privacy: .public) base_sha256=expected")
        }

        func reset() {
            lock.lock()
            byPath.removeAll()
            value = nil
            logged = false
            loggedSkip = false
            lock.unlock()
        }
    }
}
