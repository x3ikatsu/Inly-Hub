// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Firewall <-> (Web) and Firewall <-> ISS edge.
// The ONLY layer in WebPipe permitted to perform outbound HTTP(S) transport.
// Accepts requests ONLY via ISSAuthorizedFirewallRequest (minted exclusively by InlyISSWebGate)
// and returns FirewallRawWebEnvelope ONLY to InlyISSWebGate.

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
#if canImport(Glibc)
import Glibc
#elseif canImport(Darwin)
import Darwin
#endif

/// Low-level HTTP response returned by an InlyWebTransport implementation.
public nonisolated struct InlyWebTransportResponse: Sendable {
    public let statusCode: Int
    public let finalURL: URL
    public let contentType: String?
    public let data: Data

    public init(statusCode: Int, finalURL: URL, contentType: String?, data: Data) {
        self.statusCode = statusCode
        self.finalURL = finalURL
        self.contentType = contentType
        self.data = data
    }
}

/// Pluggable outbound transport abstraction owned exclusively by InlyFirewallWebEdge.
public nonisolated protocol InlyWebTransport: Sendable {
    func fetch(
        url: URL,
        timeout: TimeInterval,
        maxBytes: Int,
        headers: [String: String],
        validateRedirect: @escaping @Sendable (URL) throws -> Void
    ) async throws -> InlyWebTransportResponse
}

/// Raw web response envelope minted exclusively by InlyFirewallWebEdge (fileprivate init).
/// Neither Mind nor Zoey can construct or receive this type.
public nonisolated struct FirewallRawWebEnvelope: Sendable {
    public let requestID: UUID
    public let statusCode: Int
    public let finalURL: URL
    public let contentType: String?
    public let bodyData: Data
    public let byteCount: Int
    public let elapsedMs: Int

    fileprivate init(
        requestID: UUID,
        statusCode: Int,
        finalURL: URL,
        contentType: String?,
        bodyData: Data,
        elapsedMs: Int
    ) {
        self.requestID = requestID
        self.statusCode = statusCode
        self.finalURL = finalURL
        self.contentType = contentType
        self.bodyData = bodyData
        self.byteCount = bodyData.count
        self.elapsedMs = elapsedMs
    }
}

