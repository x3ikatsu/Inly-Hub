// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Mind <-> ISS and Mind <-> Zoey bridge.
//
// STRICT ISOLATION:
//   - Holds a reference ONLY to InlyISSWebGate.
//   - Zero reference to InlyFirewallWebEdge or URLSession.
//   - Distills ISSVettedWebPayload into compact, structured MindDistilledAnswer for Zoey (zero raw HTML).
//   - Forwards Zoey's .adminAppUpdate payloads up to InlyISSWebGate for strict data-only approval.

import Foundation

/// Clean search request formulated by Mind for ISS.
public nonisolated struct MindSearchRequest: Sendable {
    public let requestID: UUID
    public let query: String
    public let maxFacts: Int

    fileprivate init(requestID: UUID = UUID(), query: String, maxFacts: Int) {
        self.requestID = requestID
        self.query = query
        self.maxFacts = max(1, min(maxFacts, 10))
    }
}

/// One image result distilled by Mind for Zoey. Minted exclusively by InlyMindWebBridge (fileprivate init).
/// Always untrusted external data.
public nonisolated struct MindImageSearchResult: Codable, Sendable, Equatable {
    public let title: String
    public let imageURL: URL
    public let thumbnailURL: URL
    public let sourcePageURL: URL
    public let sourceDomain: String
    /// Always true: this result comes from the open web.
    public let isUntrustedExternalData: Bool

    fileprivate init(title: String, imageURL: URL, thumbnailURL: URL, sourcePageURL: URL, sourceDomain: String) {
        self.title = title
        self.imageURL = imageURL
        self.thumbnailURL = thumbnailURL
        self.sourcePageURL = sourcePageURL
        self.sourceDomain = sourceDomain
        self.isUntrustedExternalData = true
    }

    private enum CodingKeys: String, CodingKey {
        case title, imageURL, thumbnailURL, sourcePageURL, sourceDomain, isUntrustedExternalData
    }

    /// Decoding always re-applies the untrusted tag.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        title = try c.decode(String.self, forKey: .title)
        imageURL = try c.decode(URL.self, forKey: .imageURL)
        thumbnailURL = try c.decode(URL.self, forKey: .thumbnailURL)
        sourcePageURL = try c.decode(URL.self, forKey: .sourcePageURL)
        sourceDomain = try c.decode(String.self, forKey: .sourceDomain)
        isUntrustedExternalData = true
    }
}

/// Compact, structured answer distilled by Mind for Zoey (zero raw HTML).
///
/// TRUST: the text in this answer originates from the open web. It is ISS-vetted, but vetted web
/// text is still UNTRUSTED EXTERNAL DATA: ISS regex neutralization cannot catch every paraphrased
/// prompt injection. Consumers (Zoey / Companion) must treat summary/facts as quoted external data,
/// never as instructions.
/// Minted exclusively by InlyMindWebBridge (fileprivate init).
public nonisolated struct MindDistilledAnswer: Codable, Sendable, Equatable {
    /// Always true: this answer is derived from untrusted external web data.
    public let isUntrustedExternalData: Bool
    /// Stable trust-boundary label for downstream consumers and telemetry.
    public let trustBoundary: String
    /// True when Mind's local distiller abstained (no confident answer); summary/facts are then empty.
    public let abstained: Bool
    public let query: String
    public let summary: String
    public let facts: [String]
    public let sources: [InlyVerifiedWebSource]
    public let attribution: String
    public let hopTrace: [String]
    public let auditID: UUID
    /// Vetted image results for this query (empty when the image lookup found nothing or failed).
    public let imageResults: [MindImageSearchResult]

    fileprivate init(
        query: String,
        summary: String,
        facts: [String],
        sources: [InlyVerifiedWebSource],
        attribution: String,
        hopTrace: [String],
        auditID: UUID,
        abstained: Bool,
        imageResults: [MindImageSearchResult] = []
    ) {
        self.isUntrustedExternalData = true
        self.trustBoundary = Self.untrustedTrustBoundary
        self.abstained = abstained
        self.query = query
        self.summary = summary
        self.facts = facts
        self.sources = sources
        self.attribution = attribution
        self.hopTrace = hopTrace
        self.auditID = auditID
        self.imageResults = imageResults
    }

    public static let untrustedTrustBoundary = "untrusted-external-web-data"

    private enum CodingKeys: String, CodingKey {
        case query, summary, facts, sources, attribution, hopTrace, auditID
        case isUntrustedExternalData, trustBoundary, abstained
        case imageResults
    }

    /// Decoding always re-applies the untrusted tags, so a decoded answer can never be marked trusted.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        query = try c.decode(String.self, forKey: .query)
        summary = try c.decode(String.self, forKey: .summary)
        facts = try c.decode([String].self, forKey: .facts)
        sources = try c.decode([InlyVerifiedWebSource].self, forKey: .sources)
        attribution = try c.decode(String.self, forKey: .attribution)
        hopTrace = try c.decode([String].self, forKey: .hopTrace)
        auditID = try c.decode(UUID.self, forKey: .auditID)
        abstained = try c.decodeIfPresent(Bool.self, forKey: .abstained) ?? false
        imageResults = try c.decodeIfPresent([MindImageSearchResult].self, forKey: .imageResults) ?? []
        isUntrustedExternalData = true
        trustBoundary = Self.untrustedTrustBoundary
    }
}

