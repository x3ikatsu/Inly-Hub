import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import InlyWebPipe

@Suite("WebPipe everywhere: Hub bridge")
struct WebPipeEverywhereTests {
    @Test("Outbound gate: https public allowed; http, javascript, file, userinfo, private/loopback blocked")
    func outboundGate() {
        #expect(InlyHubWebPipeGate.isAllowedOutbound(URL(string: "https://en.wikipedia.org/wiki/Inly")))
        for bad in ["http://example.com", "javascript:alert(1)", "file:///etc/passwd", "data:text/html,hi",
                    "https://user:pw@example.com", "https://localhost/", "https://127.0.0.1/",
                    "https://10.0.0.5/", "https://192.168.1.1/", "https://169.254.169.254/",
                    "https://[::1]/", "https://[0:0:0:0:0:ffff:127.0.0.1]/", "https://2130706433/",
                    "https://printer.local/", "ftp://example.com"] {
            #expect(!InlyHubWebPipeGate.isAllowedOutbound(URL(string: bad)), "should block \(bad)")
        }
        #expect(!InlyHubWebPipeGate.isAllowedOutbound(nil))
    }

    @Test("Sanitized request: generic browser UA, identifying headers stripped, cookies off, refused URL throws")
    func sanitized() throws {
        var req = URLRequest(url: URL(string: "https://example.com/a")!)
        req.setValue("sid=abc", forHTTPHeaderField: "Cookie")
        req.setValue("https://inly.example/private", forHTTPHeaderField: "Referer")
        req.setValue("InlyHub/1.0", forHTTPHeaderField: "User-Agent")
        let clean = try InlyHubWebPipeGate.sanitizedRequest(req)
        #expect(clean.value(forHTTPHeaderField: "User-Agent") == InlyURLSessionWebTransport.genericBrowserUserAgent)
        #expect(clean.value(forHTTPHeaderField: "User-Agent")?.contains("Inly") == false)
        #expect(clean.value(forHTTPHeaderField: "Cookie") == nil)
        #expect(clean.value(forHTTPHeaderField: "Referer") == nil)
        #expect(clean.httpShouldHandleCookies == false)
        #expect(throws: (any Error).self) {
            try InlyHubWebPipeGate.sanitizedRequest(URLRequest(url: URL(string: "http://example.com")!))
        }
    }

    @Test("Redirect guard: allowed hop sanitized, refused hops (http, loopback, metadata) dropped")
    func redirects() {
        var ok = URLRequest(url: URL(string: "https://example.org/next")!)
        ok.setValue("sid=abc", forHTTPHeaderField: "Cookie")
        let checked = InlyHubFirewallRedirectGuard.checkedRedirect(ok)
        #expect(checked != nil)
        #expect(checked?.value(forHTTPHeaderField: "Cookie") == nil)
        #expect(checked?.value(forHTTPHeaderField: "User-Agent") == InlyHubWebPipeGate.genericBrowserUserAgent)
        for bad in ["http://example.org/", "https://127.0.0.1/admin", "https://169.254.169.254/latest/meta-data"] {
            #expect(InlyHubFirewallRedirectGuard.checkedRedirect(URLRequest(url: URL(string: bad)!)) == nil)
        }
    }

    @Test("Hardened configuration: ephemeral, no cookies, no cache, generic UA")
    func hardenedConfig() {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.httpAdditionalHeaders = ["Cookie": "a=b", "Referer": "https://x"]
        InlyHubWebPipeGate.harden(cfg)
        #expect(cfg.httpCookieStorage == nil)
        #expect(cfg.httpShouldSetCookies == false)
        #expect(cfg.httpCookieAcceptPolicy == .never)
        #expect(cfg.urlCache == nil)
        let h = cfg.httpAdditionalHeaders ?? [:]
        #expect(h["Cookie"] == nil)
        #expect(h["Referer"] == nil)
        #expect(h["User-Agent"] as? String == InlyHubWebPipeGate.genericBrowserUserAgent)
        let s = InlyHubWebPipeGate.makeEphemeralSession()
        #expect(s.configuration.httpCookieStorage == nil)
    }

    @Test("Gated data(for:) refuses a blocked URL before any connection")
    func gatedDataRefuses() async {
        for bad in ["http://example.com", "https://127.0.0.1:9/", "file:///etc/passwd"] {
            await #expect(throws: (any Error).self) {
                _ = try await InlyHubWebPipeGate.data(for: URLRequest(url: URL(string: bad)!))
            }
        }
    }

    @Test("External link gate: https public + crisis 911/988 only; javascript/file/http/SSRF/other numbers refused")
    func linkGate() {
        #expect(InlyHubExternalLinkGate.isAllowed(URL(string: "https://en.wikipedia.org/wiki/Test")!))
        #expect(InlyHubExternalLinkGate.isAllowed(URL(string: "tel:988")!))
        #expect(InlyHubExternalLinkGate.isAllowed(URL(string: "tel:911")!))
        #expect(InlyHubExternalLinkGate.isAllowed(URL(string: "sms:988")!))
        for bad in ["javascript:alert(1)", "file:///etc/passwd", "http://example.com", "https://localhost/",
                    "https://192.168.0.1/", "tel:1234567890", "sms:5551234", "tel:9881234", "inly://hub",
                    "calshow:1", "data:text/html,x"] {
            #expect(!InlyHubExternalLinkGate.isAllowed(URL(string: bad)!), "should refuse \(bad)")
        }
    }

    @Test("Zoey web query hook: empty query returns nil without touching the network; dispatcher reachable")
    func zoeyHook() async {
        let empty = await InlyHubZoeyWebQueries.search("   ")
        #expect(empty == nil)
        // The shared client exposes Zoey's update dispatcher (ZoeyUpdateDispatcher) for Feed/Admin updates.
        _ = InlyZoeyWebClient.shared.updateDispatcher
    }

    @Test("Zoey web query hook through a mock transport keeps the canonical hop trace")
    func zoeyHookMock() async throws {
        let client = zoeyClient(transport: htmlTransport("<html><body><p>Swift is a programming language.</p></body></html>"))
        let r = await InlyHubZoeyWebQueries.search("swift language", client: client)
        #expect(r != nil)
        if let r { #expect(r.hopTrace == InlyTrustStack.canonicalWebSearchHops) }
    }
}
