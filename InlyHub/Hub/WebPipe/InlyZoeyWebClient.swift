// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Zoey <-> Mind web-search client and ZoeyUpdateDispatcher.
//
// STRICT ISOLATION:
//   - Holds a reference ONLY to InlyMindWebBridge.
//   - Zero reference to ISS, Firewall, or URLSession.
//   - Every web search traverses: Zoey <-> Mind <-> ISS <-> Firewall <-> (Web).
//   - Zoey's .adminAppUpdate payloads route upward: Zoey -> Mind -> ISS -> Admin (strict data-only).
//   - Zoey's .feedUpdate payloads route to Hub Feed (strict data-only).

import Foundation

/// Search intent issued by Zoey / Companion to Mind.
public nonisolated struct ZoeySearchIntent: Sendable, Equatable {
    public let query: String
    public let maxFacts: Int
    public let requestedAt: Date

    public init(query: String, maxFacts: Int = 5, requestedAt: Date = Date()) {
        self.query = query
        self.maxFacts = maxFacts
        self.requestedAt = requestedAt
    }
}

/// Final distilled search result returned to Zoey, carrying the full end-to-end hop trace.
public nonisolated struct ZoeySearchResult: Codable, Sendable, Equatable {
    public let answer: MindDistilledAnswer
    public let hopTrace: [String]

    public init(answer: MindDistilledAnswer) {
        self.answer = answer
        self.hopTrace = answer.hopTrace
    }
}

/// Strongly-typed update payloads Zoey can push to Ry's Admin apps or Hub Feed.
public nonisolated enum ZoeyUpdatePayload: Sendable, Equatable {
    /// Routes upward: Zoey -> Mind -> ISS -> Admin (ISS enforces strict data-only; rejects code/actions/policy changes).
    case adminAppUpdate(
        appIdentifier: String,
        content: ZoeyDataOnlyContent,
        rawPayloadMetadata: [String: String] = [:]
    )
    /// Routes to Hub Feed (strict data-only).
    case feedUpdate(
        channel: String,
        content: ZoeyDataOnlyContent
    )
}

/// Sanitized, data-only Hub Feed update approved for display.
public nonisolated struct ZoeyApprovedFeedUpdate: Codable, Sendable, Equatable {
    public let updateID: UUID
    public let channel: String
    public let content: ZoeyDataOnlyContent
    public let hopTrace: [String]

    fileprivate init(
        updateID: UUID = UUID(),
        channel: String,
        content: ZoeyDataOnlyContent,
        hopTrace: [String] = InlyTrustStack.canonicalFeedUpdateHops
    ) {
        self.updateID = updateID
        self.channel = channel
        self.content = content
        self.hopTrace = hopTrace
    }
}

/// Audit receipt returned whenever Zoey dispatches an Admin-app or Feed update.
public nonisolated struct ZoeyUpdateReceipt: Codable, Sendable, Equatable {
    public let receiptID: UUID
    public let destination: String
    public let hopTrace: [String]
    public let adminApproval: InlyAdminDataUpdateReceipt?
    public let feedUpdate: ZoeyApprovedFeedUpdate?

    public init(
        receiptID: UUID = UUID(),
        destination: String,
        hopTrace: [String],
        adminApproval: InlyAdminDataUpdateReceipt? = nil,
        feedUpdate: ZoeyApprovedFeedUpdate? = nil
    ) {
        self.receiptID = receiptID
        self.destination = destination
        self.hopTrace = hopTrace
        self.adminApproval = adminApproval
        self.feedUpdate = feedUpdate
    }
}

