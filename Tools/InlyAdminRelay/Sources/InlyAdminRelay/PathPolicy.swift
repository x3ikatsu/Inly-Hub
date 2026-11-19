// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Path checks that match how macOS actually names files. APFS/HFS+ volumes are case-insensitive and
// normalization-insensitive by default, so "inlyadmin/", "INLYADMIN/" and "InlyAdmin/" are the same folder.
// An exact string compare is not a security check here (CERT/CC, Nov 2026: ß/ss, case and NFC/NFD tricks).
// Rules: only plain ASCII names, compare with full Unicode case folding after NFKC, resolve the real on-disk
// path (realpath) and refuse symlinks, '..', and any path whose on-disk spelling differs from the patch.

import Foundation

enum PathPolicy {
    /// Full fold used for every security comparison: NFKC (fullwidth -> ASCII, NFD -> NFC), Unicode case fold
    /// (ß, ẞ -> ss; I -> i), then NFC again.
    static func fold(_ s: String) -> String {
        s.precomposedStringWithCompatibilityMapping
            .folding(options: [.caseInsensitive], locale: nil)
            .precomposedStringWithCompatibilityMapping
    }

    /// True when `path` is `root` or inside it, compared folded and on component boundaries.
    /// `root` may end in "/" (a folder) or not (one file).
    static func isUnder(_ path: String, _ root: String) -> Bool {
        let p = fold(path), r = fold(root)
        if r.hasSuffix("/") { return p == String(r.dropLast()) || p.hasPrefix(r) }
        return p == r
    }

    static let allowed = Set("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._-+@ ")

    /// Why a patch-relative path is unsafe or ambiguous, or nil when it's fine.
    static func problem(_ path: String) -> String? {
        if path.isEmpty { return "empty path" }
        if path.unicodeScalars.contains(where: { !$0.isASCII }) {
            return "non-ASCII characters are not allowed in paths (ambiguous on macOS: case, ß/ss, NFC/NFD, fullwidth)"
        }
        if !path.allSatisfy({ $0 == "/" || allowed.contains($0) }) { return "path has characters that aren't allowed" }
        if path.hasPrefix("/") { return "absolute paths are not allowed" }
        let parts = path.split(separator: "/", omittingEmptySubsequences: false)
        for c in parts {
            if c.isEmpty { return "empty path component" }
            if c == "." || c == ".." { return "'.' and '..' are not allowed" }
            if c.hasPrefix(".") { return "hidden paths are not allowed" }
            if c.hasPrefix(" ") || c.hasSuffix(" ") || c.hasSuffix(".") { return "names can't start or end with a space or end with a dot" }
        }
        return nil
    }

    /// realpath(3): resolves symlinks and returns the on-disk spelling (case) of an existing path.
    static func realPath(_ p: String) -> String? {
        var buf = [CChar](repeating: 0, count: Int(PATH_MAX) + 1)
        guard let r = realpath(p, &buf) else { return nil }
        return String(cString: r)
    }

    /// Resolves `rel` under `root` on disk. Fails if any existing component is a symlink, if the on-disk spelling
    /// differs from `rel` (e.g. the patch says "inlyadmin" and the folder is "InlyAdmin"), or if it leaves `root`.
    /// Returns the canonical relative path (exactly as on disk for the parts that exist).
    static func resolve(_ rel: String, under root: URL) -> Result<String, PathError> {
        if let p = problem(rel) { return .failure(.init(p)) }
        guard let realRoot = realPath(root.path) else { return .failure(.init("project root is missing")) }
        var cur = realRoot
        var canonical: [String] = []
        for comp in rel.split(separator: "/").map(String.init) {
            let next = cur + "/" + comp
            var st = stat()
            if lstat(next, &st) != 0 {
                // Doesn't exist yet (a new file or folder): nothing on disk can alias it, but check that no
                // sibling folds to the same name with a different spelling.
                if let siblings = try? FileManager.default.contentsOfDirectory(atPath: cur),
                   siblings.contains(where: { fold($0) == fold(comp) && $0 != comp }) {
                    return .failure(.init("\(rel) differs only by case/normalization from an existing name"))
                }
                canonical.append(comp); cur = next; continue
            }
            if (st.st_mode & S_IFMT) == S_IFLNK { return .failure(.init("\(rel) goes through a symlink")) }
            guard let rp = realPath(next) else { return .failure(.init("can't resolve \(rel)")) }
            let onDisk = (rp as NSString).lastPathComponent
            // canonicalPathKey agrees with realpath on APFS; use it as a second opinion when available.
            let canon = (try? URL(fileURLWithPath: next).resourceValues(forKeys: [.canonicalPathKey]))?.canonicalPath
            if onDisk != comp || (canon.map { ($0 as NSString).lastPathComponent != comp } ?? false) {
                return .failure(.init("\(rel): on disk the name is spelled '\(onDisk)', not '\(comp)'"))
            }
            guard rp.hasPrefix(realRoot + "/") else { return .failure(.init("\(rel) escapes the project")) }
            canonical.append(onDisk); cur = rp
        }
        return .success(canonical.joined(separator: "/"))
    }

    struct PathError: Error, CustomStringConvertible {
        var description: String
        init(_ s: String) { description = s }
    }
}
