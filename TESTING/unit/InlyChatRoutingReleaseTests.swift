// Release compile of the router. The smoke-model sentences are not in this build.
import Foundation

@main
struct InlyChatRoutingReleaseTests {
    static func main() {
        var failures = 0
        func check(_ name: String, _ ok: Bool) {
            print((ok ? "PASS " : "FAIL ") + name)
            if !ok { failures += 1 }
        }
        let label = InlyChatRouting.settingsLabel(loadedAndVerified: true, testModel: true)
        let line = InlyChatRouting.profileLine(loadedAndVerified: true, testModel: true, basic: "basic copy")
        let shown = InlyChatRouting.present("hello", testModel: true)
        check("release label", label == "Inly SI")
        check("release profile", line == "Inly SI model, on this iPhone.")
        check("release reply is unchanged", shown == "hello")
        print(failures == 0 ? "ALL PASS" : "\(failures) FAILED")
        exit(failures == 0 ? 0 : 1)
    }
}
