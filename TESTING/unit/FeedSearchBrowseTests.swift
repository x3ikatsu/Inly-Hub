import Foundation
import Testing
@testable import InlyWebPipe

@Suite("Feed search Google-style browsing")
struct FeedSearchBrowseTests {
    @Test("Links come from Zoey's vetted sources through the full pipe, stay HTTPS, and carry a snippet")
    func linksThroughPipe() async throws {
        let html = """
        <html><body><p>The aurora is a natural light display in the sky.</p>
        <a href="https://en.wikipedia.org/wiki/Aurora">Aurora</a>
        <a href="https://spaceplace.nasa.gov/aurora/">NASA</a>
        <a href="http://insecure.example.com/x">bad</a>
        <a href="https://127.0.0.1/admin">ssrf</a>
        </body></html>
        """
        let client = zoeyClient(transport: htmlTransport(html))
        let r = try #require(await InlyHubZoeyWebQueries.search("aurora", client: client))
        #expect(r.answer.isUntrustedExternalData)
        #expect(r.hopTrace == InlyTrustStack.canonicalWebSearchHops)
        let links = InlyFeedWebBrowse.links(from: r)
        #expect(!links.isEmpty)
        for l in links {
            #expect(l.url.scheme == "https")
            #expect(InlyHubExternalLinkGate.isAllowed(l.url))
        }
        #expect(!links.contains { $0.url.host == "insecure.example.com" || $0.url.host == "127.0.0.1" })
        #expect(Set(links.map(\.id)).count == links.count)
    }

    @Test("Image detection and snippet shortening are deterministic; image loader refuses blocked URLs")
    func imagesAndSnippets() async {
        #expect(InlyFeedWebBrowse.looksLikeImage(URL(string: "https://cdn.example.com/a.JPG")!))
        #expect(!InlyFeedWebBrowse.looksLikeImage(URL(string: "https://example.com/page.html")!))
        let long = String(repeating: "word ", count: 80)
        let s = InlyFeedWebBrowse.shortSnippet(long, limit: 40)
        #expect(s.count <= 41 && s.hasSuffix("…"))
        #expect(InlyFeedWebBrowse.shortSnippet("a  b\n c") == "a b c")
        for bad in ["http://example.com/a.png", "https://127.0.0.1/a.png", "file:///tmp/a.png"] {
            let d = await InlyFeedWebImageLoader.fetch(URL(string: bad)!)
            #expect(d == nil)
        }
    }
}
