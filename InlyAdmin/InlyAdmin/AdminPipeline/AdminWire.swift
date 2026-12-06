// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// AdminWire: the shared wire format and crypto for the Inly Admin change pipeline.
// The same file is compiled into InlyAdmin (iPhone, admin-only) and InlyAdminRelay (Mac).
// It is never part of the public InlyHub app.
//
// Pairing: X25519 ephemeral exchange, authenticated by the 6-digit code shown on the Mac
// using a digit-by-digit commit/reveal (Bluetooth passkey-entry style), so an active attacker
// gets at most one 1-in-10 guess per digit (1 in a million per attempt) and a passive one learns nothing useful.
// Session: Noise-style. Long-term pairing key K + fresh X25519 ephemerals + fresh nonces -> HKDF ->
// one ChaCha20-Poly1305 key per direction. Strict sequence numbers stop replays inside a session;
// fresh nonces/ephemerals stop replays across sessions.

import CryptoKit
import Foundation

public enum AdminWire {
    public static let serviceType = "_inlyadmin._tcp"
    public static let maxFrame = 16 * 1024 * 1024
    public static let pairInfo = Data("inlyadmin/pair/v1".utf8)
    public static let sessionLabel = Data("inlyadmin/session/v1".utf8)
    public static let helloSkew: TimeInterval = 120

    // MARK: framing (4-byte big-endian length + body)

    public static func frame(_ body: Data) -> Data {
        var n = UInt32(body.count).bigEndian
        var out = Data(bytes: &n, count: 4)
        out.append(body)
        return out
    }

    /// Pulls whole frames off the front of `buffer`. Returns nil body if more bytes are needed; throws on oversize.
    public static func takeFrame(_ buffer: inout Data) throws -> Data? {
        guard buffer.count >= 4 else { return nil }
        let b = [UInt8](buffer.prefix(4))
        let len = Int(UInt32(b[0]) << 24 | UInt32(b[1]) << 16 | UInt32(b[2]) << 8 | UInt32(b[3]))
        guard len <= maxFrame else { throw WireError.oversize }
        guard buffer.count >= 4 + len else { return nil }
        let body = Data(buffer.dropFirst(4).prefix(len))
        buffer = Data(buffer.dropFirst(4 + len))
        return body
    }

    // MARK: helpers

    public static func random(_ n: Int) -> Data {
        var g = SystemRandomNumberGenerator()
        return Data((0..<n).map { _ in UInt8.random(in: 0...255, using: &g) })
    }

    public static func sha256(_ parts: [Data]) -> Data {
        var h = SHA256()
        for p in parts {
            var n = UInt32(p.count).bigEndian
            h.update(data: Data(bytes: &n, count: 4))
            h.update(data: p)
        }
        return Data(h.finalize())
    }

    public static func hmac(key: Data, _ parts: [Data]) -> Data {
        var m = HMAC<SHA256>(key: SymmetricKey(data: key))
        for p in parts {
            var n = UInt32(p.count).bigEndian
            m.update(data: Data(bytes: &n, count: 4))
            m.update(data: p)
        }
        return Data(m.finalize())
    }

    /// Constant-time compare.
    public static func same(_ a: Data, _ b: Data) -> Bool {
        guard a.count == b.count else { return false }
        var d: UInt8 = 0
        for (x, y) in zip(a, b) { d |= x ^ y }
        return d == 0
    }

    // MARK: pairing (commit/reveal per digit)

    /// Commitment for round `i` from `side` ("phone"/"relay"): HMAC(nonce, side, i, digit, pkPhone, pkRelay).
    public static func digitCommit(side: String, round: Int, digit: Character, nonce: Data, pkPhone: Data, pkRelay: Data) -> Data {
        hmac(key: nonce, [Data(side.utf8), Data("\(round)".utf8), Data(String(digit).utf8), pkPhone, pkRelay])
    }

    public static func pairTranscript(pkPhone: Data, pkRelay: Data, deviceId: String, relayId: String) -> Data {
        sha256([pairInfo, pkPhone, pkRelay, Data(deviceId.utf8), Data(relayId.utf8)])
    }

    public static func pairKey(shared: SharedSecret, transcript: Data) -> Data {
        let k = shared.hkdfDerivedSymmetricKey(using: SHA256.self, salt: transcript, sharedInfo: pairInfo, outputByteCount: 32)
        return k.withUnsafeBytes { Data($0) }
    }

