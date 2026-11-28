// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Match, mismatch, and a missing LoRA file. The loaded value is what this launch actually used.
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
        check("match applies the adapter", matched == file)
        check("match records v2r2", InlySIModelProvenance.loaded == .v2r2(adapterSHA256: digest))
        try? FileManager.default.removeItem(at: file)
        let cached = await InlySIModelProvenance.consider(adapter: file, expectedSHA256: digest, chunkBytes: 4)
        check("match is cached for the launch", cached == .v2r2(adapterSHA256: digest))

        InlySIModelProvenance.resetForTests()
        try? body.write(to: file)
        let wrong = await InlySIModelProvenance.consider(adapter: file, expectedSHA256: String(repeating: "ab", count: 32), chunkBytes: 4)
        check("mismatch stays on base", wrong == .base(reason: .mismatch, baseSHA256Prefix: InlySIModelProvenance.baseSHA256Prefix))
        check("mismatch does not record v2r2", InlySIModelProvenance.loaded == wrong)
        let notApplied = await InlySIGraniteDense.adapterToApply(in: dir, expectedSHA256: String(repeating: "ab", count: 32))
        check("mismatch does not apply", notApplied == nil)

        InlySIModelProvenance.resetForTests()
        let gone = dir.appendingPathComponent("missing-model")
        let missing = await InlySIGraniteDense.adapterToApply(in: gone)
        check("missing file stays on base", missing == nil)
        check("missing records the reason", InlySIModelProvenance.loaded == .base(reason: .missing, baseSHA256Prefix: InlySIModelProvenance.baseSHA256Prefix))

        try? FileManager.default.removeItem(at: dir)
        if failed == 0 { print("ALL PASS") } else { print("FAILED \(failed)"); exit(1) }
    }
}
