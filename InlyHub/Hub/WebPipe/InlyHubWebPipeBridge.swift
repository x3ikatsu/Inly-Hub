// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Hub <-> WebPipe bridge (Ry, Dec 18 2026: "add the web pipline evrywhere").
//
// Every outbound HTTP(S) request, WKWebView load and external link in Inly Hub goes through the Firewall's
// egress policy (InlyFirewallEgressPolicy) before anything leaves the phone, and every web search / Zoey web
// query goes through InlyZoeyWebClient (Zoey <-> Mind <-> ISS <-> Firewall <-> (Web)).
//
// This file only CALLS the existing WebPipe API. It does not change any WebPipe type or compile-time seal.

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
#if canImport(WebKit) && canImport(UIKit)
import WebKit
import UIKit
#endif

// MARK: - Firewall-gated egress for Hub HTTP(S)

nonisolated enum InlyHubWebPipeGate {
    /// Generic Safari/WebKit User-Agent (same value the Firewall web transport sends; no Inly identifier).
    static let genericBrowserUserAgent = InlyURLSessionWebTransport.genericBrowserUserAgent

    /// Headers that identify the user, the device or the app and are stripped before sending.
    static let identifyingHeaders = ["Cookie", "Cookie2", "Referer", "Origin", "X-Requested-With", "DNT"]

    /// Largest response any Hub transport in this gate will accept.
    static let maxResponseBytes = 4 * 1024 * 1024

    /// True when the Firewall egress policy (HTTPS-only, no userinfo, SSRF / private / loopback hosts blocked) allows it.
    static func isAllowedOutbound(_ url: URL?) -> Bool {
        guard let url else { return false }
        do {
            try InlyFirewallEgressPolicy.validate(url: url)
            return true
        } catch {
            return false
        }
    }

    /// Throws the Firewall's own error when the URL is not allowed.
    static func validateOutbound(_ url: URL?) throws {
        guard let url else { throw URLError(.badURL) }
        try InlyFirewallEgressPolicy.validate(url: url)
    }

    /// Validates a request and returns a copy with cookies disabled, identifying headers removed and the
    /// generic browser User-Agent set. Throws before any connection is made when the URL is refused.
    static func sanitizedRequest(_ request: URLRequest) throws -> URLRequest {
        try validateOutbound(request.url)
        var r = request
        r.httpShouldHandleCookies = false
        for h in identifyingHeaders { r.setValue(nil, forHTTPHeaderField: h) }
        r.setValue(genericBrowserUserAgent, forHTTPHeaderField: "User-Agent")
        return r
    }

    /// Ephemeral, cookie-free, cache-free settings with the generic browser User-Agent.
    static func harden(_ cfg: URLSessionConfiguration) {
        cfg.urlCache = nil
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        cfg.httpCookieStorage = nil
        cfg.httpShouldSetCookies = false
        cfg.httpCookieAcceptPolicy = .never
        cfg.urlCredentialStorage = nil
        var headers = cfg.httpAdditionalHeaders ?? [:]
        for h in identifyingHeaders { headers.removeValue(forKey: h) }
        headers["User-Agent"] = genericBrowserUserAgent
        cfg.httpAdditionalHeaders = headers
    }

    /// Fresh ephemeral, cookie-free session whose redirects are re-validated by the Firewall policy.
    static func makeEphemeralSession(configure: ((URLSessionConfiguration) -> Void)? = nil) -> URLSession {
        let cfg = URLSessionConfiguration.ephemeral
        configure?(cfg)
        harden(cfg)
        return URLSession(configuration: cfg, delegate: InlyHubFirewallRedirectGuard.shared, delegateQueue: nil)
    }

    /// Firewall-gated data request: validates the URL, strips identifying headers, uses an ephemeral
    /// cookie-free session, re-checks the final URL and caps the response size.
    static func data(for request: URLRequest, session: URLSession? = nil) async throws -> (Data, URLResponse) {
        let clean = try sanitizedRequest(request)
        let s = session ?? makeEphemeralSession()
        let (data, response) = try await s.data(for: clean, delegate: InlyHubFirewallRedirectGuard.shared)
        if let final = response.url { try InlyFirewallEgressPolicy.validate(url: final) }
        if data.count > maxResponseBytes {
            throw InlyWebPipeError.responseTooLarge(bytes: data.count, limit: maxResponseBytes)
        }
        return (data, response)
    }
}

/// Redirect guard: every redirect hop must pass the Firewall egress policy, otherwise the redirect is refused
/// (the 3xx response is returned instead) and the hop's request is sanitized like the original.
final nonisolated class InlyHubFirewallRedirectGuard: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    static let shared = InlyHubFirewallRedirectGuard()

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(Self.checkedRedirect(request))
    }

    /// Returns the sanitized redirect request, or nil when the Firewall refuses the hop.
    static func checkedRedirect(_ request: URLRequest) -> URLRequest? {
        try? InlyHubWebPipeGate.sanitizedRequest(request)
    }
}

