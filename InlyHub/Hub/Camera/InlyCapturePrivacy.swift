// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Default capture privacy: strips GPS/camera EXIF/IPTC/video metadata before storage and encrypts every captured
// photo (single AES-GCM-256 box) and video (chunked 256 KB AES-GCM-256 stream) with a per-file random 256-bit key
// wrapped under Hub's vault key hierarchy. Pure Swift + CryptoKit/swift-crypto so Linux tests verify every path.

import Foundation
#if canImport(CryptoKit)
import CryptoKit
#elseif canImport(Crypto)
import Crypto
#endif
#if canImport(ImageIO)
import ImageIO
#endif
#if canImport(UniformTypeIdentifiers)
import UniformTypeIdentifiers
#endif
#if canImport(AVFoundation)
import AVFoundation
#endif
#if canImport(UIKit)
import UIKit
#endif

// MARK: - Types

nonisolated enum InlyCaptureMediaKind: String, Codable, Equatable, Sendable {
    case photo
    case video
    case droneScreenshot
    case scanSnapshot
}

nonisolated enum InlyCapturePrivacyError: Error, Equatable, Sendable {
    case vaultKeyUnavailable
    case emptyInput
    case metadataStripFailed
    case encryptionFailed
    case decryptionFailed
    case invalidChunkHeader
    case truncatedChunkStream
    case chunkAuthenticationFailed(Int)
    case ioFailed
}

/// Reference to a privacy-sanitized, per-file encrypted capture stored on device.
nonisolated struct InlyEncryptedCaptureRef: Equatable, Codable, Sendable {
    var fileID: UUID
    var kind: InlyCaptureMediaKind
    var encryptedURL: URL
    /// Per-file 256-bit SymmetricKey wrapped via AES-GCM under HKDF(vaultKey, "inly.capture.wrap.v1").
    var wrappedFileKey: Data
    var contentType: String
    var byteCount: Int64
    /// 0 for single-box photo payloads; >= 1 for chunked video streams.
    var chunkCount: Int
    var createdAt: Date
    var exifStripped: Bool
}

// MARK: - Pure-Swift Binary Metadata Stripper (JPEG + PNG)

nonisolated enum InlyCaptureMetadataStripper {
    private static let pngSignature: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
    private static let iccProfilePrefix: [UInt8] = Array("ICC_PROFILE\0".utf8)
    private static let strippedPNGChunks: Set<String> = ["eXIf", "tEXt", "zTXt", "iTXt", "tIME"]

    /// Auto-detects JPEG or PNG and strips EXIF, GPS, XMP, IPTC, TIFF, and comment metadata.
    static func stripImageData(_ data: Data) -> Data {
        if isJPEG(data) { return stripJPEG(data) }
        if isPNG(data) { return stripPNG(data) }
        return data
    }

    static func isJPEG(_ data: Data) -> Bool {
        data.count > 4 && data[data.startIndex] == 0xFF && data[data.startIndex + 1] == 0xD8
    }

    static func isPNG(_ data: Data) -> Bool {
        guard data.count >= 8 else { return false }
        return zip(pngSignature, data.prefix(8)).allSatisfy { $0 == $1 }
    }

    /// Strips APP1 (EXIF/GPS/XMP), non-ICC APP2, APP12, APP13 (IPTC), APP14, and COM segments from JPEG bytes.
    static func stripJPEG(_ jpeg: Data) -> Data {
        let bytes = [UInt8](jpeg)
        guard bytes.count > 4, bytes[0] == 0xFF, bytes[1] == 0xD8 else { return jpeg }
        var out: [UInt8] = [0xFF, 0xD8]
        out.reserveCapacity(bytes.count)
        var i = 2
        while i + 1 < bytes.count {
            if bytes[i] != 0xFF {
                out.append(contentsOf: bytes[i...])
                break
            }
            while i + 1 < bytes.count, bytes[i] == 0xFF, bytes[i + 1] == 0xFF {
                i += 1
            }
            guard i + 1 < bytes.count else { break }
            let marker = bytes[i + 1]
            if marker == 0xDA || marker == 0xD9 {
                // Start of scan or end of image: copy remainder verbatim.
                out.append(contentsOf: bytes[i...])
                break
            }
            if (marker >= 0xD0 && marker <= 0xD7) || marker == 0x01 {
                out.append(contentsOf: [0xFF, marker])
                i += 2
                continue
            }
            guard i + 3 < bytes.count else { break }
            let length = (Int(bytes[i + 2]) << 8) | Int(bytes[i + 3])
            let end = i + 2 + length
            guard length >= 2, end <= bytes.count else { break }

            let shouldStrip: Bool
            switch marker {
            case 0xE1, 0xEC, 0xED, 0xEE, 0xFE:
                // APP1 (EXIF/GPS/XMP), APP12, APP13 (IPTC/Photoshop), APP14, COM
                shouldStrip = true
            case 0xE2:
                // Keep ICC color profile in APP2; strip any other APP2 metadata.
                let payloadStart = i + 4
                let hasICC = payloadStart + iccProfilePrefix.count <= end
                    && Array(bytes[payloadStart..<(payloadStart + iccProfilePrefix.count)]) == iccProfilePrefix
                shouldStrip = !hasICC
            default:
                shouldStrip = false
            }

            if !shouldStrip {
                out.append(contentsOf: bytes[i..<end])
            }
            i = end
        }
        return Data(out)
    }

    /// Strips eXIf, tEXt, zTXt, iTXt, and tIME chunks from PNG bytes while preserving pixel and color chunks.
    static func stripPNG(_ png: Data) -> Data {
        let bytes = [UInt8](png)
        guard bytes.count >= 8, Array(bytes[0..<8]) == pngSignature else { return png }
        var out: [UInt8] = pngSignature
        out.reserveCapacity(bytes.count)
        var i = 8
        while i + 12 <= bytes.count {
            let length = (Int(bytes[i]) << 24)
                | (Int(bytes[i + 1]) << 16)
                | (Int(bytes[i + 2]) << 8)
                | Int(bytes[i + 3])
            guard length >= 0 else { break }
            let chunkEnd = i + 12 + length
            guard chunkEnd <= bytes.count else { break }
            let typeBytes = bytes[(i + 4)..<(i + 8)]
            let chunkType = String(bytes: typeBytes, encoding: .ascii) ?? ""
            if !strippedPNGChunks.contains(chunkType) {
                out.append(contentsOf: bytes[i..<chunkEnd])
            }
            i = chunkEnd
            if chunkType == "IEND" { break }
        }
        return Data(out)
    }

    #if canImport(ImageIO) && canImport(UniformTypeIdentifiers)
    /// Re-encodes image bytes through ImageIO with explicit kCFNull removals for GPS/EXIF/TIFF/MakerApple/IPTC,
    /// then applies the binary JPEG stripper as a defense-in-depth second pass.
    static func stripPhotoMetadataViaImageIO(_ data: Data, compressionQuality: Double = 0.9) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            return nil
        }
        let mutableData = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            mutableData,
            UTType.jpeg.identifier as CFString,
            1,
            nil
        ) else {
            return nil
        }
        let nullValue: Any = kCFNull as Any
        let options: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: compressionQuality,
            kCGImagePropertyGPSDictionary: nullValue,
            kCGImagePropertyExifDictionary: nullValue,
            kCGImagePropertyTIFFDictionary: nullValue,
            kCGImagePropertyMakerAppleDictionary: nullValue,
            kCGImagePropertyIPTCDictionary: nullValue,
            kCGImagePropertyExifAuxDictionary: nullValue,
        ]
        CGImageDestinationAddImage(destination, cgImage, options as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return stripJPEG(mutableData as Data)
    }
    #endif

    #if canImport(UIKit)
    /// Normalizes UIImage orientation, re-encodes to JPEG, and strips all EXIF/GPS/IPTC/MakerApple metadata.
    static func stripPhotoMetadata(from image: UIImage, compressionQuality: CGFloat = 0.9) -> Data? {
        let normalized: UIImage
        if image.imageOrientation == .up {
            normalized = image
        } else {
            let format = UIGraphicsImageRendererFormat()
            format.scale = image.scale
            format.opaque = true
            normalized = UIGraphicsImageRenderer(size: image.size, format: format).image { _ in
                image.draw(in: CGRect(origin: .zero, size: image.size))
            }
        }
        guard let rawJPEG = normalized.jpegData(compressionQuality: compressionQuality) else { return nil }
        #if canImport(ImageIO) && canImport(UniformTypeIdentifiers)
        if let stripped = stripPhotoMetadataViaImageIO(rawJPEG, compressionQuality: Double(compressionQuality)) {
            return stripped
        }
        #endif
        return stripJPEG(rawJPEG)
    }
    #endif

    #if canImport(AVFoundation)
    /// Strips all location, camera, and user metadata from a captured video into outputURL.
    static func stripVideoMetadata(inputURL: URL, outputURL: URL) async throws -> URL {
        let asset = AVURLAsset(url: inputURL)
        let preset = AVAssetExportSession.exportPresets(compatibleWith: asset).contains(AVAssetExportPresetPassthrough)
            ? AVAssetExportPresetPassthrough
            : AVAssetExportPresetHighestQuality
        guard let export = AVAssetExportSession(asset: asset, presetName: preset) else {
            throw InlyCapturePrivacyError.metadataStripFailed
        }
        try? FileManager.default.removeItem(at: outputURL)
        export.outputURL = outputURL
        export.outputFileType = .mov
        export.shouldOptimizeForNetworkUse = true
        export.metadata = []
        export.metadataItemFilter = AVMetadataItemFilter.forSharing()
        try await export.export(to: outputURL, as: .mov)
        return outputURL
    }
    #endif
}

