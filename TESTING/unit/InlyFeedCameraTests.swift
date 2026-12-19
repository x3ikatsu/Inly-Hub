// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Unit tests for Unified Feed Camera privacy (EXIF/GPS strip, per-file photo & chunked video AES-GCM-256,
// guaranteed temp-file cleanup), InlyCameraQualityGovernor, InlyCameraSessionState, and capture-time
// provenance signing (ephemeral Ed25519 per capture).

import Foundation
import Crypto
import XCTest
@testable import InlyFeedCameraCore

final class InlyFeedCameraTests: XCTestCase {
    private let testVaultKey = Data((0..<32).map { UInt8(($0 &* 7 &+ 13) & 0xFF) })
    private let altVaultKey  = Data((0..<32).map { UInt8(($0 &* 11 &+ 3) & 0xFF) })

    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("inly-cam-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func makeJPEGSegment(marker: UInt8, payload: [UInt8]) -> [UInt8] {
        let len = payload.count + 2
        return [0xFF, marker, UInt8((len >> 8) & 0xFF), UInt8(len & 0xFF)] + payload
    }

    private func containsASCII(_ data: Data, _ needle: String) -> Bool {
        data.range(of: Data(needle.utf8)) != nil
    }

    private func makePNGChunk(type: String, payload: [UInt8]) -> [UInt8] {
        let len = UInt32(payload.count)
        let lenBytes: [UInt8] = [
            UInt8((len >> 24) & 0xFF),
            UInt8((len >> 16) & 0xFF),
            UInt8((len >> 8) & 0xFF),
            UInt8(len & 0xFF),
        ]
        let typeBytes = Array(type.utf8)
        let crcPlaceholder: [UInt8] = [0xDE, 0xAD, 0xBE, 0xEF]
        return lenBytes + typeBytes + payload + crcPlaceholder
    }

    // MARK: 1. EXIF / GPS / IPTC / COM Metadata Stripping

    func testJPEGMetadataStrippingRemovesExifGPSIPTCCommentAndPreservesICCAndPixels() {
        var jpeg: [UInt8] = [0xFF, 0xD8] // SOI
        let jfifPayload: [UInt8] = Array("JFIF\0".utf8) + [1, 1, 0, 0, 1, 0, 1, 0, 0]
        let exifGPSPayload: [UInt8] = Array("Exif\0\0GPSLatitude=37.3346,Apple iPhone 14".utf8)
        let iccPayload: [UInt8] = Array("ICC_PROFILE\0".utf8) + [1, 1, 0xAA, 0xBB]
        let junkApp2Payload: [UInt8] = Array("MPF\0TRACKING_ID_12345".utf8)
        let iptcPayload: [UInt8] = Array("Photoshop 3.0\0IPTC_AUTHOR_SECRET".utf8)
        let commentPayload: [UInt8] = Array("SECRET_CAMERA_COMMENT".utf8)
        let dqtPayload: [UInt8] = [0, 16, 11, 10, 16]
        let scanData: [UInt8] = [0xFF, 0xDA, 0x00, 0x08, 0x01, 0x01, 0x00, 0x00, 0x3F, 0x00, 0x11, 0x22, 0x33, 0xFF, 0xD9]

        jpeg += makeJPEGSegment(marker: 0xE0, payload: jfifPayload)     // APP0 keep
        jpeg += makeJPEGSegment(marker: 0xE1, payload: exifGPSPayload)  // APP1 strip
        jpeg += makeJPEGSegment(marker: 0xE2, payload: iccPayload)      // APP2 ICC keep
        jpeg += makeJPEGSegment(marker: 0xE2, payload: junkApp2Payload) // APP2 non-ICC strip
        jpeg += makeJPEGSegment(marker: 0xED, payload: iptcPayload)     // APP13 strip
        jpeg += makeJPEGSegment(marker: 0xFE, payload: commentPayload)  // COM strip
        jpeg += makeJPEGSegment(marker: 0xDB, payload: dqtPayload)      // DQT keep
        jpeg += scanData                                                // SOS + scan + EOI keep

        let stripped = InlyCaptureMetadataStripper.stripImageData(Data(jpeg))
        let text = String(decoding: stripped, as: UTF8.self)

        XCTAssertTrue(InlyCaptureMetadataStripper.isJPEG(stripped))
        XCTAssertFalse(text.contains("Exif"))
        XCTAssertFalse(text.contains("GPSLatitude"))
        XCTAssertFalse(text.contains("iPhone 14"))
        XCTAssertFalse(text.contains("TRACKING_ID_12345"))
        XCTAssertFalse(text.contains("IPTC_AUTHOR_SECRET"))
        XCTAssertFalse(text.contains("SECRET_CAMERA_COMMENT"))

        // Preserved segments
        XCTAssertTrue(text.contains("JFIF"))
        XCTAssertTrue(text.contains("ICC_PROFILE"))
        XCTAssertTrue(stripped.suffix(scanData.count).elementsEqual(scanData))
    }

