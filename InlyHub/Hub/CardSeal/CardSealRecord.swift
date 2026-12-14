// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// CONCEPT (Dec 13 2026): the signed record behind an Inly member card's seal. Public Inly Hub only.
// Inly's server signs it (Inly Security's sign_record.py); Hub only ever VERIFIES it, on the phone, with public keys
// (see CardSealVerifier). No UI, no network, nothing secret in the app. Spec for Security: docs/CARD-SEAL-RECORD-V1.md.
//
// Wire form (what sign_record.py writes, what the photo reader will hand over):
//   { "key_id": "seal-2026-12-v1",
//     "record": { "card_id": "...", "username": "...", "issued": "MM/DD/YYYY", "seal_code": "..." },
//     "signatures": { "ML-DSA-65": "<base64, 3309 bytes>", "Ed25519": "<base64, 64 bytes>" } }
//
// Signed bytes, byte for byte as sign_record.py builds them:
//   "Inly card seal record v1" 0x00 || key_id (UTF-8) 0x00 || canonical JSON of "record"
// canonical JSON = Python json.dumps(record, sort_keys=True, separators=(",", ":"), ensure_ascii=False) as UTF-8.
// Hub's record has exactly these four string fields, nothing more, so the canonical form is the four keys in
// alphabetical order (card_id, issued, seal_code, username) with Python's string escaping. Every field is held to a
// strict shape first, so two different records never share signed bytes.
#if !INLY_ADMIN
import Foundation

nonisolated struct CardSealRecord: Equatable, Sendable {
    static let ed25519SignatureLength = 64
    static let mldsa65SignatureLength = 3309   // FIPS 204 ML-DSA-65
    static let domainPrefix = Data("Inly card seal record v1".utf8)

    /// Card ID, 1...64 of A-Z a-z 0-9 - _
    var cardID: String
    /// The member's username as shown on the card (NFC, 1...64 UTF-8 bytes, no control characters).
    var username: String
    /// The member's sign-up date, MM/DD/YYYY (not the print date).
    var issued: String
    /// Short Inly seal code, 4...16 of A-Z 0-9.
    var sealCode: String
    /// Which public key signed this (a rotation label), 1...32 of a-z 0-9 . _ -
    var keyID: String
    /// Ed25519 signature (64 bytes) over the signed bytes.
    var ed25519Signature: Data
    /// ML-DSA-65 signature (3309 bytes) over the same bytes (pure ML-DSA, empty context, as OpenSSL signs it).
    var mldsa65Signature: Data

    nonisolated enum FormatError: Error, Equatable, Sendable {
        case badCardID, badUsername, badIssued, badSealCode, badKeyID
        case notCanonical      // not JSON, wrong or extra fields, non-string values, bad base64
    }

    // MARK: Field shapes

    private static let digitsUpper: [ClosedRange<UInt8>] = [0x30...0x39, 0x41...0x5A]
    private static let idChars: [ClosedRange<UInt8>] = [0x30...0x39, 0x41...0x5A, 0x61...0x7A, 0x2D...0x2D, 0x5F...0x5F]
    private static let keyChars: [ClosedRange<UInt8>] = [0x30...0x39, 0x61...0x7A, 0x2E...0x2E, 0x2D...0x2D, 0x5F...0x5F]

    private static func shape(_ s: String, _ count: ClosedRange<Int>, _ set: [ClosedRange<UInt8>]) -> Bool {
        let u = Array(s.utf8)
        return count.contains(u.count) && u.allSatisfy { b in set.contains { $0.contains(b) } }
    }

    /// MM/DD/YYYY with a real calendar day, year 2000...2999.
    static func isValidIssued(_ s: String) -> Bool {
        let u = Array(s.utf8)
        guard u.count == 10, u[2] == 0x2F, u[5] == 0x2F else { return false }
        func num(_ r: Range<Int>) -> Int? {
            var v = 0
            for i in r { guard (0x30...0x39).contains(u[i]) else { return nil }; v = v * 10 + Int(u[i] - 0x30) }
            return v
        }
        guard let m = num(0..<2), let d = num(3..<5), let y = num(6..<10), (1...12).contains(m), (2000...2999).contains(y) else { return false }
        let leap = (y % 4 == 0 && y % 100 != 0) || y % 400 == 0
        let days = [31, leap ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31][m - 1]
        return (1...days).contains(d)
    }

    static func isValidUsername(_ s: String) -> Bool {
        guard (1...64).contains(s.utf8.count) else { return false }
        // Swift's == treats canonically equivalent text as equal, so compare the scalars: the signed bytes are NFC.
        guard Array(s.unicodeScalars) == Array(s.precomposedStringWithCanonicalMapping.unicodeScalars) else { return false }
        return s.unicodeScalars.allSatisfy { $0.value >= 0x20 && $0.value != 0x7F && !(0x80...0x9F).contains($0.value) }
    }

    static func isValidKeyID(_ s: String) -> Bool { shape(s, 1...32, keyChars) }

    /// Throws the first field that is not in its strict canonical shape. Signatures are checked by the verifier.
    func validateFields() throws {
        guard Self.shape(cardID, 1...64, Self.idChars) else { throw FormatError.badCardID }
        guard Self.isValidUsername(username) else { throw FormatError.badUsername }
        guard Self.isValidIssued(issued) else { throw FormatError.badIssued }
        guard Self.shape(sealCode, 4...16, Self.digitsUpper) else { throw FormatError.badSealCode }
        guard Self.isValidKeyID(keyID) else { throw FormatError.badKeyID }
    }

    // MARK: Canonical encoding (matches Python json.dumps, sort_keys, compact, ensure_ascii=False)

    /// A JSON string literal the way Python writes it with ensure_ascii=False.
    static func jsonString(_ s: String) -> String {
        var out = "\""
        for u in s.unicodeScalars {
            switch u {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            case "\u{08}": out += "\\b"
            case "\u{0C}": out += "\\f"
            default:
                if u.value < 0x20 {
                    let h = String(u.value, radix: 16)
                    out += "\\u" + String(repeating: "0", count: 4 - h.count) + h
                } else { out.unicodeScalars.append(u) }
            }
        }
        return out + "\""
    }

    /// {"card_id":...,"issued":...,"seal_code":...,"username":...} (keys already in sorted order).
    func canonicalRecordJSON() throws -> Data {
        try validateFields()
        let s = "{\"card_id\":" + Self.jsonString(cardID) + ",\"issued\":" + Self.jsonString(issued)
            + ",\"seal_code\":" + Self.jsonString(sealCode) + ",\"username\":" + Self.jsonString(username) + "}"
        return Data(s.utf8)
    }

    /// The exact bytes both signatures cover. Throws if any field is not canonical.
    func signingBytes() throws -> Data {
        var out = Self.domainPrefix
        out.append(0)
        out.append(Data(keyID.utf8))
        out.append(0)
        out.append(try canonicalRecordJSON())
        return out
    }

}