// MARK: - Per-File AES-GCM-256 Encryption (Photo + Chunked Video)

nonisolated enum InlyCaptureCrypto {
    static let defaultChunkSize: Int = 256 * 1024 // 256 KB chunks so large videos stay low-RAM
    static let chunkHeaderMagic: [UInt8] = Array("INLYCV01".utf8)
    static let chunkHeaderSize: Int = 32

    static func deriveWrapKey(from vaultKey: Data) -> SymmetricKey {
        HKDF<SHA256>.deriveKey(
            inputKeyMaterial: SymmetricKey(data: vaultKey),
            info: Data("inly.capture.wrap.v1".utf8),
            outputByteCount: 32
        )
    }

    static func keyWrapAAD(fileID: UUID) -> Data {
        Data("inly.capture.keywrap.v1.\(fileID.uuidString)".utf8)
    }

    static func photoAAD(fileID: UUID) -> Data {
        Data("inly.capture.photo.v1.\(fileID.uuidString)".utf8)
    }

    static func videoChunkAAD(fileID: UUID, chunkIndex: Int, totalChunks: Int) -> Data {
        Data("inly.capture.video.v1.\(fileID.uuidString).chunk.\(chunkIndex).of.\(totalChunks)".utf8)
    }

    static func wrapFileKey(_ fileKey: SymmetricKey, fileID: UUID, vaultKey: Data) throws -> Data {
        let rawKey = fileKey.withUnsafeBytes { Data($0) }
        guard let combined = try AES.GCM.seal(
            rawKey,
            using: deriveWrapKey(from: vaultKey),
            authenticating: keyWrapAAD(fileID: fileID)
        ).combined else {
            throw InlyCapturePrivacyError.encryptionFailed
        }
        return combined
    }

    static func unwrapFileKey(_ wrapped: Data, fileID: UUID, vaultKey: Data) throws -> SymmetricKey {
        let box = try AES.GCM.SealedBox(combined: wrapped)
        let rawKey = try AES.GCM.open(
            box,
            using: deriveWrapKey(from: vaultKey),
            authenticating: keyWrapAAD(fileID: fileID)
        )
        guard rawKey.count == 32 else { throw InlyCapturePrivacyError.decryptionFailed }
        return SymmetricKey(data: rawKey)
    }

    // MARK: Photo (single AES-GCM-256 box)

    static func encryptPhoto(
        _ plaintext: Data,
        fileID: UUID = UUID(),
        vaultKey: Data
    ) throws -> (ciphertext: Data, wrappedFileKey: Data, fileID: UUID) {
        guard !plaintext.isEmpty else { throw InlyCapturePrivacyError.emptyInput }
        let fileKey = SymmetricKey(size: .bits256)
        guard let combined = try AES.GCM.seal(
            plaintext,
            using: fileKey,
            authenticating: photoAAD(fileID: fileID)
        ).combined else {
            throw InlyCapturePrivacyError.encryptionFailed
        }
        let wrapped = try wrapFileKey(fileKey, fileID: fileID, vaultKey: vaultKey)
        return (combined, wrapped, fileID)
    }

    static func decryptPhoto(
        _ ciphertext: Data,
        wrappedFileKey: Data,
        fileID: UUID,
        vaultKey: Data
    ) throws -> Data {
        let fileKey = try unwrapFileKey(wrappedFileKey, fileID: fileID, vaultKey: vaultKey)
        let box = try AES.GCM.SealedBox(combined: ciphertext)
        return try AES.GCM.open(box, using: fileKey, authenticating: photoAAD(fileID: fileID))
    }

    // MARK: Video (chunked AES-GCM-256 streaming)

    /// Encrypts plaintextURL into encryptedURL in bounded chunks (default 256 KB) with per-chunk nonces and
    /// AAD bound to (fileID, chunkIndex, totalChunks). Never loads the full video into RAM.
    static func encryptVideoFile(
        at plaintextURL: URL,
        to encryptedURL: URL,
        fileID: UUID = UUID(),
        vaultKey: Data,
        chunkSize: Int = defaultChunkSize
    ) throws -> (wrappedFileKey: Data, byteCount: Int64, chunkCount: Int, fileID: UUID) {
        guard chunkSize >= 1024 else { throw InlyCapturePrivacyError.encryptionFailed }
        let attrs = try FileManager.default.attributesOfItem(atPath: plaintextURL.path)
        let byteCount = (attrs[.size] as? NSNumber)?.int64Value ?? 0
        guard byteCount > 0 else { throw InlyCapturePrivacyError.emptyInput }

        let totalChunks = Int((byteCount + Int64(chunkSize) - 1) / Int64(chunkSize))
        let fileKey = SymmetricKey(size: .bits256)
        let wrappedKey = try wrapFileKey(fileKey, fileID: fileID, vaultKey: vaultKey)

        let reader = try FileHandle(forReadingFrom: plaintextURL)
        defer { try? reader.close() }

        FileManager.default.createFile(atPath: encryptedURL.path, contents: nil)
        let writer = try FileHandle(forWritingTo: encryptedURL)
        defer { try? writer.close() }

        // 32-byte header: magic(8) + chunkSize(4) + totalChunks(4) + byteCount(8) + reserved(8)
        var header = Data()
        header.reserveCapacity(chunkHeaderSize)
        header.append(contentsOf: chunkHeaderMagic)
        appendBigEndian(UInt32(chunkSize), to: &header)
        appendBigEndian(UInt32(totalChunks), to: &header)
        appendBigEndian(UInt64(byteCount), to: &header)
        header.append(Data(repeating: 0, count: 8))
        try writer.write(contentsOf: header)

        for chunkIndex in 0..<totalChunks {
            guard let chunk = try reader.read(upToCount: chunkSize), !chunk.isEmpty else {
                throw InlyCapturePrivacyError.truncatedChunkStream
            }
            let nonce = AES.GCM.Nonce()
            let aad = videoChunkAAD(fileID: fileID, chunkIndex: chunkIndex, totalChunks: totalChunks)
            guard let combined = try AES.GCM.seal(chunk, using: fileKey, nonce: nonce, authenticating: aad).combined else {
                throw InlyCapturePrivacyError.encryptionFailed
            }
            var lenBuf = Data()
            appendBigEndian(UInt32(combined.count), to: &lenBuf)
            try writer.write(contentsOf: lenBuf)
            try writer.write(contentsOf: combined)
        }

        return (wrappedKey, byteCount, totalChunks, fileID)
    }

    /// Decrypts a chunked encrypted video stream back to plaintextURL, verifying every chunk's index and tag.
    static func decryptVideoFile(
        at encryptedURL: URL,
        to plaintextURL: URL,
        wrappedFileKey: Data,
        fileID: UUID,
        vaultKey: Data
    ) throws {
        let fileKey = try unwrapFileKey(wrappedFileKey, fileID: fileID, vaultKey: vaultKey)
        let reader = try FileHandle(forReadingFrom: encryptedURL)
        defer { try? reader.close() }

        guard let header = try reader.read(upToCount: chunkHeaderSize),
              header.count == chunkHeaderSize,
              Array(header.prefix(8)) == chunkHeaderMagic else {
            throw InlyCapturePrivacyError.invalidChunkHeader
        }
        let totalChunks = Int(readBigEndianUInt32(header, offset: 12))
        let expectedByteCount = readBigEndianUInt64(header, offset: 16)
        guard totalChunks > 0 else { throw InlyCapturePrivacyError.invalidChunkHeader }

        FileManager.default.createFile(atPath: plaintextURL.path, contents: nil)
        let writer = try FileHandle(forWritingTo: plaintextURL)
        var succeeded = false
        defer {
            try? writer.close()
            if !succeeded {
                InlyCaptureVault.secureRemoveTemporaryFile(at: plaintextURL)
            }
        }

        var written: UInt64 = 0
        for chunkIndex in 0..<totalChunks {
            guard let lenData = try reader.read(upToCount: 4), lenData.count == 4 else {
                throw InlyCapturePrivacyError.truncatedChunkStream
            }
            let boxLen = Int(readBigEndianUInt32(lenData, offset: 0))
            guard boxLen > 28,
                  let combined = try reader.read(upToCount: boxLen),
                  combined.count == boxLen else {
                throw InlyCapturePrivacyError.truncatedChunkStream
            }
            let aad = videoChunkAAD(fileID: fileID, chunkIndex: chunkIndex, totalChunks: totalChunks)
            let plaintext: Data
            do {
                let box = try AES.GCM.SealedBox(combined: combined)
                plaintext = try AES.GCM.open(box, using: fileKey, authenticating: aad)
            } catch {
                throw InlyCapturePrivacyError.chunkAuthenticationFailed(chunkIndex)
            }
            try writer.write(contentsOf: plaintext)
            written += UInt64(plaintext.count)
        }

        // Ensure no trailing unauthenticated garbage remains and total byte count matches header.
        if let trailing = try reader.read(upToCount: 1), !trailing.isEmpty {
            throw InlyCapturePrivacyError.invalidChunkHeader
        }
        guard written == expectedByteCount else {
            throw InlyCapturePrivacyError.truncatedChunkStream
        }
        succeeded = true
    }

    private static func appendBigEndian(_ value: UInt32, to data: inout Data) {
        var be = value.bigEndian
        withUnsafeBytes(of: &be) { data.append(contentsOf: $0) }
    }

    private static func appendBigEndian(_ value: UInt64, to data: inout Data) {
        var be = value.bigEndian
        withUnsafeBytes(of: &be) { data.append(contentsOf: $0) }
    }

    private static func readBigEndianUInt32(_ data: Data, offset: Int) -> UInt32 {
        let base = data.startIndex + offset
        return (UInt32(data[base]) << 24)
            | (UInt32(data[base + 1]) << 16)
            | (UInt32(data[base + 2]) << 8)
            | UInt32(data[base + 3])
    }

    private static func readBigEndianUInt64(_ data: Data, offset: Int) -> UInt64 {
        let hi = UInt64(readBigEndianUInt32(data, offset: offset))
        let lo = UInt64(readBigEndianUInt32(data, offset: offset + 4))
        return (hi << 32) | lo
    }
}