/// Deterministic egress policy enforced on every outbound request and every redirect hop.
public nonisolated enum InlyFirewallEgressPolicy {
    /// Strict HTTPS-only + SSRF / local-network host validation.
    public static func validate(url: URL) throws {
        guard let scheme = url.scheme?.lowercased(), !scheme.isEmpty else {
            throw InlyWebPipeError.invalidURL(url.absoluteString)
        }
        guard scheme == "https" else {
            throw InlyWebPipeError.nonHTTPSScheme(scheme)
        }
        if url.user != nil || url.password != nil {
            throw InlyWebPipeError.urlUserInfoNotAllowed
        }
        guard let rawHost = url.host, !rawHost.isEmpty else {
            throw InlyWebPipeError.invalidURL(url.absoluteString)
        }

        let host = rawHost.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        guard !host.isEmpty else {
            throw InlyWebPipeError.invalidURL(url.absoluteString)
        }

        // Reject hostname forms known to target loopback, LAN, or cloud metadata services.
        if isBlockedHostname(host) {
            throw InlyWebPipeError.ssrfHostBlocked(host)
        }

        // Reject IPv6 private/loopback/link-local/multicast/unspecified and IPv4-mapped IPv6.
        // Parsed with inet_pton into the raw 16-byte address so every textual form is normalized.
        if host.contains(":") {
            guard let bytes = parseIPv6Bytes(host) else {
                // Fail closed: an IPv6-looking literal inet_pton cannot parse is never fetched.
                throw InlyWebPipeError.ssrfHostBlocked(host)
            }
            if isBlockedIPv6(bytes) {
                throw InlyWebPipeError.ssrfHostBlocked(host)
            }
            return
        }

        // Reject any single-integer, hex, or octal IP obfuscation (e.g., 2130706433, 0x7f000001, 0177.0.0.1).
        if isObfuscatedNumericHost(host) {
            throw InlyWebPipeError.ssrfHostBlocked(host)
        }

        // Reject private, loopback, link-local, CGNAT, multicast, and reserved IPv4 addresses.
        if let ipv4 = parseCanonicalIPv4(host) {
            if isBlockedIPv4(ipv4) {
                throw InlyWebPipeError.ssrfHostBlocked(host)
            }
        }
    }

    private static func isBlockedHostname(_ host: String) -> Bool {
        let exactBlocked: Set<String> = [
            "localhost",
            "localhost.localdomain",
            "ip6-localhost",
            "ip6-loopback",
            "0.0.0.0",
            "metadata.google.internal",
            "metadata",
            "instance-data"
        ]
        if exactBlocked.contains(host) { return true }

        let suffixBlocked = [
            ".local",
            ".internal",
            ".localhost",
            ".localdomain",
            ".lan",
            ".home.arpa"
        ]
        for suffix in suffixBlocked where host.hasSuffix(suffix) {
            return true
        }
        return false
    }

    private static func isObfuscatedNumericHost(_ host: String) -> Bool {
        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        if labels.isEmpty { return true }
        // Single-label all-numeric or hex host (e.g. 2130706433 or 0x7f000001)
        if labels.count == 1 {
            let s = String(labels[0])
            if s.allSatisfy({ $0.isNumber }) { return true }
            if s.hasPrefix("0x"), s.dropFirst(2).allSatisfy({ $0.isHexDigit }) { return true }
            return false
        }
        // Dotted host where all labels look numeric/hex/octal
        let allNumericLike = labels.allSatisfy { label in
            guard !label.isEmpty else { return false }
            let s = String(label)
            if s.hasPrefix("0x") { return s.dropFirst(2).allSatisfy({ $0.isHexDigit }) }
            return s.allSatisfy({ $0.isNumber })
        }
        if allNumericLike {
            if labels.count != 4 { return true }
            // Leading zero on multi-digit octet -> octal form (e.g. 0177.0.0.1)
            for label in labels where label.count > 1 && label.hasPrefix("0") {
                return true
            }
        }
        return false
    }

    private static func parseCanonicalIPv4(_ host: String) -> (UInt8, UInt8, UInt8, UInt8)? {
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4 else { return nil }
        var octets: [UInt8] = []
        octets.reserveCapacity(4)
        for p in parts {
            guard !p.isEmpty, p.allSatisfy({ $0.isNumber }), let val = UInt8(p) else {
                return nil
            }
            octets.append(val)
        }
        return (octets[0], octets[1], octets[2], octets[3])
    }

    private static func isBlockedIPv4(_ ip: (UInt8, UInt8, UInt8, UInt8)) -> Bool {
        let (a, b, _, _) = ip
        if a == 0 { return true }                              // 0.0.0.0/8
        if a == 10 { return true }                             // 10.0.0.0/8
        if a == 100 && (b >= 64 && b <= 127) { return true }   // 100.64.0.0/10 (CGNAT)
        if a == 127 { return true }                            // 127.0.0.0/8 (loopback)
        if a == 169 && b == 254 { return true }                // 169.254.0.0/16 (link-local / metadata)
        if a == 172 && (b >= 16 && b <= 31) { return true }    // 172.16.0.0/12
        if a == 192 && b == 168 { return true }                // 192.168.0.0/16
        if a == 192 && b == 0 { return true }                  // 192.0.0.0/24 & 192.0.2.0/24
        if a == 198 && (b == 18 || b == 19) { return true }    // 198.18.0.0/15 (benchmark)
        if a >= 224 { return true }                            // multicast & reserved
        return false
    }

    /// Parses an IPv6 literal with inet_pton(AF_INET6) into its raw 16 bytes.
    /// Zone identifiers (e.g. fe80::1%en0) are stripped before parsing.
    static func parseIPv6Bytes(_ rawHost: String) -> [UInt8]? {
        let host = rawHost.split(separator: "%", maxSplits: 1).first.map(String.init) ?? rawHost
        guard !host.isEmpty else { return nil }
        var addr = in6_addr()
        let rc = host.withCString { cstr in inet_pton(AF_INET6, cstr, &addr) }
        guard rc == 1 else { return nil }
        return withUnsafeBytes(of: addr) { Array($0) }
    }

    /// Classifies a raw 16-byte IPv6 address. Catches expanded forms such as
    /// 0:0:0:0:0:ffff:127.0.0.1 and 0000::1 that string-prefix checks miss.
    static func isBlockedIPv6(_ b: [UInt8]) -> Bool {
        guard b.count == 16 else { return true }
        let first10Zero = b[0..<10].allSatisfy { $0 == 0 }
        let first12Zero = first10Zero && b[10] == 0 && b[11] == 0

        // Unspecified :: and loopback ::1
        if first12Zero && b[12] == 0 && b[13] == 0 && b[14] == 0 && (b[15] == 0 || b[15] == 1) {
            return true
        }
        // IPv4-mapped ::ffff:0:0/96 and deprecated IPv4-compatible ::/96 -> classify embedded IPv4
        if first12Zero || (first10Zero && b[10] == 0xff && b[11] == 0xff) {
            return isBlockedIPv4((b[12], b[13], b[14], b[15]))
        }
        // NAT64 well-known prefix 64:ff9b::/96 -> classify embedded IPv4
        if b[0] == 0x00 && b[1] == 0x64 && b[2] == 0xff && b[3] == 0x9b && b[4..<12].allSatisfy({ $0 == 0 }) {
            return isBlockedIPv4((b[12], b[13], b[14], b[15]))
        }
        // 6to4 2002::/16 -> classify embedded IPv4 (bytes 2...5)
        if b[0] == 0x20 && b[1] == 0x02 {
            return isBlockedIPv4((b[2], b[3], b[4], b[5]))
        }
        if (b[0] & 0xfe) == 0xfc { return true }               // fc00::/7 unique local
        if b[0] == 0xfe && (b[1] & 0xc0) == 0x80 { return true } // fe80::/10 link-local
        if b[0] == 0xfe && (b[1] & 0xc0) == 0xc0 { return true } // fec0::/10 deprecated site-local
        if b[0] == 0xff { return true }                        // ff00::/8 multicast
        // 2001:db8::/32 documentation
        if b[0] == 0x20 && b[1] == 0x01 && b[2] == 0x0d && b[3] == 0xb8 { return true }
        return false
    }

    // MARK: - DNS-rebinding mitigation: approved search-endpoint host pinning

    /// TEMPORARY PLACEHOLDER host: the third-party search endpoint used until Inly's own search
    /// endpoint is ready. Matches InlyISSWebGate.placeholderSearchEndpointBase.
    public static let placeholderSearchEndpointHost = "duckduckgo.com"

    /// Explicit allowlist of hosts the Firewall may open outbound connections to.
    /// Defaults to the placeholder search endpoint host only.
    ///
    /// DNS-rebinding mitigation: validate(url:) only inspects the URL text, so a public hostname
    /// that later resolves to a private/loopback address could otherwise reach internal services.
    /// By pinning outbound fetches (and every redirect hop) to this small, explicitly approved set of
    /// search-endpoint hosts, arbitrary open-URL fetches are rejected before any connection is made.
    /// Residual risk: a rebinding of an allowlisted host itself is not detected here, because the
    /// system resolver result is not exposed to this layer; keep the allowlist minimal and trusted.
    public static let defaultApprovedSearchEndpointHosts: Set<String> = [placeholderSearchEndpointHost]

    /// Normalizes an allowlist/host entry (lowercase, trims brackets and a trailing dot).
    static func normalizeHost(_ host: String) -> String {
        var h = host.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        while h.hasSuffix(".") { h.removeLast() }
        return h
    }

    /// Outbound fetch check: HTTPS + SSRF rules, then the approved search-endpoint host allowlist.
    public static func validateOutbound(
        url: URL,
        approvedHosts: Set<String> = defaultApprovedSearchEndpointHosts
    ) throws {
        try validate(url: url)
        let host = normalizeHost(url.host ?? "")
        let allowed = Set(approvedHosts.map(normalizeHost))
        guard !host.isEmpty, allowed.contains(host) else {
            throw InlyWebPipeError.hostNotAllowlisted(host)
        }
    }
}

