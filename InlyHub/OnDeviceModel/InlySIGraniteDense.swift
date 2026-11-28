// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Public Hub only. Checks the v2r2 file. This build does not apply it. No message in the app.

import Foundation

#if !INLY_ADMIN
nonisolated enum InlySIGraniteDense {
    /// Checks `lora/adapters.safetensors` and records the result. Always nil: LoRA is not applied.
    static func adapterToApply(in modelDirectory: URL, expectedSHA256: String = InlySIModelProvenance.v2r2SHA256) async -> URL? {
        let url = modelDirectory.appendingPathComponent("lora/adapters.safetensors")
        _ = await InlySIModelProvenance.consider(adapter: url, expectedSHA256: expectedSHA256)
        return nil
    }
}
#endif