// MARK: - Capture-Time Provenance Signing (ephemeral Ed25519 per capture, Ry "add", Dec 18 2026)
//
// Privacy model: provenance is computed strictly AFTER the EXIF/GPS/IPTC/video-metadata strip. Every capture is
// signed by a FRESH ephemeral Ed25519 key that is discarded immediately after signing, so no static device key
// links captures to one phone. The payload carries no device ID, serial, GPS, or EXIF. The detached receipt is
// sealed (AES-GCM-256) under a key derived from the per-file key and stored next to the encrypted media with
// .completeFileProtection and isExcludedFromBackup = true.
//
// Honest limitation: an ephemeral self-signed receipt proves that the media is byte-identical to what was signed
// at seal time and that the receipt was not altered; it does not by itself prove which device produced it (that
// is intentional — no device-linkable identity).

nonisolated enum InlyCaptureProvenanceMediaKind: String, Codable, Equatable, Sendable {
    case photo
    case video
}

nonisolated enum InlyCaptureProvenanceMode: String, Codable, Equatable, Sendable {
    case photo
    case video
    case drone
    case scan
}

nonisolated enum InlyCaptureProvenanceError: Error, Equatable, Sendable {
    case signingFailed
    case malformedReceipt
    case ioFailed
}

/// Canonical, deterministic statement signed for one capture. Field order is fixed by canonicalBytes().
nonisolated struct InlyCaptureProvenancePayload: Codable, Equatable, Sendable {
    static let currentVersion = "inly.provenance.v1"
    static let domainSeparator = "INLY-CAPTURE-PROVENANCE-V1"

    var version: String
    var fileID: UUID
    var mediaKind: InlyCaptureProvenanceMediaKind
    var captureMode: InlyCaptureProvenanceMode
    /// Lowercase hex SHA-256 of the STRIPPED media bytes.
    var mediaSHA256Hex: String
    var capturedAtEpochSeconds: Int64
    var metadataStripped: Bool
    var ephemeralPublicKeyBase64: String

    init(
        version: String = InlyCaptureProvenancePayload.currentVersion,
        fileID: UUID,
        mediaKind: InlyCaptureProvenanceMediaKind,
        captureMode: InlyCaptureProvenanceMode,
        mediaSHA256Hex: String,
        capturedAtEpochSeconds: Int64,
        metadataStripped: Bool = true,
        ephemeralPublicKeyBase64: String
    ) {
        self.version = version
        self.fileID = fileID
        self.mediaKind = mediaKind
        self.captureMode = captureMode
        self.mediaSHA256Hex = mediaSHA256Hex
        self.capturedAtEpochSeconds = capturedAtEpochSeconds
        self.metadataStripped = metadataStripped
        self.ephemeralPublicKeyBase64 = ephemeralPublicKeyBase64
    }

    /// Deterministic encoding: domain separator + length-prefixed UTF-8 fields in a fixed order. Independent of
    /// JSON key ordering, locale, or floating-point formatting.
    var canonicalBytes: Data {
        var out = Data()
        let fields = [
            Self.domainSeparator,
            version,
            fileID.uuidString.lowercased(),
            mediaKind.rawValue,
            captureMode.rawValue,
            mediaSHA256Hex,
            String(capturedAtEpochSeconds),
            metadataStripped ? "true" : "false",
            ephemeralPublicKeyBase64,
        ]
        for field in fields {
            let bytes = Data(field.utf8)
            var len = UInt32(bytes.count).bigEndian
            withUnsafeBytes(of: &len) { out.append(contentsOf: $0) }
            out.append(bytes)
        }
        return out
    }
}

