import Foundation

/// Result of comparing a bundle with the hash compiled into the app.
public enum InlyBundleVerdict: Equatable, Sendable {
    case verified(modelID: String, sha256: String)
    case refused(InlyBundleRefusal)

    public var logLine: String {
        switch self {
        case .verified(let modelID, let sha):
            return "model=\(modelID) sha=\(sha)"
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
            return .refused(.checksumMismatch)
        }
        guard let bundle, FileManager.default.fileExists(atPath: bundle.path) else {
            return .refused(.bundleMissing)
        }
        let checksURL = bundle.appendingPathComponent("CHECKSUMS.sha256")
        guard let checks = try? Data(contentsOf: checksURL) else {
            return .refused(.checksumMismatch)
        }
        let bundleSHA = InlySHA256.hex(checks)
        guard bundleSHA == pinned else { return .refused(.checksumMismatch) }
        guard let text = String(data: checks, encoding: .utf8) else { return .refused(.checksumMismatch) }
        for line in text.split(whereSeparator: \.isNewline) {
            let parts = line.split(separator: " ", omittingEmptySubsequences: true)
            guard parts.count >= 2, parts[0].count == 64 else { return .refused(.checksumMismatch) }
            let name = String(parts[1])
            guard name != "CHECKSUMS.sha256" else { return .refused(.checksumMismatch) }
            let file = bundle.appendingPathComponent(name)
            guard let data = try? Data(contentsOf: file) else { return .refused(.checksumMismatch) }
            guard InlySHA256.hex(data) == String(parts[0]).lowercased() else { return .refused(.checksumMismatch) }
        }
        let modelID = readModelID(bundle) ?? "inly-scratch"
        return .verified(modelID: modelID, sha256: bundleSHA)
    }

    private static func readModelID(_ bundle: URL) -> String? {
        guard let data = try? Data(contentsOf: bundle.appendingPathComponent("config.json")),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let id = json["model_id"] as? String, !id.isEmpty else { return nil }
        return id
    }
}
