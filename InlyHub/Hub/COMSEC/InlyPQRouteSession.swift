// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Joins Security's confirmed COMSEC sessions to InlyPQRoute's rules. No crypto here; it only reads what the session
// negotiated. Call `InlyPQRoute.admit(_:host:)` once, right after InlyComsecHybrid.complete returns a session and
// before any payload is sealed. Not called by any live traffic yet (Hub has no Mind transport).
#if !INLY_ADMIN
import Foundation

nonisolated extension InlyPQRoute {
    private static let seenLock = NSLock()
    nonisolated(unsafe) private static var seen = Set<Data>()

    /// Suite from the negotiated protocol label. Unknown labels are treated as classical (never as PQ).
    static func suite(forProto proto: String) -> InlyKeyExchangeSuite {
        proto == InlyComsecVersion.v2 ? .hybridX25519MLKEM768 : .classicalX25519
    }

    /// Admits a session for `host` or throws. Refuses: an unconfirmed session, and a classical session to an Inly host
    /// (downgrade). Logs the negotiated suite once per session in DEBUG builds. Closes a refused session.
    @discardableResult
    static func admit(_ session: InlyComsecSession, host: String) throws -> InlyKeyExchangeSuite {
        guard session.confirmed else { session.close(); throw InlyComsecError.notConfirmed }
        let s = suite(forProto: session.proto)
        guard accepts(s, host: host) else {
            session.close()
            throw InlyComsecHandshakeError.downgradeRefused
        }
        seenLock.lock()
        let first = seen.insert(session.sid).inserted
        if seen.count > 256 { seen.removeAll() }
        seenLock.unlock()
        if first { logNegotiated(suite: s, proto: session.proto, host: host) }
        return s
    }
}
#endif