/// Detached provenance receipt: the canonical payload plus the ephemeral Ed25519 signature over it.
nonisolated struct InlyCaptureProvenanceReceipt: Codable, Equatable, Sendable {
    var payload: InlyCaptureProvenancePayload
    /// Base64 of the 64-byte Ed25519 signature.
    var signatureBase64: String
}

/// Privacy-sanitized, per-file encrypted capture plus its capture-time provenance receipt.
nonisolated struct InlyCaptureSealedRecord: Equatable, Sendable {
    var encryptedRef: InlyEncryptedCaptureRef
    var provenance: InlyCaptureProvenanceReceipt
    /// Sealed detached receipt file (<fileID>.inlyprov) stored beside the encrypted media.
    var provenanceReceiptURL: URL
}

nonisolated enum InlyCaptureProvenance {
    static let hashChunkSize = 256 * 1024
    static let receiptFileExtension = "inlyprov"
    static let receiptMagic: [UInt8] = Array("INLYPR01".utf8)

    // MARK: Hashing (stripped media only)

    static func hexLowercase<D: Sequence>(_ digest: D) -> String where D.Element == UInt8 {
        let table = Array("0123456789abcdef".utf8)
        var out: [UInt8] = []
        for byte in digest {
            out.append(table[Int(byte >> 4)])
            out.append(table[Int(byte & 0x0F)])
        }
        return String(decoding: out, as: UTF8.self)
    }

    static func sha256Hex(ofStrippedMedia data: Data) -> String {
        hexLowercase(SHA256.hash(data: data))
    }

    /// Streaming SHA-256 over a file in 256 KB reads so large videos stay low-RAM.
    static func sha256Hex(ofStrippedMediaFileAt url: URL, chunkSize: Int = hashChunkSize) throws -> String {
        let reader: FileHandle
        do { reader = try FileHandle(forReadingFrom: url) } catch { throw InlyCapturePrivacyError.ioFailed }
        defer { try? reader.close() }
        var hasher = SHA256()
        while true {
            let chunk: Data?
            do { chunk = try reader.read(upToCount: max(chunkSize, 1024)) } catch { throw InlyCapturePrivacyError.ioFailed }
            guard let chunk, !chunk.isEmpty else { break }
            hasher.update(data: chunk)
        }
        return hexLowercase(hasher.finalize())
    }

    // MARK: Signing

    /// Signs the stripped media hash with a fresh ephemeral Ed25519 key. The private key exists only inside this
    /// call and is dropped (and zeroed on a best-effort basis) before returning.
    static func signStrippedCapture(
        mediaSHA256Hex: String,
        fileID: UUID,
        mediaKind: InlyCaptureProvenanceMediaKind,
        captureMode: InlyCaptureProvenanceMode,
        capturedAt: Date
    ) throws -> InlyCaptureProvenanceReceipt {
        var ephemeralKey = Curve25519.Signing.PrivateKey()
        defer {
            ephemeralKey = Curve25519.Signing.PrivateKey() // overwrite local copy with unrelated fresh material
            _ = ephemeralKey
        }
        let payload = InlyCaptureProvenancePayload(
            fileID: fileID,
            mediaKind: mediaKind,
            captureMode: captureMode,
            mediaSHA256Hex: mediaSHA256Hex,
            capturedAtEpochSeconds: Int64(capturedAt.timeIntervalSince1970.rounded(.down)),
            metadataStripped: true,
            ephemeralPublicKeyBase64: ephemeralKey.publicKey.rawRepresentation.base64EncodedString()
        )
        guard let signature = try? ephemeralKey.signature(for: payload.canonicalBytes) else {
            throw InlyCaptureProvenanceError.signingFailed
        }
        return InlyCaptureProvenanceReceipt(payload: payload, signatureBase64: signature.base64EncodedString())
    }

    static func defaultMode(for kind: InlyCaptureMediaKind) -> InlyCaptureProvenanceMode {
        switch kind {
        case .photo: return .photo
        case .video: return .video
        case .droneScreenshot: return .drone
        case .scanSnapshot: return .scan
        }
    }

    // MARK: Verification

    /// Checks receipt structure, version, metadataStripped flag, Ed25519 signature over the canonical payload,
    /// and that the recomputed SHA-256 of the stripped media matches mediaSHA256Hex.
    static func verifySignatureAndStructure(_ receipt: InlyCaptureProvenanceReceipt) -> Bool {
        let p = receipt.payload
        guard p.version == InlyCaptureProvenancePayload.currentVersion,
              p.metadataStripped,
              p.mediaSHA256Hex.count == 64,
              p.mediaSHA256Hex.allSatisfy({ "0123456789abcdef".contains($0) }),
              let publicKeyData = Data(base64Encoded: p.ephemeralPublicKeyBase64),
              publicKeyData.count == 32,
              let signature = Data(base64Encoded: receipt.signatureBase64),
              signature.count == 64,
              let publicKey = try? Curve25519.Signing.PublicKey(rawRepresentation: publicKeyData) else {
            return false
        }
        return publicKey.isValidSignature(signature, for: p.canonicalBytes)
    }

    static func constantTimeEqualHex(_ a: String, _ b: String) -> Bool {
        let x = Array(a.utf8), y = Array(b.utf8)
        guard x.count == y.count else { return false }
        var diff: UInt8 = 0
        for i in 0..<x.count { diff |= x[i] ^ y[i] }
        return diff == 0
    }

    static func verify(receipt: InlyCaptureProvenanceReceipt, againstMediaData strippedMedia: Data) -> Bool {
        guard verifySignatureAndStructure(receipt) else { return false }
        return constantTimeEqualHex(sha256Hex(ofStrippedMedia: strippedMedia), receipt.payload.mediaSHA256Hex)
    }

    static func verify(receipt: InlyCaptureProvenanceReceipt, againstMediaFileURL strippedMediaURL: URL) -> Bool {
        guard verifySignatureAndStructure(receipt),
              let actual = try? sha256Hex(ofStrippedMediaFileAt: strippedMediaURL) else { return false }
        return constantTimeEqualHex(actual, receipt.payload.mediaSHA256Hex)
    }

    // MARK: Sealed detached receipt file

    static func receiptURL(for ref: InlyEncryptedCaptureRef) -> URL {
        ref.encryptedURL.deletingLastPathComponent()
            .appendingPathComponent("\(ref.fileID.uuidString).\(receiptFileExtension)")
    }

    private static func receiptKey(fileKey: SymmetricKey, fileID: UUID) -> SymmetricKey {
        HKDF<SHA256>.deriveKey(
            inputKeyMaterial: fileKey,
            info: Data("inly.capture.provenance.receipt.v1.\(fileID.uuidString)".utf8),
            outputByteCount: 32
        )
    }

    private static func receiptAAD(fileID: UUID) -> Data {
        Data("inly.capture.provenance.receipt.v1.\(fileID.uuidString)".utf8)
    }

    /// Writes the receipt sealed under HKDF(per-file key) as <fileID>.inlyprov, then applies
    /// .completeFileProtection and isExcludedFromBackup = true (same as the encrypted media files).
    static func writeSealedReceipt(
        _ receipt: InlyCaptureProvenanceReceipt,
        for ref: InlyEncryptedCaptureRef,
        vaultKey: Data
    ) throws -> URL {
        let fileKey = try InlyCaptureCrypto.unwrapFileKey(ref.wrappedFileKey, fileID: ref.fileID, vaultKey: vaultKey)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let plaintext = try encoder.encode(receipt)
        guard let sealed = try AES.GCM.seal(
            plaintext,
            using: receiptKey(fileKey: fileKey, fileID: ref.fileID),
            authenticating: receiptAAD(fileID: ref.fileID)
        ).combined else {
            throw InlyCaptureProvenanceError.ioFailed
        }
        var blob = Data(receiptMagic)
        blob.append(sealed)
        let url = receiptURL(for: ref)
        #if os(iOS) || os(tvOS) || os(watchOS)
        try blob.write(to: url, options: [.atomic, .completeFileProtection])
        #else
        try blob.write(to: url, options: [.atomic])
        #endif
        InlyCaptureVault.applyCompleteProtectionAndExcludeBackup(to: url)
        return url
    }

    /// Loads and unseals the detached receipt for a capture. Throws if missing, tampered, or wrong vault key.
    static func loadSealedReceipt(
        for ref: InlyEncryptedCaptureRef,
        vaultKey: Data
    ) throws -> InlyCaptureProvenanceReceipt {
        let blob = try Data(contentsOf: receiptURL(for: ref))
        guard blob.count > receiptMagic.count,
              Array(blob.prefix(receiptMagic.count)) == receiptMagic else {
            throw InlyCaptureProvenanceError.malformedReceipt
        }
        let fileKey = try InlyCaptureCrypto.unwrapFileKey(ref.wrappedFileKey, fileID: ref.fileID, vaultKey: vaultKey)
        let box = try AES.GCM.SealedBox(combined: blob.dropFirst(receiptMagic.count))
        let plaintext = try AES.GCM.open(
            box,
            using: receiptKey(fileKey: fileKey, fileID: ref.fileID),
            authenticating: receiptAAD(fileID: ref.fileID)
        )
        guard let receipt = try? JSONDecoder().decode(InlyCaptureProvenanceReceipt.self, from: plaintext) else {
            throw InlyCaptureProvenanceError.malformedReceipt
        }
        return receipt
    }
}