    public static func isSixDigits(_ code: String) -> Bool {
        code.count == 6 && code.allSatisfy { $0.isASCII && $0.isNumber }
    }

    /// Short fingerprint of a pairing key (safe to show; one-way and truncated).
    public static func fingerprint(_ key: Data) -> String {
        let h = sha256([Data("inlyadmin/fp".utf8), key]).prefix(4)
        return h.map { String(format: "%02X", $0) }.joined().inserted(dashAt: 4)
    }

    // MARK: session keys

    public struct SessionKeys: Sendable {
        public let phoneToRelay: SymmetricKey
        public let relayToPhone: SymmetricKey
    }

    public static func sessionKeys(pairKey: Data, ephemeral: SharedSecret, deviceId: String, relayId: String,
                                   epkPhone: Data, epkRelay: Data, nPhone: Data, nRelay: Data) -> SessionKeys {
        let eph = ephemeral.withUnsafeBytes { Data($0) }
        let ikm = SymmetricKey(data: pairKey + eph)
        let salt = sha256([sessionLabel, Data(deviceId.utf8), Data(relayId.utf8), epkPhone, epkRelay, nPhone, nRelay])
        let a = HKDF<SHA256>.deriveKey(inputKeyMaterial: ikm, salt: salt, info: Data("p2r".utf8), outputByteCount: 32)
        let b = HKDF<SHA256>.deriveKey(inputKeyMaterial: ikm, salt: salt, info: Data("r2p".utf8), outputByteCount: 32)
        return SessionKeys(phoneToRelay: a, relayToPhone: b)
    }

    // MARK: sealed frames (8-byte seq || ChaChaPoly combined); AAD = direction || seq

    public static func nonce(_ seq: UInt64) -> ChaChaPoly.Nonce {
        var be = seq.bigEndian
        let bytes = Data(count: 4) + Data(bytes: &be, count: 8)
        return try! ChaChaPoly.Nonce(data: bytes)
    }

    public static func seal(_ plain: Data, key: SymmetricKey, seq: UInt64, direction: String) throws -> Data {
        var be = seq.bigEndian
        let seqData = Data(bytes: &be, count: 8)
        let box = try ChaChaPoly.seal(plain, using: key, nonce: nonce(seq), authenticating: Data(direction.utf8) + seqData)
        return seqData + box.combined
    }

    public static func open(_ sealed: Data, key: SymmetricKey, expectedSeq: UInt64, direction: String) throws -> Data {
        guard sealed.count > 8 + 12 + 16 else { throw WireError.badFrame }
        let seqData = Data(sealed.prefix(8))
        let seq = seqData.reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
        guard seq == expectedSeq else { throw WireError.replay }
        let box = try ChaChaPoly.SealedBox(combined: Data(sealed.dropFirst(8)))
        guard box.nonce.withUnsafeBytes({ Data($0) }) == nonce(seq).withUnsafeBytes({ Data($0) }) else { throw WireError.badFrame }
        return try ChaChaPoly.open(box, using: key, authenticating: Data(direction.utf8) + seqData)
    }
}

public enum WireError: Error, Sendable {
    case oversize, badFrame, replay, auth, notPaired, pairingClosed, protocolError(String)
}

extension String {
    func inserted(dashAt i: Int) -> String {
        guard count > i else { return self }
        var s = self
        s.insert("-", at: s.index(s.startIndex, offsetBy: i))
        return s
    }
}

// MARK: plaintext handshake frames

public struct HandshakeFrame: Codable, Sendable {
    public var t: String
    public var deviceId: String?
    public var deviceName: String?
    public var relayId: String?
    public var pk: Data?
    public var nonce: Data?
    public var round: Int?
    public var value: Data?
    public var ts: Double?
    public var reason: String?
    public init(t: String) { self.t = t }
}

// MARK: encrypted messages

public struct ChangeRequest: Codable, Sendable, Identifiable, Hashable {
    public var id: String
    public var text: String
    public var targetScreens: [String]
    public var riskNotes: [String]
    public var createdAt: Date
    public init(id: String, text: String, targetScreens: [String], riskNotes: [String], createdAt: Date) {
        self.id = id; self.text = text; self.targetScreens = targetScreens; self.riskNotes = riskNotes; self.createdAt = createdAt
    }

