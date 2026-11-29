// Hub gate: an empty pin falls back immediately. A matching pin loads once, off the main thread.
// Run: TESTING/unit/run-model-gate-tests.sh
import Foundation

@MainActor
@main
struct InlySIModelGateTests {
    static var failures = 0

    static func check(_ name: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") {
        print((ok ? "PASS " : "FAIL ") + name + (ok ? "" : "  " + detail()))
        if !ok { failures += 1 }
    }

    static func main() async {
        let vectors = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("inly-si-runtime/vectors")
        let bundle = vectors.appendingPathComponent("InlySIModel-toy-int4.bundle")
        let line = (try? String(contentsOf: vectors.appendingPathComponent("expected_log_line.toy-int4.txt"), encoding: .utf8)) ?? ""
        let sha = String(line.split(separator: "=").last ?? "").trimmingCharacters(in: .whitespacesAndNewlines)

        InlySIModelGate.resetForTests()
        let started = ContinuousClock.now
        InlySIModelGate.start(pin: "", bundle: bundle)
        let empty = InlySIModelGate.snapshot()
        let elapsed = ContinuousClock.now - started
        let fallback = InlySIModelGate.companion()
        check("empty pin falls back immediately", fallback == nil && empty.loaded == false && empty.loads == 0, "\(empty)")
        check("empty pin does not wait", elapsed < .milliseconds(100), "\(elapsed)")
        check("empty pin is a missing hash", empty.logLine == "model=basic reason=missing-hash" && empty.checks == 1, empty.logLine)

        InlySIModelGate.resetForTests()
        InlySIModelGate.start(pin: sha, bundle: bundle)
        InlySIModelGate.start(pin: sha, bundle: bundle)
        let deadline = Date().addingTimeInterval(15)
        var loaded = InlySIModelGate.snapshot()
        while loaded.checks == 0 && Date() < deadline {
            try? await Task.sleep(for: .milliseconds(20))
            loaded = InlySIModelGate.snapshot()
        }
        check("matching pin loads once", loaded.loads == 1 && loaded.checks == 1, "\(loaded)")
        check("matching pin loads off the main thread", loaded.offMainThread, "\(loaded)")
        check("matching pin log line", loaded.logLine == line.trimmingCharacters(in: .whitespacesAndNewlines), loaded.logLine)
        let companion = InlySIModelGate.companion()
        check("matching pin keeps the loaded model", companion != nil)
        InlySIModelGate.start(pin: sha, bundle: bundle)
        try? await Task.sleep(for: .milliseconds(200))
        let again = InlySIModelGate.snapshot()
        check("a second start does not load again", again.checks == 1 && again.loads == 1, "\(again)")

        print(failures == 0 ? "ALL PASS" : "\(failures) FAILED")
        exit(failures == 0 ? 0 : 1)
    }
}
