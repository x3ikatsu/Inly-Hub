// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Locates InlySIModel.bundle in the app resources. The weights are not in the repo.
// If the bundle is missing, callers fall back to rule-based Basic.

import Foundation

nonisolated enum InlySIModelBundle {
    static var url: URL? {
        Bundle.main.url(forResource: "InlySIModel", withExtension: "bundle")
    }

    /// A short type name from config.json, or nil when the bundle is not in this build.
    static var modelType: String? {
        guard let url,
              let data = try? Data(contentsOf: url.appendingPathComponent("config.json")),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        if let type = json["model_type"] as? String, !type.isEmpty { return type }
        return (json["architectures"] as? [String])?.first
    }
}
