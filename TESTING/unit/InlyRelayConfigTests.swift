// GB-48: the privacy relay's config rules, on the Mac (no simulator): 6 h rotation on Admin's schedule, Inly-only
// relays, decoding, and the no-config = direct default.
#if INLY_XCTEST_HOST
@testable import InlyHub
#endif
import Foundation

@MainActor
enum InlyRelayConfigChecks {
    static var failures = 0
    static func check(_ name: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") {
        print((ok ? "PASS " : "FAIL ") + name + (ok ? "" : "  " + detail())); if !ok { failures += 1 }
    }
    static func run() -> Int {
        failures = 0
        let exits = [InlyRelayConfig.Exit(host: "a.relay.mind.inly", port: 1080),
                     InlyRelayConfig.Exit(host: "b.relay.mind.inly", port: 1080),
                     InlyRelayConfig.Exit(host: "c.relay.mind.inly", port: 8443, kind: .httpConnect, tls: true)]
        let cfg = InlyRelayConfig(exits: exits, epoch: 0, inlyRelayDomains: ["relay.mind.inly"])
        check("default rotation is 6 hours", cfg.rotationSeconds == 21_600)
        let t0 = Date(timeIntervalSince1970: 0)
        check("slot 0 -> exit 0", cfg.exit(at: t0)?.index == 0)
        check("5h59m later still exit 0", cfg.exit(at: t0.addingTimeInterval(21_599))?.index == 0)
        check("6 h later -> exit 1", cfg.exit(at: t0.addingTimeInterval(21_600))?.index == 1)
        check("18 h later wraps -> exit 0", cfg.exit(at: t0.addingTimeInterval(3 * 21_600))?.index == 0)
        check("before the epoch still a valid exit", (cfg.exit(at: t0.addingTimeInterval(-1))?.index ?? -1) == 2)
        var changes = 0; var last = -1
        for h in 0..<48 { let i = cfg.exit(at: t0.addingTimeInterval(Double(h) * 3600))!.index; if i != last { changes += 1; last = i } }
        check("exactly 8 exit changes in 48 h (only the schedule moves it)", changes == 8, "\(changes)")
        check("no exits = no relay (direct)", InlyRelayConfig().exit(at: .now) == nil)
        check("Inly relay host accepted", cfg.isInlyRelay("a.relay.mind.inly"))
        check("apex domain accepted", cfg.isInlyRelay("relay.mind.inly"))
        check("look-alike rejected", !cfg.isInlyRelay("evilrelay.mind.inly"))
        check("other host rejected", !cfg.isInlyRelay("proxy.example.com"))
        check("suffix trick rejected", !cfg.isInlyRelay("relay.mind.inly.example.com"))
        check("empty domains = nothing is an Inly relay", !InlyRelayConfig(exits: exits).isInlyRelay("a.relay.mind.inly"))
        let json = #"{"version":2,"exits":[{"host":"a.relay.mind.inly","port":1080,"kind":"socks5"}],"rotationSeconds":21600,"inlyRelayDomains":["relay.mind.inly"]}"#
        let decoded = try? JSONDecoder().decode(InlyRelayConfig.self, from: Data(json.utf8))
        check("decodes Admin's JSON", decoded?.exits.count == 1 && decoded?.version == 2 && decoded?.exits[0].kind == .socks5)
        let tiny = InlyRelayConfig(exits: exits, rotationSeconds: 1, epoch: 0, inlyRelayDomains: ["relay.mind.inly"])
        check("rotation can't be set below 60 s", tiny.exit(at: t0.addingTimeInterval(59))?.index == 0)
        print(failures == 0 ? "ALL PASS" : "\(failures) FAILED")
        return failures
    }
}

#if !INLY_XCTEST_HOST
@MainActor
@main
struct InlyRelayConfigTests {
    static func main() {
        let failures = InlyRelayConfigChecks.run()
        exit(failures == 0 ? 0 : 1)
    }
}
#endif
