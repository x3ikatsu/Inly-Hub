import Foundation
import Testing
@testable import InlyWebPipe

let commonsJSON = #"""
{"batchcomplete":true,"query":{"pages":[
 {"pageid":2,"ns":6,"title":"File:Aurora second.png","index":2,"imageinfo":[{"url":"https://upload.wikimedia.org/wikipedia/commons/a/a1/Aurora_second.png","thumburl":"https://upload.wikimedia.org/wikipedia/commons/thumb/a/a1/Aurora_second.png/640px-Aurora_second.png","descriptionurl":"https://commons.wikimedia.org/wiki/File:Aurora_second.png","mime":"image/png"}]},
 {"pageid":1,"ns":6,"title":"File:Aurora borealis.jpg","index":1,"imageinfo":[{"url":"https://upload.wikimedia.org/wikipedia/commons/a/aa/Aurora_borealis.jpg","thumburl":"https://upload.wikimedia.org/wikipedia/commons/thumb/a/aa/Aurora_borealis.jpg/640px-Aurora_borealis.jpg","descriptionurl":"https://commons.wikimedia.org/wiki/File:Aurora_borealis.jpg","mime":"image/jpeg"}]},
 {"pageid":3,"ns":6,"title":"File:Bad http.jpg","index":3,"imageinfo":[{"url":"http://upload.wikimedia.org/wikipedia/commons/b/b1/Bad.jpg","descriptionurl":"https://commons.wikimedia.org/wiki/File:Bad_http.jpg","mime":"image/jpeg"}]},
 {"pageid":4,"ns":6,"title":"File:Private.jpg","index":4,"imageinfo":[{"url":"https://127.0.0.1/private.jpg","descriptionurl":"https://commons.wikimedia.org/wiki/File:Private.jpg","mime":"image/jpeg"}]},
 {"pageid":5,"ns":6,"title":"File:Offsite.jpg","index":5,"imageinfo":[{"url":"https://evil.example.com/offsite.jpg","descriptionurl":"https://commons.wikimedia.org/wiki/File:Offsite.jpg","mime":"image/jpeg"}]},
 {"pageid":6,"ns":6,"title":"File:Vector.svg","index":6,"imageinfo":[{"url":"https://upload.wikimedia.org/wikipedia/commons/c/c1/Vector.svg","thumburl":"https://upload.wikimedia.org/wikipedia/commons/thumb/c/c1/Vector.svg/640px-Vector.svg.png","descriptionurl":"https://commons.wikimedia.org/wiki/File:Vector.svg","mime":"image/svg+xml"}]},
 {"pageid":7,"ns":6,"title":"File:Bad thumb.jpg","index":7,"imageinfo":[{"url":"https://upload.wikimedia.org/wikipedia/commons/d/d1/BadThumb.jpg","thumburl":"https://10.0.0.9/thumb.jpg","descriptionurl":"https://commons.wikimedia.org/wiki/File:Bad_thumb.jpg","mime":"image/jpeg"}]},
 {"pageid":8,"ns":6,"title":"File:Bad page.jpg","index":8,"imageinfo":[{"url":"https://upload.wikimedia.org/wikipedia/commons/e/e1/BadPage.jpg","descriptionurl":"javascript:alert(1)","mime":"image/jpeg"}]}
]}}
"""#

@Suite("WebPipe image results + tap-to-search")
struct WebPipeImageSearchTests {
    @Test("Commons JSON parsing keeps ranked, pinned, HTTPS raster images and drops http/private/offsite/SVG/bad URLs")
    func parseCommons() {
        let parsed = InlyISSWebGate.parseCommonsImageResults(Data(commonsJSON.utf8))
        #expect(parsed.map(\.title) == ["Aurora borealis.jpg", "Aurora second.png", "Bad thumb.jpg"])
        for img in parsed {
            for u in [img.imageURL, img.thumbnailURL, img.sourcePageURL] {
                #expect(u.scheme == "https")
                #expect(["upload.wikimedia.org", "commons.wikimedia.org"].contains(u.host ?? ""))
            }
        }
        // Bad thumbnail falls back to the vetted full image URL.
        #expect(parsed.last?.thumbnailURL == parsed.last?.imageURL)
        #expect(InlyISSWebGate.parseCommonsImageResults(Data("not json".utf8)).isEmpty)
    }

    @Test("Image search URL uses the Commons API with the requested parameters and no key")
    func imageURL() throws {
        let url = try InlyISSWebGate.commonsImageSearchURL(for: "aurora borealis")
        #expect(url.host == "commons.wikimedia.org")
        #expect(url.scheme == "https")
        let q = url.query ?? ""
        for part in ["generator=search", "gsrnamespace=6", "prop=imageinfo", "iiurlwidth=640", "format=json"] {
            #expect(q.contains(part))
        }
        #expect(!q.contains("key"))
        #expect(InlyISSWebGate.imageSearchEndpointIsPlaceholder)
        #expect(InlyFirewallEgressPolicy.imageSearchEndpointIsPlaceholder)
    }

    @Test("Image results travel Zoey <-> Mind <-> ISS <-> Firewall, are untrusted, and reach Feed search")
    func endToEndImages() async throws {
        let text = htmlTransport("<html><body><p>Aurora borealis is a natural light display.</p></body></html>")
        let images = htmlTransport(commonsJSON, contentType: "application/json", finalURL: "https://commons.wikimedia.org/w/api.php")
        let client = zoeyClient(transport: text, imageTransport: images)
        let r = try #require(await InlyHubZoeyWebQueries.search("aurora", client: client))
        #expect(r.hopTrace == InlyTrustStack.canonicalWebSearchHops)
        #expect(r.answer.imageResults.count == 3)
        #expect(r.answer.imageResults.allSatisfy { $0.isUntrustedExternalData })
        let feed = InlyFeedWebBrowse.images(from: r)
        #expect(feed.count == 3)
        #expect(feed.first?.pageURL?.host == "commons.wikimedia.org")
        // Round trip keeps the untrusted tag and the image results.
        let data = try JSONEncoder().encode(r.answer)
        let back = try JSONDecoder().decode(MindDistilledAnswer.self, from: data)
        #expect(back.imageResults.count == 3)
        #expect(back.imageResults.allSatisfy { $0.isUntrustedExternalData })
        #expect(back.isUntrustedExternalData)
    }

    @Test("Image edge is pinned: a non-Wikimedia image endpoint is rejected before transport; failures leave images empty")
    func imagePinningAndFailure() async throws {
        let text = htmlTransport("<html><body><p>Aurora borealis is a natural light display.</p></body></html>")
        let offsite = htmlTransport(commonsJSON, contentType: "application/json", finalURL: "https://duckduckgo.com/")
        let fw = InlyFirewallWebEdge(transport: text)
        let gate = InlyISSWebGate(firewall: fw, imageFirewall: InlyFirewallWebEdge.makeImageSearchEdge(transport: offsite))
        let client = InlyZoeyWebClient(mindBridge: InlyMindWebBridge(issGate: gate))
        let r = try #require(await InlyHubZoeyWebQueries.search("aurora", client: client))
        #expect(r.answer.imageResults.isEmpty)
        #expect(!r.answer.summary.isEmpty)

        let html = htmlTransport("<html>nope</html>", contentType: "text/html", finalURL: "https://commons.wikimedia.org/w/api.php")
        let r2 = try #require(await InlyHubZoeyWebQueries.search("aurora", client: zoeyClient(transport: text, imageTransport: html)))
        #expect(r2.answer.imageResults.isEmpty)
    }

    @Test("Older answers without imageResults still decode, with an empty image list")
    func backwardCompatibleDecode() async throws {
        let client = zoeyClient(transport: htmlTransport("<html><body><p>Aurora borealis is a natural light display.</p></body></html>"))
        let r = try #require(await InlyHubZoeyWebQueries.search("aurora", client: client))
        var obj = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(r.answer)) as? [String: Any])
        obj.removeValue(forKey: "imageResults")
        let back = try JSONDecoder().decode(MindDistilledAnswer.self, from: JSONSerialization.data(withJSONObject: obj))
        #expect(back.imageResults.isEmpty)
    }

    @Test("Tap-to-search gate: typing never produces an outbound query; only an explicit submit does")
    func tapToSearch() {
        #expect(InlyFeedWebSearchGate.outboundQuery(submittedQuery: nil, currentText: "my journal about") == nil)
        #expect(InlyFeedWebSearchGate.awaitingExplicitSearch(submittedQuery: nil, currentText: "my journal about"))
        #expect(InlyFeedWebSearchGate.outboundQuery(submittedQuery: "aurora", currentText: "aurora") == "aurora")
        #expect(InlyFeedWebSearchGate.outboundQuery(submittedQuery: " aurora ", currentText: "aurora") == "aurora")
        // Editing after a submit stops outbound use until the next submit.
        #expect(InlyFeedWebSearchGate.outboundQuery(submittedQuery: "aurora", currentText: "aurora b") == nil)
        #expect(InlyFeedWebSearchGate.outboundQuery(submittedQuery: "   ", currentText: "   ") == nil)
        #expect(!InlyFeedWebSearchGate.awaitingExplicitSearch(submittedQuery: nil, currentText: "  "))
    }
}
