// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Local web app for Inly (groundwork for the Android app). Served only from this Mac:
//   http://localhost:8737        this Mac's own browser (a secure context, so the PWA installs and works offline)
//   https://<mac>.local:8738     other devices on Ry's own network (self-signed certificate made on this Mac)
// No public hosting, domains or cloud. Requests from outside loopback, private ranges or this Mac's own subnets are
// dropped, and the Host and Origin headers must name this Mac, which stops DNS-rebinding pages.
// The browser is a sync device like any other: it pairs with a one-time 6-digit code and every message after the
// handshake is sealed (AES-256-GCM, keys from X25519 + the pairing key), so the web socket carries no readable state.

import CryptoKit
import Foundation
import Network
import Security

final class WebGateway {
    unowned let node: InlySyncNode
    let root: URL
    let port: UInt16
    let lan: Bool
    private var loopback: NWListener?
    private var secure: NWListener?
    private var conns: [ObjectIdentifier: WebConn] = [:]

    init(node: InlySyncNode, root: URL, port: UInt16, lan: Bool) {
        self.node = node; self.root = root; self.port = port; self.lan = lan
    }

    func start() {
        node.q.async { self.startLoopback(); if self.lan { self.startLAN() } }
    }

    private func startLoopback() {
        let p = NWParameters.tcp
        p.requiredInterfaceType = .loopback
        p.includePeerToPeer = false
        p.allowLocalEndpointReuse = true
        do {
            let l = try NWListener(using: p, on: NWEndpoint.Port(rawValue: port)!)
            l.stateUpdateHandler = { st in
                if case .ready = st { log("web app on http://localhost:\(self.port) (this Mac only)") }
                if case .failed(let e) = st { log("web loopback listener failed: \(e)") }
            }
            l.newConnectionHandler = { [weak self] c in self?.accept(c, secure: false) }
            l.start(queue: node.q)
            loopback = l
        } catch { log("web loopback listener error: \(error)") }
    }

    private func startLAN() {
        guard let identity = WebTLS.identity() else { log("web LAN listener off: no local certificate"); return }
        let tls = NWProtocolTLS.Options()
        sec_protocol_options_set_local_identity(tls.securityProtocolOptions, identity)
        sec_protocol_options_set_min_tls_protocol_version(tls.securityProtocolOptions, .TLSv12)
        let p = NWParameters(tls: tls, tcp: .init())
        p.includePeerToPeer = false
        p.allowLocalEndpointReuse = true
        do {
            let l = try NWListener(using: p, on: NWEndpoint.Port(rawValue: port + 1)!)
            l.stateUpdateHandler = { st in
                if case .ready = st { log("web app on https://\(WebTLS.localHostName):\(self.port + 1) (Ry's network only, certificate \(WebTLS.fingerprint() ?? "?"))") }
                if case .failed(let e) = st { log("web LAN listener failed: \(e)") }
            }
            l.newConnectionHandler = { [weak self] c in self?.accept(c, secure: true) }
            l.start(queue: node.q)
            secure = l
        } catch { log("web LAN listener error: \(error)") }
    }

    private func accept(_ c: NWConnection, secure: Bool) {
        guard InlySyncNet.allowed(c.endpoint) else {
            log("web dropped \(c.endpoint): not on this network")
            c.cancel()
            return
        }
        let w = WebConn(conn: c, gateway: self, secure: secure)
        conns[ObjectIdentifier(w)] = w
        w.start()
    }

    func drop(_ w: WebConn) { conns[ObjectIdentifier(w)] = nil }

    /// Host must be this Mac by a local name or an allowed address literal (blocks DNS rebinding).
    static func hostAllowed(_ host: String) -> Bool {
        var h = host.lowercased()
        if h.hasPrefix("["), let end = h.firstIndex(of: "]") { h = String(h[h.index(after: h.startIndex)..<end]) }
        else if let colon = h.lastIndex(of: ":"), h.filter({ $0 == ":" }).count == 1 { h = String(h[..<colon]) }
        if h == "localhost" || h == "127.0.0.1" || h == "::1" { return true }
        if h.hasSuffix(".local") { return true }
        if let v4 = IPv4Address(h) { return InlySyncNet.allowed(.hostPort(host: .ipv4(v4), port: 1)) }
        if let v6 = IPv6Address(h) { return InlySyncNet.allowed(.hostPort(host: .ipv6(v6), port: 1)) }
        return false
    }

