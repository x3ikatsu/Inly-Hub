// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
//
// Public Inly Hub glue for InlyLocalFileSlicer: offline "skim cheap, zoom selectively" file tools
// (inly_file_skim / inly_file_search / inly_file_zoom) under the phone_3b budget (2,400 chars).
// The index cache lives in a COMSEC-hardened folder (no backup, complete file protection) and is
// scrubbed with InlyComsecFiles.secureDelete. Nothing here talks to a network. Not built into InlyAdmin.

#if !INLY_ADMIN
import Foundation

nonisolated enum InlyHubFileTools {
    /// Tool names exactly as Inly SI Mind uses them.
    static let toolNames = InlyFileSliceWire.toolNames
    static let profile: InlyFileSliceProfile = .phone3b

    /// One-line hint for the on-device model's tool prompt.
    static let promptHint = "For an attached file: call inly_file_skim first, then inly_file_search, then inly_file_zoom with a hit's selector. Cite citation (file_id, sha256, range). Results always fit 2400 characters."

    /// Tool schemas (same contract as Mind's `python3 -m inly_si_mind.file_slicing schema`), compact.
    static let schemaJSON = """
    [{"name":"inly_file_skim","description":"Skim cheap: tiny overview of a local file (type, size, pages/sheets/lines/duration, table of contents or time buckets). Call first.","input_schema":{"type":"object","properties":{"file":{"type":"string"},"profile":{"type":"string","enum":["mind_10gb","phone_3b"]},"max_chars":{"type":"integer","minimum":768,"maximum":50000}},"required":["file"],"additionalProperties":false}},\
    {"name":"inly_file_search","description":"Keyword search over the local index; each hit has a zoom selector and a snippet.","input_schema":{"type":"object","properties":{"file":{"type":"string"},"query":{"type":"string","minLength":1,"maxLength":500},"top_k":{"type":"integer","minimum":1,"maximum":20},"profile":{"type":"string","enum":["mind_10gb","phone_3b"]},"max_chars":{"type":"integer","minimum":768,"maximum":50000}},"required":["file","query"],"additionalProperties":false}},\
    {"name":"inly_file_zoom","description":"Return only the requested slice with exact citation. PDF {pages:[start,end]}; table {sheet,row_start,row_end,columns?}; text {line_start,line_end}; transcript/media {start_sec,end_sec}.","input_schema":{"type":"object","properties":{"file":{"type":"string"},"selector":{"type":"object"},"profile":{"type":"string","enum":["mind_10gb","phone_3b"]},"max_chars":{"type":"integer","minimum":768,"maximum":50000}},"required":["file","selector"],"additionalProperties":false}}]
    """

    /// Application Support/InlySICore — base for the cache and the imported files.
    static func baseDirectory(_ fm: FileManager = .default) -> URL {
        let support = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? fm.temporaryDirectory
        return support.appendingPathComponent("InlySICore", isDirectory: true)
    }

    /// The SHA-256 keyed index cache (hardened: excluded from backup, complete protection).
    static func cacheDirectory(_ fm: FileManager = .default) -> URL {
        baseDirectory(fm).appendingPathComponent("FileSliceCache", isDirectory: true)
    }

    /// Files the user imported for Inly SI to read (the only allowed root besides the share-sheet inbox).
    static func filesDirectory(_ fm: FileManager = .default) -> URL {
        baseDirectory(fm).appendingPathComponent("Files", isDirectory: true)
    }

    static func inboxDirectory(_ fm: FileManager = .default) -> URL? {
        fm.urls(for: .documentDirectory, in: .userDomainMask).first?.appendingPathComponent("Inbox", isDirectory: true)
    }

    /// Allowed roots: hardened Files folder, plus Documents/Inbox only if it exists.
    static func allowedRoots(_ fm: FileManager = .default) -> [URL] {
        var roots = [filesDirectory(fm)]
        if let inbox = inboxDirectory(fm) {
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: inbox.path, isDirectory: &isDir), isDir.boolValue { roots.append(inbox) }
        }
        return roots
    }

    /// Builds a slicer with COMSEC-hardened folders. Never pass nil roots in the app.
    static func makeSlicer(_ fm: FileManager = .default) throws -> InlyLocalFileSlicer {
        InlyComsecFiles.harden(cacheDirectory(fm), fm: fm)
        InlyComsecFiles.harden(filesDirectory(fm), fm: fm)
        return try InlyLocalFileSlicer(cacheDirectory: cacheDirectory(fm), allowedRoots: allowedRoots(fm), defaultProfile: profile)
    }

    /// Copies a user-picked file into the hardened Files folder (complete protection) and returns its new URL.
    static func importFile(from source: URL, fm: FileManager = .default) throws -> URL {
        let dir = filesDirectory(fm)
        InlyComsecFiles.harden(dir, fm: fm)
        let scoped = source.startAccessingSecurityScopedResource()
        defer { if scoped { source.stopAccessingSecurityScopedResource() } }
        let safeName = source.lastPathComponent.replacingOccurrences(of: "/", with: "_")
        var dest = dir.appendingPathComponent(safeName)
        if fm.fileExists(atPath: dest.path) {
            dest = dir.appendingPathComponent(String(UUID().uuidString.prefix(8)) + "-" + safeName)
        }
        let data = try Data(contentsOf: source)
        #if os(iOS)
        try data.write(to: dest, options: [.atomic, .completeFileProtection])
        #else
        try data.write(to: dest, options: [.atomic])
        #endif
        return dest
    }

    /// Runs one tool call off the main thread. Always returns a compact JSON string (errors included).
    static func run(name: String, argumentsJSON: String) async -> String {
        await Task.detached(priority: .userInitiated) {
            runSync(name: name, argumentsJSON: argumentsJSON)
        }.value
    }

    static func runSync(name: String, argumentsJSON: String, fm: FileManager = .default) -> String {
        do {
            let slicer = try makeSlicer(fm)
            // Default the budget to phone_3b when the model does not say.
            var args = JSONValue.parse(argumentsJSON) ?? .null
            if case .object(var fields) = args, !fields.contains(where: { $0.key == "profile" }) {
                fields.append(JSONField(key: "profile", value: .string(profile.rawValue)))
                args = .object(fields)
            }
            return slicer.callTool(name: name, arguments: args).compact
        } catch let e as InlyFileSliceError {
            return JSONValue.obj(["tool": .string(name), "error": .string(e.message), "code": .string(e.code.rawValue)]).compact
        } catch {
            return JSONValue.obj(["tool": .string(name), "error": .string("file tools unavailable"), "code": .string("tool_unavailable")]).compact
        }
    }

    /// COMSEC zeroization hook: scrubs every cached index (overwrite, truncate, unlink). Imported files stay.
    @discardableResult
    static func purgeCache(_ fm: FileManager = .default) -> Int {
        InlyComsecFiles.purge(cacheDirectory(fm), fm: fm)
    }

    /// Deletes every imported file and the index cache. True only when no regular file remains.
    @discardableResult
    static func forgetAll(_ fm: FileManager = .default) -> Bool {
        var dirs = [cacheDirectory(fm), filesDirectory(fm)]
        if let inbox = inboxDirectory(fm) { dirs.append(inbox) }
        if let docs = fm.urls(for: .documentDirectory, in: .userDomainMask).first { dirs.append(docs) }
        var ok = true
        for dir in dirs {
            guard fm.fileExists(atPath: dir.path) else { continue }
            guard let files = fm.enumerator(at: dir, includingPropertiesForKeys: [.isRegularFileKey]) else {
                ok = false
                continue
            }
            for case let url as URL in files {
                let isFile = (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) ?? false
                if isFile, !InlyComsecFiles.secureDelete(url, fm: fm) { ok = false }
            }
            if regularFilesRemain(dir, fm) { ok = false }
        }
        return ok
    }

    private static func regularFilesRemain(_ dir: URL, _ fm: FileManager) -> Bool {
        guard let files = fm.enumerator(at: dir, includingPropertiesForKeys: [.isRegularFileKey]) else { return true }
        for case let url as URL in files {
            if (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true { return true }
        }
        return false
    }

    /// Removes an imported file and its cached index (secure delete).
    @discardableResult
    static func forget(fileAt url: URL, fm: FileManager = .default) -> Bool {
        if let sha = try? InlySHA256.hex(ofFile: url) {
            let cached = cacheDirectory(fm).appendingPathComponent("f_\(sha.prefix(24)).json")
            InlyComsecFiles.secureDelete(cached, fm: fm)
        }
        return InlyComsecFiles.secureDelete(url, fm: fm)
    }
}
#endif
