// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// `inlyadmin-relay web-demo [--port 47270]`: the local web app against made-up demo state, for screenshots and trying
// the flow. Nothing is saved, nothing is advertised on Bonjour, and Ry's real state and pairings are not touched.
// A second in-process "demo iPhone" connects over the real TLS-PSK path and answers web messages with a labelled demo line.

import Foundation
import Network

enum WebDemo {
    static func run(port: UInt16, webRoot: URL) -> Never {
        let mac = InlySyncNode(me: SyncDevice(id: "relay-demo", name: "Demo Mac", kind: "mac"), replica: SyncReplica(deviceId: "relay-demo"), peers: [])
        let key = InlySyncCrypto.random(32)
        let phoneDev = SyncDevice(id: "dev-demo-iphone", name: "Ry's iPhone (demo)", kind: "iphone", app: "Inly Admin")
        let phone = InlySyncNode(me: phoneDev, replica: SyncReplica(deviceId: phoneDev.id),
                                 peers: [SyncPeerRecord(id: "relay-demo", name: "Demo Mac", kind: "mac", key: key, pairedAt: Date(), via: "admin-pairing")])
        mac.addPeer(SyncPeerRecord(id: phoneDev.id, name: phoneDev.name, kind: "iphone", key: key, pairedAt: Date(), via: "admin-pairing"))
        mac.log = { log("[demo mac] \($0)") }
        let syncPort = port + 2
        mac.start(port: syncPort, advertise: false, browse: false)
        phone.start(port: syncPort + 1, advertise: false, browse: false)
        let gw = WebGateway(node: mac, root: webRoot, port: port, lan: false)
        gw.start()
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        let chat = "8D1C2E77-5B0A-4F7E-9C11-2A8E5D3B4F60"
        var seed: [(String, String?)] = [
            ("device.\(phoneDev.id)", SyncJSON.encode(phoneDev)),
            ("device.relay-demo", SyncJSON.encode(mac.me)),
            ("si.chat.\(chat)", SyncJSON.encode(SyncChat(id: chat, title: "Can't settle tonight", startedAt: now - 900_000, lastAt: now - 120_000))),
            ("si.msg.A1", SyncJSON.encode(SyncChatMessage(id: "A1", chat: chat, role: "me", text: "Can't settle tonight. Head's loud.", at: now - 900_000))),
            ("si.msg.A2", SyncJSON.encode(SyncChatMessage(id: "A2", chat: chat, role: "inly", text: "That's a lot to carry at this hour. Want to slow your breathing for a minute, or tell me what's loudest?", at: now - 890_000))),
            ("si.msg.A3", SyncJSON.encode(SyncChatMessage(id: "A3", chat: chat, role: "me", text: "The launch. Feels like too many pieces.", at: now - 120_000))),
            ("bb.stay", "{\"by\":\"\(phoneDev.id)\",\"savedAt\":\(now - 3_600_000),\"depth\":2,\"data\":\"\"}"),
            ("nav.focus", SyncJSON.encode(SyncFocus(screen: "si", tab: "home", chatOpen: true, chat: chat, by: phoneDev.id, byName: phoneDev.name, at: now - 60_000))),
        ]
        seed.append(("goals.snapshot", """
        {"goals":[{"id":"g1","text":"Form Inly, Inc. in Virginia","definitionOfDone":"Articles filed with the SCC and EIN issued","stepBudget":3,"createdAt":\(now - 86_400_000),"items":[{"id":"s1","text":"Name check on SCC CIS","state":"done"},{"id":"s2","text":"Draft articles of incorporation","state":"done"},{"id":"s3","text":"File with the SCC ($75)","state":"held","holdReason":"Needs your signature"},{"id":"s4","text":"Apply for the EIN","state":"next"}]},{"id":"g2","text":"Inly SI shared core","definitionOfDone":"Every feature reads and writes one on-device memory","stepBudget":4,"createdAt":\(now - 43_200_000),"items":[{"id":"t1","text":"Spec the core","state":"running"},{"id":"t2","text":"Wire chats and Goals","state":"next"}]}],"lastRun":"Last night: 3 steps done, 1 waiting on you."}
        """))
        phone.set(seed)
        phone.setScreen("si")
        phone.connect(to: .hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: syncPort)!), peerId: "relay-demo")
        // The demo iPhone answers web messages with a clearly labelled demo line (the real iPhone runs Inly SI on-device).
        phone.onApplied = { entries in
            for e in entries where e.k.hasPrefix("si.ask.") {
                guard var ask = SyncJSON.decode(SyncAsk.self, e.v), ask.state == "pending" else { continue }
                let t = Int64(Date().timeIntervalSince1970 * 1000)
                let cid = ask.chat ?? chat
                let mine = SyncChatMessage(id: "W" + ask.id, chat: cid, role: "me", text: ask.text, at: ask.at)
                let reply = SyncChatMessage(id: "R" + ask.id, chat: cid, role: "inly", text: "(Demo reply. On your real iPhone, Inly SI answers this on-device.)", at: t + 900)
                ask.state = "answered"; ask.answeredBy = phoneDev.id; ask.chat = cid
                phone.set([("si.msg.\(mine.id)", SyncJSON.encode(mine)), ("si.msg.\(reply.id)", SyncJSON.encode(reply)), (e.k, SyncJSON.encode(ask)),
                           ("si.chat.\(cid)", SyncJSON.encode(SyncChat(id: cid, title: "Can't settle tonight", startedAt: now - 900_000, lastAt: t + 900)))])
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            let code = mac.openPairWindow(minutes: 30, kinds: ["web"])
            print("Inly web demo on http://localhost:\(port)  ·  demo pairing code \(code) (30 minutes, one try)")
            try? Data(code.utf8).write(to: URL(fileURLWithPath: "/tmp/inly-web-demo-code"))
        }
        let keep = [mac, phone] as [AnyObject] + [gw]
        _ = keep
        dispatchMain()
    }
}
