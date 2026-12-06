// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Hybrid post-quantum key exchange: X25519 + ML-KEM-768 (FIPS 203), CryptoKit only (iOS 26+; Hub targets iOS 27).
// Shared by inly-comsec/v2 (InlyComsecHybrid.swift) and the Inly Sync v2 pairing draft
// (Shared/sync-protocol/InlySyncPQ.swift). No new primitives: CryptoKit Curve25519, MLKEM768, SHA256, HKDF, HMAC.
//
// Combiner input order follows RFC 10024 X25519MLKEM768: ikm = ML-KEM-768 shared secret (32) || X25519 secret (32).
// Callers must also bind every public value (X25519 keys, ML-KEM encapsulation key and ciphertext), the version
// offer and a context label into the KDF (the transcript), so the result is safe if either X25519 or ML-KEM holds.
// Public Inly Hub only for now: compiles to nothing in Inly Admin.
#if !INLY_ADMIN
import CryptoKit
import Foundation

nonisolated enum InlyHybridKEM {
    static let x25519Length = 32
    static let encapsulationKeyLength = 1184  // ML-KEM-768 ek
    static let ciphertextLength = 1088        // ML-KEM-768 ct
    static let sharedSecretLength = 32
    static let seedLength = 64                // FIPS 203 seed form d || z

    /// X25519 with the all-zero (low-order point) result refused.
    static func x25519(_ priv: Curve25519.KeyAgreement.PrivateKey, _ peer: Data) throws -> Data {
        guard peer.count == x25519Length else { throw InlyComsecError.badHandshake }
        let shared: SharedSecret
        do { shared = try priv.sharedSecretFromKeyAgreement(with: .init(rawRepresentation: peer)) }
        catch { throw InlyComsecError.badHandshake }
        var out = shared.withUnsafeBytes { Data($0) }
        try checkedX25519(&out)
        return out
    }

    /// Refuses (and wipes) a short or all-zero X25519 result, i.e. a low-order peer point. Kept apart from the
    /// backend call so the check itself is tested: BoringSSL (swift-crypto on Linux) already refuses an all-zero
    /// result, and Inly does not rely on CryptoKit doing the same.
    static func checkedX25519(_ out: inout Data) throws {
        guard out.count == x25519Length, !InlyZeroize.isZero(out) else {
            InlyZeroize.wipe(&out); throw InlyComsecError.badHandshake
        }
    }

    /// ikm = kem_ss || x_ss, in one scrubbed buffer (inputs are wiped).
    static func combine(kem: inout Data, x: inout Data, extra: InlySecureBytes? = nil) throws -> InlySecureBytes {
        defer { InlyZeroize.wipe(&kem); InlyZeroize.wipe(&x) }
        guard kem.count == sharedSecretLength, x.count == x25519Length else { throw InlyComsecError.badHandshake }
        var ikm = Data(capacity: 64 + (extra?.count ?? 0))
        ikm.append(kem); ikm.append(x)
        if let extra { try extra.withBytes { ikm.append(contentsOf: $0) } }
        return InlySecureBytes(consuming: &ikm)
    }

    /// The side that sends the encapsulation key (phone in COMSEC, I in Sync pairing). Keys live for one handshake.
    nonisolated final class Initiator: @unchecked Sendable {
        let x: Curve25519.KeyAgreement.PrivateKey
        let kem: MLKEM768.PrivateKey
        var xPublic: Data { x.publicKey.rawRepresentation }
        var encapsulationKey: Data { kem.publicKey.rawRepresentation }

        init(x: Curve25519.KeyAgreement.PrivateKey = .init(), kem: MLKEM768.PrivateKey) {
            self.x = x; self.kem = kem
        }

        static func generate() throws -> Initiator { Initiator(kem: try MLKEM768.PrivateKey()) }

        #if DEBUG
        /// Test vectors only: fixed X25519 scalar and fixed ML-KEM seed (d || z). Not in Release builds.
        static func fixed(x: Data, kemSeed: Data) throws -> Initiator {
            guard kemSeed.count == seedLength else { throw InlyComsecError.badHandshake }
            return Initiator(x: try .init(rawRepresentation: x),
                             kem: try MLKEM768.PrivateKey(seedRepresentation: kemSeed, publicKey: nil))
        }
        #endif

        /// Decapsulates and runs X25519. A tampered ciphertext gives an unrelated secret (FIPS 203 implicit
        /// rejection), so the caller's key confirmation fails; it never falls back to X25519 alone.
        func finish(peerX: Data, ciphertext: Data, extra: InlySecureBytes? = nil) throws -> InlySecureBytes {
            guard ciphertext.count == ciphertextLength else { throw InlyComsecError.badHandshake }
            var xs = try InlyHybridKEM.x25519(x, peerX)
            var ks: Data
            do { ks = try kem.decapsulate(ciphertext).withUnsafeBytes { Data($0) } }
            catch { InlyZeroize.wipe(&xs); throw InlyComsecError.badHandshake }
            return try InlyHybridKEM.combine(kem: &ks, x: &xs, extra: extra)
        }
    }

    /// The side that receives the encapsulation key (Mind in COMSEC, A in Sync pairing).
    static func respond(peerX: Data, encapsulationKey: Data, x: Curve25519.KeyAgreement.PrivateKey = .init(),
                        extra: InlySecureBytes? = nil) throws -> (xPublic: Data, ciphertext: Data, ikm: InlySecureBytes) {
        guard encapsulationKey.count == encapsulationKeyLength else { throw InlyComsecError.badHandshake }
        let pk: MLKEM768.PublicKey
        do { pk = try MLKEM768.PublicKey(rawRepresentation: encapsulationKey) }  // FIPS 203 modulus check
        catch { throw InlyComsecError.badHandshake }
        var xs = try x25519(x, peerX)
        let enc: KEM.EncapsulationResult
        do { enc = try pk.encapsulate() } catch { InlyZeroize.wipe(&xs); throw InlyComsecError.badHandshake }
        var ks = enc.sharedSecret.withUnsafeBytes { Data($0) }
        let ikm = try combine(kem: &ks, x: &xs, extra: extra)
        return (x.publicKey.rawRepresentation, enc.encapsulated, ikm)
    }
}
#endif