// MARK: - Vault Orchestration, Protection & Guaranteed Temp Cleanup

nonisolated enum InlyCaptureVault {
    /// Default encrypted capture storage directory under Application Support (protected + excluded from backup).
    static var defaultDirectory: URL {
        let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = root.appendingPathComponent("InlyCaptures", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        applyCompleteProtectionAndExcludeBackup(to: dir)
        return dir
    }

    /// Applies NSFileProtectionComplete (on Apple platforms) and excludes the URL from cloud backups.
    static func applyCompleteProtectionAndExcludeBackup(to url: URL) {
        #if os(iOS) || os(tvOS) || os(watchOS)
        try? FileManager.default.setAttributes(
            [.protectionKey: FileProtectionType.complete],
            ofItemAtPath: url.path
        )
        #endif
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var mutableURL = url
        try? mutableURL.setResourceValues(values)
    }

    /// Best-effort zero-overwrite (bounded to 4 MB to avoid stalling flash I/O), truncate to 0, and unlink.
    static func secureRemoveTemporaryFile(at url: URL) {
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path) else { return }
        if let attrs = try? fm.attributesOfItem(atPath: url.path),
           let size = (attrs[.size] as? NSNumber)?.int64Value,
           size > 0,
           let handle = try? FileHandle(forWritingTo: url) {
            let maxWipe = min(Int(size), 4 * 1024 * 1024)
            let zeroBlock = Data(repeating: 0, count: 64 * 1024)
            var remaining = maxWipe
            try? handle.seek(toOffset: 0)
            while remaining > 0 {
                let n = min(remaining, zeroBlock.count)
                try? handle.write(contentsOf: n == zeroBlock.count ? zeroBlock : zeroBlock.prefix(n))
                remaining -= n
            }
            try? handle.truncate(atOffset: 0)
            try? handle.synchronize()
            try? handle.close()
        }
        try? fm.removeItem(at: url)
    }

    /// Strips EXIF/GPS/IPTC metadata and encrypts captured photo bytes with a fresh per-file AES-GCM-256 key.
    static func sealCapturedPhoto(
        _ rawImageData: Data,
        kind: InlyCaptureMediaKind = .photo,
        vaultKey: Data? = nil,
        directory: URL? = nil
    ) throws -> InlyEncryptedCaptureRef {
        try sealCapturedPhotoRecord(rawImageData, kind: kind, vaultKey: vaultKey, directory: directory).encryptedRef
    }

    /// Strips EXIF/GPS/IPTC, signs the STRIPPED bytes with a fresh ephemeral Ed25519 key, encrypts with a fresh
    /// per-file AES-GCM-256 key, and writes the sealed detached provenance receipt beside the encrypted media.
    static func sealCapturedPhotoRecord(
        _ rawImageData: Data,
        kind: InlyCaptureMediaKind = .photo,
        captureMode: InlyCaptureProvenanceMode? = nil,
        vaultKey: Data? = nil,
        directory: URL? = nil
    ) throws -> InlyCaptureSealedRecord {
        guard !rawImageData.isEmpty else { throw InlyCapturePrivacyError.emptyInput }
        let key = try resolveVaultKey(explicit: vaultKey)

        let stripped: Data
        #if canImport(ImageIO) && canImport(UniformTypeIdentifiers)
        if let imageIOStripped = InlyCaptureMetadataStripper.stripPhotoMetadataViaImageIO(rawImageData) {
            stripped = imageIOStripped
        } else {
            stripped = InlyCaptureMetadataStripper.stripImageData(rawImageData)
        }
        #else
        stripped = InlyCaptureMetadataStripper.stripImageData(rawImageData)
        #endif

        let fileID = UUID()
        let result = try InlyCaptureCrypto.encryptPhoto(stripped, fileID: fileID, vaultKey: key)
        let dir = directory ?? defaultDirectory
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let dest = dir.appendingPathComponent("\(fileID.uuidString).inlyphoto")
        #if os(iOS) || os(tvOS) || os(watchOS)
        try result.ciphertext.write(to: dest, options: [.atomic, .completeFileProtection])
        #else
        try result.ciphertext.write(to: dest, options: [.atomic])
        #endif
        applyCompleteProtectionAndExcludeBackup(to: dest)

        let ref = InlyEncryptedCaptureRef(
            fileID: fileID,
            kind: kind,
            encryptedURL: dest,
            wrappedFileKey: result.wrappedFileKey,
            contentType: InlyCaptureMetadataStripper.isPNG(stripped) ? "image/png" : "image/jpeg",
            byteCount: Int64(stripped.count),
            chunkCount: 0,
            createdAt: Date(),
            exifStripped: true
        )

        // Provenance: hash the post-strip bytes only.
        do {
            let receipt = try InlyCaptureProvenance.signStrippedCapture(
                mediaSHA256Hex: InlyCaptureProvenance.sha256Hex(ofStrippedMedia: stripped),
                fileID: fileID,
                mediaKind: .photo,
                captureMode: captureMode ?? InlyCaptureProvenance.defaultMode(for: kind),
                capturedAt: ref.createdAt
            )
            let receiptURL = try InlyCaptureProvenance.writeSealedReceipt(receipt, for: ref, vaultKey: key)
            return InlyCaptureSealedRecord(encryptedRef: ref, provenance: receipt, provenanceReceiptURL: receiptURL)
        } catch {
            try? FileManager.default.removeItem(at: dest)
            throw error
        }
    }

    /// Decrypts a previously sealed photo back into memory.
    static func openCapturedPhoto(
        _ ref: InlyEncryptedCaptureRef,
        vaultKey: Data? = nil
    ) throws -> Data {
        let key = try resolveVaultKey(explicit: vaultKey)
        let ciphertext = try Data(contentsOf: ref.encryptedURL)
        return try InlyCaptureCrypto.decryptPhoto(
            ciphertext,
            wrappedFileKey: ref.wrappedFileKey,
            fileID: ref.fileID,
            vaultKey: key
        )
    }

    /// Strips video metadata, encrypts in 256 KB AES-GCM chunks, and guarantees secure cleanup of ALL unencrypted
    /// temporary files (both the raw capture and intermediate stripped file) whether sealing succeeds or throws.
    static func sealCapturedVideo(
        at rawTempVideoURL: URL,
        vaultKey: Data? = nil,
        directory: URL? = nil,
        chunkSize: Int = InlyCaptureCrypto.defaultChunkSize
    ) async throws -> InlyEncryptedCaptureRef {
        try await sealCapturedVideoRecord(
            at: rawTempVideoURL, vaultKey: vaultKey, directory: directory, chunkSize: chunkSize
        ).encryptedRef
    }

    /// Strips video metadata, signs the STRIPPED file with a streaming SHA-256 and a fresh ephemeral Ed25519 key,
    /// encrypts in 256 KB AES-GCM chunks, writes the sealed detached provenance receipt, and guarantees secure
    /// cleanup of ALL unencrypted temporary files.
    static func sealCapturedVideoRecord(
        at rawTempVideoURL: URL,
        captureMode: InlyCaptureProvenanceMode = .video,
        vaultKey: Data? = nil,
        directory: URL? = nil,
        chunkSize: Int = InlyCaptureCrypto.defaultChunkSize
    ) async throws -> InlyCaptureSealedRecord {
        let strippedTempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("inly-strip-\(UUID().uuidString).mov")
        defer {
            secureRemoveTemporaryFile(at: rawTempVideoURL)
            secureRemoveTemporaryFile(at: strippedTempURL)
        }

        let key = try resolveVaultKey(explicit: vaultKey)
        let sourceForEncryption: URL
        #if canImport(AVFoundation)
        sourceForEncryption = try await InlyCaptureMetadataStripper.stripVideoMetadata(
            inputURL: rawTempVideoURL,
            outputURL: strippedTempURL
        )
        #else
        sourceForEncryption = rawTempVideoURL
        #endif

        let fileID = UUID()
        let dir = directory ?? defaultDirectory
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let dest = dir.appendingPathComponent("\(fileID.uuidString).inlyvideo")
        let encrypted = try InlyCaptureCrypto.encryptVideoFile(
            at: sourceForEncryption,
            to: dest,
            fileID: fileID,
            vaultKey: key,
            chunkSize: chunkSize
        )
        applyCompleteProtectionAndExcludeBackup(to: dest)

        let ref = InlyEncryptedCaptureRef(
            fileID: fileID,
            kind: .video,
            encryptedURL: dest,
            wrappedFileKey: encrypted.wrappedFileKey,
            contentType: "video/quicktime",
            byteCount: encrypted.byteCount,
            chunkCount: encrypted.chunkCount,
            createdAt: Date(),
            exifStripped: true
        )

        // Provenance: streaming hash of the post-strip video file only.
        do {
            let receipt = try InlyCaptureProvenance.signStrippedCapture(
                mediaSHA256Hex: try InlyCaptureProvenance.sha256Hex(ofStrippedMediaFileAt: sourceForEncryption),
                fileID: fileID,
                mediaKind: .video,
                captureMode: captureMode,
                capturedAt: ref.createdAt
            )
            let receiptURL = try InlyCaptureProvenance.writeSealedReceipt(receipt, for: ref, vaultKey: key)
            return InlyCaptureSealedRecord(encryptedRef: ref, provenance: receipt, provenanceReceiptURL: receiptURL)
        } catch {
            try? FileManager.default.removeItem(at: dest)
            throw error
        }
    }

    // MARK: Provenance verification from the vault

    /// Opens a sealed photo, loads its detached receipt, and verifies signature + stripped-media hash.
    static func verifyCapturedPhotoProvenance(
        _ ref: InlyEncryptedCaptureRef,
        receipt: InlyCaptureProvenanceReceipt? = nil,
        vaultKey: Data? = nil
    ) throws -> Bool {
        let key = try resolveVaultKey(explicit: vaultKey)
        let loaded = try receipt ?? InlyCaptureProvenance.loadSealedReceipt(for: ref, vaultKey: key)
        guard loaded.payload.fileID == ref.fileID else { return false }
        let stripped = try openCapturedPhoto(ref, vaultKey: key)
        return InlyCaptureProvenance.verify(receipt: loaded, againstMediaData: stripped)
    }

    /// Decrypts a sealed video to a private temp file, verifies signature + streaming stripped-media hash, and
    /// securely wipes the temp file afterwards.
    static func verifyCapturedVideoProvenance(
        _ ref: InlyEncryptedCaptureRef,
        receipt: InlyCaptureProvenanceReceipt? = nil,
        vaultKey: Data? = nil
    ) throws -> Bool {
        let key = try resolveVaultKey(explicit: vaultKey)
        let loaded = try receipt ?? InlyCaptureProvenance.loadSealedReceipt(for: ref, vaultKey: key)
        guard loaded.payload.fileID == ref.fileID else { return false }
        let temp = FileManager.default.temporaryDirectory
            .appendingPathComponent("inly-prov-verify-\(UUID().uuidString).mov")
        defer { secureRemoveTemporaryFile(at: temp) }
        try InlyCaptureCrypto.decryptVideoFile(
            at: ref.encryptedURL,
            to: temp,
            wrappedFileKey: ref.wrappedFileKey,
            fileID: ref.fileID,
            vaultKey: key
        )
        return InlyCaptureProvenance.verify(receipt: loaded, againstMediaFileURL: temp)
    }

    private static func resolveVaultKey(explicit: Data?) throws -> Data {
        if let explicit, explicit.count >= 32 { return explicit }
        #if canImport(UIKit) && !INLY_ADMIN && !INLY_CAPTURE_STANDALONE
        if case .success(let key) = InlyVault.hmacKey() {
            return key
        }
        #endif
        throw InlyCapturePrivacyError.vaultKeyUnavailable
    }
}
// MARK: - Atomic Capture & Provenance Deletion (Ry, Dec 18 2026, 8:20 AM; Inly Security note on orphaned receipts)

