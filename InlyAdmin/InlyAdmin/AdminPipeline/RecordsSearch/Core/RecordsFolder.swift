// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// The records folder on this device: where records live, how they are protected, and how they are read.
// Records are stored with file protection and excluded from backup. Nothing here touches the network.

#if !INLY_ADMIN
#error("InlyAdmin/ code is admin-only: it must be built by the InlyAdmin target with INLY_ADMIN defined.")
#endif

import Foundation

public enum RecordsFolder {
    /// Application Support/InlyRecords, on this device only.
    public static func defaultURL() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("InlyRecords", isDirectory: true)
    }

    /// Creates the folder if needed, then applies protection and the backup exclusion.
    @discardableResult
    public static func prepare(at url: URL) throws -> URL {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        try protect(url)
        return url
    }

    /// File protection (iPhone/iPad: readable only while unlocked) and excluded from every backup.
    /// On a Mac the folder sits under the user's FileVault-encrypted volume.
    public static func protect(_ url: URL) throws {
        var u = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try u.setResourceValues(values)
        #if os(iOS)
        try FileManager.default.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: url.path)
        #endif
    }

    /// Writes one record as a text file (header lines, blank line, body). Secrets are masked before they reach disk.
    public static func save(_ record: Record, in folder: URL) throws {
        try prepare(at: folder)
        let r = record.masked
        let day = ISO8601DateFormatter().string(from: r.date).prefix(10)
        let text = "type: \(r.kind.rawValue)\ndate: \(day)\ntitle: \(r.title)\n\n\(r.body)\n"
        let file = folder.appendingPathComponent(safeName(r.id) + ".txt")
        #if os(iOS)
        try text.data(using: .utf8)?.write(to: file, options: [.atomic, .completeFileProtection])
        #else
        try text.data(using: .utf8)?.write(to: file, options: [.atomic])
        #endif
        try protect(file)
    }

    private static func safeName(_ s: String) -> String {
        String(s.map { ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") ? $0 : "-" })
    }

    /// Reads every .txt, .md and .eml file in the folder into records. Skips files over 2 MB. Text is masked as it is read.
    public static func load(from folder: URL) -> [Record] {
        let fm = FileManager.default
        guard let walker = fm.enumerator(at: folder, includingPropertiesForKeys: [.isRegularFileKey, .contentModificationDateKey, .fileSizeKey]) else { return [] }
        var out: [Record] = []
        for case let url as URL in walker {
            guard ["txt", "md", "eml"].contains(url.pathExtension.lowercased()) else { continue }
            let vals = try? url.resourceValues(forKeys: [.isRegularFileKey, .contentModificationDateKey, .fileSizeKey])
            guard vals?.isRegularFile == true, (vals?.fileSize ?? 0) <= 2_000_000 else { continue }
            guard let text = try? String(contentsOf: url, encoding: .utf8) else { continue }
            let rel = url.path.hasPrefix(folder.path) ? String(url.path.dropFirst(folder.path.count)).trimmingCharacters(in: CharacterSet(charactersIn: "/")) : url.lastPathComponent
            out.append(parse(text, id: rel, fallbackTitle: url.deletingPathExtension().lastPathComponent, fallbackDate: vals?.contentModificationDate ?? Date(), fallbackKind: kind(forExtension: url.pathExtension)).masked)
        }
        return out.sorted { $0.id < $1.id }
    }

    private static func kind(forExtension ext: String) -> RecordKind { ext.lowercased() == "eml" ? .email : .note }

    /// Optional header ("type:", "date:", "title:") then a blank line, then the body.
    public static func parse(_ text: String, id: String, fallbackTitle: String, fallbackDate: Date, fallbackKind: RecordKind) -> Record {
        var kind = fallbackKind
        var date = fallbackDate
        var dayOnly = false
        var title = fallbackTitle
        var bodyStart = 0
        let lines = text.components(separatedBy: "\n")
        var sawHeader = false
        for (i, line) in lines.enumerated() {
            let t = line.trimmingCharacters(in: .whitespaces)
            if t.isEmpty { if sawHeader { bodyStart = i + 1 }; break }
            guard let colon = t.firstIndex(of: ":") else { break }
            let key = t[t.startIndex..<colon].lowercased()
            let value = t[t.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            switch key {
            case "type": if let k = RecordKind(rawValue: value.lowercased()) { kind = k; sawHeader = true }
            case "date": if let d = RecordDate.day(value) { date = d; dayOnly = true; sawHeader = true }
            case "title": if !value.isEmpty { title = value; sawHeader = true }
            default: break
            }
            if !sawHeader { break }
        }
        let body = sawHeader ? lines[bodyStart...].joined(separator: "\n") : text
        return Record(id: id, kind: kind, date: date, dayOnly: dayOnly, title: title, body: body)
    }
}
