// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// inlyadmin-relay: the Mac half of the Inly Admin change pipeline (stage 1: request -> preview -> local approve).
//
//   inlyadmin-relay serve [--project PATH] [--queue PATH] [--sim UDID] [--port N] [--patch-timeout SECONDS] [--engine agent-inbox|local-model]
//   inlyadmin-relay pair      opens a 5-minute, one-attempt pairing window and shows the 6-digit code here on the Mac
//   inlyadmin-relay status    shows whether an iPhone is paired (fingerprint only) and recent requests
//   inlyadmin-relay unpair    forgets the paired iPhone
//   inlyadmin-relay check-patch FILE "request text"   runs the patch guard only
//   inlyadmin-relay confirm ID   second confirm for a change that adds INLY_ADMIN code to shared files
//   inlyadmin-relay web-pair     one-try, 5-minute code to pair a browser with the local Inly web app
//   inlyadmin-relay sync-status  paired sync devices (fingerprints only) and the local web addresses
//   serve also runs nearby sync (_inlysync._tcp) and the local web app unless --no-sync / --no-web / --no-lan-web

import Foundation

let home = FileManager.default.homeDirectoryForCurrentUser
var args = Array(CommandLine.arguments.dropFirst())
let cmd = args.isEmpty ? "serve" : args.removeFirst()

func opt(_ name: String) -> String? {
    guard let i = args.firstIndex(of: name), i + 1 < args.count else { return nil }
    return args[i + 1]
}
func expand(_ p: String) -> URL { URL(fileURLWithPath: (p as NSString).expandingTildeInPath) }

let defaultProject = home.appendingPathComponent("Downloads/oRhyojwQcUFZbx25-grok-workspace/ios")
let queue = opt("--queue").map(expand) ?? home.appendingPathComponent("InlyAdminQueue")

