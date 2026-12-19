// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Passkey / security-key client for Settings > Security. Hidden behind a flag, off by default, until Security
// tests the server check end to end. The check lives on the same endpoint as DeviceCheck. The server stores
// only each key's public key and credential ID, plus a one-time challenge to block replays.
// The client: fetch a challenge, then register or assert, sending the public key and credential ID (and, for
// assert, a one-time signature over that challenge — not stored). No IP address. No Face ID step of our own;
// iOS may show its own Face ID or passcode prompt when a passkey is used, and we cannot remove that.

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Same endpoint as DeviceCheck once that server is live. Nil means no network and no errors.
enum InlyPasskeyConfig {
    static let endpoint: URL? = nil
    static let timeout: TimeInterval = 8

    /// Off by default. Security turns this on to test the check end to end (`inly.mfaPasskeys` or `-inlyMFAPasskeys YES`).
    static func isEnabled(_ defaults: UserDefaults = .standard) -> Bool {
        #if DEBUG
        if defaults.object(forKey: InlySettingsKey.mfaPasskeys.rawValue) != nil {
            return defaults.bool(forKey: InlySettingsKey.mfaPasskeys.rawValue)
        }
        if defaults.bool(forKey: "inlyMFAPasskeys") { return true }
        return false
        #else
        return defaults.bool(forKey: InlySettingsKey.mfaPasskeys.rawValue)
        #endif
    }
}

enum InlyPasskeyError: Error, Equatable, Sendable {
    case disabled
    case noEndpoint
    case transport
    case timeout
    case encoding
    case challenge
}

enum InlyPasskeyOutcome: Equatable, Sendable {
    case skippedDisabled
    case skippedNoEndpoint
    case challenge([String: String])
    case sent
    case failedOpen
}

/// The only fields that may leave the phone, and only to Inly's server (the DeviceCheck endpoint).
enum InlyPasskeyPayload {
    static let challengeRequestKeys: Set<String> = ["action"]
    static let registerKeys: Set<String> = ["action", "challenge", "credentialID", "publicKey"]
    /// `signature` is a one-time proof of the challenge. The server must not store it.
    static let assertKeys: Set<String> = ["action", "challenge", "credentialID", "publicKey", "signature"]
    static let forbiddenKeys: Set<String> = ["ip", "ipAddress", "IP Address", "location", "faceID", "faceId"]

    static func encodeChallengeRequest() throws -> Data {
        try encode(["action": "challenge"], allowed: challengeRequestKeys)
    }

    static func encodeRegister(challenge: String, credentialID: String, publicKey: String) throws -> Data {
        try encode(
            ["action": "register", "challenge": challenge, "credentialID": credentialID, "publicKey": publicKey],
            allowed: registerKeys
        )
    }

    static func encodeAssert(challenge: String, credentialID: String, publicKey: String, signature: String) throws -> Data {
        try encode(
            [
                "action": "assert",
                "challenge": challenge,
                "credentialID": credentialID,
                "publicKey": publicKey,
                "signature": signature
            ],
            allowed: assertKeys
        )
    }

    static func encode(_ body: [String: String], allowed: Set<String>) throws -> Data {
        for key in body.keys {
            if !allowed.contains(key) || forbiddenKeys.contains(key) {
                throw InlyPasskeyError.encoding
            }
        }
        return try JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])
    }

    static func keys(in data: Data) -> Set<String> {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [] }
        return Set(obj.keys)
    }
}

protocol InlyPasskeyTransport: Sendable {
    func send(payload: Data, to endpoint: URL) async throws -> Data
}

/// Firewall-gated transport: ephemeral, cookie-free, generic browser User-Agent, HTTPS-only with SSRF
/// protection through InlyFirewallEgressPolicy, redirect hops re-validated (WebPipe everywhere, Dec 18 2026).
struct InlyPasskeyURLSessionTransport: InlyPasskeyTransport {
    var timeout: TimeInterval = InlyPasskeyConfig.timeout

    func send(payload: Data, to endpoint: URL) async throws -> Data {
        var request = URLRequest(url: endpoint, timeoutInterval: timeout)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = payload
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await InlyHubWebPipeGate.data(for: request)
        } catch is InlyWebPipeError {
            throw InlyPasskeyError.transport
        }
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw InlyPasskeyError.transport
        }
        return data
    }
}

/// Client for the passkey check. A no-op until the flag is on and the shared DeviceCheck endpoint is set.
struct InlyPasskeyBinding: Sendable {
    let endpoint: URL?
    let enabled: Bool
    let timeout: TimeInterval
    let transport: any InlyPasskeyTransport

    init(
        endpoint: URL? = InlyPasskeyConfig.endpoint,
        enabled: Bool = InlyPasskeyConfig.isEnabled(),
        timeout: TimeInterval = InlyPasskeyConfig.timeout,
        transport: any InlyPasskeyTransport = InlyPasskeyURLSessionTransport()
    ) {
        self.endpoint = endpoint
        self.enabled = enabled
        self.timeout = timeout
        self.transport = transport
    }

    func fetchChallenge() async -> InlyPasskeyOutcome {
        guard enabled else { return .skippedDisabled }
        guard let endpoint else { return .skippedNoEndpoint }
        do {
            let data = try await transport.send(payload: try InlyPasskeyPayload.encodeChallengeRequest(), to: endpoint)
            let obj = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
            var parsed: [String: String] = [:]
            if let challenge = obj["challenge"] as? String { parsed["challenge"] = challenge }
            // The server may also echo a challenge id; ignore everything else, including any IP.
            return .challenge(parsed)
        } catch {
            return .failedOpen
        }
    }

    func register(challenge: String, credentialID: String, publicKey: String) async -> InlyPasskeyOutcome {
        await post(enabled: enabled, endpoint: endpoint) {
            try InlyPasskeyPayload.encodeRegister(challenge: challenge, credentialID: credentialID, publicKey: publicKey)
        }
    }

    func assert(challenge: String, credentialID: String, publicKey: String, signature: String) async -> InlyPasskeyOutcome {
        await post(enabled: enabled, endpoint: endpoint) {
            try InlyPasskeyPayload.encodeAssert(
                challenge: challenge,
                credentialID: credentialID,
                publicKey: publicKey,
                signature: signature
            )
        }
    }

    private func post(enabled: Bool, endpoint: URL?, body: () throws -> Data) async -> InlyPasskeyOutcome {
        guard enabled else { return .skippedDisabled }
        guard let endpoint else { return .skippedNoEndpoint }
        do {
            let payload = try body()
            _ = try await transport.send(payload: payload, to: endpoint)
            return .sent
        } catch {
            return .failedOpen
        }
    }
}
