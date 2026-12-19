// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Signed SHA-256 release integrity verifier (Inly Security Guard Spec §2).
//
// Fails closed on:
//   - Non-HTTPS or non-allowlisted download host (or URL with userinfo)
//   - Unknown/unpinned signing keyID or malformed Ed25519 public key / signature
//   - Invalid Ed25519 signature over canonical release manifest
//   - SHA-256 digest mismatch against downloaded artifact bytes

import Foundation
import CryptoKit

/// Detached signed manifest published alongside every Inly binary/installer/update.
public nonisolated struct InlyReleaseManifest: Codable, Equatable, Sendable {
    public let artifactName: String
    public let version: String
    public let sha256Hex: String
    public let downloadURL: URL
    public let keyID: String
    public let ed25519SignatureBase64: String
    /// Reserved for hybrid Ed25519 + ML-DSA-65 signature once PQ signing ships.
    public let pqSignatureBase64: String?
    public let issuedAtISO8601: String

    public init(
        artifactName: String,
        version: String,
        sha256Hex: String,
        downloadURL: URL,
        keyID: String,
        ed25519SignatureBase64: String,
        pqSignatureBase64: String? = nil,
        issuedAtISO8601: String
    ) {
        self.artifactName = artifactName
        self.version = version
        self.sha256Hex = sha256Hex
        self.downloadURL = downloadURL
        self.keyID = keyID
        self.ed25519SignatureBase64 = ed25519SignatureBase64
        self.pqSignatureBase64 = pqSignatureBase64
        self.issuedAtISO8601 = issuedAtISO8601
    }

    /// Length-prefixed canonical UTF-8 bytes signed by Inly's release signing key (unambiguous, collision-free).
    public var canonicalSigningPayload: Data {
        let fields = [
            "inly-release-v1",
            artifactName,
            version,
            sha256Hex.lowercased(),
            downloadURL.absoluteString,
            keyID,
            issuedAtISO8601
        ]
        var out = Data()
        for field in fields {
            let utf8 = Data(field.utf8)
            var lengthBE = UInt32(utf8.count).bigEndian
            withUnsafeBytes(of: &lengthBE) { out.append(contentsOf: $0) }
            out.append(utf8)
        }
        return out
    }
}

/// Pinned Inly release signing public key (Ed25519 raw 32-byte representation).
public nonisolated struct InlyPinnedReleaseKey: Equatable, Sendable {
    public let keyID: String
    public let ed25519PublicKeyRaw: Data

    public init(keyID: String, ed25519PublicKeyRaw: Data) {
        self.keyID = keyID
        self.ed25519PublicKeyRaw = ed25519PublicKeyRaw
    }
}

/// Verified artifact receipt minted exclusively by InlyReleaseVerifier.
public nonisolated struct InlyVerifiedReleaseArtifact: Sendable, Equatable {
    public let artifactName: String
    public let version: String
    public let sha256Hex: String
    public let keyID: String
    public let verifiedAt: Date

    fileprivate init(
        artifactName: String,
        version: String,
        sha256Hex: String,
        keyID: String,
        verifiedAt: Date = Date()
    ) {
        self.artifactName = artifactName
        self.version = version
        self.sha256Hex = sha256Hex
        self.keyID = keyID
        self.verifiedAt = verifiedAt
    }
}

public nonisolated enum InlyReleaseVerificationError: Error, Equatable, Sendable {
    case nonHTTPSDownloadURL
    case downloadURLHasCredentials
    case disallowedDownloadHost(String)
    case disallowedDownloadPort(Int)
    case invalidManifestFields
    case unknownSigningKey(String)
    case invalidPinnedPublicKey
    case invalidSignatureEncoding
    case signatureVerificationFailed
    case sha256Mismatch(expected: String, actual: String)
}