/// Ephemeral, cookie-free, tracker-stripped URLSession transport with redirect re-validation.
public final nonisolated class InlyURLSessionWebTransport: NSObject, InlyWebTransport, @unchecked Sendable {
    public override init() {
        super.init()
    }

    public func fetch(
        url: URL,
        timeout: TimeInterval,
        maxBytes: Int,
        headers: [String: String],
        validateRedirect: @escaping @Sendable (URL) throws -> Void
    ) async throws -> InlyWebTransportResponse {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.httpShouldSetCookies = false
        cfg.httpCookieAcceptPolicy = .never
        cfg.httpCookieStorage = nil
        cfg.urlCache = nil
        cfg.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        cfg.timeoutIntervalForRequest = timeout
        cfg.timeoutIntervalForResource = timeout
        #if !os(Linux)
        cfg.waitsForConnectivity = false
        #endif

        let delegate = StreamingCappedDelegate(
            maxBytes: maxBytes,
            validateRedirect: validateRedirect
        )
        let session = URLSession(configuration: cfg, delegate: delegate, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }

        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: timeout)
        request.httpMethod = "GET"
        request.httpShouldHandleCookies = false

        // Strip any identifying/secret headers even if accidentally passed (including any caller UA).
        let bannedHeaders: Set<String> = [
            "cookie", "authorization", "proxy-authorization",
            "x-device-id", "x-inly-token", "x-api-key", "referer", "origin", "user-agent"
        ]
        for (k, v) in headers where !bannedHeaders.contains(k.lowercased()) {
            request.setValue(v, forHTTPHeaderField: k)
        }
        // Generic browser User-Agent so Inly traffic is not fingerprinted to third-party servers.
        request.setValue(Self.genericBrowserUserAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("text/plain, text/html;q=0.9, application/json;q=0.8", forHTTPHeaderField: "Accept")

        // Streaming, capped download: the delegate receives body chunks and cancels the task as soon
        // as the accumulated bytes exceed maxBytes, so the full body is never buffered in memory.
        // (Chunked URLSessionDataDelegate works identically on Darwin and Linux FoundationNetworking;
        // URLSession.bytes(for:) is not available in Linux FoundationNetworking.)
        let task = session.dataTask(with: request)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                delegate.start(continuation: continuation, task: task)
                task.resume()
            }
        } onCancel: {
            task.cancel()
        }
    }

    /// Standard Safari/WebKit User-Agent (no Inly identifier).
    public static let genericBrowserUserAgent =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.6 Safari/605.1.15"

    /// Streams the response body chunk by chunk, re-validates every redirect hop, and aborts as soon
    /// as received bytes exceed maxBytes (or Content-Length already declares more than maxBytes).
    private final class StreamingCappedDelegate: NSObject, URLSessionDataDelegate, @unchecked Sendable {
        private let maxBytes: Int
        private let validateRedirect: @Sendable (URL) throws -> Void
        private let lock = NSLock()
        private var buffer = Data()
        private var httpResponse: HTTPURLResponse?
        private var continuation: CheckedContinuation<InlyWebTransportResponse, Error>?
        private var finished = false
        private var failure: Error?

        init(maxBytes: Int, validateRedirect: @escaping @Sendable (URL) throws -> Void) {
            self.maxBytes = maxBytes
            self.validateRedirect = validateRedirect
        }

        func start(continuation: CheckedContinuation<InlyWebTransportResponse, Error>, task: URLSessionDataTask) {
            lock.lock()
            self.continuation = continuation
            lock.unlock()
        }

        /// Records the first failure and resumes the continuation exactly once.
        private func fail(_ error: Error, task: URLSessionTask?) {
            lock.lock()
            if failure == nil { failure = error }
            let cont = finished ? nil : continuation
            finished = true
            continuation = nil
            lock.unlock()
            task?.cancel()
            cont?.resume(throwing: error)
        }

        func urlSession(
            _ session: URLSession,
            task: URLSessionTask,
            willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest,
            completionHandler: @escaping (URLRequest?) -> Void
        ) {
            guard let nextURL = request.url else {
                fail(InlyWebPipeError.redirectBlocked("missing redirect URL"), task: task)
                completionHandler(nil)
                return
            }
            do {
                try validateRedirect(nextURL)
                var sanitized = request
                sanitized.httpShouldHandleCookies = false
                sanitized.setValue(nil, forHTTPHeaderField: "Cookie")
                sanitized.setValue(nil, forHTTPHeaderField: "Authorization")
                sanitized.setValue(nil, forHTTPHeaderField: "Referer")
                sanitized.setValue(InlyURLSessionWebTransport.genericBrowserUserAgent, forHTTPHeaderField: "User-Agent")
                completionHandler(sanitized)
            } catch {
                fail(InlyWebPipeError.redirectBlocked(nextURL.absoluteString), task: task)
                completionHandler(nil)
            }
        }

        func urlSession(
            _ session: URLSession,
            dataTask: URLSessionDataTask,
            didReceive response: URLResponse,
            completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
        ) {
            guard let http = response as? HTTPURLResponse else {
                fail(InlyWebPipeError.transportFailure("Non-HTTP response"), task: dataTask)
                completionHandler(.cancel)
                return
            }
            lock.lock()
            httpResponse = http
            lock.unlock()
            if response.expectedContentLength > Int64(maxBytes) {
                fail(
                    InlyWebPipeError.responseTooLarge(bytes: Int(response.expectedContentLength), limit: maxBytes),
                    task: dataTask
                )
                completionHandler(.cancel)
                return
            }
            completionHandler(.allow)
        }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
            lock.lock()
            let alreadyFailed = failure != nil || finished
            if !alreadyFailed { buffer.append(data) }
            let count = buffer.count
            lock.unlock()
            if alreadyFailed { return }
            if count > maxBytes {
                // Abort immediately; do not keep buffering the rest of the body.
                lock.lock()
                buffer.removeAll(keepingCapacity: false)
                lock.unlock()
                fail(InlyWebPipeError.responseTooLarge(bytes: count, limit: maxBytes), task: dataTask)
            }
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
            lock.lock()
            if finished {
                lock.unlock()
                return
            }
            finished = true
            let cont = continuation
            continuation = nil
            let priorFailure = failure
            let http = httpResponse
            let data = buffer
            lock.unlock()

            if let priorFailure {
                cont?.resume(throwing: priorFailure)
                return
            }
            if let error {
                cont?.resume(throwing: InlyWebPipeError.transportFailure(error.localizedDescription))
                return
            }
            guard let http else {
                cont?.resume(throwing: InlyWebPipeError.transportFailure("Non-HTTP response"))
                return
            }
            let finalURL = http.url ?? task.originalRequest?.url
            guard let finalURL else {
                cont?.resume(throwing: InlyWebPipeError.transportFailure("Missing final URL"))
                return
            }
            do {
                try validateRedirect(finalURL)
            } catch {
                cont?.resume(throwing: InlyWebPipeError.redirectBlocked(finalURL.absoluteString))
                return
            }
            if data.count > maxBytes {
                cont?.resume(throwing: InlyWebPipeError.responseTooLarge(bytes: data.count, limit: maxBytes))
                return
            }
            cont?.resume(returning: InlyWebTransportResponse(
                statusCode: http.statusCode,
                finalURL: finalURL,
                contentType: http.value(forHTTPHeaderField: "Content-Type"),
                data: data
            ))
        }
    }
}

