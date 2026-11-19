// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// admin-inlysi-test-runner, Mac half. Tails ios/TESTING/reports/live/feed.jsonl and forwards each line, the latest
// simulator frame, and at run end the saved report and its screenshots, to the paired iPhone over the same
// encrypted same-subnet session (Bonjour _inlyadmin._tcp). Local only: no cloud, no public hosting, no new port.

import Foundation
import ImageIO
import UniformTypeIdentifiers

final class TestFeedRelay {
    private let testing: URL
    private let q: DispatchQueue
    private let send: (AdminMessage) -> Void
    private var timer: DispatchSourceTimer?
    private var offset: UInt64 = 0
    private var frameDate: Date?
    private var sentReportRun: String?

    init(project: URL, queue: DispatchQueue, send: @escaping (AdminMessage) -> Void) {
        testing = project.appendingPathComponent("TESTING", isDirectory: true)
        q = queue; self.send = send
    }

    private var feedURL: URL { testing.appendingPathComponent("reports/live/feed.jsonl") }
    private var frameURL: URL { testing.appendingPathComponent("reports/live/frame.png") }
    private var latestReport: URL { testing.appendingPathComponent("reports/latest-run/report-phone.json") }

    func start() {
        // Skip what is already in the file: a phone that connects later gets the saved report instead.
        offset = (try? FileManager.default.attributesOfItem(atPath: feedURL.path)[.size] as? UInt64) ?? 0
        let t = DispatchSource.makeTimerSource(queue: q)
        t.schedule(deadline: .now() + 1, repeating: 1)
        t.setEventHandler { [weak self] in self?.tick() }
        t.resume()
        timer = t
    }

    /// A phone just authenticated: give it the latest saved report (and its screenshots).
    func sessionAuthed(_ sendOne: (AdminMessage) -> Void) {
        sendReport(sendOne)
    }

    private func tick() {
        guard let h = try? FileHandle(forReadingFrom: feedURL) else { return }
        defer { try? h.close() }
        let size = (try? h.seekToEnd()) ?? 0
        if size < offset { offset = 0 }               // a new run truncated the feed
        guard size > offset else { pushFrameIfNew(); return }
        try? h.seek(toOffset: offset)
        guard let chunk = try? h.readToEnd() else { return }
        offset += UInt64(chunk.count)
        var ended = false
        for line in chunk.split(separator: UInt8(ascii: "\n")) where !line.isEmpty {
            var m = AdminMessage(type: "testfeed"); m.testFeed = Data(line)
            send(m)
            if let o = try? JSONSerialization.jsonObject(with: Data(line)) as? [String: Any], (o["type"] as? String) == "run-end" { ended = true }
        }
        pushFrameIfNew()
        if ended { sendReport(send) }
    }

    private func pushFrameIfNew() {
        guard let m = (try? FileManager.default.attributesOfItem(atPath: frameURL.path))?[.modificationDate] as? Date, m != frameDate,
              let jpeg = Self.jpeg(frameURL, maxPixel: 640, quality: 0.55) else { return }
        frameDate = m
        var msg = AdminMessage(type: "testframe"); msg.testShot = Screenshot(name: "live-frame", jpeg: jpeg)
        send(msg)
    }

    /// Report without inline images first (small), then one message per screenshot, each well under the frame cap.
    private func sendReport(_ out: (AdminMessage) -> Void) {
        guard let d = try? Data(contentsOf: latestReport),
              var o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return }
        let images = o["images"] as? [String: String] ?? [:]
        o["images"] = nil
        guard let slim = try? JSONSerialization.data(withJSONObject: o), slim.count < AdminWire.maxFrame - 64_000 else {
            log("test report too large to send (\(d.count) bytes)"); return
        }
        var m = AdminMessage(type: "testreport"); m.testReport = slim
        out(m)
        for (name, b64) in images {
            guard let jpeg = Data(base64Encoded: b64), jpeg.count < AdminWire.maxFrame / 2 else { continue }
            var s = AdminMessage(type: "testshot"); s.testShot = Screenshot(name: name, jpeg: jpeg)
            out(s)
        }
        sentReportRun = o["runId"] as? String
    }

    static func jpeg(_ url: URL, maxPixel: Int, quality: Double) -> Data? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let img = CGImageSourceCreateThumbnailAtIndex(src, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                                                     kCGImageSourceThumbnailMaxPixelSize: maxPixel] as CFDictionary) else { return nil }
        let out = NSMutableData()
        guard let dst = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dst, img, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        return CGImageDestinationFinalize(dst) ? out as Data : nil
    }
}
