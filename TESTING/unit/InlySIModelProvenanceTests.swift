// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Match, mismatch, and a missing file. No adapter is applied.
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
        let file = dir.appendingPathComponent("adapters.safetensors")
        let body = Data(repeating: 0x61, count: 32)
        try? body.write(to: file)
        let digest = SHA256.hash(data: body).map { String(format: "%02x", $0) }.joined()

        InlySIModelProvenance.resetForTests()
        let matched = await InlySIModelProvenance.consider(adapter: file, expectedSHA256: digest, chunkBytes: 4)
        check("match records base and verified-not-applied", matched == InlySIModelProvenance.Loaded.base(.verifiedNotApplied(adapterSHA256: digest)))
        check("match marks the base hash expected", InlySIModelProvenance.loaded?.baseSHA256 == "expected" && InlySIModelProvenance.loaded?.model == "base")
        try? FileManager.default.removeItem(at: file)
        let cached = await InlySIModelProvenance.consider(adapter: file, expectedSHA256: digest, chunkBytes: 4)
        check("match is cached for the launch", cached == InlySIModelProvenance.Loaded.base(.verifiedNotApplied(adapterSHA256: digest)))

        InlySIModelProvenance.resetForTests()
        try? body.write(to: file)
        let wrong = await InlySIModelProvenance.consider(adapter: file, expectedSHA256: String(repeating: "ab", count: 32), chunkBytes: 4)
        check("mismatch stays on base", wrong == InlySIModelProvenance.Loaded.base(.mismatch))
        check("mismatch records the same fact", InlySIModelProvenance.loaded == wrong && wrong.baseSHA256 == "expected")

        InlySIModelProvenance.resetForTests()
        let missing = await InlySIModelProvenance.consider(adapter: dir.appendingPathComponent("missing"))
        check("missing stays on base", missing == InlySIModelProvenance.Loaded.base(.missing))
        check("missing records the reason", InlySIModelProvenance.loaded == missing && missing.baseSHA256 == "expected")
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