    func testPNGMetadataStrippingRemovesExifTextTimeAndPreservesImageChunks() {
        var png: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
        png += makePNGChunk(type: "IHDR", payload: Array(repeating: 0x01, count: 13))
        png += makePNGChunk(type: "sRGB", payload: [0x00])
        png += makePNGChunk(type: "eXIf", payload: Array("GPS_COORDS_37_122".utf8))
        png += makePNGChunk(type: "tEXt", payload: Array("Camera\0iPhone 14".utf8))
        png += makePNGChunk(type: "iTXt", payload: Array("Location\0Home".utf8))
        png += makePNGChunk(type: "tIME", payload: [0x07, 0xEA, 0x0C, 0x12, 0x07, 0x1E, 0x00])
        png += makePNGChunk(type: "IDAT", payload: [0x78, 0x9C, 0x63, 0x00, 0x00])
        png += makePNGChunk(type: "IEND", payload: [])

        let stripped = InlyCaptureMetadataStripper.stripImageData(Data(png))
        XCTAssertTrue(InlyCaptureMetadataStripper.isPNG(stripped))
        XCTAssertFalse(containsASCII(stripped, "eXIf"))
        XCTAssertFalse(containsASCII(stripped, "GPS_COORDS_37_122"))
        XCTAssertFalse(containsASCII(stripped, "tEXt"))
        XCTAssertFalse(containsASCII(stripped, "iPhone 14"))
        XCTAssertFalse(containsASCII(stripped, "iTXt"))
        XCTAssertFalse(containsASCII(stripped, "tIME"))

        XCTAssertTrue(containsASCII(stripped, "IHDR"))
        XCTAssertTrue(containsASCII(stripped, "sRGB"))
        XCTAssertTrue(containsASCII(stripped, "IDAT"))
        XCTAssertTrue(containsASCII(stripped, "IEND"))
    }

    // MARK: 2. Per-File AES-GCM-256 Photo Encryption & Tamper Rejection

    func testPhotoSealAndOpenRoundTripStripsMetadataAndUsesUniquePerFileKeys() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        var rawJPEG: [UInt8] = [0xFF, 0xD8]
        rawJPEG += makeJPEGSegment(marker: 0xE1, payload: Array("Exif\0\0GPS=PRIVATE".utf8))
        rawJPEG += [0xFF, 0xDA, 0x00, 0x04, 0xAA, 0xBB, 0xFF, 0xD9]
        let input = Data(rawJPEG)

        let ref1 = try InlyCaptureVault.sealCapturedPhoto(input, kind: .photo, vaultKey: testVaultKey, directory: dir)
        let ref2 = try InlyCaptureVault.sealCapturedPhoto(input, kind: .photo, vaultKey: testVaultKey, directory: dir)

        XCTAssertTrue(ref1.exifStripped)
        XCTAssertEqual(ref1.chunkCount, 0)
        XCTAssertNotEqual(ref1.fileID, ref2.fileID)
        XCTAssertNotEqual(ref1.wrappedFileKey, ref2.wrappedFileKey)

        let cipher1 = try Data(contentsOf: ref1.encryptedURL)
        let cipher2 = try Data(contentsOf: ref2.encryptedURL)
        XCTAssertNotEqual(cipher1, cipher2)
        XCTAssertFalse(String(decoding: cipher1, as: UTF8.self).contains("GPS=PRIVATE"))

