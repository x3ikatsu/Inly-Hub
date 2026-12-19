// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// ISS <-> Firewall, ISS <-> Mind, and ISS -> Admin data-only enforcement gate.
//
// Compile-time capability guarantees:
//   - ISSAuthorizedFirewallRequest has fileprivate init -> ONLY InlyISSWebGate can mint Firewall requests.
//   - ISSVettedWebPayload has fileprivate init -> ONLY InlyISSWebGate can produce vetted web payloads for Mind.
//   - InlyAdminDataUpdateReceipt has fileprivate init -> ONLY InlyISSWebGate can approve Zoey -> Mind -> ISS -> Admin updates.

import Foundation

/// Capability token required by InlyFirewallWebEdge. Minted exclusively by InlyISSWebGate.
public nonisolated struct ISSAuthorizedFirewallRequest: Sendable {
    public let requestID: UUID
    public let targetURL: URL
    public let sanitizedQuery: String
    public let sanitizedHeaders: [String: String]
    public let maxBytes: Int
    public let timeoutSeconds: TimeInterval

    fileprivate init(
        requestID: UUID = UUID(),
        targetURL: URL,
        sanitizedQuery: String,
        sanitizedHeaders: [String: String] = [:],
        maxBytes: Int = InlyFirewallWebEdge.defaultMaxResponseBytes,
        timeoutSeconds: TimeInterval = InlyFirewallWebEdge.defaultTimeoutSeconds
    ) {
        self.requestID = requestID
        self.targetURL = targetURL
        self.sanitizedQuery = sanitizedQuery
        self.sanitizedHeaders = sanitizedHeaders
        self.maxBytes = maxBytes
        self.timeoutSeconds = timeoutSeconds
    }
}

/// Sanitized, prompt-injection-vetted web payload handed from ISS to Mind.
/// Minted exclusively by InlyISSWebGate (fileprivate init).
public nonisolated struct ISSVettedWebPayload: Sendable {
    public let requestID: UUID
    public let sanitizedQuery: String
    public let sourceURL: URL
    public let vettedText: String
    public let extractedLinks: [URL]
    public let auditTrace: InlyISSAuditTrace
    /// Vetted image results (image search only; empty for text web search).
    public let vettedImages: [ISSVettedImageResult]

    fileprivate init(
        requestID: UUID,
        sanitizedQuery: String,
        sourceURL: URL,
        vettedText: String,
        extractedLinks: [URL],
        auditTrace: InlyISSAuditTrace,
        vettedImages: [ISSVettedImageResult] = []
    ) {
        self.requestID = requestID
        self.sanitizedQuery = sanitizedQuery
        self.sourceURL = sourceURL
        self.vettedText = vettedText
        self.extractedLinks = extractedLinks
        self.auditTrace = auditTrace
        self.vettedImages = vettedImages
    }
}

/// One image result vetted by ISS: every URL passed InlyFirewallEgressPolicy.validate(url:) and the
/// pinned image hosts. Still untrusted external data.
public nonisolated struct ISSVettedImageResult: Sendable, Equatable {
    public let title: String
    public let imageURL: URL
    public let thumbnailURL: URL
    public let sourcePageURL: URL
    public let sourceDomain: String

    fileprivate init(title: String, imageURL: URL, thumbnailURL: URL, sourcePageURL: URL, sourceDomain: String) {
        self.title = title
        self.imageURL = imageURL
        self.thumbnailURL = thumbnailURL
        self.sourcePageURL = sourcePageURL
        self.sourceDomain = sourceDomain
    }

    fileprivate static func vetted(title: String, imageURL: URL, thumbnailURL: URL, sourcePageURL: URL) -> ISSVettedImageResult {
        ISSVettedImageResult(
            title: title,
            imageURL: imageURL,
            thumbnailURL: thumbnailURL,
            sourcePageURL: sourcePageURL,
            sourceDomain: sourcePageURL.host?.lowercased() ?? imageURL.host?.lowercased() ?? "web"
        )
    }
}

