// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Decides whether a patch may even be tried. A change can never edit its own checks.
// Paths are compared the way macOS names files (see PathPolicy): case-folded, NFKC, ASCII only.
// Only plain unified-diff lines are accepted, so patch(1) can't be steered by "Index:", context or normal diffs.

import Foundation

struct PatchGuard {
    struct Verdict {
        var ok: Bool; var files: [String]; var reason: String?
        /// Shared files whose added lines mention INLY_ADMIN (or add compile flags): needs a second confirm on the Mac.
        var adminCode: [String] = []
    }

    /// Paths no patch may touch (relative to ios/). Compared folded: "inlyadmin/" and "INLYADMIN/" are locked too.
    static let locked = ["InlyAdmin/", "Tools/"]
    /// Bloodbook renderer: allowed only when the request names it.
    static let renderer = ["InlyHub/Hub/BloodbookMetal.swift", "InlyHub/Hub/BloodbookShaders.metal.txt",
                           "InlyHub/Hub/BloodbookView.swift", "Hub/BBSI/"]

    static func requestNamesRenderer(_ text: String) -> Bool {
        let l = text.lowercased()
        return (l.contains("bloodbook") || l.contains("bbsi")) && ["render", "shader", "metal"].contains { l.contains($0) }
    }

    static func isLocked(_ path: String) -> String? { locked.first { PathPolicy.isUnder(path, $0) } }
    static func isRenderer(_ path: String) -> Bool { renderer.contains { PathPolicy.isUnder(path, $0) } }

    /// An added line that would compile admin-only code into a shared file, or change compile conditions.
    static func smugglesAdminCode(_ line: String) -> Bool {
        let f = PathPolicy.fold(line).replacingOccurrences(of: " ", with: "")
        return f.contains("inly_admin") || f.contains("swift_active_compilation_conditions") || f.contains("other_swift_flags")
            || f.contains("gcc_preprocessor_definitions")
    }

