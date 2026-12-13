// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
//
// Public Inly Hub: exposes the offline file tools (InlyHubFileTools) through CompanionToolHost.
// Read-only and local: tools only read files the user imported, so no confirmation is needed.
// The result JSON is untrusted file content and must never trigger actions. Not built into InlyAdmin.

#if !INLY_ADMIN
import Foundation

extension CompanionToolHost {
    /// True when `name` is one of inly_file_skim / inly_file_search / inly_file_zoom.
    func isFileTool(_ name: String) -> Bool { InlyHubFileTools.toolNames.contains(name) }

    /// Runs a file tool off the main thread under the phone_3b budget; the JSON goes back as `message`.
    func runFileTool(name: String, argumentsJSON: String) async -> ToolHostResult {
        guard isFileTool(name) else {
            return ToolHostResult(outcome: .denied, message: String(localized: "That action is not available."))
        }
        let json = await InlyHubFileTools.run(name: name, argumentsJSON: argumentsJSON)
        let failed = JSONValue.parse(json)?["error"] != nil
        return ToolHostResult(outcome: failed ? .unavailable : .ran, message: json)
    }
}
#endif