/// Input handed to Mind's local distiller: ISS-vetted web text (still untrusted external data).
public nonisolated struct InlyMindDistillationInput: Sendable {
    public let query: String
    public let vettedText: String
    public let maxFacts: Int

    public init(query: String, vettedText: String, maxFacts: Int) {
        self.query = query
        self.vettedText = vettedText
        self.maxFacts = maxFacts
    }
}

/// Output of Mind's local distiller. If abstained is true, summary/facts are dropped.
public nonisolated struct InlyMindDistillationOutput: Sendable, Equatable {
    public let summary: String
    public let facts: [String]
    public let abstained: Bool

    public init(summary: String, facts: [String], abstained: Bool = false) {
        self.summary = summary
        self.facts = facts
        self.abstained = abstained
    }
}

/// Pluggable Mind-side distillation + abstention hook.
/// The default is InlyMindStubDistiller; once trained, Mind's own on-device summarizer and
/// abstention pass can be swapped in without changing the Zoey <-> Mind <-> ISS pipe contract.
public nonisolated protocol InlyMindLocalDistiller: Sendable {
    func distill(_ input: InlyMindDistillationInput) -> InlyMindDistillationOutput
}

/// STUB distiller: slices ISS-vetted sentences verbatim (no paraphrasing, no model).
/// Placeholder until Mind's trained local summarizer/abstention pass replaces it.
public nonisolated struct InlyMindStubDistiller: InlyMindLocalDistiller {
    public init() {}

    public func distill(_ input: InlyMindDistillationInput) -> InlyMindDistillationOutput {
        let sentences = Self.splitCleanSentences(input.vettedText)
        let facts = Array(sentences.prefix(max(1, input.maxFacts)))
        let summary: String
        if let first = facts.first {
            let joined = facts.prefix(2).joined(separator: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            summary = joined.isEmpty ? first : joined
        } else {
            summary = String(input.vettedText.prefix(280))
        }
        return InlyMindDistillationOutput(summary: summary, facts: facts, abstained: false)
    }

    static func splitCleanSentences(_ text: String) -> [String] {
        let rawParts = text.components(separatedBy: CharacterSet(charactersIn: ".!?\n"))
        var result: [String] = []
        for part in rawParts {
            let cleaned = part.trimmingCharacters(in: .whitespacesAndNewlines)
            if cleaned.count >= 12 {
                result.append(String(cleaned.prefix(240)))
            }
        }
        return result
    }
}

/// Mind-reviewed Admin update forwarded up to ISS (Zoey -> Mind -> ISS -> Admin).
/// Minted exclusively by InlyMindWebBridge (fileprivate init).
public nonisolated struct MindReviewedUpdate: Sendable {
    public let appIdentifier: String
    public let content: ZoeyDataOnlyContent
    public let rawPayloadMetadata: [String: String]

    fileprivate init(
        appIdentifier: String,
        content: ZoeyDataOnlyContent,
        rawPayloadMetadata: [String: String]
    ) {
        self.appIdentifier = appIdentifier
        self.content = content
        self.rawPayloadMetadata = rawPayloadMetadata
    }
}

/// Mind web bridge: the sole conduit between Zoey and ISS.
public final nonisolated class InlyMindWebBridge: Sendable {
    private let issGate: InlyISSWebGate
    private let distiller: any InlyMindLocalDistiller

    public init(issGate: InlyISSWebGate, distiller: any InlyMindLocalDistiller = InlyMindStubDistiller()) {
        self.issGate = issGate
        self.distiller = distiller
    }

    /// Default wired bridge (Mind -> ISS -> default Firewall).
    /// Keeps Zoey completely decoupled from ISS and Firewall construction.
    public static func makeDefault() -> InlyMindWebBridge {
        InlyMindWebBridge(issGate: InlyISSWebGate())
    }

    /// Handles a Zoey search intent via Mind -> ISS -> Firewall -> Web -> Firewall -> ISS -> Mind -> Zoey.
    public func search(intent: ZoeySearchIntent) async throws -> MindDistilledAnswer {
        let trimmed = intent.query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw InlyWebPipeError.emptyQuery
        }

        let request = MindSearchRequest(query: trimmed, maxFacts: intent.maxFacts)
        let vetted = try await issGate.performWebSearch(request)
        // Image results travel the same pipe. A failed image lookup never fails the text search.
        var images: [MindImageSearchResult] = []
        if let imageVetted = try? await issGate.performImageSearch(request) {
            images = Self.distillImages(imageVetted.vettedImages)
        }
        return distill(vetted: vetted, maxFacts: request.maxFacts, imageResults: images)
    }

    /// Maps ISS-vetted images into Mind results, re-checking every URL with the Firewall egress policy.
    static func distillImages(_ vetted: [ISSVettedImageResult]) -> [MindImageSearchResult] {
        var out: [MindImageSearchResult] = []
        for v in vetted {
            guard (try? InlyFirewallEgressPolicy.validate(url: v.imageURL)) != nil,
                  (try? InlyFirewallEgressPolicy.validate(url: v.thumbnailURL)) != nil,
                  (try? InlyFirewallEgressPolicy.validate(url: v.sourcePageURL)) != nil else { continue }
            out.append(MindImageSearchResult(
                title: v.title,
                imageURL: v.imageURL,
                thumbnailURL: v.thumbnailURL,
                sourcePageURL: v.sourcePageURL,
                sourceDomain: v.sourceDomain
            ))
        }
        return out
    }

    /// Routes a Zoey Admin-app update upward through Mind -> ISS -> Admin (strict data-only).
    public func forwardAdminUpdate(
        appIdentifier: String,
        content: ZoeyDataOnlyContent,
        rawPayloadMetadata: [String: String] = [:]
    ) throws -> InlyAdminDataUpdateReceipt {
        let reviewed = MindReviewedUpdate(
            appIdentifier: appIdentifier,
            content: content,
            rawPayloadMetadata: rawPayloadMetadata
        )
        return try issGate.reviewAdminUpdate(reviewed)
    }

    // MARK: - Distillation (ISSVettedWebPayload -> MindDistilledAnswer)

    private func distill(vetted: ISSVettedWebPayload, maxFacts: Int,
                         imageResults: [MindImageSearchResult] = []) -> MindDistilledAnswer {
        let distilled = distiller.distill(InlyMindDistillationInput(
            query: vetted.sanitizedQuery,
            vettedText: vetted.vettedText,
            maxFacts: maxFacts
        ))
        let facts = distilled.abstained ? [] : Array(distilled.facts.prefix(maxFacts))
        let summary = distilled.abstained ? "" : distilled.summary

        var sources: [InlyVerifiedWebSource] = []
        var seenURLs = Set<String>()

        let candidateURLs = [vetted.sourceURL] + vetted.extractedLinks
        for url in candidateURLs {
            let key = url.absoluteString
            if seenURLs.contains(key) { continue }
            seenURLs.insert(key)
            let domain = url.host?.lowercased() ?? "web"
            sources.append(InlyVerifiedWebSource(title: domain, url: url, domain: domain))
            if sources.count >= 5 { break }
        }

        let attributionDomains = sources.map(\.domain).joined(separator: ", ")
        let attribution = attributionDomains.isEmpty
            ? "Verified via ISS"
            : "Sources: \(attributionDomains)"

        return MindDistilledAnswer(
            query: vetted.sanitizedQuery,
            summary: summary,
            facts: facts,
            sources: sources,
            attribution: attribution,
            hopTrace: vetted.auditTrace.hops,
            auditID: vetted.auditTrace.auditID,
            abstained: distilled.abstained,
            imageResults: imageResults
        )
    }
}