    static func check(_ patch: String, request: ChangeRequest) -> Verdict {
        var files: [String] = []
        var folded: [String: String] = [:]   // fold(path) -> path, to catch two spellings of one file
        var adminCode: [String] = []
        func bad(_ r: String) -> Verdict { Verdict(ok: false, files: files, reason: r) }
        if patch.utf8.count > 2_000_000 { return bad("patch is too large") }
        if patch.contains("GIT binary patch") || patch.contains("Binary files ") { return bad("binary patches are not allowed") }
        var sawHunk = false
        var oldLeft = 0, newLeft = 0
        var current: String?        // file the current hunks belong to
        var pendingOld: String?     // path from the last "--- " header, waiting for its "+++ "
        for raw in patch.components(separatedBy: "\n") {
            let line = raw.hasSuffix("\r") ? String(raw.dropLast()) : raw
            // Inside a hunk: count lines off the @@ header so content lines are never read as headers.
            if oldLeft > 0 || newLeft > 0 {
                if line.hasPrefix("\\") { continue }
                switch line.first {
                case " ": oldLeft -= 1; newLeft -= 1
                case "-": oldLeft -= 1
                case "+":
                    newLeft -= 1
                    if let c = current, PathPolicy.isUnder(c, "InlyAdmin/") == false, smugglesAdminCode(String(line.dropFirst())),
                       !adminCode.contains(c) { adminCode.append(c) }
                case nil: oldLeft -= 1; newLeft -= 1  // blank context line
                default: return bad("malformed hunk")
                }
                if oldLeft < 0 || newLeft < 0 { return bad("malformed hunk counts") }
                continue
            }
            for p in ["rename from", "rename to", "copy from", "copy to", "deleted file mode", "old mode", "new mode",
                      "similarity index"] where line.hasPrefix(p) {
                return bad("'\(p)' is not allowed (no deletes, renames or mode changes)")
            }
            if line.hasPrefix("new file mode") {
                if !line.hasSuffix("100644") { return bad("only regular files may be added") }
                continue
            }
            if line.hasPrefix("@@") {
                guard current != nil, pendingOld == nil, let counts = Self.hunkCounts(line) else { return bad("malformed hunk header") }
                sawHunk = true
                (oldLeft, newLeft) = counts
                continue
            }
            // Outside a hunk only plain unified-diff header lines are allowed. Anything else could be read by
            // patch(1) as another format ("Index:", "*** " context diffs, "1c1" normal diffs) naming other files.
            if line.isEmpty || line.hasPrefix("index ") { continue }
            if line.hasPrefix("diff --git ") {
                // Must be exactly "diff --git a/P b/P" with a safe, unlocked P.
                let rest = String(line.dropFirst(11))
                guard rest.count >= 7, (rest.count - 5) % 2 == 0 else { return bad("malformed diff --git header") }
                let p = String(rest.dropFirst(2).prefix((rest.count - 5) / 2))
                guard rest == "a/\(p) b/\(p)" else { return bad("diff --git header names two different files") }
                if let why = PathPolicy.problem(p) { return bad("unsafe path: \(p) (\(why))") }
                if let l = isLocked(p) { return bad("\(l) is locked (\(p))") }
                continue
            }
            guard line.hasPrefix("--- ") || line.hasPrefix("+++ ") else {
                return bad("unexpected line outside a hunk (only unified diffs are accepted): \(line.prefix(60))")
            }
            var path = String(line.dropFirst(4))
            if let tab = path.firstIndex(of: "\t") { path = String(path[..<tab]) }
            if line.hasPrefix("--- ") {
                if pendingOld != nil { return bad("'---' header without '+++'") }
                if path == "/dev/null" { pendingOld = path; continue }
                guard path.hasPrefix("a/") else { return bad("paths must use a/ and b/ prefixes: \(path)") }
                pendingOld = String(path.dropFirst(2))
                if let p = PathPolicy.problem(pendingOld!) { return bad("unsafe path: \(pendingOld!) (\(p))") }
                continue
            }
            // "+++ "
            guard let old = pendingOld else { return bad("'+++' header without '---'") }
            pendingOld = nil
            if path == "/dev/null" { return bad("file deletions are not allowed") }
            guard path.hasPrefix("b/") else { return bad("paths must use a/ and b/ prefixes: \(path)") }
            path = String(path.dropFirst(2))
            if let p = PathPolicy.problem(path) { return bad("unsafe path: \(path) (\(p))") }
            if old != "/dev/null" && old != path { return bad("'---' and '+++' name different files (\(old) vs \(path))") }
            if path.contains("~") { return bad("unsafe path: \(path)") }
            if let l = isLocked(path) { return bad("\(l) is locked: changes can't modify InlyAdmin, the relay, the verify gate or the evals (\(path))") }
            if isRenderer(path) && !requestNamesRenderer(request.text) {
                return bad("the Bloodbook renderer is locked unless the request names it (\(path))")
            }
            let key = PathPolicy.fold(path)
            if let other = folded[key], other != path { return bad("ambiguous: \(other) and \(path) are the same file on macOS") }
            folded[key] = path
            current = path
            if !files.contains(path) { files.append(path) }
        }
        if pendingOld != nil { return bad("'---' header without '+++'") }
        if files.isEmpty || !sawHunk { return bad("no file changes found in the patch") }
        return Verdict(ok: true, files: files, reason: nil, adminCode: adminCode)
    }

    /// "@@ -a,b +c,d @@" -> (b, d); a missing count means 1.
    static func hunkCounts(_ h: String) -> (Int, Int)? {
        let parts = h.split(separator: " ")
        guard parts.count >= 3, parts[1].hasPrefix("-"), parts[2].hasPrefix("+") else { return nil }
        func count(_ s: Substring) -> Int? {
            let r = s.dropFirst().split(separator: ",", omittingEmptySubsequences: false)
            guard let first = r.first, Int(first) != nil else { return nil }
            return r.count > 1 ? Int(r[1]) : 1
        }
        guard let a = count(parts[1]), let b = count(parts[2]) else { return nil }
        return (a, b)
    }
}