/// Fail-closed verifier for signed Inly release manifests + SHA-256 artifact digests.
public nonisolated enum InlyReleaseVerifier {
    public static let defaultAllowedDownloadHosts: Set<String> = [
        "releases.inlysi.us",
        "updates.inlysi.us"
    ]

    public static func sha256Hex(of data: Data) -> String {
        let digest = SHA256.hash(data: data)
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    public static func verify(
        artifactData: Data,
        manifest: InlyReleaseManifest,
        pinnedKeys: [InlyPinnedReleaseKey],
        allowedDownloadHosts: Set<String> = defaultAllowedDownloadHosts
    ) throws -> InlyVerifiedReleaseArtifact {
        // 1. Validate download host allowlist (HTTPS only, no userinfo).
        guard manifest.downloadURL.scheme?.lowercased() == "https" else {
            throw InlyReleaseVerificationError.nonHTTPSDownloadURL
        }
        if manifest.downloadURL.user != nil || manifest.downloadURL.password != nil {
            throw InlyReleaseVerificationError.downloadURLHasCredentials
        }
        if let port = manifest.downloadURL.port, port != 443 {
            throw InlyReleaseVerificationError.disallowedDownloadPort(port)
        }
        guard var host = manifest.downloadURL.host?.lowercased(), !host.isEmpty else {
            throw InlyReleaseVerificationError.disallowedDownloadHost("")
        }
        if host.hasSuffix(".") {
            host.removeLast()
        }
        guard !host.isEmpty, !host.hasSuffix(".") else {
            throw InlyReleaseVerificationError.disallowedDownloadHost(host)
        }
        let normalizedAllowed = Set(allowedDownloadHosts.map {
            let lowered = $0.lowercased()
            return lowered.hasSuffix(".") ? String(lowered.dropLast()) : lowered
        })
        guard normalizedAllowed.contains(host) else {
            throw InlyReleaseVerificationError.disallowedDownloadHost(host)
        }

        // 2. Validate manifest metadata (non-empty, no newlines/control chars) and expected SHA-256 format.
        let expectedHex = manifest.sha256Hex.lowercased()
        let textFields = [manifest.artifactName, manifest.version, manifest.keyID, manifest.issuedAtISO8601]
        let hasControlOrNewline = textFields.contains { field in
            field.unicodeScalars.contains { $0.value < 0x20 || ($0.value >= 0x7F && $0.value <= 0x9F) }
        }
        guard !hasControlOrNewline,
              textFields.allSatisfy({ !$0.isEmpty }),
              expectedHex.count == 64,
              expectedHex.allSatisfy({ $0.isHexDigit }) else {
            throw InlyReleaseVerificationError.invalidManifestFields
        }

        // 3. Look up pinned Ed25519 signing key.
        guard let pinned = pinnedKeys.first(where: { $0.keyID == manifest.keyID }) else {
            throw InlyReleaseVerificationError.unknownSigningKey(manifest.keyID)
        }
        let publicKey: Curve25519.Signing.PublicKey
        do {
            publicKey = try Curve25519.Signing.PublicKey(rawRepresentation: pinned.ed25519PublicKeyRaw)
        } catch {
            throw InlyReleaseVerificationError.invalidPinnedPublicKey
        }

        // 4. Verify Ed25519 signature over canonical manifest payload.
        guard let signatureData = Data(base64Encoded: manifest.ed25519SignatureBase64),
              signatureData.count == 64 else {
            throw InlyReleaseVerificationError.invalidSignatureEncoding
        }
        guard publicKey.isValidSignature(signatureData, for: manifest.canonicalSigningPayload) else {
            throw InlyReleaseVerificationError.signatureVerificationFailed
        }

        // 5. Verify SHA-256 digest of the artifact bytes (constant-time equality).
        let actualHex = sha256Hex(of: artifactData)
        guard constantTimeEquals(expectedHex, actualHex) else {
            throw InlyReleaseVerificationError.sha256Mismatch(expected: expectedHex, actual: actualHex)
        }

        return InlyVerifiedReleaseArtifact(
            artifactName: manifest.artifactName,
            version: manifest.version,
            sha256Hex: actualHex,
            keyID: manifest.keyID
        )
    }

    private static func constantTimeEquals(_ a: String, _ b: String) -> Bool {
        let aBytes = Array(a.utf8)
        let bBytes = Array(b.utf8)
        guard aBytes.count == bBytes.count else { return false }
        var diff: UInt8 = 0
        for i in 0..<aBytes.count {
            diff |= aBytes[i] ^ bBytes[i]
        }
        return diff == 0
    }
}