nonisolated enum InlyCaptureDeletionError: Error, Equatable, Sendable {
    /// The file ID is empty or contains path characters, so it could point outside the vault.
    case invalidFileID
}

/// Result of deleting one capture. "deleted" is true when the file existed and is now gone from disk.
nonisolated struct InlyCaptureDeletionReport: Equatable, Sendable {
    var fileID: String
    /// True when the encrypted media file (.inlyphoto or .inlyvideo) existed and was removed.
    var deletedMediaFile: Bool
    /// True when the <fileID>.inlyprov provenance receipt existed and was removed.
    var deletedProvenanceReceipt: Bool
    /// Cached thumbnail/preview files named <fileID>* that were removed.
    var deletedCacheFilesCount: Int
    /// Anything still on disk for this file ID after deletion (empty means zero orphans).
    var remainingOrphans: [String]
    /// Every path removed by this call.
    var removedPaths: [String] = []

    var isClean: Bool { remainingOrphans.isEmpty }
}

nonisolated enum InlyCapturePrivacy {
    static let encryptedMediaExtensions = ["inlyphoto", "inlyvideo"]
    /// Preview/thumbnail extensions that may be cached next to a capture under the same file ID.
    static let cachedPreviewExtensions = ["thumb", "thumbnail", "preview", "jpg", "jpeg", "png", "heic"]

    /// Atomically deletes a capture: securely overwrites and unlinks BOTH the encrypted media file
    /// (.inlyphoto / .inlyvideo) AND its <fileID>.inlyprov receipt, plus every cached file named <fileID>*
    /// in the vault and in each cache directory, so no orphaned receipt or preview stays on disk.
    /// Idempotent: missing files are simply reported as not deleted.
    @discardableResult
    static func deleteCapturedMedia(
        fileID: String,
        mediaKind: InlyCaptureMediaKind? = nil,
        vaultDirectory: URL,
        cacheDirectories: [URL] = []
    ) throws -> InlyCaptureDeletionReport {
        let id = try validatedFileID(fileID)
        let fm = FileManager.default
        var removed: [String] = []
        var deletedMedia = false
        var deletedReceipt = false
        var cacheCount = 0

        // The receipt is keyed by the capture's canonical (uppercase) UUID string; also cover a lowercase spelling.
        var idSpellings = [id]
        if let uuid = UUID(uuidString: id) {
            for s in [uuid.uuidString, uuid.uuidString.lowercased()] where !idSpellings.contains(s) { idSpellings.append(s) }
        }

        var dirs = [vaultDirectory]
        for c in cacheDirectories where !dirs.contains(where: { $0.standardizedFileURL.path == c.standardizedFileURL.path }) {
            dirs.append(c)
        }

        for dir in dirs {
            guard let names = try? fm.contentsOfDirectory(atPath: dir.path) else { continue }
            for name in names {
                guard let owner = ownerFileID(ofFileNamed: name, spellings: idSpellings) else { continue }
                _ = owner
                let url = dir.appendingPathComponent(name)
                var isDir: ObjCBool = false
                guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else { continue }
                let ext = (name as NSString).pathExtension.lowercased()
                if isDir.boolValue {
                    try? fm.removeItem(at: url)
                } else {
                    InlyCaptureVault.secureRemoveTemporaryFile(at: url)
                }
                guard !fm.fileExists(atPath: url.path) else { continue }
                removed.append(url.path)
                if dir.standardizedFileURL.path == vaultDirectory.standardizedFileURL.path,
                   encryptedMediaExtensions.contains(ext) {
                    deletedMedia = true
                } else if ext == InlyCaptureProvenance.receiptFileExtension {
                    deletedReceipt = true
                } else {
                    cacheCount += 1
                }
            }
        }
        _ = mediaKind

        let orphans = remainingFiles(forFileIDSpellings: idSpellings, in: dirs)
        return InlyCaptureDeletionReport(
            fileID: id,
            deletedMediaFile: deletedMedia,
            deletedProvenanceReceipt: deletedReceipt,
            deletedCacheFilesCount: cacheCount,
            remainingOrphans: orphans,
            removedPaths: removed
        )
    }

    /// Convenience: deletes the capture an encrypted reference points at (its own folder is the vault).
    @discardableResult
    static func deleteCapturedMedia(
        _ ref: InlyEncryptedCaptureRef,
        vaultDirectory: URL? = nil,
        cacheDirectories: [URL] = []
    ) throws -> InlyCaptureDeletionReport {
        try deleteCapturedMedia(
            fileID: ref.fileID.uuidString,
            mediaKind: ref.kind,
            vaultDirectory: vaultDirectory ?? ref.encryptedURL.deletingLastPathComponent(),
            cacheDirectories: cacheDirectories
        )
    }

    /// Convenience: deletes the capture a sealed record points at, including its receipt.
    @discardableResult
    static func deleteCapturedMedia(
        _ record: InlyCaptureSealedRecord,
        vaultDirectory: URL? = nil,
        cacheDirectories: [URL] = []
    ) throws -> InlyCaptureDeletionReport {
        let ref = record.encryptedRef
        return try deleteCapturedMedia(
            fileID: ref.fileID.uuidString,
            mediaKind: ref.kind,
            vaultDirectory: vaultDirectory ?? record.provenanceReceiptURL.deletingLastPathComponent(),
            cacheDirectories: cacheDirectories
        )
    }

    /// Files still on disk for a capture (media, receipt, previews) across the given directories.
    static func remainingFiles(forFileID fileID: String, in directories: [URL]) -> [String] {
        guard let id = try? validatedFileID(fileID) else { return [] }
        var spellings = [id]
        if let uuid = UUID(uuidString: id) {
            for s in [uuid.uuidString, uuid.uuidString.lowercased()] where !spellings.contains(s) { spellings.append(s) }
        }
        return remainingFiles(forFileIDSpellings: spellings, in: directories)
    }

    private static func remainingFiles(forFileIDSpellings spellings: [String], in directories: [URL]) -> [String] {
        let fm = FileManager.default
        var out: [String] = []
        for dir in directories {
            guard let names = try? fm.contentsOfDirectory(atPath: dir.path) else { continue }
            for name in names where ownerFileID(ofFileNamed: name, spellings: spellings) != nil {
                out.append(dir.appendingPathComponent(name).path)
            }
        }
        return out.sorted()
    }

    /// A file belongs to a capture when its name is "<fileID>" or "<fileID>" followed by ".", "-" or "_".
    private static func ownerFileID(ofFileNamed name: String, spellings: [String]) -> String? {
        for s in spellings {
            if name == s { return s }
            for sep in [".", "-", "_"] where name.hasPrefix(s + sep) { return s }
        }
        return nil
    }

    private static func validatedFileID(_ fileID: String) throws -> String {
        let id = fileID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty, !id.contains("/"), !id.contains("\\"), id != ".", id != "..", !id.contains("\0") else {
            throw InlyCaptureDeletionError.invalidFileID
        }
        return id
    }
}