/// Firewall web edge: executes ONLY ISS-authorized requests and returns raw envelopes ONLY to ISS.
public final nonisolated class InlyFirewallWebEdge: Sendable {
    public static let defaultMaxResponseBytes = 256 * 1024
    public static let defaultTimeoutSeconds: TimeInterval = 10.0

    private let transport: any InlyWebTransport
    private let maxResponseBytes: Int
    private let timeoutSeconds: TimeInterval
    /// Approved search-endpoint hosts this edge may connect to (DNS-rebinding mitigation).
    public let approvedHosts: Set<String>

    public init(
        transport: any InlyWebTransport = InlyURLSessionWebTransport(),
        maxResponseBytes: Int = InlyFirewallWebEdge.defaultMaxResponseBytes,
        timeoutSeconds: TimeInterval = InlyFirewallWebEdge.defaultTimeoutSeconds,
        approvedHosts: Set<String> = InlyFirewallEgressPolicy.defaultApprovedSearchEndpointHosts
    ) {
        self.transport = transport
        self.maxResponseBytes = maxResponseBytes
        self.timeoutSeconds = timeoutSeconds
        self.approvedHosts = approvedHosts
    }

    /// Executes an ISS-authorized outbound web request.
    /// Compile-time guarantee: only InlyISSWebGate can mint ISSAuthorizedFirewallRequest.
    public func execute(_ request: ISSAuthorizedFirewallRequest) async throws -> FirewallRawWebEnvelope {
        let start = Date()
        try InlyFirewallEgressPolicy.validateOutbound(url: request.targetURL, approvedHosts: approvedHosts)

        let effectiveMaxBytes = min(request.maxBytes, maxResponseBytes)
        let effectiveTimeout = min(request.timeoutSeconds, timeoutSeconds)

        let response = try await transport.fetch(
            url: request.targetURL,
            timeout: effectiveTimeout,
            maxBytes: effectiveMaxBytes,
            headers: request.sanitizedHeaders,
            validateRedirect: { [approvedHosts] candidate in
                do {
                    // Every redirect hop must stay HTTPS, non-SSRF, and on an approved host.
                    try InlyFirewallEgressPolicy.validateOutbound(url: candidate, approvedHosts: approvedHosts)
                } catch {
                    throw InlyWebPipeError.redirectBlocked(candidate.absoluteString)
                }
            }
        )

        // Re-validate final URL and response size cap even for custom/mock transports.
        try InlyFirewallEgressPolicy.validateOutbound(url: response.finalURL, approvedHosts: approvedHosts)
        if response.data.count > effectiveMaxBytes {
            throw InlyWebPipeError.responseTooLarge(bytes: response.data.count, limit: effectiveMaxBytes)
        }

        let elapsedMs = max(0, Int(Date().timeIntervalSince(start) * 1000.0))
        return FirewallRawWebEnvelope(
            requestID: request.requestID,
            statusCode: response.statusCode,
            finalURL: response.finalURL,
            contentType: response.contentType,
            bodyData: response.data,
            elapsedMs: elapsedMs
        )
    }
}

