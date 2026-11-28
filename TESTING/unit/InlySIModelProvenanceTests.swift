// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Match, mismatch, and a missing LoRA file. The loaded value is base weights plus the adapter state.
import CryptoKit
import Foundation

@main
struct InlySIModelProvenanceTests {
    static func main() async {
        var failed = 0
        func check(_ name: String, _ ok: Bool) {
            if ok { print("PASS \(name)") } else { failed += 1; print("FAIL \(name)") }
        }

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("inly-lora-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let lora = dir.appendingPathComponent("lora", isDirectory: true)
        try? FileManager.default.createDirectory(at: lora, withIntermediateDirectories: true)
        let file = lora.appendingPathComponent("adapters.safetensors")
        let body = Data(repeating: 0x61, count: 32)
        try? body.write(to: file)
        let digest = SHA256.hash(data: body).map { String(format: "%02x", $0) }.joined()
        InlySIModelProvenance.resetForTests()
        let matched = await InlySIGraniteDense.adapterToApply(in: dir, expectedSHA256: digest)
        check("match does not apply the adapter", matched == nil)
        check("match records base and verified-not-applied", InlySIModelProvenance.loaded == InlySIModelProvenance.Loaded.base(.verifiedNotApplied(adapterSHA256: digest)))
        check("match marks the base hash expected", InlySIModelProvenance.loaded?.baseSHA256 == "expected" && InlySIModelProvenance.loaded?.model == "base")
        try? FileManager.default.removeItem(at: file)
        let cached = await InlySIModelProvenance.consider(adapter: file, expectedSHA256: digest, chunkBytes: 4)
        check("match is cached for the launch", cached == InlySIModelProvenance.Loaded.base(.verifiedNotApplied(adapterSHA256: digest)))

        InlySIModelProvenance.resetForTests()
        try? body.write(to: file)
        let wrong = await InlySIModelProvenance.consider(adapter: file, expectedSHA256: String(repeating: "ab", count: 32), chunkBytes: 4)
        check("mismatch stays on base", wrong == InlySIModelProvenance.Loaded.base(.mismatch))
        check("mismatch records the same fact", InlySIModelProvenance.loaded == wrong && wrong.baseSHA256 == "expected")
        let notApplied = await InlySIGraniteDense.adapterToApply(in: dir, expectedSHA256: String(repeating: "ab", count: 32))
        check("mismatch does not apply", notApplied == nil)

        InlySIModelProvenance.resetForTests()
        let gone = dir.appendingPathComponent("missing-model")
        let missing = await InlySIGraniteDense.adapterToApply(in: gone)
        check("missing file stays on base", missing == nil)
        check("missing records the reason", InlySIModelProvenance.loaded == InlySIModelProvenance.Loaded.base(.missing) && InlySIModelProvenance.loaded?.baseSHA256 == "expected")
        check("simulator skips before other reasons", InlySIModelProvenance.loadSkipReason(simulator: true, bundled: false, lowPower: true, memoryTight: true) == "simulator")
        check("missing bundle is not-bundled", InlySIModelProvenance.loadSkipReason(simulator: false, bundled: false, lowPower: false, memoryTight: false) == "not-bundled")
        check("low power is named", InlySIModelProvenance.loadSkipReason(simulator: false, bundled: true, lowPower: true, memoryTight: true) == "low-power")
        check("tight memory is named", InlySIModelProvenance.loadSkipReason(simulator: false, bundled: true, lowPower: false, memoryTight: true) == "memory")
        check("a device that can load has no skip reason", InlySIModelProvenance.loadSkipReason(simulator: false, bundled: true, lowPower: false, memoryTight: false) == nil)
        check("known base digest is recorded but not hashed here", InlySIModelProvenance.knownBaseSHA256.count == 64)

        try? FileManager.default.removeItem(at: dir)
        if failed == 0 { print("ALL PASS") } else { print("FAILED \(failed)"); exit(1) }
    }
}