switch cmd {
case "pair":
    let w = try Store.openWindow()
    let f = DateFormatter(); f.dateFormat = "h:mm a"
    print("""
    Inly Admin pairing code:  \(w.code.prefix(3)) \(w.code.suffix(3))
    Type it in Inly Admin › Inly SI · Admin › Pair with Mac. Valid for one try, until \(f.string(from: w.expires)).
    The relay must be running (LaunchAgent or `inlyadmin-relay serve`).
    """)
case "web-pair":
    let w = try SyncStore.openWebWindow()
    let f = DateFormatter(); f.dateFormat = "h:mm a"
    print("""
    Inly web pairing code:  \(w.code.prefix(3)) \(w.code.suffix(3))
    Open http://localhost:8737 on this Mac (or https://\(WebTLS.localHostName):8738 on your own network) and type it.
    Valid for one try, until \(f.string(from: w.expires)). You can also get a code in Inly Admin › Devices › Pair a browser.
    """)
case "web-demo":
    let p = opt("--port").flatMap(UInt16.init) ?? 47270
    WebDemo.run(port: p, webRoot: opt("--web-root").map(expand) ?? defaultProject.appendingPathComponent("Tools/InlyAdminRelay/Web"))
case "sync-status":
    let peers = SyncStore.loadPeers()
    print("This Mac: \(SyncHost.macName) (\(Store.relayId))")
    if let p = Store.loadPairing() { print("iPhone (via Inly Admin pairing): \(p.deviceName)") }
    for p in peers { print("\(p.kind)  \(p.name)  paired \(p.pairedAt)  fingerprint \(InlySyncCrypto.fingerprint(p.key))") }
    print("Web: http://localhost:8737 (this Mac) · https://\(WebTLS.localHostName):8738 (your network) · certificate \(WebTLS.fingerprint() ?? "not made yet")")
case "status":
    if let p = Store.loadPairing() {
        print("Paired with \(p.deviceName) since \(p.pairedAt). Fingerprint \(AdminWire.fingerprint(p.key)).")
    } else { print("No iPhone paired.") }
    let pl = Pipeline(cfg: PipelineConfig(project: defaultProject, queue: queue, safetyDir: home.appendingPathComponent("Downloads"), simUDID: ""), engine: LocalModelEngine())
    for s in pl.allStatuses() { print("\(s.id)  \(s.state)  \(s.detail)") }
    let ost = OvernightStore(root: queue)
    if let last = ost.lastRunSummary { print(last) }
    for g in ost.loadGoals() {
        let done = g.items.filter { $0.state == "done" }.count
        let held = g.items.filter { $0.state == "held" || $0.state == "blocked" }.count
        let next = g.items.filter { $0.state == "next" }.count
        print("goal \(g.id)  done \(done)  held \(held)  next \(next)  budget \(g.stepBudget)/night")
        print("  done-when: \(g.definitionOfDone)")
    }
case "unpair":
    Store.unpair(); print("Forgot the paired iPhone. Pair again with `inlyadmin-relay pair`.")
case "confirm":
    // Second confirm for a change that adds INLY_ADMIN code to shared files. Runs on the Mac only.
    guard let id = args.first else { print("usage: confirm ID"); exit(64) }
    let pl = Pipeline(cfg: PipelineConfig(project: opt("--project").map(expand) ?? defaultProject, queue: queue,
                                          safetyDir: home.appendingPathComponent("Downloads"), simUDID: ""), engine: LocalModelEngine())
    print(pl.confirmAdminCode(id))
case "check-patch":
    guard args.count >= 2 else { print("usage: check-patch FILE \"request\""); exit(64) }
    let text = try String(contentsOf: expand(args[0]), encoding: .utf8)
    let v = PatchGuard.check(text, request: ChangeRequest.from(text: args[1]))
    print(v.ok ? "OK: \(v.files.joined(separator: ", "))" : "REFUSED: \(v.reason ?? "")")
    if v.ok && !v.adminCode.isEmpty { print("NEEDS MAC CONFIRM (INLY_ADMIN code in shared files): \(v.adminCode.joined(separator: ", "))") }
    exit(v.ok ? 0 : 1)
case "serve":
    let project = opt("--project").map(expand) ?? defaultProject
    let sim = opt("--sim") ?? ProcessInfo.processInfo.environment["INLY_SIM_UDID"] ?? ""
    let timeout = opt("--patch-timeout").flatMap(Double.init) ?? 6 * 3600
    let engine: ChangeEngine = opt("--engine") == "local-model" ? LocalModelEngine() : AgentInboxEngine(queue: queue, timeout: timeout)
    let cfg = PipelineConfig(project: project, queue: queue, safetyDir: opt("--safety-dir").map(expand) ?? home.appendingPathComponent("Downloads"), simUDID: sim)
    guard FileManager.default.fileExists(atPath: project.appendingPathComponent("InlyHub.xcodeproj").path) else {
        log("no InlyHub.xcodeproj under \(project.path)"); exit(66)
    }
    let pipeline = Pipeline(cfg: cfg, engine: engine)
    let store = OvernightStore(root: queue)
    let night = OvernightScheduler(pipeline: pipeline, store: store)
    Pipeline.overnight = night
    night.start()
    let server = RelayServer(pipeline: pipeline)
    try server.start(port: opt("--port").flatMap(UInt16.init))
    store.listeningNote = "Bonjour _inlyadmin._tcp, local and private addresses only (no public port)"
    if !args.contains("--no-sync") {
        let installedWeb = Store.dir.appendingPathComponent("web", isDirectory: true)
        let sourceWeb = project.appendingPathComponent("Tools/InlyAdminRelay/Web", isDirectory: true)
        let webRoot = opt("--web-root").map(expand)
            ?? (FileManager.default.fileExists(atPath: installedWeb.appendingPathComponent("index.html").path) ? installedWeb : sourceWeb)
        let sync = SyncHost(goals: store, webRoot: args.contains("--no-web") ? nil : webRoot,
                            webPort: opt("--web-port").flatMap(UInt16.init) ?? 8737, lanWeb: !args.contains("--no-lan-web"))
        sync.start(syncPort: opt("--sync-port").flatMap(UInt16.init))
        RelayKeepAlive.sync = sync
    }
    log("project \(project.path), queue \(queue.path), engine \(engine.name), paired: \(Store.loadPairing() != nil), overnight on")
    dispatchMain()
default:
    print("unknown command \(cmd)"); exit(64)
}

enum RelayKeepAlive {
    nonisolated(unsafe) static var sync: SyncHost?
}
