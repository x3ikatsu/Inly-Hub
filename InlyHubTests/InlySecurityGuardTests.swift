// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Unit tests for Inly Security Guard Spec (Dec 19, 2026):
//   - Progressive per-surface opt-in permission store + ISS gate
//   - Signed SHA-256 release verification
//   - Unicode Variation Selector / Tag smuggling strip + UTF-8 byte cap

import XCTest
import CryptoKit
@testable import InlyHub

nonisolated final class InlySecurityGuardTests: XCTestCase {

    private func makeTempStoreURL() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("inly-perm-test-\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent("surface-permissions.json")
    }

    // MARK: - Progressive Per-Surface Opt-In Permissions (§3)

    func testDefaultDenyAcrossAllSurfacesAndCapabilities() {
        let store = InlyHubPermissionStore(storageURL: makeTempStoreURL())
        for surface in InlyHubSurface.allCases {
            for cap in InlyHubCapability.allCases {
                XCTAssertFalse(store.isGranted(cap, on: surface))
                XCTAssertThrowsError(try InlyISSPermissionGate.authorize(cap, on: surface, using: store))
            }
        }
    }

    func testGrantIsStrictlyScopedToSingleSurfaceAndCapability() throws {
        let store = InlyHubPermissionStore(storageURL: makeTempStoreURL())
        store.grant(.camera, on: .feed)

        // Granted pair succeeds through ISS gate.
        let auth = try InlyISSPermissionGate.authorize(.camera, on: .feed, using: store)
        XCTAssertEqual(auth.surface, .feed)
        XCTAssertEqual(auth.capability, .camera)

        // Same capability on another surface remains denied.
        XCTAssertFalse(store.isGranted(.camera, on: .luv))
        XCTAssertThrowsError(try InlyISSPermissionGate.authorize(.camera, on: .luv, using: store))

        // Different capability on same surface remains denied.
        XCTAssertFalse(store.isGranted(.microphone, on: .feed))
        XCTAssertThrowsError(try InlyISSPermissionGate.authorize(.microphone, on: .feed, using: store))
    }

    func testRevokeImmediatelyFailsClosedAndPersistsBackupExclusion() throws {
        let url = makeTempStoreURL()
        let store = InlyHubPermissionStore(storageURL: url)
        store.grant(.webSearch, on: .search)
        XCTAssertTrue(store.isGranted(.webSearch, on: .search))

        // Verify persisted file excludes backup and reloads cleanly.
        let values = try url.resourceValues(forKeys: [.isExcludedFromBackupKey])
        XCTAssertEqual(values.isExcludedFromBackup, true)

        let reloaded = InlyHubPermissionStore(storageURL: url)
        XCTAssertTrue(reloaded.isGranted(.webSearch, on: .search))

        // One-tap revoke fails closed immediately.
        reloaded.revoke(.webSearch, on: .search)
        XCTAssertFalse(reloaded.isGranted(.webSearch, on: .search))
        XCTAssertThrowsError(try InlyISSPermissionGate.authorize(.webSearch, on: .search, using: reloaded))
    }

    func testCorruptPermissionFileFailsClosedToDefaultDeny() throws {
        let url = makeTempStoreURL()
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("not-valid-json{{{".utf8).write(to: url)

        let store = InlyHubPermissionStore(storageURL: url)
        XCTAssertFalse(store.isGranted(.camera, on: .feed))
    }

    // MARK: - Signed SHA-256 Release Verification (§2)

    private func makeSignedManifest(
        artifactData: Data,
        signingKey: Curve25519.Signing.PrivateKey,
        downloadURL: URL = URL(string: "https://releases.inlysi.us/hub/InlyHub-1.0.0.ipa")!,
        keyID: String = "inly-rel-2026-01",
        overrideHash: String? = nil
    ) throws -> InlyReleaseManifest {
        let hex = overrideHash ?? InlyReleaseVerifier.sha256Hex(of: artifactData)
        let unsigned = InlyReleaseManifest(
            artifactName: "InlyHub-1.0.0.ipa",
            version: "1.0.0",
            sha256Hex: hex,
            downloadURL: downloadURL,
            keyID: keyID,
            ed25519SignatureBase64: "",
            issuedAtISO8601: "2026-12-19T16:15:00Z"
        )
        let sig = try signingKey.signature(for: unsigned.canonicalSigningPayload)
        return InlyReleaseManifest(
            artifactName: unsigned.artifactName,
            version: unsigned.version,
            sha256Hex: unsigned.sha256Hex,
            downloadURL: unsigned.downloadURL,
            keyID: unsigned.keyID,
            ed25519SignatureBase64: sig.base64EncodedString(),
            issuedAtISO8601: unsigned.issuedAtISO8601
        )
    }

    func testValidSignedReleasePassesVerification() throws {
        let key = Curve25519.Signing.PrivateKey()
        let payload = Data("inly-hub-binary-payload-v1".utf8)
        let manifest = try makeSignedManifest(artifactData: payload, signingKey: key)
        let pinned = [InlyPinnedReleaseKey(keyID: "inly-rel-2026-01", ed25519PublicKeyRaw: key.publicKey.rawRepresentation)]

        let receipt = try InlyReleaseVerifier.verify(artifactData: payload, manifest: manifest, pinnedKeys: pinned)
        XCTAssertEqual(receipt.artifactName, "InlyHub-1.0.0.ipa")
        XCTAssertEqual(receipt.sha256Hex, InlyReleaseVerifier.sha256Hex(of: payload))
    }

    func testTamperedArtifactPayloadFailsClosed() throws {
        let key = Curve25519.Signing.PrivateKey()
        let payload = Data("clean-release".utf8)
        let manifest = try makeSignedManifest(artifactData: payload, signingKey: key)
        let pinned = [InlyPinnedReleaseKey(keyID: "inly-rel-2026-01", ed25519PublicKeyRaw: key.publicKey.rawRepresentation)]

        let tampered = Data("hijacked-release".utf8)
        XCTAssertThrowsError(try InlyReleaseVerifier.verify(artifactData: tampered, manifest: manifest, pinnedKeys: pinned))
    }

    func testWrongSigningKeyOrDisallowedHostFailsClosed() throws {
        let realKey = Curve25519.Signing.PrivateKey()
        let attackerKey = Curve25519.Signing.PrivateKey()
        let payload = Data("release-bytes".utf8)

        let pinned = [InlyPinnedReleaseKey(keyID: "inly-rel-2026-01", ed25519PublicKeyRaw: realKey.publicKey.rawRepresentation)]
        let badSigManifest = try makeSignedManifest(artifactData: payload, signingKey: attackerKey)
        XCTAssertThrowsError(try InlyReleaseVerifier.verify(artifactData: payload, manifest: badSigManifest, pinnedKeys: pinned))

        let badHostManifest = try makeSignedManifest(
            artifactData: payload,
            signingKey: realKey,
            downloadURL: URL(string: "https://evil-mirror.example.com/InlyHub.ipa")!
        )
        XCTAssertThrowsError(try InlyReleaseVerifier.verify(artifactData: payload, manifest: badHostManifest, pinnedKeys: pinned))
    }

    // MARK: - Unicode Variation Selector / Tag Smuggling Strip

    func testStripInvisibleUnicodeRemovesVariationSelectorsTagsAndEnforcesUTF8Cap() {
        let smuggled = "Hi\u{FE0F}\u{E0041}\u{E0100}!"
        XCTAssertEqual(InlyWebPipeTextChecks.stripInvisibleUnicode(smuggled), "Hi!")

        let longText = String(repeating: "a", count: 200)
        let capped = InlyWebPipeTextChecks.stripInvisibleUnicode(longText, maxUTF8Bytes: 32)
        XCTAssertEqual(capped.utf8.count, 32)
    }

    func testUnknownPermissionSchemaVersionFailsClosed() throws {
        let url = makeTempStoreURL()
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let futureJSON = #"{"version":99,"grants":[{"surface":"feed","capability":"camera","grantedAt":0}]}"#
        try Data(futureJSON.utf8).write(to: url)

        let store = InlyHubPermissionStore(storageURL: url)
        XCTAssertFalse(store.isGranted(.camera, on: .feed))
    }

    func testDisallowedPortAndControlCharsFailClosedAndTrailingDotNormalizes() throws {
        let key = Curve25519.Signing.PrivateKey()
        let payload = Data("release-bytes-v2".utf8)
        let pinned = [InlyPinnedReleaseKey(keyID: "inly-rel-2026-01", ed25519PublicKeyRaw: key.publicKey.rawRepresentation)]

        // Non-443 port must fail closed.
        let badPort = try makeSignedManifest(
            artifactData: payload,
            signingKey: key,
            downloadURL: URL(string: "https://releases.inlysi.us:8443/hub/InlyHub.ipa")!
        )
        XCTAssertThrowsError(try InlyReleaseVerifier.verify(artifactData: payload, manifest: badPort, pinnedKeys: pinned))

        // Trailing dot on allowlisted host normalizes cleanly.
        let trailingDot = try makeSignedManifest(
            artifactData: payload,
            signingKey: key,
            downloadURL: URL(string: "https://releases.inlysi.us./hub/InlyHub.ipa")!
        )
        _ = try InlyReleaseVerifier.verify(artifactData: payload, manifest: trailingDot, pinnedKeys: pinned)

        // Newline/control char in keyID/artifactName must fail closed.
        let badFieldUnsigned = InlyReleaseManifest(
            artifactName: "InlyHub\nEvil.ipa",
            version: "1.0.0",
            sha256Hex: InlyReleaseVerifier.sha256Hex(of: payload),
            downloadURL: URL(string: "https://releases.inlysi.us/hub/InlyHub.ipa")!,
            keyID: "inly-rel-2026-01",
            ed25519SignatureBase64: "",
            issuedAtISO8601: "2026-12-19T16:15:00Z"
        )
        let sig = try key.signature(for: badFieldUnsigned.canonicalSigningPayload)
        let badFieldManifest = InlyReleaseManifest(
            artifactName: badFieldUnsigned.artifactName,
            version: badFieldUnsigned.version,
            sha256Hex: badFieldUnsigned.sha256Hex,
            downloadURL: badFieldUnsigned.downloadURL,
            keyID: badFieldUnsigned.keyID,
            ed25519SignatureBase64: sig.base64EncodedString(),
            issuedAtISO8601: badFieldUnsigned.issuedAtISO8601
        )
        XCTAssertThrowsError(try InlyReleaseVerifier.verify(artifactData: payload, manifest: badFieldManifest, pinnedKeys: pinned))
    }
}
