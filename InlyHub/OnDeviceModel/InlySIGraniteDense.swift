// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Public Hub only. Decides whether v2r2 may be applied. A miss stays on base Granite with no message in the app.

import Foundation

#if !INLY_ADMIN
nonisolated enum InlySIGraniteDense {
    /// `lora/adapters.safetensors` beside the base weights. Nil means do not apply it.
    static func adapterToApply(in modelDirectory: URL, expectedSHA256: String = InlySIModelProvenance.v2r2SHA256) async -> URL? {
        let url = modelDirectory.appendingPathComponent("lora/adapters.safetensors")
        let decision = await InlySIModelProvenance.consider(adapter: url, expectedSHA256: expectedSHA256)
        if case .v2r2 = decision { return url }
        return nil
    }
}
#endif