nonisolated extension CardSealRecord {
    // MARK: Signed JSON (the wire form above)

    private struct Envelope: Codable {
        let key_id: String
        let record: [String: String]
        let signatures: [String: String]
    }
    private static let sigNames = ["ML-DSA-65", "Ed25519"]
    private static let fieldNames = ["card_id", "issued", "seal_code", "username"]

    /// Strict parse of the signed JSON. Refuses extra or missing fields, non-string values and bad base64.
    /// Short or wrong-sized signatures parse; the verifier rejects them.
    init(signedJSON data: Data) throws {
        guard let e = try? JSONDecoder().decode(Envelope.self, from: data),
              e.record.keys.sorted() == Self.fieldNames,
              e.signatures.keys.sorted() == Self.sigNames.sorted(),
              let pq = Data(base64Encoded: e.signatures["ML-DSA-65"]!),
              let ed = Data(base64Encoded: e.signatures["Ed25519"]!) else { throw FormatError.notCanonical }
        self.init(cardID: e.record["card_id"]!, username: e.record["username"]!, issued: e.record["issued"]!,
                  sealCode: e.record["seal_code"]!, keyID: e.key_id, ed25519Signature: ed, mldsa65Signature: pq)
        try validateFields()
    }

    /// The same wire form back out (used by tests and tooling; Hub itself never signs).
    func signedJSON() throws -> Data {
        try validateFields()
        let e = Envelope(key_id: keyID,
                         record: ["card_id": cardID, "issued": issued, "seal_code": sealCode, "username": username],
                         signatures: ["ML-DSA-65": mldsa65Signature.base64EncodedString(),
                                      "Ed25519": ed25519Signature.base64EncodedString()])
        let enc = JSONEncoder(); enc.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try enc.encode(e)
    }
}
#endif
