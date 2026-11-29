// Routing, readiness, and a hash that does not match the pin.
// Run: TESTING/unit/run-chat-routing-tests.sh
import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

@main
@MainActor
struct InlyChatRoutingTests {
    static var failures = 0

    static func check(_ name: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") {
        print((ok ? "PASS " : "FAIL ") + name + (ok ? "" : "  " + detail()))
        if !ok { failures += 1 }
    }

    static func main() async {
        let basicCopy = "Inly SI runs entirely on your iPhone using Inly’s own built-in replies. Inly is building its own model."
        check("empty pin stays on basic", InlyChatRouting.route(loadedAndVerified: false) == .basic)
        check("verified pin uses the runtime", InlyChatRouting.route(loadedAndVerified: true) == .runtime)
        check("unloaded readiness is basic", InlyChatRouting.readiness(loadedAndVerified: false, testModel: false) == .basic)
        check("unloaded test flag is still basic", InlyChatRouting.readiness(loadedAndVerified: false, testModel: true) == .basic)
        check("loaded readiness is the model", InlyChatRouting.readiness(loadedAndVerified: true, testModel: false) == .modelLoaded)
        check("smoke readiness is the test model", InlyChatRouting.readiness(loadedAndVerified: true, testModel: true) == .testModel)
        check("basic label", InlyChatRouting.settingsLabel(loadedAndVerified: false, testModel: false) == "Basic")
        check("loaded label", InlyChatRouting.settingsLabel(loadedAndVerified: true, testModel: false) == "Inly SI")
        check("smoke label", InlyChatRouting.settingsLabel(loadedAndVerified: true, testModel: true) == "Test model")
        check("smoke label is not the trained name", !InlyChatRouting.settingsLabel(loadedAndVerified: true, testModel: true).contains("Zoey"))
        check("basic copy is unchanged", InlyChatRouting.profileLine(loadedAndVerified: false, testModel: false, basic: basicCopy) == basicCopy)
        check("basic copy stays when the smoke flag is off", InlyChatRouting.profileLine(loadedAndVerified: false, testModel: true, basic: basicCopy) == basicCopy)
        let loadedLine = InlyChatRouting.profileLine(loadedAndVerified: true, testModel: false, basic: basicCopy)
        check("loaded copy does not claim built-in replies", loadedLine != basicCopy && loadedLine.contains("Inly SI model"))
        let smokeLine = InlyChatRouting.profileLine(loadedAndVerified: true, testModel: true, basic: basicCopy)
        check("smoke copy names a test model", smokeLine.contains("Test model") && !smokeLine.contains("Zoey"))
        let shown = InlyChatRouting.present("nonsense output", testModel: true)
        check("smoke output is labeled", shown == "Test model: nonsense output")
        check("smoke output is not named Zoey", !shown.contains("Zoey"))
        check("a real reply is not relabeled", InlyChatRouting.present("hello", testModel: false) == "hello")
        check("smoke bundle waits for an empty pin", InlyChatRouting.usesSmokeBundle(pinIsEmpty: true, testRequested: true))
        check("a set pin ignores the smoke bundle", !InlyChatRouting.usesSmokeBundle(pinIsEmpty: false, testRequested: true))
        check("no smoke request stays on the pin", !InlyChatRouting.usesSmokeBundle(pinIsEmpty: true, testRequested: false))
        check("compiled pin is empty", InlySIModelPin.bundleSHA256.isEmpty)

        let vectors = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("inly-si-runtime/vectors")
        for name in ["fp32", "int8", "int4"] {
            let bundle = vectors.appendingPathComponent("InlySIModel-toy-\(name).bundle")
            let line = (try? String(contentsOf: vectors.appendingPathComponent("expected_log_line.toy-\(name).txt"), encoding: .utf8)) ?? ""
            let expected = line.trimmingCharacters(in: .whitespacesAndNewlines)
            let sha = String(expected.split(separator: "=").last ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let verdict = InlyBundleCheck.verify(bundle: bundle, expectedSHA256: sha)
            check("\(name) log is model and sha", verdict.logLine == expected && isModelLog(verdict.logLine), verdict.logLine)
            let wrong = InlyBundleCheck.verify(bundle: bundle, expectedSHA256: String(repeating: "ab", count: 32))
            check("\(name) mismatched pin is refused", wrong == .refused(.checksumMismatch) && wrong.logLine == "model=basic reason=checksum-mismatch")
        }

        let source = vectors.appendingPathComponent("InlySIModel-toy-int4.bundle")
        let copy = FileManager.default.temporaryDirectory.appendingPathComponent("inly-route-flip-\(UUID().uuidString)")
        do {
            try FileManager.default.copyItem(at: source, to: copy)
            let weights = copy.appendingPathComponent("model.safetensors")
            var bytes = try Data(contentsOf: weights)
            bytes[bytes.count / 2] ^= 0xFF
            try bytes.write(to: weights)
            let line = try String(contentsOf: vectors.appendingPathComponent("expected_log_line.toy-int4.txt"), encoding: .utf8)
            let sha = String(line.split(separator: "=").last ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let verdict = InlyBundleCheck.verify(bundle: copy, expectedSHA256: sha)
            check("flipped byte is refused", verdict == .refused(.checksumMismatch))
        } catch {
            check("flipped byte is refused", false, "\(error)")
        }
        try? FileManager.default.removeItem(at: copy)

        var config = (try? JSONSerialization.jsonObject(with: Data(contentsOf: source.appendingPathComponent("config.json")))) as? [String: Any] ?? [:]
        config["quant"] = ["scheme": "other", "group_size": 64, "bits": 4]
        check("wrong quant scheme is refused", rejects(config))
        config = (try? JSONSerialization.jsonObject(with: Data(contentsOf: source.appendingPathComponent("config.json")))) as? [String: Any] ?? [:]
        config["pad_token_id"] = 7
        check("wrong pad id is refused", rejects(config))
        config["pad_token_id"] = 0
        config["model_id"] = "Zoey"
        check("a Zoey model id is refused", rejects(config))

        let words = try? Data(contentsOf: vectors.appendingPathComponent("toy_tokenizer.json"))
        if var raw = words, let text = String(data: raw, encoding: .utf8) {
            let changed = text.replacingOccurrences(of: "\"bos\": 1", with: "\"bos\": 9")
            raw = Data(changed.utf8)
            check("a moved bos id is refused", (try? InlyTokenizer(json: raw)) == nil)
        } else {
            check("a moved bos id is refused", false, "no tokenizer")
        }
        if let words, let tokenizer = try? InlyTokenizer(json: words),
           let vector = try? JSONSerialization.jsonObject(with: Data(contentsOf: vectors.appendingPathComponent("tokenizer_vectors.json"))) as? [String: Any] {
            let encodes = vector["encode"] as? [[String: Any]] ?? []
            var encodeOK = !encodes.isEmpty
            for item in encodes {
                let text = item["text"] as? String ?? ""
                let ids = (item["ids"] as? [Any])?.compactMap { ($0 as? NSNumber)?.intValue ?? ($0 as? Int) } ?? []
                if tokenizer.encode(text) != ids { encodeOK = false }
            }
            check("tokenizer ids are unchanged", encodeOK)
            let chats = vector["chat"] as? [[String: Any]] ?? []
            var chatOK = !chats.isEmpty
            for chat in chats {
                let system = chat["system"] as? String
                let messages = (chat["messages"] as? [[Any]] ?? []).map { ($0[0] as? String ?? "", $0[1] as? String ?? "") }
                let ids = (chat["ids"] as? [Any])?.compactMap { ($0 as? NSNumber)?.intValue ?? ($0 as? Int) } ?? []
                if tokenizer.renderChat(messages: messages, system: system) != ids { chatOK = false }
            }
            check("chat template ids are unchanged", chatOK)
            check("template ids stay fixed", tokenizer.bos == 1 && tokenizer.eos == 2 && tokenizer.pad == 0 && tokenizer.endOfTurn == 6)
        } else {
            check("tokenizer ids are unchanged", false, "load")
        }

        let bundle = vectors.appendingPathComponent("InlySIModel-toy-int4.bundle")
        let line = (try? String(contentsOf: vectors.appendingPathComponent("expected_log_line.toy-int4.txt"), encoding: .utf8)) ?? ""
        let expected = line.trimmingCharacters(in: .whitespacesAndNewlines)
        let sha = String(expected.split(separator: "=").last ?? "").trimmingCharacters(in: .whitespacesAndNewlines)

        InlySIModelGate.resetForTests()
        InlySIModelGate.start(pin: "", bundle: bundle)
        let empty = InlySIModelGate.snapshot()
        check("gate empty pin does not load", empty.loaded == false && empty.loads == 0 && InlySIModelGate.companion() == nil)
        check("gate empty pin routes basic", InlyChatRouting.route(loadedAndVerified: empty.loaded) == .basic)
        check("gate empty pin label", InlyChatRouting.settingsLabel(loadedAndVerified: empty.loaded, testModel: empty.testModel) == "Basic")
        check("gate empty pin reason", empty.logLine == "model=basic reason=missing-hash")

        InlySIModelGate.resetForTests()
        InlySIModelGate.start(pin: String(repeating: "ab", count: 32), bundle: bundle)
        let mismatch = await settled()
        check("gate sha mismatch does not load", mismatch.loaded == false && mismatch.loads == 0 && InlySIModelGate.companion() == nil, "\(mismatch)")
        check("gate sha mismatch routes basic", InlyChatRouting.route(loadedAndVerified: mismatch.loaded) == .basic)
        check("gate sha mismatch readiness", InlyChatRouting.readiness(loadedAndVerified: mismatch.loaded, testModel: mismatch.testModel) == .basic)
        check("gate sha mismatch log", mismatch.logLine == "model=basic reason=checksum-mismatch", mismatch.logLine)

        InlySIModelGate.resetForTests()
        InlySIModelGate.start(pin: sha, bundle: bundle)
        let loaded = await settled()
        check("gate matching pin loads", loaded.loaded && loaded.loads == 1 && InlySIModelGate.companion() != nil, "\(loaded)")
        check("gate matching pin is not the smoke model", loaded.testModel == false)
        check("gate matching pin routes to the runtime", InlyChatRouting.route(loadedAndVerified: loaded.loaded) == .runtime)
        check("gate matching pin readiness", InlyChatRouting.readiness(loadedAndVerified: loaded.loaded, testModel: loaded.testModel) == .modelLoaded)
        check("gate matching pin label", InlyChatRouting.settingsLabel(loadedAndVerified: loaded.loaded, testModel: loaded.testModel) == "Inly SI")
        check("gate matching pin log has no prompt", loaded.logLine == expected && isModelLog(loaded.logLine), loaded.logLine)

        InlySIModelGate.resetForTests()
        InlySIModelGate.start(pin: sha, bundle: bundle, testModel: true)
        let smoke = await settled()
        check("smoke bundle loads", smoke.loaded && smoke.testModel, "\(smoke)")
        check("smoke bundle label", InlyChatRouting.settingsLabel(loadedAndVerified: smoke.loaded, testModel: smoke.testModel) == "Test model")
        check("smoke bundle log is still only the hash", smoke.logLine == expected && !smoke.logLine.contains("Zoey") && !smoke.logLine.lowercased().contains("prompt"), smoke.logLine)
        let labeled = InlyChatRouting.present("blah blah", testModel: smoke.testModel)
        check("smoke reply is labeled and not Zoey", labeled == "Test model: blah blah" && !labeled.contains("Zoey"))

        setenv("INLY_SI_TEST_BUNDLE", bundle.path, 1)
        setenv("INLY_SI_TEST_SHA256", String(repeating: "cd", count: 32), 1)
        check("debug loader sees the request", InlySITestBundle.request()?.url.path == bundle.path)
        InlySIModelGate.resetForTests()
        InlySIModelGate.startOnce()
        let refusedSmoke = await settled()
        check("debug loader refuses a bad hash", refusedSmoke.loaded == false && refusedSmoke.logLine == "model=basic reason=checksum-mismatch", refusedSmoke.logLine)
        check("debug loader bad hash stays basic", InlyChatRouting.settingsLabel(loadedAndVerified: refusedSmoke.loaded, testModel: refusedSmoke.testModel) == "Basic")

        setenv("INLY_SI_TEST_SHA256", sha, 1)
        InlySIModelGate.resetForTests()
        InlySIModelGate.startOnce()
        let debugSmoke = await settled()
        check("debug loader accepts the pinned hash", debugSmoke.loaded && debugSmoke.testModel && debugSmoke.logLine == expected, debugSmoke.logLine)
        check("debug loader label", InlyChatRouting.settingsLabel(loadedAndVerified: debugSmoke.loaded, testModel: debugSmoke.testModel) == "Test model")
        unsetenv("INLY_SI_TEST_BUNDLE")
        unsetenv("INLY_SI_TEST_SHA256")
        check("debug loader is off without a path", InlySITestBundle.request() == nil)

        print(failures == 0 ? "ALL PASS" : "\(failures) FAILED")
        exit(failures == 0 ? 0 : 1)
    }

    static func isModelLog(_ line: String) -> Bool {
        let pattern = #"^model=inly-scratch-[A-Za-z0-9.-]+ sha=[0-9a-f]{64}$"#
        return line.range(of: pattern, options: .regularExpression) != nil
    }

    static func rejects(_ json: [String: Any]) -> Bool {
        guard let data = try? JSONSerialization.data(withJSONObject: json) else { return false }
        return (try? InlyModel.parseConfig(data)) == nil
    }

    static func settled() async -> InlySIModelGateSnapshot {
        let deadline = Date().addingTimeInterval(20)
        var snap = InlySIModelGate.snapshot()
        while snap.checks == 0 && Date() < deadline {
            try? await Task.sleep(for: .milliseconds(20))
            snap = InlySIModelGate.snapshot()
        }
        return snap
    }
}