// MARK: - Image search source (Ry, Dec 18 2026: Feed search browses links, images, etc. like Google)

nonisolated extension InlyFirewallEgressPolicy {
    /// TEMPORARY PLACEHOLDER image-search source: Wikimedia Commons' public MediaWiki API (no API key,
    /// no cookies). Used only until Inly's own search endpoint is ready.
    public static let placeholderImageSearchEndpointHost = "commons.wikimedia.org"
    /// Host that serves Commons image and thumbnail bytes.
    public static let wikimediaUploadHost = "upload.wikimedia.org"

    /// True while the image-search source is the temporary placeholder.
    public static let imageSearchEndpointIsPlaceholder = true

    /// Pinned hosts for image search: the Commons API host plus the upload host (redirects included).
    public static let defaultApprovedImageSearchEndpointHosts: Set<String> =
        [placeholderImageSearchEndpointHost, wikimediaUploadHost]
}

nonisolated extension InlyFirewallWebEdge {
    /// Firewall edge pinned to the image-search hosts only (DNS-rebinding mitigation, same rules as web search).
    public static func makeImageSearchEdge(
        transport: any InlyWebTransport = InlyURLSessionWebTransport()
    ) -> InlyFirewallWebEdge {
        InlyFirewallWebEdge(
            transport: transport,
            approvedHosts: InlyFirewallEgressPolicy.defaultApprovedImageSearchEndpointHosts
        )
    }
}