// MARK: - External links (openURL / Link)

nonisolated enum InlyHubExternalLinkGate {
    /// Crisis lines the Hub is allowed to dial or text directly. Nothing else on tel:/sms: is opened.
    static let allowedCrisisNumbers: Set<String> = ["911", "988"]

    /// External links the user taps:
    ///  - https links must pass InlyFirewallEgressPolicy.validate(url:) (blocks http://, javascript:, file:,
    ///    data:, userinfo tricks and SSRF / private / loopback hosts).
    ///  - tel: / sms: are device actions, not web fetches; only the crisis numbers 911 and 988 are allowed,
    ///    so the crisis buttons keep working and no other number can be launched from a link.
    static func isAllowed(_ url: URL) -> Bool {
        let scheme = url.scheme?.lowercased() ?? ""
        switch scheme {
        case "tel", "sms":
            let raw = String(url.absoluteString.dropFirst(scheme.count + 1))
            let number = raw.split(separator: "?", maxSplits: 1).first.map(String.init) ?? ""
            let digits = number.filter { $0.isNumber }
            let onlyDialChars = number.allSatisfy { $0.isNumber || $0 == "-" || $0 == " " || $0 == "(" || $0 == ")" || $0 == "+" }
            return onlyDialChars && allowedCrisisNumbers.contains(digits)
        case "https":
            return InlyHubWebPipeGate.isAllowedOutbound(url)
        default:
            return false
        }
    }
}

#if canImport(SwiftUI)
import SwiftUI

extension OpenURLAction {
    /// Opens the url only when the Firewall-gated external link gate allows it; otherwise does nothing.
    @MainActor
    func callFirewallChecked(_ url: URL) {
        guard InlyHubExternalLinkGate.isAllowed(url) else { return }
        self(url)
    }
}
#endif

// MARK: - WKWebView

#if canImport(WebKit) && canImport(UIKit)
/// Navigation policy for Hub web views: every main-frame or subframe navigation to a web URL must pass the
/// Firewall egress policy. about:blank (used by embedded players) is allowed; anything else is cancelled.
final class InlyHubWebViewFirewallDelegate: NSObject, WKNavigationDelegate {
    static let shared = InlyHubWebViewFirewallDelegate()

    static func allows(_ url: URL?) -> Bool {
        guard let url else { return false }
        if url.absoluteString == "about:blank" { return true }
        return InlyHubWebPipeGate.isAllowedOutbound(url)
    }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        decisionHandler(Self.allows(navigationAction.request.url) ? .allow : .cancel)
    }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationResponse: WKNavigationResponse,
        decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void
    ) {
        decisionHandler(Self.allows(navigationResponse.response.url) ? .allow : .cancel)
    }
}

extension WKWebViewConfiguration {
    /// Non-persistent (no cookies, cache or storage kept) configuration for Hub web views.
    static func inlyFirewallGated() -> WKWebViewConfiguration {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        return config
    }
}
#endif

// MARK: - Zoey web queries (Zoey <-> Mind <-> ISS <-> Firewall <-> (Web))

/// The only web-search entry Hub features use. Holds no transport of its own; everything goes through
/// InlyZoeyWebClient, which talks only to Mind.
nonisolated enum InlyHubZoeyWebQueries {
    /// Distilled web answer for a Hub query, or nil when the query is empty or the pipe refused/failed
    /// (invisible to the user: callers simply show no web results).
    static func search(_ query: String, maxFacts: Int = 5, client: InlyZoeyWebClient = .shared) async -> ZoeySearchResult? {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return nil }
        return try? await client.search(q, maxFacts: maxFacts)
    }

    /// Pushes a data-only update through Zoey's dispatcher (Admin apps via Mind -> ISS -> Admin, or Hub Feed).
    static func pushUpdate(_ payload: ZoeyUpdatePayload, client: InlyZoeyWebClient = .shared) async -> ZoeyUpdateReceipt? {
        try? await client.pushUpdate(payload)
    }
}

// MARK: - Google-style Feed search browsing (Ry, Dec 18 2026, 8:16 AM ET)

/// One vetted web link shown in Feed search (Links / All).
nonisolated struct InlyFeedWebLinkItem: Identifiable, Sendable, Equatable {
    var id: String { url.absoluteString }
    let title: String
    let domain: String
    let url: URL
    let snippet: String
}

/// One vetted image result shown in Feed search (Images). The image itself is fetched only through the
/// Firewall-gated transport when the card appears.
nonisolated struct InlyFeedWebImageItem: Identifiable, Sendable, Equatable {
    var id: String { imageURL.absoluteString }
    let imageURL: URL
    let pageURL: URL?
    let title: String
    let domain: String
}

