// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Unit tests for AdminNetworkGuard (admin push: admin-network-guard). Run: TESTING/unit/run-network-guard-tests.sh
// Pure logic only; nothing opens a socket. The relay values below are made-up test fixtures, not a real Mac.

import Foundation

@main
struct AdminNetworkGuardTests {
    static func main() {
        var passed = 0, failed = 0
        func check(_ name: String, _ ok: Bool) {
            if ok { passed += 1; print("PASS \(name)") } else { failed += 1; print("FAIL \(name)") }
        }
        let pin = AdminPinnedRelay(relayId: "relay-TEST", keyFingerprint: "AB12-CD34",
                                   serviceName: "Test Mac Relay", host: "192.168.1.20", port: 7788)
        let g = AdminNetworkGuard(pinned: pin)
        let relayType = AdminNetworkGuard.relayServiceType

        // the one allowed peer
        check("pinned relay over Wi-Fi allowed pending handshake",
              g.check(.bonjour(name: "Test Mac Relay", type: relayType, domain: "local."), over: .wifi) == .allowPendingHandshake)
        check("pinned relay over wired allowed",
              g.check(.hostPort(host: "192.168.1.20", port: 7788), over: .wiredEthernet).isAllowed)
        check("bonjour name match is case-insensitive",
              g.check(.bonjour(name: "test mac relay", type: "_inlyadmin._tcp.", domain: ""), over: .wifi).isAllowed)

        // everything else
        check("other Bonjour name denied", !g.check(.bonjour(name: "Someone Else", type: relayType, domain: "local."), over: .wifi).isAllowed)
        check("other service type denied", !g.check(.bonjour(name: "Test Mac Relay", type: "_inlysync._tcp", domain: "local."), over: .wifi).isAllowed)
        check("wide-area Bonjour denied", !g.check(.bonjour(name: "Test Mac Relay", type: relayType, domain: "example.com."), over: .wifi).isAllowed)
        check("cellular denied even to the relay", !g.check(.hostPort(host: "192.168.1.20", port: 7788), over: .cellular).isAllowed)
        check("unknown interface denied", !g.check(.hostPort(host: "192.168.1.20", port: 7788), over: .unknown).isAllowed)
        check("same host, wrong port denied", !g.check(.hostPort(host: "192.168.1.20", port: 80), over: .wifi).isAllowed)
        check("other LAN host denied", !g.check(.hostPort(host: "192.168.1.21", port: 7788), over: .wifi).isAllowed)
        let pubPin = AdminNetworkGuard(pinned: AdminPinnedRelay(relayId: "r", keyFingerprint: "f", serviceName: nil, host: "8.8.8.8", port: 443))
        check("public IP denied even if pinned", !pubPin.check(.hostPort(host: "8.8.8.8", port: 443), over: .wifi).isAllowed)
        check("https URL denied", !g.check(.url(URL(string: "https://example.com/update")!), over: .wifi).isAllowed)
        check("websocket URL denied", !g.check(.url(URL(string: "ws://192.168.1.20:7788")!), over: .wifi).isAllowed)
        check("loopback denied by default", !g.check(.hostPort(host: "127.0.0.1", port: 7788), over: .loopback).isAllowed)
        for s in ["weatherkit", "mapkit", "shazamkit", "sign-in-with-apple", "geocoder", "CloudKit"] {
            check("\(s) always denied", !g.check(.appleService(s), over: .wifi).isAllowed)
        }

        // Ry: no exceptions, sync goes via the Mac, no listening, no outbound links
        check("cloudkit denied (sync goes through the Mac)", !g.check(.appleService("cloudkit"), over: .wifi).isAllowed)
        check("outbound https link denied", !g.check(.outboundLink(URL(string: "https://example.com")!), over: .wifi).isAllowed)
        check("outbound app link denied", !g.check(.outboundLink(URL(string: "x-apple-reminderkit://")!), over: .wifi).isAllowed)
        check("listening for nearby sync denied", !g.checkListen(serviceType: "_inlysync._tcp").isAllowed)
        check("listening for the relay type denied too", !g.checkListen(serviceType: relayType).isAllowed)
        check("other iPhone's nearby sync advert denied", !g.check(.bonjour(name: "Other iPhone", type: "_inlysync._tcp", domain: "local."), over: .wifi).isAllowed)
        check("other iPad by address denied", !g.check(.hostPort(host: "192.168.1.30", port: 52000), over: .wifi).isAllowed)
        check("pinned Mac on the sync port denied (sync rides the relay link)", !g.check(.hostPort(host: "192.168.1.20", port: 52000), over: .wifi).isAllowed)

        // pairing
        let unpaired = AdminNetworkGuard(pinned: nil)
        check("unpaired: relay advert denied outside pairing", !unpaired.check(.bonjour(name: "Any Mac", type: relayType, domain: "local."), over: .wifi).isAllowed)
        let pairing = AdminNetworkGuard(pinned: nil, pairingWindowOpen: true)
        check("pairing window: local relay advert allowed", pairing.check(.bonjour(name: "Any Mac", type: relayType, domain: "local."), over: .wifi).isAllowed)
        check("pairing window: public host still denied", !pairing.check(.hostPort(host: "1.2.3.4", port: 7788), over: .wifi).isAllowed)
        check("pairing window: cellular still denied", !pairing.check(.bonjour(name: "Any Mac", type: relayType, domain: "local."), over: .cellular).isAllowed)

        // handshake confirmation
        check("handshake with pinned id + key passes", g.confirmHandshake(relayId: "relay-TEST", keyFingerprint: "AB12-CD34"))
        check("handshake with other key fails", !g.confirmHandshake(relayId: "relay-TEST", keyFingerprint: "AB12-CD35"))
        check("handshake with other relay id fails", !g.confirmHandshake(relayId: "relay-OTHER", keyFingerprint: "AB12-CD34"))

        // address helpers
        check("private ranges are local", ["10.0.0.5", "172.16.0.1", "172.31.255.1", "192.168.0.2", "169.254.3.4", "fe80::1%en0", "fd12::3", "macbook.local."]
            .allSatisfy { AdminNetworkGuard.isLocalHost(AdminNetworkGuard.normalise($0)) })
        check("public / odd hosts are not local", ["172.32.0.1", "8.8.8.8", "2001:db8::1", "example.com", ".local", "192.168.1", "999.1.1.1"]
            .allSatisfy { !AdminNetworkGuard.isLocalHost(AdminNetworkGuard.normalise($0)) })

        // DEBUG simulator hook
        let sim = AdminNetworkGuard(pinned: AdminPinnedRelay(relayId: "r", keyFingerprint: "f", serviceName: nil, host: "127.0.0.1", port: 7788),
                                    allowLoopbackRelay: true)
        check("simulator loopback allowed only with the flag", sim.check(.hostPort(host: "127.0.0.1", port: 7788), over: .loopback).isAllowed)

        print("passed \(passed) failed \(failed)")
        exit(failed == 0 ? 0 : 1)
    }
}