    func file(for path: String) -> (Data, String)? {
        var name = path.split(separator: "?").first.map(String.init) ?? "/"
        if name == "/" || name.isEmpty { name = "/index.html" }
        name.removeFirst()
        let ok = !name.isEmpty && name.count < 80 && !name.contains("..") && name.allSatisfy { $0.isLetter || $0.isNumber || "._-/".contains($0) }
        guard ok else { return nil }
        let types = ["html": "text/html; charset=utf-8", "js": "text/javascript; charset=utf-8", "css": "text/css; charset=utf-8",
                     "webmanifest": "application/manifest+json", "svg": "image/svg+xml", "png": "image/png", "json": "application/json"]
        guard let ext = name.split(separator: ".").last.map(String.init), let type = types[ext] else { return nil }
        let url = root.appendingPathComponent(name).standardizedFileURL
        guard url.path.hasPrefix(root.standardizedFileURL.path + "/"), let d = try? Data(contentsOf: url) else { return nil }
        return (d, type)
    }
}

final class WebConn: SyncTransport, @unchecked Sendable {
    let conn: NWConnection
    unowned let gateway: WebGateway
    let secure: Bool
    private var buffer = Data()
    private var ws = false
    private var message = Data()
    private var closed = false
    var label: String { "web \(conn.endpoint)" }

    init(conn: NWConnection, gateway: WebGateway, secure: Bool) { self.conn = conn; self.gateway = gateway; self.secure = secure }

    func start() {
        conn.stateUpdateHandler = { [weak self] st in
            guard let self else { return }
            if case .failed = st { self.finish() }
            if case .cancelled = st { self.finish() }
        }
        conn.start(queue: gateway.node.q)
        let t = DispatchWorkItem { [weak self] in if self?.ws == false { self?.close() } }
        gateway.node.q.asyncAfter(deadline: .now() + 20, execute: t)
        receive()
    }

