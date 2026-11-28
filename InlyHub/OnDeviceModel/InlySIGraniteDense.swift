// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Public Hub only. Checks the v2r2 file. This build does not apply it. No message in the app.

import Foundation

#if !INLY_ADMIN
struct VerifiedAdapter: Sendable {
    var sha256: String
    /// The bytes that were hashed. An apply must use these and must not open the path again.
    var bytes: Data
}

nonisolated enum InlySIGraniteDense {
    /// Checks `lora/adapters.safetensors` and records the result.
    /// Always nil in this build: LoRA is not applied.
    /// TODO: If an adapter is ever applied, return `VerifiedAdapter` from the same read that produced the digest. Do not return a URL or reopen the file by path.
    static func adapterToApply(in modelDirectory: URL, expectedSHA256: String = InlySIModelProvenance.v2r2SHA256) async -> VerifiedAdapter? {
        let url = modelDirectory.appendingPathComponent("lora/adapters.safetensors")
        _ = await InlySIModelProvenance.consider(adapter: url, expectedSHA256: expectedSHA256)
        return nil
    }
}
#endif