    /// Admin-side builder: turns Ry's words into a structured request.
    public static func from(text raw: String, now: Date = .now) -> ChangeRequest {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let l = text.lowercased()
        let map: [(String, [String])] = [
            ("Calm", ["calm", "breath", "breathe"]),
            ("Bloodbook", ["bloodbook", "bbsi", "blood book"]),
            ("Companion chat", ["chat", "companion", "inly si", "reply", "replies"]),
            ("Settings", ["setting", "privacy", "diagnostic"]),
            ("Journal", ["journal"]),
            ("Future Self", ["future self", "futureself"]),
            ("Your sessions", ["sessions", "timeline"]),
            ("Home", ["home", "logo", "dock", "menu"]),
            ("Launch", ["launch", "intro", "splash"]),
        ]
        var screens = map.filter { pair in pair.1.contains { l.contains($0) } }.map(\.0)
        if screens.isEmpty { screens = ["Unspecified (the agent will decide)"] }
        var risks: [String] = []
        if l.contains("bloodbook") && ["render", "shader", "metal", "renderer"].contains(where: { l.contains($0) }) {
            risks.append("Names the Bloodbook renderer: renderer files are allowed for this request only.")
        } else if l.contains("bloodbook") {
            risks.append("Bloodbook is named, but not its renderer: renderer files stay locked.")
        }
        if ["privacy", "data", "share", "upload", "network", "analytics", "track"].contains(where: { l.contains($0) }) {
            risks.append("May touch privacy or data flow: needs a privacy-policy check before shipping.")
        }
        if ["health", "medic", "sleep", "heart"].contains(where: { l.contains($0) }) {
            risks.append("Health-related: Inly SI must not diagnose or dose.")
        }
        if ["lock", "face id", "passcode", "vault", "keychain", "encrypt"].contains(where: { l.contains($0) }) {
            risks.append("Security-related: review carefully.")
        }
        if ["title", "text", "say", "label", "word", "copy", "rename"].contains(where: { l.contains($0) }) && risks.isEmpty {
            risks.append("Wording change: low risk.")
        }
        risks.append("Checks, InlyAdmin and the relay are locked: a change can't edit its own checks.")
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyyMMdd-HHmmss"
        let stamp = f.string(from: now)
        let id = "cr-\(stamp)-\(AdminWire.random(3).map { String(format: "%02x", $0) }.joined())"
        return ChangeRequest(id: id, text: text, targetScreens: screens, riskNotes: risks, createdAt: now)
    }
}

public struct Screenshot: Codable, Sendable, Hashable {
    public var name: String
    public var jpeg: Data
    public init(name: String, jpeg: Data) { self.name = name; self.jpeg = jpeg }
}

public struct Preview: Codable, Sendable, Hashable {
    public var id: String
    public var attempt: Int
    public var summary: String
    public var filesTouched: [String]
    public var diffStat: String
    public var diffExcerpt: String
    public var buildPassed: Bool
    public var evalPassed: Bool
    public var evalSummary: String
    public var smokePassed: Bool
    public var screenshots: [Screenshot]
    public init(id: String, attempt: Int, summary: String, filesTouched: [String], diffStat: String, diffExcerpt: String,
                buildPassed: Bool, evalPassed: Bool, evalSummary: String, smokePassed: Bool, screenshots: [Screenshot],
                held: Bool = false, holdReason: String? = nil, architecture: ArchGraph? = nil,
                launchEvalPassed: Bool? = nil, uiTestsPassed: Bool? = nil, goalId: String? = nil) {
        self.id = id; self.attempt = attempt; self.summary = summary; self.filesTouched = filesTouched; self.diffStat = diffStat
        self.diffExcerpt = diffExcerpt; self.buildPassed = buildPassed; self.evalPassed = evalPassed; self.evalSummary = evalSummary
        self.smokePassed = smokePassed; self.screenshots = screenshots
        self.held = held; self.holdReason = holdReason; self.architecture = architecture
        self.launchEvalPassed = launchEvalPassed; self.uiTestsPassed = uiTestsPassed; self.goalId = goalId
    }
    public var held: Bool
    public var holdReason: String?
    public var architecture: ArchGraph?
    public var launchEvalPassed: Bool?
    public var uiTestsPassed: Bool?
    public var goalId: String?
}