    private func receive() {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) { [weak self] data, _, done, err in
            guard let self else { return }
            if let data { self.buffer.append(data) }
            if self.ws { self.parseFrames() } else { self.parseRequest() }
            if done || err != nil { self.close(); return }
            if !self.closed { self.receive() }
        }
    }

    private func finish() {
        guard !closed else { return }
        closed = true
        if ws { gateway.node.transportClosed(self) }
        gateway.drop(self)
    }

    func close() {
        if ws, !closed { conn.send(content: Data([0x88, 0x00]), completion: .contentProcessed { _ in }) }
        conn.cancel()
        finish()
    }

    // MARK: HTTP

    private func parseRequest() {
        guard let end = buffer.range(of: Data("\r\n\r\n".utf8)) else {
            if buffer.count > 16_384 { respond(431, "text/plain", Data("Too large".utf8)) }
            return
        }
        let head = String(decoding: buffer[..<end.lowerBound], as: UTF8.self)
        buffer = Data(buffer[end.upperBound...])
        var lines = head.components(separatedBy: "\r\n")
        let reqLine = lines.removeFirst().split(separator: " ")
        guard reqLine.count >= 2 else { respond(400, "text/plain", Data("Bad request".utf8)); return }
        let method = String(reqLine[0]), path = String(reqLine[1])
        var h: [String: String] = [:]
        for l in lines { if let i = l.firstIndex(of: ":") { h[l[..<i].lowercased()] = l[l.index(after: i)...].trimmingCharacters(in: .whitespaces) } }
        guard let host = h["host"], WebGateway.hostAllowed(host) else {
            respond(421, "text/plain", Data("This page only opens from Ry's own Mac or network.".utf8)); return
        }
        if let origin = h["origin"] {
            let o = origin.replacingOccurrences(of: "https://", with: "").replacingOccurrences(of: "http://", with: "")
            guard o.lowercased() == host.lowercased() else { respond(403, "text/plain", Data("Cross-site request refused.".utf8)); return }
        }
        guard method == "GET" || method == "HEAD" else { respond(405, "text/plain", Data("GET only".utf8)); return }
        if path.hasPrefix("/sync") {
            guard h["upgrade"]?.lowercased() == "websocket", let key = h["sec-websocket-key"], h["sec-websocket-version"] == "13" else {
                respond(426, "text/plain", Data("WebSocket required".utf8)); return
            }
            let accept = Data(Insecure.SHA1.hash(data: Data((key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11").utf8))).base64EncodedString()
            let resp = "HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: \(accept)\r\n\r\n"
            conn.send(content: Data(resp.utf8), completion: .contentProcessed { _ in })
            ws = true
            gateway.node.attach(self)
            if !buffer.isEmpty { parseFrames() }
            return
        }
        guard let (body, type) = gateway.file(for: path) else { respond(404, "text/plain", Data("Not found".utf8)); return }
        respond(200, type, method == "HEAD" ? Data() : body, length: body.count)
    }

    private func respond(_ code: Int, _ type: String, _ body: Data, length: Int? = nil) {
        let reason = [200: "OK", 400: "Bad Request", 403: "Forbidden", 404: "Not Found", 405: "Method Not Allowed",
                      421: "Misdirected Request", 426: "Upgrade Required", 431: "Request Header Fields Too Large"][code] ?? "Error"
        let headers = [
            "HTTP/1.1 \(code) \(reason)",
            "Content-Type: \(type)",
            "Content-Length: \(length ?? body.count)",
            "Cache-Control: no-cache",
            "X-Content-Type-Options: nosniff",
            "Referrer-Policy: no-referrer",
            "Cross-Origin-Opener-Policy: same-origin",
            "Content-Security-Policy: default-src 'self'; connect-src 'self'; img-src 'self' data:; style-src 'self'; script-src 'self'; frame-ancestors 'none'; base-uri 'none'; form-action 'none'",
            "Permissions-Policy: camera=(), microphone=(), geolocation=()",
            "Connection: close",
        ].joined(separator: "\r\n") + "\r\n\r\n"
        conn.send(content: Data(headers.utf8) + body, completion: .contentProcessed { [weak self] _ in self?.close() })
    }

    // MARK: WebSocket (RFC 6455, binary messages only; each message is one sync frame)

    private func parseFrames() {
        while true {
            let b = [UInt8](buffer.prefix(14))
            guard b.count >= 2 else { return }
            let fin = b[0] & 0x80 != 0, op = b[0] & 0x0F, masked = b[1] & 0x80 != 0
            var len = Int(b[1] & 0x7F), off = 2
            if len == 126 { guard b.count >= 4 else { return }; len = Int(b[2]) << 8 | Int(b[3]); off = 4 }
            else if len == 127 {
                guard b.count >= 10 else { return }
                len = (2..<10).reduce(0) { $0 << 8 | Int(b[$1]) }; off = 10
            }
            guard masked, len <= InlySyncSpec.maxFrame else { close(); return }
            guard buffer.count >= off + 4 + len else { return }
            let mask = [UInt8](buffer[buffer.startIndex + off ..< buffer.startIndex + off + 4])
            var payload = [UInt8](buffer[buffer.startIndex + off + 4 ..< buffer.startIndex + off + 4 + len])
            for i in 0..<payload.count { payload[i] ^= mask[i & 3] }
            buffer = Data(buffer.dropFirst(off + 4 + len))
            switch op {
            case 0x0, 0x2:
                message.append(contentsOf: payload)
                guard message.count <= InlySyncSpec.maxFrame else { close(); return }
                if fin { let m = message; message = Data(); gateway.node.receive(frame: m, from: self) }
            case 0x8: close(); return
            case 0x9: sendWS(op: 0xA, Data(payload))
            case 0xA: break
            default: close(); return   // text frames are not part of the protocol
            }
            if closed { return }
        }
    }

    private func sendWS(op: UInt8, _ d: Data) {
        var h = Data([0x80 | op])
        if d.count < 126 { h.append(UInt8(d.count)) }
        else if d.count < 65_536 { h.append(126); h.append(UInt8(d.count >> 8)); h.append(UInt8(d.count & 0xFF)) }
        else { h.append(127); for i in (0..<8).reversed() { h.append(UInt8((d.count >> (i * 8)) & 0xFF)) } }
        conn.send(content: h + d, completion: .contentProcessed { _ in })
    }

    func sendFrame(_ body: Data) { if ws, !closed { sendWS(op: 0x2, body) } }
}

/// Self-signed certificate for the LAN listener, made once on this Mac with /usr/bin/openssl. Private key stays in
/// ~/Library/Application Support/InlyAdminRelay/sync/web-tls (0600). Nothing is uploaded or registered anywhere.
enum WebTLS {
    static var dir: URL {
        let d = SyncStore.dir.appendingPathComponent("web-tls", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        return d
    }

    static var localHostName: String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/scutil")
        p.arguments = ["--get", "LocalHostName"]
        let pipe = Pipe()
        p.standardOutput = pipe
        try? p.run(); p.waitUntilExit()
        let n = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return (n.isEmpty ? "localhost" : n) + ".local"
    }

    static func run(_ args: [String]) -> Bool {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/openssl")
        p.arguments = args
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return false }
        p.waitUntilExit()
        return p.terminationStatus == 0
    }

    static func identity() -> sec_identity_t? {
        let key = dir.appendingPathComponent("key.pem"), cert = dir.appendingPathComponent("cert.pem")
        let p12 = dir.appendingPathComponent("identity.p12"), pass = dir.appendingPathComponent("p12-pass")
        if !FileManager.default.fileExists(atPath: p12.path) {
            let host = localHostName
            guard run(["req", "-x509", "-newkey", "ec", "-pkeyopt", "ec_paramgen_curve:prime256v1", "-nodes", "-days", "825",
                       "-subj", "/CN=Inly on \(host)", "-addext", "subjectAltName=DNS:\(host),DNS:localhost,IP:127.0.0.1",
                       "-addext", "extendedKeyUsage=serverAuth", "-keyout", key.path, "-out", cert.path]) else { return nil }
            let pw = InlySyncCrypto.random(18).base64EncodedString()
            try? Store.writePrivate(Data(pw.utf8), to: pass)
            guard run(["pkcs12", "-export", "-inkey", key.path, "-in", cert.path, "-out", p12.path, "-passout", "pass:\(pw)",
                       "-name", "Inly local"]) else { return nil }
            for f in [key, cert, p12] { try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: f.path) }
        }
        guard let data = try? Data(contentsOf: p12), let pw = try? String(contentsOf: pass, encoding: .utf8) else { return nil }
        var items: CFArray?
        let opts: [String: Any] = [kSecImportExportPassphrase as String: pw, kSecImportToMemoryOnly as String: true]
        guard SecPKCS12Import(data as CFData, opts as CFDictionary, &items) == errSecSuccess,
              let arr = items as? [[String: Any]], let first = arr.first,
              let idRef = first[kSecImportItemIdentity as String] else { return nil }
        return sec_identity_create(idRef as! SecIdentity)
    }

    /// SHA-256 of the certificate (DER), short form, so Ry can check what his browser shows.
    static func fingerprint() -> String? {
        guard let pem = try? String(contentsOf: dir.appendingPathComponent("cert.pem"), encoding: .utf8) else { return nil }
        let b64 = pem.components(separatedBy: "\n").filter { !$0.hasPrefix("-----") }.joined()
        guard let der = Data(base64Encoded: b64) else { return nil }
        return SHA256.hash(data: der).prefix(6).map { String(format: "%02X", $0) }.joined(separator: ":")
    }
}