/// Strict data-only Admin update receipt minted exclusively by InlyISSWebGate on the
/// Zoey -> Mind -> ISS -> Admin return path.
public nonisolated struct InlyAdminDataUpdateReceipt: Codable, Sendable, Equatable {
    public let approvalID: UUID
    public let appIdentifier: String
    public let content: ZoeyDataOnlyContent
    public let auditTrace: InlyISSAuditTrace

    fileprivate init(
        approvalID: UUID = UUID(),
        appIdentifier: String,
        content: ZoeyDataOnlyContent,
        auditTrace: InlyISSAuditTrace
    ) {
        self.approvalID = approvalID
        self.appIdentifier = appIdentifier
        self.content = content
        self.auditTrace = auditTrace
    }
}

/// ISS web-search and Admin-return gate.
public final nonisolated class InlyISSWebGate: Sendable {
    public static let defaultMaxQueryLength = 256
    public static let defaultMaxVettedTextLength = 8_192
    /// TEMPORARY PLACEHOLDER search endpoint (third-party DuckDuckGo HTML) used only until
    /// Inly's own search endpoint is ready. Its host is the default entry of
    /// InlyFirewallEgressPolicy.defaultApprovedSearchEndpointHosts.
    public static let placeholderSearchEndpointBase = "https://duckduckgo.com/html/"

    /// Backward-compatible alias of placeholderSearchEndpointBase (TEMPORARY PLACEHOLDER).
    public static let defaultSearchEndpointBase = placeholderSearchEndpointBase

    /// True while the search endpoint is the temporary placeholder.
    public static let searchEndpointIsPlaceholder = true

    private let firewall: InlyFirewallWebEdge
    /// Separate Firewall edge pinned to the image-search hosts (commons/upload.wikimedia.org).
    private let imageFirewall: InlyFirewallWebEdge
    private let imageSearchEndpointBuilder: @Sendable (String) throws -> URL
    private let searchEndpointBuilder: @Sendable (String) throws -> URL
    private let maxVettedTextLength: Int

    public init(
        firewall: InlyFirewallWebEdge = InlyFirewallWebEdge(),
        maxVettedTextLength: Int = InlyISSWebGate.defaultMaxVettedTextLength,
        searchEndpointBuilder: (@Sendable (String) throws -> URL)? = nil,
        imageFirewall: InlyFirewallWebEdge = InlyFirewallWebEdge.makeImageSearchEdge(),
        imageSearchEndpointBuilder: (@Sendable (String) throws -> URL)? = nil
    ) {
        self.firewall = firewall
        self.imageFirewall = imageFirewall
        self.imageSearchEndpointBuilder = imageSearchEndpointBuilder ?? { sanitizedQuery in
            try InlyISSWebGate.commonsImageSearchURL(for: sanitizedQuery)
        }
        self.maxVettedTextLength = maxVettedTextLength
        self.searchEndpointBuilder = searchEndpointBuilder ?? { sanitizedQuery in
            var components = URLComponents(string: InlyISSWebGate.placeholderSearchEndpointBase)
            components?.queryItems = [URLQueryItem(name: "q", value: sanitizedQuery)]
            guard let url = components?.url else {
                throw InlyWebPipeError.invalidURL(InlyISSWebGate.placeholderSearchEndpointBase)
            }
            return url
        }
    }

    // MARK: - Web Search (Mind -> ISS -> Firewall -> Web -> Firewall -> ISS -> Mind)

    /// Executes a vetted web search on behalf of Mind.
    public func performWebSearch(_ request: MindSearchRequest) async throws -> ISSVettedWebPayload {
        // 1. Outbound sanitization: strip PII, secrets, PINs, device identifiers.
        let (cleanQuery, redactions) = try sanitizeOutboundQuery(request.query)
        let targetURL = try searchEndpointBuilder(cleanQuery)
        // Host pinning (DNS-rebinding mitigation) is enforced by InlyFirewallWebEdge on the
        // request, every redirect hop, and the final URL.
        try InlyFirewallEgressPolicy.validate(url: targetURL)

        let authorized = ISSAuthorizedFirewallRequest(
            requestID: request.requestID,
            targetURL: targetURL,
            sanitizedQuery: cleanQuery,
            sanitizedHeaders: [:],
            maxBytes: InlyFirewallWebEdge.defaultMaxResponseBytes,
            timeoutSeconds: InlyFirewallWebEdge.defaultTimeoutSeconds
        )

        // 2. Single-pipe handoff to Firewall (the only layer allowed to touch the web).
        let rawEnvelope = try await firewall.execute(authorized)

        // 3. Inbound sanitization & prompt-injection defense before Mind ever sees the data.
        return try vetInboundEnvelope(
            rawEnvelope,
            sanitizedQuery: cleanQuery,
            outboundRedactions: redactions
        )
    }

    // MARK: - Image Search (same single pipe: Mind -> ISS -> Firewall -> Web -> Firewall -> ISS -> Mind)

    /// TEMPORARY PLACEHOLDER image-search endpoint (Wikimedia Commons MediaWiki API, no API key).
    public static let placeholderImageSearchEndpointBase = "https://commons.wikimedia.org/w/api.php"
    /// True while the image-search endpoint is the temporary placeholder.
    public static let imageSearchEndpointIsPlaceholder = true
    public static let maxImageResults = 12
    /// Raster image types Commons may return; SVG and anything else is dropped (scripts in SVG).
    static let allowedImageExtensions: Set<String> = ["jpg", "jpeg", "png", "webp", "gif"]

    static func commonsImageSearchURL(for sanitizedQuery: String) throws -> URL {
        var c = URLComponents(string: placeholderImageSearchEndpointBase)
        c?.queryItems = [
            URLQueryItem(name: "action", value: "query"),
            URLQueryItem(name: "generator", value: "search"),
            URLQueryItem(name: "gsrsearch", value: sanitizedQuery),
            URLQueryItem(name: "gsrnamespace", value: "6"),
            URLQueryItem(name: "gsrlimit", value: String(maxImageResults)),
            URLQueryItem(name: "prop", value: "imageinfo"),
            URLQueryItem(name: "iiprop", value: "url|mime|extmetadata"),
            URLQueryItem(name: "iiurlwidth", value: "640"),
            URLQueryItem(name: "format", value: "json"),
            URLQueryItem(name: "formatversion", value: "2"),
        ]
        guard let url = c?.url else { throw InlyWebPipeError.invalidURL(placeholderImageSearchEndpointBase) }
        return url
    }

    /// Executes a vetted image search on behalf of Mind, through the same ISS checks as web search.
    public func performImageSearch(_ request: MindSearchRequest) async throws -> ISSVettedWebPayload {
        // 1. Outbound sanitization: same PII / secret stripping as text web search.
        let (cleanQuery, redactions) = try sanitizeOutboundQuery(request.query)
        let targetURL = try imageSearchEndpointBuilder(cleanQuery)
        try InlyFirewallEgressPolicy.validateOutbound(
            url: targetURL, approvedHosts: InlyFirewallEgressPolicy.defaultApprovedImageSearchEndpointHosts)

        let authorized = ISSAuthorizedFirewallRequest(
            requestID: request.requestID,
            targetURL: targetURL,
            sanitizedQuery: cleanQuery,
            sanitizedHeaders: [:],
            maxBytes: InlyFirewallWebEdge.defaultMaxResponseBytes,
            timeoutSeconds: InlyFirewallWebEdge.defaultTimeoutSeconds
        )
        // 2. Firewall (pinned image hosts, 256 KB streaming cap, redirect re-validation).
        let rawEnvelope = try await imageFirewall.execute(authorized)
        // 3. Inbound vetting: JSON only, every URL checked.
        return try vetInboundImageEnvelope(rawEnvelope, sanitizedQuery: cleanQuery, outboundRedactions: redactions)
    }

    internal func vetInboundImageEnvelope(
        _ envelope: FirewallRawWebEnvelope,
        sanitizedQuery: String,
        outboundRedactions: Int
    ) throws -> ISSVettedWebPayload {
        guard let rawCT = envelope.contentType,
              !rawCT.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw InlyWebPipeError.invalidContentType("missing")
        }
        let ct = rawCT.lowercased()
        guard ct.contains("application/json") else {
            throw InlyWebPipeError.invalidContentType(ct)
        }
        let images = Self.parseCommonsImageResults(envelope.bodyData)
        let trace = InlyISSAuditTrace(
            direction: "zoey<->mind<->iss<->firewall<->web",
            hops: InlyTrustStack.canonicalWebSearchHops,
            piiRedactions: outboundRedactions,
            injectionPatternsNeutralized: 0,
            bytesReceived: envelope.byteCount,
            elapsedMs: envelope.elapsedMs
        )
        return ISSVettedWebPayload(
            requestID: envelope.requestID,
            sanitizedQuery: sanitizedQuery,
            sourceURL: envelope.finalURL,
            vettedText: "",
            extractedLinks: [],
            auditTrace: trace,
            vettedImages: images
        )
    }

    /// Parses Commons generator=search JSON (formatversion=2: query.pages is an array) and keeps only
    /// results whose image, thumbnail and source-page URLs are HTTPS, non-SSRF, on the pinned Wikimedia hosts,
    /// and raster images. Malformed JSON yields no results (never a crash).
    static func parseCommonsImageResults(_ data: Data) -> [ISSVettedImageResult] {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let query = root["query"] as? [String: Any] else { return [] }
        var pages: [[String: Any]] = []
        if let arr = query["pages"] as? [[String: Any]] {
            pages = arr
        } else if let dict = query["pages"] as? [String: Any] {
            pages = dict.values.compactMap { $0 as? [String: Any] }
        }
        // Keep Commons' search ranking.
        pages.sort { (($0["index"] as? Int) ?? Int.max) < (($1["index"] as? Int) ?? Int.max) }

        let pinned = Set(InlyFirewallEgressPolicy.defaultApprovedImageSearchEndpointHosts
            .map(InlyFirewallEgressPolicy.normalizeHost))
        func vettedURL(_ any: Any?) -> URL? {
            guard let s = any as? String, let url = URL(string: s) else { return nil }
            guard (try? InlyFirewallEgressPolicy.validate(url: url)) != nil else { return nil }
            guard pinned.contains(InlyFirewallEgressPolicy.normalizeHost(url.host ?? "")) else { return nil }
            return url
        }

        var out: [ISSVettedImageResult] = []
        var seen = Set<String>()
        for page in pages {
            guard let info = (page["imageinfo"] as? [[String: Any]])?.first,
                  let image = vettedURL(info["url"]) else { continue }
            if let mime = (info["mime"] as? String)?.lowercased(),
               !(mime.hasPrefix("image/") && !mime.contains("svg")) { continue }
            guard allowedImageExtensions.contains(image.pathExtension.lowercased()) else { continue }
            let thumb = vettedURL(info["thumburl"]) ?? image
            guard allowedImageExtensions.contains(thumb.pathExtension.lowercased()) else { continue }
            guard let sourcePage = vettedURL(info["descriptionurl"]) else { continue }
            guard seen.insert(image.absoluteString).inserted else { continue }

            var title = (page["title"] as? String) ?? ""
            title = Self.stripInvisibleUnicode(title)
            if title.hasPrefix("File:") { title.removeFirst("File:".count) }
            title = Self.neutralizePromptInjection(in: Self.stripHTMLAndScripts(title)).cleaned
            title = Self.collapseWhitespace(title)
            if title.count > 120 { title = String(title.prefix(120)) }
            if title.isEmpty { title = sourcePage.host ?? "image" }

            out.append(.vetted(title: title, imageURL: image, thumbnailURL: thumb, sourcePageURL: sourcePage))
            if out.count >= maxImageResults { break }
        }
        return out
    }

    // MARK: - Admin Return Gate (Zoey -> Mind -> ISS -> Admin, strict data-only)

    /// Reviews an update climbing up from Zoey -> Mind -> ISS -> Admin.
    /// Enforces strict data-only payloads and rejects executable actions, code/script payloads,
    /// and Admin policy or permission changes so nothing from the web can escalate into Admin.
    public func reviewAdminUpdate(_ reviewed: MindReviewedUpdate) throws -> InlyAdminDataUpdateReceipt {
        let appID = reviewed.appIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !appID.isEmpty, appID.count <= 128 else {
            throw InlyWebPipeError.invalidUpdateDestination(reviewed.appIdentifier)
        }
        // Only clean alphanumeric / dot / dash / underscore identifiers for Admin apps.
        let allowedIDChars = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: ".-_"))
        guard appID.unicodeScalars.allSatisfy({ allowedIDChars.contains($0) }) else {
            throw InlyWebPipeError.invalidUpdateDestination(appID)
        }

        // Strip invisible Unicode FIRST from every text field, THEN run the regex checks, so a
        // zero-width character (e.g. "dis" + U+200B + "able_firewall") cannot split a blocked token,
        // slip past the check, and reassemble cleanly afterward.
        func normalized(_ s: String) -> String {
            Self.stripInvisibleUnicode(s).precomposedStringWithCompatibilityMapping
        }

        // Inspect all metadata keys & values + title + body for forbidden escalation signals.
        var fieldsToInspect: [(String, String)] = [
            ("title", normalized(reviewed.content.title)),
            ("body", normalized(reviewed.content.body))
        ]
        for (k, v) in reviewed.content.metrics {
            let ck = normalized(k)
            fieldsToInspect.append(("metric.\(ck)", "\(ck)=\(normalized(v))"))
        }
        for (k, v) in reviewed.rawPayloadMetadata {
            let ck = normalized(k)
            fieldsToInspect.append(("meta.\(ck)", "\(ck)=\(normalized(v))"))
        }

        for (fieldName, value) in fieldsToInspect {
            if let hit = Self.detectAdminPolicyChange(in: value) {
                throw InlyWebPipeError.adminPolicyChangeRejected("\(fieldName): \(hit)")
            }
            if let hit = Self.detectExecutableAction(in: value) {
                throw InlyWebPipeError.executableActionRejected("\(fieldName): \(hit)")
            }
            if let hit = Self.detectCodeOrScriptPayload(in: value) {
                throw InlyWebPipeError.codeOrScriptPayloadRejected("\(fieldName): \(hit)")
            }
            if Self.containsPromptInjection(in: value) {
                throw InlyWebPipeError.disallowedUpdateContent("prompt injection marker in \(fieldName)")
            }
            if Self.containsHardSecret(in: value) {
                throw InlyWebPipeError.disallowedUpdateContent("secret material in \(fieldName)")
            }
        }

        // Validate every attached source URL through the same HTTPS + SSRF policy.
        for url in reviewed.content.sourceURLs {
            try InlyFirewallEgressPolicy.validate(url: url)
        }

        let cleanTitle = normalized(reviewed.content.title)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanBody = normalized(reviewed.content.body)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard !cleanTitle.isEmpty, cleanTitle.count <= 240, cleanBody.count <= 4_096 else {
            throw InlyWebPipeError.disallowedUpdateContent("title/body length bounds violated")
        }

        var cleanMetrics: [String: String] = [:]
        for (k, v) in reviewed.content.metrics {
            let ck = normalized(k).trimmingCharacters(in: .whitespacesAndNewlines)
            let cv = normalized(v).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !ck.isEmpty, ck.count <= 64, cv.count <= 256 else {
                throw InlyWebPipeError.disallowedUpdateContent("metric bounds violated")
            }
            cleanMetrics[ck] = cv
        }

        let sanitizedContent = ZoeyDataOnlyContent(
            kind: reviewed.content.kind,
            title: cleanTitle,
            body: cleanBody,
            metrics: cleanMetrics,
            sourceURLs: reviewed.content.sourceURLs
        )

        let trace = InlyISSAuditTrace(
            direction: "zoey->mind->iss->admin",
            hops: InlyTrustStack.canonicalAdminUpdateHops,
            piiRedactions: 0,
            injectionPatternsNeutralized: 0,
            bytesReceived: cleanTitle.utf8.count + cleanBody.utf8.count,
            elapsedMs: 0
        )

        return InlyAdminDataUpdateReceipt(
            appIdentifier: appID,
            content: sanitizedContent,
            auditTrace: trace
        )
    }

    // MARK: - Outbound Query Sanitization

    internal func sanitizeOutboundQuery(_ raw: String) throws -> (sanitized: String, redactions: Int) {
        var text = Self.stripInvisibleUnicode(raw).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw InlyWebPipeError.emptyQuery }

        // Hard-block private key blocks immediately.
        if Self.containsHardSecret(in: text) {
            throw InlyWebPipeError.queryContainsBlockedSecret
        }

        var redactions = 0
        let patterns: [String] = [
            // Emails
            #"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}"#,
            // US-style phone numbers
            #"\b(?:\+?1[-.\s]?)?\(?\d{3}\)?[-.\s]?\d{3}[-.\s]?\d{4}\b"#,
            // SSN
            #"\b\d{3}-\d{2}-\d{4}\b"#,
            // Credit card-like 13-19 digit sequences
            #"\b(?:\d[ -]*?){13,19}\b"#,
            // Common API keys / tokens
            #"\b(?:sk-[A-Za-z0-9_-]{16,}|ghp_[A-Za-z0-9]{20,}|gho_[A-Za-z0-9]{20,}|xox[baprs]-[A-Za-z0-9-]{10,}|AKIA[0-9A-Z]{16})\b"#,
            // Key=value secret or PIN expressions
            #"(?i)\b(?:password|passwd|secret|api[_-]?key|token|bearer|passcode|pin)\s*[:=]\s*[^\s,;]+"#,
            // Spoken/spaced PIN phrases ("pin 1234", "passcode 998877")
            #"(?i)\b(?:pin|passcode)\s+\d{4,8}\b"#,
            // UUIDs / device IDs
            #"\b[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}\b"#,
            // Local filesystem paths
            #"(?:/Users/|/var/mobile/|/home/|/workspace/)[^\s]+"#,
            // Private IPv4 addresses
            #"\b(?:10\.\d{1,3}\.\d{1,3}\.\d{1,3}|192\.168\.\d{1,3}\.\d{1,3}|172\.(?:1[6-9]|2\d|3[01])\.\d{1,3}\.\d{1,3}|127\.\d{1,3}\.\d{1,3}\.\d{1,3})\b"#
        ]

        for pattern in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern) {
                let ns = text as NSString
                let range = NSRange(location: 0, length: ns.length)
                let matches = regex.numberOfMatches(in: text, range: range)
                if matches > 0 {
                    redactions += matches
                    text = regex.stringByReplacingMatches(in: text, range: range, withTemplate: " ")
                }
            }
        }

        text = Self.collapseWhitespace(text)
        if text.count > Self.defaultMaxQueryLength {
            text = String(text.prefix(Self.defaultMaxQueryLength)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard !text.isEmpty else {
            throw InlyWebPipeError.emptyQuery
        }
        return (text, redactions)
    }

    // MARK: - Inbound Vetting & Prompt-Injection Defense

    internal func vetInboundEnvelope(
        _ envelope: FirewallRawWebEnvelope,
        sanitizedQuery: String,
        outboundRedactions: Int
    ) throws -> ISSVettedWebPayload {
        // Fail closed: a missing or empty Content-Type is rejected.
        guard let rawCT = envelope.contentType,
              !rawCT.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw InlyWebPipeError.invalidContentType("missing")
        }
        let ct = rawCT.lowercased()
        do {
            let allowed = ct.contains("text/html")
                || ct.contains("text/plain")
                || ct.contains("application/json")
                || ct.contains("application/xml")
                || ct.contains("text/xml")
            if !allowed {
                throw InlyWebPipeError.invalidContentType(ct)
            }
        }

        let rawString = String(decoding: envelope.bodyData, as: UTF8.self)

        // Extract clean HTTPS links before stripping tags.
        let extractedLinks = Self.extractSafeHTTPSLinks(from: rawString)

        // Strip scripts, styles, comments, HTML tags, entities, and invisible Unicode controls.
        var text = Self.stripHTMLAndScripts(rawString)
        text = Self.stripInvisibleUnicode(text)

        // Detect and neutralize prompt-injection lines/phrases.
        let (vetted, neutralizedCount) = Self.neutralizePromptInjection(in: text)
        var finalText = Self.collapseWhitespace(vetted)

        let hasSubstance = finalText.unicodeScalars.contains { CharacterSet.alphanumerics.contains($0) }
        if !hasSubstance && neutralizedCount > 0 {
            throw InlyWebPipeError.promptInjectionQuarantined(patternCount: neutralizedCount)
        }

        if finalText.count > maxVettedTextLength {
            finalText = String(finalText.prefix(maxVettedTextLength))
        }

        let trace = InlyISSAuditTrace(
            direction: "zoey<->mind<->iss<->firewall<->web",
            hops: InlyTrustStack.canonicalWebSearchHops,
            piiRedactions: outboundRedactions,
            injectionPatternsNeutralized: neutralizedCount,
            bytesReceived: envelope.byteCount,
            elapsedMs: envelope.elapsedMs
        )

        return ISSVettedWebPayload(
            requestID: envelope.requestID,
            sanitizedQuery: sanitizedQuery,
            sourceURL: envelope.finalURL,
            vettedText: finalText,
            extractedLinks: extractedLinks,
            auditTrace: trace
        )
    }

    // MARK: - Static Sanitizers & Detectors (shared implementation: InlyWebPipeTextChecks)

    internal static func stripInvisibleUnicode(_ input: String) -> String {
        InlyWebPipeTextChecks.stripInvisibleUnicode(input)
    }

    internal static func stripHTMLAndScripts(_ html: String) -> String {
        InlyWebPipeTextChecks.stripHTMLAndScripts(html)
    }

    internal static func extractSafeHTTPSLinks(from text: String) -> [URL] {
        InlyWebPipeTextChecks.extractSafeHTTPSLinks(from: text)
    }

    internal static func neutralizePromptInjection(in text: String) -> (cleaned: String, count: Int) {
        InlyWebPipeTextChecks.neutralizePromptInjection(in: text)
    }

    internal static func containsPromptInjection(in text: String) -> Bool {
        InlyWebPipeTextChecks.containsPromptInjection(in: text)
    }

    internal static func containsHardSecret(in text: String) -> Bool {
        InlyWebPipeTextChecks.containsHardSecret(in: text)
    }

    internal static func detectExecutableAction(in text: String) -> String? {
        InlyWebPipeTextChecks.detectExecutableAction(in: text)
    }

    internal static func detectCodeOrScriptPayload(in text: String) -> String? {
        InlyWebPipeTextChecks.detectCodeOrScriptPayload(in: text)
    }

    internal static func detectAdminPolicyChange(in text: String) -> String? {
        InlyWebPipeTextChecks.detectAdminPolicyChange(in: text)
    }

    internal static func collapseWhitespace(_ s: String) -> String {
        InlyWebPipeTextChecks.collapseWhitespace(s)
    }
}