public struct StatusUpdate: Codable, Sendable, Hashable {
    public var id: String
    public var state: String   // queued, waiting-for-patch, verifying, preview-ready, approved-local, rejected, needs-ry, failed, held, overnight
    public var detail: String
    public var buildNumber: Int?
    public init(id: String, state: String, detail: String, buildNumber: Int? = nil) {
        self.id = id; self.state = state; self.detail = detail; self.buildNumber = buildNumber
    }
}

public struct Decision: Codable, Sendable, Hashable {
    public var id: String
    public var approve: Bool
    public init(id: String, approve: Bool) { self.id = id; self.approve = approve }
}

public struct ArchNode: Codable, Sendable, Hashable {
    public var id: String
    public var title: String
    public var kind: String   // module, view, service
    public var changed: Bool
    public init(id: String, title: String, kind: String, changed: Bool) {
        self.id = id; self.title = title; self.kind = kind; self.changed = changed
    }
}

public struct ArchEdge: Codable, Sendable, Hashable {
    public var from: String
    public var to: String
    public init(from: String, to: String) { self.from = from; self.to = to }
}

public struct ArchSide: Codable, Sendable, Hashable {
    public var nodes: [ArchNode]
    public var edges: [ArchEdge]
    public init(nodes: [ArchNode], edges: [ArchEdge]) { self.nodes = nodes; self.edges = edges }
}

public struct ArchGraph: Codable, Sendable, Hashable {
    public var current: ArchSide
    public var proposed: ArchSide
    public init(current: ArchSide, proposed: ArchSide) { self.current = current; self.proposed = proposed }
}

public struct GoalItem: Codable, Sendable, Identifiable, Hashable {
    public var id: String
    public var text: String
    public var state: String   // next, running, done, held, blocked
    public var holdReason: String?
    public init(id: String, text: String, state: String, holdReason: String? = nil) {
        self.id = id; self.text = text; self.state = state; self.holdReason = holdReason
    }
}

public struct Goal: Codable, Sendable, Identifiable, Hashable {
    public var id: String
    public var text: String
    public var definitionOfDone: String
    public var stepBudget: Int
    public var createdAt: Date
    public var items: [GoalItem]
    public var blockedReason: String?
    public init(id: String, text: String, definitionOfDone: String, stepBudget: Int, createdAt: Date,
                items: [GoalItem], blockedReason: String? = nil) {
        self.id = id; self.text = text; self.definitionOfDone = definitionOfDone
        self.stepBudget = stepBudget; self.createdAt = createdAt; self.items = items
        self.blockedReason = blockedReason
    }
}

public struct QueueEntry: Codable, Sendable, Identifiable, Hashable {
    public var id: String
    public var text: String
    public var state: String
    public var goalId: String?
    public var createdAt: Date
    public init(id: String, text: String, state: String, goalId: String? = nil, createdAt: Date) {
        self.id = id; self.text = text; self.state = state; self.goalId = goalId; self.createdAt = createdAt
    }
}

public struct RelayHealth: Codable, Sendable, Hashable {
    public var paired: Bool
    public var fingerprint: String?
    public var listening: Bool
    public var bind: String
    public var lastRun: String?
    public var phoneBuild: String?
    public init(paired: Bool, fingerprint: String?, listening: Bool, bind: String, lastRun: String?, phoneBuild: String?) {
        self.paired = paired; self.fingerprint = fingerprint; self.listening = listening
        self.bind = bind; self.lastRun = lastRun; self.phoneBuild = phoneBuild
    }
}

// MARK: push to the public app (Ry, 22 Nov 2026)
// "you tell me the new builds pass testing, i tell you to push it to the admin side, i confirm the update;
//  Inly Admin pushes it to the public app." After Face ID, Inly Admin signs a confirm for exactly one item with the
// pairing key and sends it to the Mac relay over the local, encrypted session. The relay checks the signature and
// that the item is a reviewed public build, then installs that build on this iPhone. Nothing is uploaded.

public struct PublishConfirm: Codable, Sendable, Hashable {
    public var itemId: String
    public var publicBuild: String
    public var deviceId: String
    public var confirmedAt: Int64      // unix seconds, signed as text
    public var nonce: Data             // 16 random bytes
    public var tag: Data               // HMAC-SHA256(pairing key, domain | item | build | device | time | nonce)

