import Foundation

/// Bytes that were hashed. The model and tokenizer are built only from these.
public struct InlyVerifiedBundle: Equatable, Sendable {
    public var modelID: String
    public var sha256: String
    public var files: [String: Data]
}

/// Result of comparing a bundle with the hash compiled into the app.
public enum InlyBundleVerdict: Equatable, Sendable {
    case verified(InlyVerifiedBundle)
    case refused(InlyBundleRefusal)

    public var logLine: String {
        switch self {
        case .verified(let bundle):
            return "model=\(bundle.modelID) sha=\(bundle.sha256)"
        case .refused(let reason):
            return "model=basic reason=\(reason.rawValue)"
        }
    }

    public var loads: Bool {
        if case .verified = self { return true }
        return false
    }
}

public enum InlyBundleRefusal: String, Equatable, Sendable {
    case bundleMissing = "bundle-missing"
    case missingHash = "missing-hash"
    case checksumMismatch = "checksum-mismatch"
    case configInvalid = "config-invalid"
    case tensorInvalid = "tensor-invalid"
    case loadFailed = "load-failed"
}

/// The bundle hash is the SHA-256 of `CHECKSUMS.sha256` itself.
/// `expectedSHA256` is the constant compiled into the app, never a value read from the bundle.
public enum InlyBundleCheck {
    public static func verify(bundle: URL?, expectedSHA256: String) -> InlyBundleVerdict {
        let pinned = expectedSHA256.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard pinned.count == 64, pinned.allSatisfy({ $0.isHexDigit }) else {
            return .refused(.missingHash)
        }
        guard let bundle, FileManager.default.fileExists(atPath: bundle.path) else {
            return .refused(.bundleMissing)
        }
        let checksURL = bundle.appendingPathComponent("CHECKSUMS.sha256")
        guard let checks = try? InlySHA256.readAndHash(checksURL) else {
            return .refused(.checksumMismatch)
        }
        guard checks.hex == pinned else { return .refused(.checksumMismatch) }
        guard let text = String(data: checks.data, encoding: .utf8) else { return .refused(.checksumMismatch) }
        var files: [String: Data] = [:]
        for line in text.split(whereSeparator: \.isNewline) {
            let parts = line.split(separator: " ", omittingEmptySubsequences: true)
            guard parts.count >= 2, parts[0].count == 64 else { return .refused(.checksumMismatch) }
            let name = String(parts[1])
            guard name != "CHECKSUMS.sha256", !name.contains("/"), !name.contains("..") else {
                return .refused(.checksumMismatch)
            }
            let file = bundle.appendingPathComponent(name)
            guard let read = try? InlySHA256.readAndHash(file), read.hex == String(parts[0]).lowercased() else {
                return .refused(.checksumMismatch)
            }
            files[name] = read.data
        }
        guard let configData = files["config.json"], let _ = files["tokenizer.json"], files["PROVENANCE.txt"] != nil else {
            return .refused(.checksumMismatch)
        }
        guard let parsed = try? InlyModel.parseConfig(configData) else { return .refused(.configInvalid) }
        guard files[parsed.weightsName] != nil else { return .refused(.checksumMismatch) }
        return .verified(InlyVerifiedBundle(modelID: parsed.config.modelID, sha256: checks.hex, files: files))
    }
}