/// Turns Zoey's distilled answer (untrusted external data, already vetted by ISS) into browsable results.
/// Every URL is re-checked with the Firewall egress policy before it is shown or opened.
nonisolated enum InlyFeedWebBrowse {
    static let imageExtensions: Set<String> = ["jpg", "jpeg", "png", "webp", "gif", "heic", "avif"]

    static func isVettedHTTPS(_ url: URL) -> Bool {
        InlyHubWebPipeGate.isAllowedOutbound(url)
    }

    static func looksLikeImage(_ url: URL) -> Bool {
        imageExtensions.contains(url.pathExtension.lowercased())
    }

    static func shortSnippet(_ text: String, limit: Int = 160) -> String {
        let flat = text.split(whereSeparator: { $0.isWhitespace || $0.isNewline }).joined(separator: " ")
        guard flat.count > limit else { return flat }
        let cut = flat.prefix(limit)
        if let space = cut.lastIndex(of: " ") { return String(cut[..<space]) + "…" }
        return String(cut) + "…"
    }

    /// Most common vetted links: Mind's verified sources in their ranked order, de-duplicated, HTTPS only.
    static func links(from result: ZoeySearchResult) -> [InlyFeedWebLinkItem] {
        let answer = result.answer
        let snippet = shortSnippet(answer.summary.isEmpty ? (answer.facts.first ?? "") : answer.summary)
        var seen = Set<String>()
        var out: [InlyFeedWebLinkItem] = []
        for source in answer.sources where isVettedHTTPS(source.url) && !looksLikeImage(source.url) {
            let key = source.url.absoluteString
            guard seen.insert(key).inserted else { continue }
            let domain = source.domain.isEmpty ? (source.url.host ?? "") : source.domain
            let title = source.title.isEmpty || source.title == domain ? domain : source.title
            out.append(InlyFeedWebLinkItem(title: title, domain: domain, url: source.url, snippet: snippet))
        }
        return out
    }

    /// Vetted image results: only HTTPS image URLs that pass the Firewall egress policy.
    static func images(from result: ZoeySearchResult) -> [InlyFeedWebImageItem] {
        let answer = result.answer
        var seen = Set<String>()
        var out: [InlyFeedWebImageItem] = []
        // Structured image results from the Commons image search through the same pipe.
        for image in answer.imageResults
        where isVettedHTTPS(image.imageURL) && isVettedHTTPS(image.thumbnailURL) && isVettedHTTPS(image.sourcePageURL) {
            guard seen.insert(image.thumbnailURL.absoluteString).inserted else { continue }
            out.append(InlyFeedWebImageItem(imageURL: image.thumbnailURL, pageURL: image.sourcePageURL,
                                            title: image.title.isEmpty ? image.sourceDomain : image.title,
                                            domain: image.sourceDomain))
        }
        // Plus any image links that came back among the verified sources.
        for source in answer.sources where looksLikeImage(source.url) && isVettedHTTPS(source.url) {
            guard seen.insert(source.url.absoluteString).inserted else { continue }
            let domain = source.domain.isEmpty ? (source.url.host ?? "") : source.domain
            out.append(InlyFeedWebImageItem(imageURL: source.url, pageURL: nil,
                                            title: source.title.isEmpty ? domain : source.title, domain: domain))
        }
        return out
    }
}

/// Loads image bytes for an image result through the Firewall-gated transport (validated URL, ephemeral,
/// cookie-free, generic browser User-Agent, redirects re-validated). Returns nil on any failure.
nonisolated enum InlyFeedWebImageLoader {
    static let maxImageBytes = 6 * 1024 * 1024

    static func fetch(_ url: URL) async -> Data? {
        guard InlyFeedWebBrowse.isVettedHTTPS(url) else { return nil }
        var request = URLRequest(url: url, timeoutInterval: 12)
        request.httpMethod = "GET"
        guard let (data, response) = try? await InlyHubWebPipeGate.data(for: request) else { return nil }
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { return nil }
        let type = (http.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
        guard type.hasPrefix("image/"), !data.isEmpty, data.count <= maxImageBytes else { return nil }
        return data
    }
}

/// Tap-to-search gate (Ry, Dec 18 2026, 8:21 AM ET: "also yes"): local Feed results filter live as the user
/// types, but the outbound web + image lookup through Zoey fires ONLY when the user explicitly submits
/// (keyboard Search / Return), so half-typed text never leaves the phone.
nonisolated enum InlyFeedWebSearchGate {
    /// Returns the query to send to the web, or nil when nothing may leave the phone.
    /// submittedQuery is the text captured at the moment of the explicit submit; it must be non-empty
    /// and still equal to what is in the field.
    static func outboundQuery(submittedQuery: String?, currentText: String) -> String? {
        guard let submittedQuery else { return nil }
        let submitted = submittedQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let current = currentText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !submitted.isEmpty, submitted == current else { return nil }
        return submitted
    }

    /// True when the user typed something but has not submitted it (or changed it after submitting).
    static func awaitingExplicitSearch(submittedQuery: String?, currentText: String) -> Bool {
        let current = currentText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !current.isEmpty else { return false }
        return outboundQuery(submittedQuery: submittedQuery, currentText: currentText) == nil
    }
}