/// Dispatches Zoey's data-only updates to Ry's Admin apps (via Mind -> ISS -> Admin) or Hub Feed.
public final nonisolated class ZoeyUpdateDispatcher: Sendable {
    private let mindBridge: InlyMindWebBridge
    private let onAdminUpdate: (@Sendable (InlyAdminDataUpdateReceipt) async -> Void)?
    private let onFeedUpdate: (@Sendable (ZoeyApprovedFeedUpdate) async -> Void)?

    public init(
        mindBridge: InlyMindWebBridge,
        onAdminUpdate: (@Sendable (InlyAdminDataUpdateReceipt) async -> Void)? = nil,
        onFeedUpdate: (@Sendable (ZoeyApprovedFeedUpdate) async -> Void)? = nil
    ) {
        self.mindBridge = mindBridge
        self.onAdminUpdate = onAdminUpdate
        self.onFeedUpdate = onFeedUpdate
    }

    /// Dispatches a strongly-typed Zoey update payload.
    /// - .adminAppUpdate climbs Zoey -> Mind -> ISS -> Admin, where ISS enforces strict data-only rules.
    /// - .feedUpdate validates data-only hygiene and delivers to the Hub Feed sink.
    public func dispatch(_ payload: ZoeyUpdatePayload) async throws -> ZoeyUpdateReceipt {
        switch payload {
        case let .adminAppUpdate(appIdentifier, content, rawPayloadMetadata):
            let receipt = try mindBridge.forwardAdminUpdate(
                appIdentifier: appIdentifier,
                content: content,
                rawPayloadMetadata: rawPayloadMetadata
            )
            if let sink = onAdminUpdate {
                await sink(receipt)
            }
            return ZoeyUpdateReceipt(
                destination: "admin:\(receipt.appIdentifier)",
                hopTrace: receipt.auditTrace.hops,
                adminApproval: receipt,
                feedUpdate: nil
            )

        case let .feedUpdate(channel, content):
            // Strip invisible Unicode FIRST (same normalization as the ISS Admin gate), THEN check
            // for scripts/injections, so zero-width splits cannot slip past and reassemble later.
            func normalized(_ s: String) -> String {
                InlyWebPipeTextChecks.stripInvisibleUnicode(s).precomposedStringWithCompatibilityMapping
            }
            let cleanChannel = normalized(channel).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleanChannel.isEmpty, cleanChannel.count <= 64 else {
                throw InlyWebPipeError.invalidUpdateDestination(channel)
            }
            let cleanTitle = normalized(content.title).trimmingCharacters(in: .whitespacesAndNewlines)
            let cleanBody = normalized(content.body).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleanTitle.isEmpty, cleanTitle.count <= 240, cleanBody.count <= 4_096 else {
                throw InlyWebPipeError.disallowedUpdateContent("feed title/body bounds violated")
            }
            var cleanMetrics: [String: String] = [:]
            var fieldsToInspect: [String] = [cleanChannel, cleanTitle, cleanBody]
            for (k, v) in content.metrics {
                let ck = normalized(k).trimmingCharacters(in: .whitespacesAndNewlines)
                let cv = normalized(v).trimmingCharacters(in: .whitespacesAndNewlines)
                guard !ck.isEmpty, ck.count <= 64, cv.count <= 256 else {
                    throw InlyWebPipeError.disallowedUpdateContent("feed metric bounds violated")
                }
                cleanMetrics[ck] = cv
                fieldsToInspect.append("\(ck)=\(cv)")
            }
            // Reject script/HTML injection, executable actions, policy changes, and prompt
            // injection on the normalized Feed text.
            for value in fieldsToInspect {
                let lower = value.lowercased()
                if lower.contains("<script") || lower.contains("javascript:") || lower.contains("data:text/html") {
                    throw InlyWebPipeError.codeOrScriptPayloadRejected("script payload in feed update")
                }
                if let hit = InlyWebPipeTextChecks.detectCodeOrScriptPayload(in: value) {
                    throw InlyWebPipeError.codeOrScriptPayloadRejected(hit)
                }
                if let hit = InlyWebPipeTextChecks.detectExecutableAction(in: value) {
                    throw InlyWebPipeError.executableActionRejected(hit)
                }
                if let hit = InlyWebPipeTextChecks.detectAdminPolicyChange(in: value) {
                    throw InlyWebPipeError.adminPolicyChangeRejected(hit)
                }
                if InlyWebPipeTextChecks.containsPromptInjection(in: value) {
                    throw InlyWebPipeError.disallowedUpdateContent("prompt injection marker in feed update")
                }
            }
            // Every source URL passes the full HTTPS + SSRF / local-network policy.
            for url in content.sourceURLs {
                try InlyFirewallEgressPolicy.validate(url: url)
            }

            let sanitized = ZoeyDataOnlyContent(
                kind: content.kind,
                title: cleanTitle,
                body: cleanBody,
                metrics: cleanMetrics,
                sourceURLs: content.sourceURLs
            )
            let approvedFeed = ZoeyApprovedFeedUpdate(channel: cleanChannel, content: sanitized)
            if let sink = onFeedUpdate {
                await sink(approvedFeed)
            }
            return ZoeyUpdateReceipt(
                destination: "feed:\(cleanChannel)",
                hopTrace: approvedFeed.hopTrace,
                adminApproval: nil,
                feedUpdate: approvedFeed
            )
        }
    }
}

/// The ONLY web-search entry point exposed to Zoey / Companion.
/// Holds a reference ONLY to InlyMindWebBridge.
public final nonisolated class InlyZoeyWebClient: Sendable {
    /// Ready-to-use shared client wired to the full single-pipe stack.
    public static let shared = InlyZoeyWebClient(mindBridge: InlyMindWebBridge.makeDefault())

    private let mindBridge: InlyMindWebBridge
    public let updateDispatcher: ZoeyUpdateDispatcher

    public init(
        mindBridge: InlyMindWebBridge,
        onAdminUpdate: (@Sendable (InlyAdminDataUpdateReceipt) async -> Void)? = nil,
        onFeedUpdate: (@Sendable (ZoeyApprovedFeedUpdate) async -> Void)? = nil
    ) {
        self.mindBridge = mindBridge
        self.updateDispatcher = ZoeyUpdateDispatcher(
            mindBridge: mindBridge,
            onAdminUpdate: onAdminUpdate,
            onFeedUpdate: onFeedUpdate
        )
    }

    /// Performs a single-pipe web search through Zoey <-> Mind <-> ISS <-> Firewall <-> (Web).
    public func search(_ query: String, maxFacts: Int = 5) async throws -> ZoeySearchResult {
        let intent = ZoeySearchIntent(query: query, maxFacts: maxFacts)
        return try await search(intent: intent)
    }

    /// Performs a single-pipe web search from a structured ZoeySearchIntent.
    public func search(intent: ZoeySearchIntent) async throws -> ZoeySearchResult {
        let answer = try await mindBridge.search(intent: intent)
        return ZoeySearchResult(answer: answer)
    }

    /// Pushes a data-only update to Ry's Admin apps (via Mind -> ISS -> Admin) or Hub Feed.
    public func pushUpdate(_ payload: ZoeyUpdatePayload) async throws -> ZoeyUpdateReceipt {
        try await updateDispatcher.dispatch(payload)
    }
}
