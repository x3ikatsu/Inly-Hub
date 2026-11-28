// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Unit tests for InlySyncCloudGate (CloudKit launch-crash fix, 18 Nov 2026). Run: TESTING/unit/run-sync-cloud-gate-tests.sh
// The live check runs in this unsigned test binary, so it exercises the real no-entitlement path.
import Foundation

@main
struct InlySyncCloudGateTests {
    static func main() {
        var passed = 0, failed = 0
        func check(_ n: String, _ ok: Bool) { if ok { passed += 1; print("PASS \(n)") } else { failed += 1; print("FAIL \(n)") } }
        let id = "iCloud.com.inly.hub.admin"
        typealias G = InlySyncCloudGate
        check("no entitlements at all -> not on this build", G.decide(app: .publicHub, containerId: id, containers: nil, services: nil, identityTokenPresent: true) == .notOnThisBuild)
        check("container missing, services present -> not on this build", G.decide(app: .publicHub, containerId: id, containers: nil, services: ["CloudKit"], identityTokenPresent: true) == .notOnThisBuild)
        check("other container only -> not on this build", G.decide(app: .publicHub, containerId: id, containers: ["iCloud.other"], services: ["CloudKit"], identityTokenPresent: true) == .notOnThisBuild)
        check("empty container list -> not on this build", G.decide(app: .publicHub, containerId: id, containers: [String](), services: ["CloudKit"], identityTokenPresent: true) == .notOnThisBuild)
        check("container but no CloudKit service -> not on this build", G.decide(app: .publicHub, containerId: id, containers: [id], services: ["CloudDocuments"], identityTokenPresent: true) == .notOnThisBuild)
        check("wrong value type -> not on this build", G.decide(app: .publicHub, containerId: id, containers: id, services: ["CloudKit"], identityTokenPresent: true) == .notOnThisBuild)
        check("entitled but signed out -> no account", G.decide(app: .publicHub, containerId: id, containers: [id], services: ["CloudKit"], identityTokenPresent: false) == .noAccount)
        check("entitled and signed in -> ready", G.decide(app: .publicHub, containerId: id, containers: [id], services: ["CloudKit"], identityTokenPresent: true) == .ready)
        check("admin refuses direct CloudKit even fully entitled and signed in", G.decide(app: .admin, containerId: id, containers: [id], services: ["CloudKit"], identityTokenPresent: true) == .routedThroughMac)
        check("admin refuses with no entitlements too", G.decide(app: .admin, containerId: id, containers: nil, services: nil, identityTokenPresent: false) == .routedThroughMac)
        #if INLY_ADMIN
        check("admin build: thisApp is admin", G.thisApp == .admin)
        check("admin build: live check is routed through the Mac", G.current(containerId: id) == .routedThroughMac)
        #else
        check("live: unsigned process has no container entitlement", G.entitlement(G.containerKey) == nil)
        check("live: unsigned process is not on this build", G.current(containerId: id) == .notOnThisBuild)
        #endif
        check("status copy", G.unavailableText == "iCloud not available on this build")
        print("\(passed) passed, \(failed) failed"); exit(failed == 0 ? 0 : 1)
    }
}