        let opened = try InlyCaptureVault.openCapturedPhoto(ref1, vaultKey: testVaultKey)
        XCTAssertFalse(String(decoding: opened, as: UTF8.self).contains("GPS=PRIVATE"))
        XCTAssertEqual(opened, InlyCaptureMetadataStripper.stripImageData(input))
    }

    func testPhotoTamperWrongVaultKeyAndWrongFileIDAreRejected() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let payload = Data("synthetic-photo-bytes-1234567890".utf8)
        let ref = try InlyCaptureVault.sealCapturedPhoto(payload, kind: .droneScreenshot, vaultKey: testVaultKey, directory: dir)

        // Wrong vault key
        XCTAssertThrowsError(try InlyCaptureVault.openCapturedPhoto(ref, vaultKey: altVaultKey))

        // Wrong fileID (AAD mismatch)
        var swappedID = ref
        swappedID.fileID = UUID()
        XCTAssertThrowsError(try InlyCaptureVault.openCapturedPhoto(swappedID, vaultKey: testVaultKey))

        // 1-bit ciphertext tamper
        var tampered = try Data(contentsOf: ref.encryptedURL)
        tampered[tampered.count / 2] ^= 0x01
        try tampered.write(to: ref.encryptedURL)
        XCTAssertThrowsError(try InlyCaptureVault.openCapturedPhoto(ref, vaultKey: testVaultKey))
    }

    // MARK: 3. Chunked AES-GCM-256 Video Encryption, AAD Reorder Rejection & Temp Cleanup

    func testChunkedVideoEncryptDecryptRoundTripAndGuaranteedTempCleanup() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        // 550 KB synthetic video payload -> 3 chunks at 256 KB
        let totalSize = 550 * 1024 + 137
        let original = Data((0..<totalSize).map { UInt8(($0 &* 31 &+ 7) & 0xFF) })
        let tempVideoURL = dir.appendingPathComponent("raw-capture.mov")
        try original.write(to: tempVideoURL)
        XCTAssertTrue(FileManager.default.fileExists(atPath: tempVideoURL.path))

        let ref = try await InlyCaptureVault.sealCapturedVideo(
            at: tempVideoURL,
            vaultKey: testVaultKey,
            directory: dir,
            chunkSize: 256 * 1024
        )

        // Raw temp file must be removed immediately after sealing
        XCTAssertFalse(FileManager.default.fileExists(atPath: tempVideoURL.path))
        XCTAssertEqual(ref.chunkCount, 3)
        XCTAssertEqual(ref.byteCount, Int64(totalSize))
        XCTAssertTrue(ref.exifStripped)

        let decryptedURL = dir.appendingPathComponent("decrypted.mov")
        try InlyCaptureCrypto.decryptVideoFile(
            at: ref.encryptedURL,
            to: decryptedURL,
            wrappedFileKey: ref.wrappedFileKey,
            fileID: ref.fileID,
            vaultKey: testVaultKey
        )
        let recovered = try Data(contentsOf: decryptedURL)
        XCTAssertEqual(recovered, original)
    }

    func testTempFileCleanedUpEvenWhenVideoSealingFails() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let tempVideoURL = dir.appendingPathComponent("raw-fail.mov")
        try Data(repeating: 0xAB, count: 4096).write(to: tempVideoURL)
        XCTAssertTrue(FileManager.default.fileExists(atPath: tempVideoURL.path))

        // Invalid short vault key forces failure
        do {
            _ = try await InlyCaptureVault.sealCapturedVideo(
                at: tempVideoURL,
                vaultKey: Data([1, 2, 3]),
                directory: dir
            )
            XCTFail("Expected vaultKeyUnavailable")
        } catch {
            // Expected
        }
        // Guaranteed cleanup via defer
        XCTAssertFalse(FileManager.default.fileExists(atPath: tempVideoURL.path))
    }

    func testChunkedVideoRejectsReorderedChunksTamperAndTruncation() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        // 3 chunks of 2048 bytes each
        let chunkSize = 2048
        let original = Data((0..<(chunkSize * 3)).map { UInt8(($0 &* 13 &+ 5) & 0xFF) })
        let plainURL = dir.appendingPathComponent("plain.mov")
        let encURL = dir.appendingPathComponent("enc.inlyvideo")
        try original.write(to: plainURL)

        let sealed = try InlyCaptureCrypto.encryptVideoFile(
            at: plainURL,
            to: encURL,
            vaultKey: testVaultKey,
            chunkSize: chunkSize
        )
        XCTAssertEqual(sealed.chunkCount, 3)

        let encData = try Data(contentsOf: encURL)
        let header = encData.prefix(InlyCaptureCrypto.chunkHeaderSize)
        var offset = InlyCaptureCrypto.chunkHeaderSize
        var frames: [Data] = []
        for _ in 0..<3 {
            let len = (Int(encData[offset]) << 24)
                | (Int(encData[offset + 1]) << 16)
                | (Int(encData[offset + 2]) << 8)
                | Int(encData[offset + 3])
            let frameEnd = offset + 4 + len
            frames.append(Data(encData[offset..<frameEnd]))
            offset = frameEnd
        }

        // 1) Reorder chunk 0 and chunk 1 -> must reject because AAD binds chunkIndex
        let reorderedURL = dir.appendingPathComponent("reordered.inlyvideo")
        var reordered = Data(header)
        reordered.append(frames[1])
        reordered.append(frames[0])
        reordered.append(frames[2])
        try reordered.write(to: reorderedURL)

        let out1 = dir.appendingPathComponent("out1.mov")
        XCTAssertThrowsError(try InlyCaptureCrypto.decryptVideoFile(
            at: reorderedURL,
            to: out1,
            wrappedFileKey: sealed.wrappedFileKey,
            fileID: sealed.fileID,
            vaultKey: testVaultKey
        )) { error in
            XCTAssertEqual(error as? InlyCapturePrivacyError, .chunkAuthenticationFailed(0))
        }
        // Failed decrypt must not leave partial plaintext behind
        XCTAssertFalse(FileManager.default.fileExists(atPath: out1.path))

        // 2) Flip 1 bit inside chunk 1 -> must reject with chunkAuthenticationFailed(1)
        let tamperedURL = dir.appendingPathComponent("tampered.inlyvideo")
        var badFrame1 = frames[1]
        badFrame1[badFrame1.count - 5] ^= 0x80
        var tampered = Data(header)
        tampered.append(frames[0])
        tampered.append(badFrame1)
        tampered.append(frames[2])
        try tampered.write(to: tamperedURL)

        let out2 = dir.appendingPathComponent("out2.mov")
        XCTAssertThrowsError(try InlyCaptureCrypto.decryptVideoFile(
            at: tamperedURL,
            to: out2,
            wrappedFileKey: sealed.wrappedFileKey,
            fileID: sealed.fileID,
            vaultKey: testVaultKey
        )) { error in
            XCTAssertEqual(error as? InlyCapturePrivacyError, .chunkAuthenticationFailed(1))
        }

        // 3) Truncate last chunk -> must reject with truncatedChunkStream
        let truncatedURL = dir.appendingPathComponent("truncated.inlyvideo")
        var truncated = Data(header)
        truncated.append(frames[0])
        truncated.append(frames[1])
        try truncated.write(to: truncatedURL)

        let out3 = dir.appendingPathComponent("out3.mov")
        XCTAssertThrowsError(try InlyCaptureCrypto.decryptVideoFile(
            at: truncatedURL,
            to: out3,
            wrappedFileKey: sealed.wrappedFileKey,
            fileID: sealed.fileID,
            vaultKey: testVaultKey
        )) { error in
            XCTAssertEqual(error as? InlyCapturePrivacyError, .truncatedChunkStream)
        }
    }

    // MARK: 4. Dynamic Device-Adaptive Quality Governor

    func testQualityGovernorScalesDynamicallyWithThermalAndLowPowerMode() {
        let nominalVideo = InlyCameraQualityGovernor.profile(for: .nominal, lowPowerMode: false, mode: .video)
        XCTAssertEqual(nominalVideo.videoResolution, .uhd4K)
        XCTAssertEqual(nominalVideo.maxFPS, 60)
        XCTAssertEqual(nominalVideo.scanCadenceHz, 10.0)
        XCTAssertEqual(nominalVideo.droneRenderScale, 1.0)
        XCTAssertTrue(nominalVideo.allowHDR)

        // Low Power Mode steps nominal down to fair tier
        let nominalLowPower = InlyCameraQualityGovernor.profile(for: .nominal, lowPowerMode: true, mode: .video)
        XCTAssertEqual(nominalLowPower.videoResolution, .hd1080)
        XCTAssertEqual(nominalLowPower.maxFPS, 30)
        XCTAssertEqual(nominalLowPower.scanCadenceHz, 6.0)
        XCTAssertEqual(nominalLowPower.droneRenderScale, 0.85)
        XCTAssertFalse(nominalLowPower.allowHDR)

        let serious = InlyCameraQualityGovernor.profile(for: .serious, lowPowerMode: false, mode: .drone)
        XCTAssertEqual(serious.videoResolution, .hd720)
        XCTAssertEqual(serious.maxFPS, 24)
        XCTAssertEqual(serious.scanCadenceHz, 3.0)
        XCTAssertEqual(serious.droneRenderScale, 0.65)
        XCTAssertFalse(serious.allowHDR)

        let critical = InlyCameraQualityGovernor.profile(for: .critical, lowPowerMode: true, mode: .scan)
        XCTAssertEqual(critical.videoResolution, .sd540)
        XCTAssertEqual(critical.maxFPS, 15)
        XCTAssertEqual(critical.scanCadenceHz, 1.0)
        XCTAssertEqual(critical.droneRenderScale, 0.5)
        XCTAssertFalse(critical.allowHDR)
    }

    // MARK: 5. Mode Switching, Brand Invariants & Drone Gimbal Clamping

    func testSessionStateModeSwitchingAndDroneClamping() {
        XCTAssertEqual(InlyFeedCameraMode.inlyRedHex, 0x690008)
        XCTAssertEqual(InlyFeedCameraMode.allCases, [.photo, .video, .drone, .scan])

        var state = InlyCameraSessionState(mode: .video, thermalLevel: .nominal, lowPowerMode: false)
        XCTAssertEqual(state.qualityProfile.videoResolution, .uhd4K)

        state.isRecording = true
        state.recordingDuration = 12.5
        state.switchMode(to: .scan)
        XCTAssertFalse(state.isRecording)
        XCTAssertEqual(state.recordingDuration, 0)
        XCTAssertEqual(state.mode, .scan)
        XCTAssertEqual(state.qualityProfile.videoResolution, .hd1080)

        state.lastScan = .barcode(payload: "INLY-123", symbology: "QR")
        state.switchMode(to: .drone)
        XCTAssertNil(state.lastScan)

        state.droneState.adjust(pitch: -120, yaw: 270, altitude: 999, fov: 10)
        XCTAssertEqual(state.droneState.pitchDegrees, -85.0)
        XCTAssertEqual(state.droneState.yawDegrees, -90.0)
        XCTAssertEqual(state.droneState.altitudeMeters, 60.0)
        XCTAssertEqual(state.droneState.fovDegrees, 45.0)

        // Flash turns off when flipping to front camera
        state.toggleFlash()
        XCTAssertTrue(state.flashEnabled)
        state.flipCamera()
        XCTAssertTrue(state.usingFrontCamera)
        XCTAssertFalse(state.flashEnabled)
        state.toggleFlash()
        XCTAssertFalse(state.flashEnabled)
    }

    // MARK: 6. Capture-Time Provenance Signing (ephemeral Ed25519 per capture)

    private func makeMetadataJPEG(secret: String = "GPS=37.3346,iPhone 14 SERIAL") -> Data {
        var jpeg: [UInt8] = [0xFF, 0xD8]
        jpeg += makeJPEGSegment(marker: 0xE1, payload: Array("Exif\0\0\(secret)".utf8))
        jpeg += makeJPEGSegment(marker: 0xFE, payload: Array("COMMENT_\(secret)".utf8))
        jpeg += [0xFF, 0xDA, 0x00, 0x08, 0x01, 0x01, 0x00, 0x00, 0x3F, 0x00, 0x11, 0x22, 0x33, 0xFF, 0xD9]
        return Data(jpeg)
    }

    private func makeSyntheticVideo(in dir: URL, size: Int) throws -> (URL, Data) {
        let data = Data((0..<size).map { UInt8(($0 &* 31 &+ 7) & 0xFF) })
        let url = dir.appendingPathComponent("raw-\(UUID().uuidString).mov")
        try data.write(to: url)
        return (url, data)
    }

    private func receiptJSON(_ receipt: InlyCaptureProvenanceReceipt) throws -> (Data, [String: Any]) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(receipt)
        let obj = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        return (data, obj)
    }

    func testSealedPhotoProvenanceVerifiesAndReceiptIsSealedOnDisk() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let input = makeMetadataJPEG()
        let record = try InlyCaptureVault.sealCapturedPhotoRecord(
            input, kind: .photo, vaultKey: testVaultKey, directory: dir
        )
        let stripped = InlyCaptureMetadataStripper.stripImageData(input)
        let p = record.provenance.payload

        XCTAssertEqual(p.version, "inly.provenance.v1")
        XCTAssertEqual(p.fileID, record.encryptedRef.fileID)
        XCTAssertEqual(p.mediaKind, .photo)
        XCTAssertEqual(p.captureMode, .photo)
        XCTAssertTrue(p.metadataStripped)
        XCTAssertEqual(p.mediaSHA256Hex, InlyCaptureProvenance.sha256Hex(ofStrippedMedia: stripped))
        XCTAssertEqual(Data(base64Encoded: p.ephemeralPublicKeyBase64)?.count, 32)
        XCTAssertEqual(Data(base64Encoded: record.provenance.signatureBase64)?.count, 64)

        // Direct verification APIs
        XCTAssertTrue(InlyCaptureProvenance.verify(receipt: record.provenance, againstMediaData: stripped))
        let strippedFile = dir.appendingPathComponent("stripped-copy.jpg")
        try stripped.write(to: strippedFile)
        XCTAssertTrue(InlyCaptureProvenance.verify(receipt: record.provenance, againstMediaFileURL: strippedFile))

        // Vault-level verification (decrypts, loads detached receipt)
        XCTAssertTrue(try InlyCaptureVault.verifyCapturedPhotoProvenance(record.encryptedRef, vaultKey: testVaultKey))

        // Detached receipt file exists beside the media, is sealed (no plaintext fields), and is excluded from backup
        XCTAssertEqual(record.provenanceReceiptURL.lastPathComponent, "\(record.encryptedRef.fileID.uuidString).inlyprov")
        XCTAssertTrue(FileManager.default.fileExists(atPath: record.provenanceReceiptURL.path))
        let blob = try Data(contentsOf: record.provenanceReceiptURL)
        XCTAssertEqual(Array(blob.prefix(8)), Array("INLYPR01".utf8))
        XCTAssertFalse(containsASCII(blob, "inly.provenance"))
        XCTAssertFalse(containsASCII(blob, p.mediaSHA256Hex))
        XCTAssertFalse(containsASCII(blob, p.ephemeralPublicKeyBase64))
        let excluded = try record.provenanceReceiptURL.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup
        #if canImport(Darwin)
        XCTAssertEqual(excluded, true)
        #else
        // Linux Foundation does not persist isExcludedFromBackup (reads back nil); the receipt write path calls the
        // same applyCompleteProtectionAndExcludeBackup helper (.completeFileProtection + isExcludedFromBackup) as media.
        XCTAssertTrue(excluded == nil || excluded == true)
        #endif

        let loaded = try InlyCaptureProvenance.loadSealedReceipt(for: record.encryptedRef, vaultKey: testVaultKey)
        XCTAssertEqual(loaded, record.provenance)
        XCTAssertThrowsError(try InlyCaptureProvenance.loadSealedReceipt(for: record.encryptedRef, vaultKey: altVaultKey))

        // Legacy API still returns the plain ref and also writes a receipt
        let legacyRef = try InlyCaptureVault.sealCapturedPhoto(input, kind: .scanSnapshot, vaultKey: testVaultKey, directory: dir)
        let legacyReceipt = try InlyCaptureProvenance.loadSealedReceipt(for: legacyRef, vaultKey: testVaultKey)
        XCTAssertEqual(legacyReceipt.payload.captureMode, .scan)
        XCTAssertTrue(try InlyCaptureVault.verifyCapturedPhotoProvenance(legacyRef, vaultKey: testVaultKey))

        let drone = try InlyCaptureVault.sealCapturedPhotoRecord(input, kind: .droneScreenshot, vaultKey: testVaultKey, directory: dir)
        XCTAssertEqual(drone.provenance.payload.captureMode, .drone)
    }

    func testChunkedVideoProvenanceVerifiesWithStreamingHash() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let (rawURL, original) = try makeSyntheticVideo(in: dir, size: 3 * 256 * 1024 + 12_345) // 4 chunks
        let record = try await InlyCaptureVault.sealCapturedVideoRecord(
            at: rawURL, vaultKey: testVaultKey, directory: dir, chunkSize: 256 * 1024
        )
        XCTAssertFalse(FileManager.default.fileExists(atPath: rawURL.path))
        XCTAssertEqual(record.encryptedRef.chunkCount, 4)
        XCTAssertEqual(record.provenance.payload.mediaKind, .video)
        XCTAssertEqual(record.provenance.payload.captureMode, .video)
        XCTAssertEqual(record.provenance.payload.mediaSHA256Hex, InlyCaptureProvenance.sha256Hex(ofStrippedMedia: original))

        let copy = dir.appendingPathComponent("copy.mov")
        try original.write(to: copy)
        XCTAssertTrue(InlyCaptureProvenance.verify(receipt: record.provenance, againstMediaFileURL: copy))
        XCTAssertTrue(InlyCaptureProvenance.verify(receipt: record.provenance, againstMediaData: original))
        XCTAssertTrue(try InlyCaptureVault.verifyCapturedVideoProvenance(record.encryptedRef, vaultKey: testVaultKey))
        XCTAssertTrue(FileManager.default.fileExists(atPath: record.provenanceReceiptURL.path))
        let excluded = try record.provenanceReceiptURL.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup
        #if canImport(Darwin)
        XCTAssertEqual(excluded, true)
        #else
        // Linux Foundation does not persist isExcludedFromBackup (reads back nil); the receipt write path calls the
        // same applyCompleteProtectionAndExcludeBackup helper (.completeFileProtection + isExcludedFromBackup) as media.
        XCTAssertTrue(excluded == nil || excluded == true)
        #endif

        // Verification temp file must be wiped
        let tmpBefore = Set(try FileManager.default.contentsOfDirectory(atPath: FileManager.default.temporaryDirectory.path)
            .filter { $0.hasPrefix("inly-prov-verify-") })
        _ = try InlyCaptureVault.verifyCapturedVideoProvenance(record.encryptedRef, vaultKey: testVaultKey)
        let tmpAfter = Set(try FileManager.default.contentsOfDirectory(atPath: FileManager.default.temporaryDirectory.path)
            .filter { $0.hasPrefix("inly-prov-verify-") })
        XCTAssertTrue(tmpAfter.subtracting(tmpBefore).isEmpty)
    }

    func testProvenanceFailsOnSingleByteMediaTamper() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let input = makeMetadataJPEG()
        let photo = try InlyCaptureVault.sealCapturedPhotoRecord(input, kind: .photo, vaultKey: testVaultKey, directory: dir)
        var stripped = InlyCaptureMetadataStripper.stripImageData(input)
        stripped[stripped.count - 3] ^= 0x01
        XCTAssertFalse(InlyCaptureProvenance.verify(receipt: photo.provenance, againstMediaData: stripped))
        let tamperedFile = dir.appendingPathComponent("tampered.jpg")
        try stripped.write(to: tamperedFile)
        XCTAssertFalse(InlyCaptureProvenance.verify(receipt: photo.provenance, againstMediaFileURL: tamperedFile))

        // Unstripped original (still carrying EXIF) must not match the post-strip hash
        XCTAssertFalse(InlyCaptureProvenance.verify(receipt: photo.provenance, againstMediaData: input))

        let (rawURL, original) = try makeSyntheticVideo(in: dir, size: 600 * 1024)
        let video = try await InlyCaptureVault.sealCapturedVideoRecord(at: rawURL, vaultKey: testVaultKey, directory: dir)
        var tamperedVideo = original
        tamperedVideo[tamperedVideo.count / 2] ^= 0x80
        let tvURL = dir.appendingPathComponent("tampered.mov")
        try tamperedVideo.write(to: tvURL)
        XCTAssertFalse(InlyCaptureProvenance.verify(receipt: video.provenance, againstMediaFileURL: tvURL))
        XCTAssertFalse(InlyCaptureProvenance.verify(receipt: video.provenance, againstMediaData: tamperedVideo))

        // Swapping receipts between two captures fails
        XCTAssertFalse(try InlyCaptureVault.verifyCapturedPhotoProvenance(
            photo.encryptedRef, receipt: video.provenance, vaultKey: testVaultKey
        ))
    }

    func testProvenanceFailsOnAnyReceiptFieldTamper() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let input = makeMetadataJPEG()
        let record = try InlyCaptureVault.sealCapturedPhotoRecord(input, kind: .photo, vaultKey: testVaultKey, directory: dir)
        let stripped = InlyCaptureMetadataStripper.stripImageData(input)
        let good = record.provenance
        XCTAssertTrue(InlyCaptureProvenance.verify(receipt: good, againstMediaData: stripped))

        var variants: [(String, InlyCaptureProvenanceReceipt)] = []
        var r = good; r.payload.version = "inly.provenance.v2"; variants.append(("version", r))
        r = good; r.payload.fileID = UUID(); variants.append(("fileID", r))
        r = good; r.payload.mediaKind = .video; variants.append(("mediaKind", r))
        r = good; r.payload.captureMode = .drone; variants.append(("captureMode", r))
        r = good; r.payload.mediaSHA256Hex = String(repeating: "0", count: 64); variants.append(("mediaSHA256Hex", r))
        r = good; r.payload.capturedAtEpochSeconds += 1; variants.append(("capturedAtEpochSeconds", r))
        r = good; r.payload.metadataStripped = false; variants.append(("metadataStripped", r))
        let otherKey = Curve25519.Signing.PrivateKey()
        r = good; r.payload.ephemeralPublicKeyBase64 = otherKey.publicKey.rawRepresentation.base64EncodedString()
        variants.append(("ephemeralPublicKeyBase64", r))

        // Signature tamper (flip one bit) and malformed signature
        var sig = try XCTUnwrap(Data(base64Encoded: good.signatureBase64))
        sig[0] ^= 0x01
        r = good; r.signatureBase64 = sig.base64EncodedString(); variants.append(("signature", r))
        r = good; r.signatureBase64 = "not-base64!"; variants.append(("signature-malformed", r))

        for (name, variant) in variants {
            XCTAssertFalse(InlyCaptureProvenance.verify(receipt: variant, againstMediaData: stripped), "tampered \(name) must fail")
            XCTAssertFalse(InlyCaptureProvenance.verifySignatureAndStructure(variant), "tampered \(name) must fail signature/structure")
        }

        // Attacker re-signs altered payload with their own key but leaves the original public key -> fails
        var forged = good
        forged.payload.captureMode = .scan
        let forgedSig = try otherKey.signature(for: forged.payload.canonicalBytes)
        forged.signatureBase64 = forgedSig.base64EncodedString()
        XCTAssertFalse(InlyCaptureProvenance.verify(receipt: forged, againstMediaData: stripped))

        // Tampering the sealed receipt file on disk is rejected by AES-GCM authentication
        var blob = try Data(contentsOf: record.provenanceReceiptURL)
        blob[blob.count - 1] ^= 0x01
        try blob.write(to: record.provenanceReceiptURL)
        XCTAssertThrowsError(try InlyCaptureProvenance.loadSealedReceipt(for: record.encryptedRef, vaultKey: testVaultKey))
        XCTAssertThrowsError(try InlyCaptureVault.verifyCapturedPhotoProvenance(record.encryptedRef, vaultKey: testVaultKey))
    }

    func testConsecutiveCapturesUseDistinctEphemeralKeysAndReceiptHasNoDeviceOrLocationFields() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let input = makeMetadataJPEG(secret: "GPSLatitude=40.7128 DEVICE_SERIAL_XYZ")
        let a = try InlyCaptureVault.sealCapturedPhotoRecord(input, kind: .photo, vaultKey: testVaultKey, directory: dir)
        let b = try InlyCaptureVault.sealCapturedPhotoRecord(input, kind: .photo, vaultKey: testVaultKey, directory: dir)
        let (rawURL, _) = try makeSyntheticVideo(in: dir, size: 300 * 1024)
        let c = try await InlyCaptureVault.sealCapturedVideoRecord(at: rawURL, vaultKey: testVaultKey, directory: dir)
        let (rawURL2, _) = try makeSyntheticVideo(in: dir, size: 300 * 1024)
        let d = try await InlyCaptureVault.sealCapturedVideoRecord(at: rawURL2, vaultKey: testVaultKey, directory: dir)

        let keys = [a, b, c, d].map { $0.provenance.payload.ephemeralPublicKeyBase64 }
        XCTAssertEqual(Set(keys).count, 4, "every capture must use a fresh ephemeral public key")
        // Same media bytes -> same media hash, yet different keys and signatures
        XCTAssertEqual(a.provenance.payload.mediaSHA256Hex, b.provenance.payload.mediaSHA256Hex)
        XCTAssertNotEqual(a.provenance.signatureBase64, b.provenance.signatureBase64)

        let allowedTop: Set<String> = ["payload", "signatureBase64"]
        let allowedPayload: Set<String> = [
            "version", "fileID", "mediaKind", "captureMode", "mediaSHA256Hex",
            "capturedAtEpochSeconds", "metadataStripped", "ephemeralPublicKeyBase64",
        ]
        for record in [a, b, c, d] {
            let (json, obj) = try receiptJSON(record.provenance)
            XCTAssertEqual(Set(obj.keys), allowedTop)
            let payload = try XCTUnwrap(obj["payload"] as? [String: Any])
            XCTAssertEqual(Set(payload.keys), allowedPayload)
            let text = String(decoding: json, as: UTF8.self).lowercased()
            for forbidden in ["gps", "exif", "latitude", "longitude", "serial", "device", "iphone", "make", "model", "location", "40.7128"] {
                XCTAssertFalse(text.contains(forbidden), "receipt must not contain \(forbidden)")
            }
            // Canonical bytes must also exclude the stripped metadata secrets
            let canon = String(decoding: record.provenance.payload.canonicalBytes, as: UTF8.self)
            XCTAssertFalse(canon.contains("DEVICE_SERIAL_XYZ"))
            XCTAssertFalse(canon.lowercased().contains("gps"))
        }

        // Canonical encoding is deterministic
        XCTAssertEqual(a.provenance.payload.canonicalBytes, a.provenance.payload.canonicalBytes)
        XCTAssertNotEqual(a.provenance.payload.canonicalBytes, b.provenance.payload.canonicalBytes) // different fileID/key
    }
}