    public static let domain = Data("inlyadmin/publish/v1".utf8)

    public static func signature(key: Data, itemId: String, publicBuild: String, deviceId: String,
                                 confirmedAt: Int64, nonce: Data) -> Data {
        AdminWire.hmac(key: key, [domain, Data(itemId.utf8), Data(publicBuild.utf8), Data(deviceId.utf8),
                                  Data(String(confirmedAt).utf8), nonce])
    }

    public static func make(key: Data, itemId: String, publicBuild: String, deviceId: String,
                            now: Date = Date()) -> PublishConfirm {
        let t = Int64(now.timeIntervalSince1970)
        let n = AdminWire.random(16)
        return PublishConfirm(itemId: itemId, publicBuild: publicBuild, deviceId: deviceId, confirmedAt: t, nonce: n,
                              tag: signature(key: key, itemId: itemId, publicBuild: publicBuild, deviceId: deviceId,
                                             confirmedAt: t, nonce: n))
    }

    /// Constant-time check of the tag against the pairing key.
    public func verifies(key: Data) -> Bool {
        nonce.count == 16 && AdminWire.same(tag, Self.signature(key: key, itemId: itemId, publicBuild: publicBuild,
                                                                deviceId: deviceId, confirmedAt: confirmedAt, nonce: nonce))
    }
}

public struct PublishStatus: Codable, Sendable, Hashable {
    public var itemId: String
    public var publicBuild: String
    public var state: String           // queued, building, installing, installed, failed
    public var detail: String
    public var installedBuild: String?
    public var updatedAt: Date
    public init(itemId: String, publicBuild: String, state: String, detail: String, installedBuild: String? = nil,
                updatedAt: Date = Date()) {
        self.itemId = itemId; self.publicBuild = publicBuild; self.state = state; self.detail = detail
        self.installedBuild = installedBuild; self.updatedAt = updatedAt
    }
}

public struct AdminMessage: Codable, Sendable {
    public var type: String   // auth, authok, request, ack, status, preview, decision, list, ping, enqueue, goal, goal-edit, run-tonight, goals, queue, health, testfeed, testreport, testshot, testframe, doctor, doctor-report, teaching, teaching-report, wellbeing, wellbeing-report, publish, publish-list, publish-status
    public var request: ChangeRequest?
    public var preview: Preview?
    public var status: StatusUpdate?
    public var decision: Decision?
    public var statuses: [StatusUpdate]?
    public var goal: Goal?
    public var goals: [Goal]?
    public var queue: [QueueEntry]?
    public var health: RelayHealth?
    public var command: String?
    public var phoneBuild: String?
    /// admin-inlysi-test-runner: one live feed line (JSON), a saved report (JSON), or a screenshot / live frame.
    /// Optional, so older peers ignore them. Types: testfeed, testreport, testshot, testframe.
    public var testFeed: Data?
    public var testReport: Data?
    public var testShot: Screenshot?
    /// admin-inly-doctor: a DoctorReport or DoctorMacFacts envelope (JSON). Optional, so older peers ignore it.
    /// Types: doctor (phone → Mac, request a run), doctor-report (Mac → phone).
    public var doctorReport: Data?
    /// Inly SI teaching (Ry, 18 Nov 2026): read-only JSON bundles from the Mac. Optional, so older peers ignore them.
    /// Types: teaching / teaching-report (scorecard, cases, lessons, exams), wellbeing / wellbeing-report (private check).
    public var teachingReport: Data?
    public var wellbeingReport: Data?
    /// Push to the public app (22 Nov 2026). Optional, so older peers ignore them.
    /// publish (phone → Mac): one signed confirm. publish-list (phone → Mac): ask for every push status.
    /// publish-status (Mac → phone): statuses, plus the item ids the Mac holds a reviewed, not-yet-installed build for.
    public var publish: PublishConfirm?
    public var publishStatuses: [PublishStatus]?
    public var publishOffers: [String]?
    public init(type: String) { self.type = type }
}


public enum AdminCoding {
    public static func encode<T: Encodable>(_ v: T) throws -> Data {
        let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; e.outputFormatting = [.sortedKeys]
        return try e.encode(v)
    }
    public static func decode<T: Decodable>(_ t: T.Type, _ d: Data) throws -> T {
        let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
        return try dec.decode(t, from: d)
    }
}
