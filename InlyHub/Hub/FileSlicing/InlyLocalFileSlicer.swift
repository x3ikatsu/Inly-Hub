//
//  InlyLocalFileSlicer.swift
//  Inly Hub — offline "Index Once -> Skim Cheap -> Zoom Selectively" file slicing.
//
//  Owner: Rylan O'Neal Smith / Inly. Public Inly Hub only (never InlyAdmin).
//
//  Zero third-party dependencies: Foundation, CryptoKit (SHA-256 cache keys),
//  PDFKit (PDF pages), AVFoundation (audio/video duration, tracks, chapters),
//  and pure Swift CSV/TSV/Markdown/text/code/SRT/VTT parsing.
//  No network calls. Same JSON wire contract as Inly SI Mind's Python
//  `inly_si_mind/file_slicing` (inly-file-slice/v1):
//  tools `inly_file_skim`, `inly_file_search`, `inly_file_zoom`,
//  budgets `phone_3b` = 2400 chars and `mind_10gb` = 6000 chars, where the
//  budget is the Unicode-scalar length of the compact JSON result.
//
//  Public Inly Hub only: the whole file is compiled out of InlyAdmin (INLY_ADMIN),
//  which shares the InlyHub folder. Types are `nonisolated` because InlyHub builds
//  with SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor and the slicer runs off the main thread.
//

#if !INLY_ADMIN

import Foundation
#if canImport(CryptoKit)
import CryptoKit
#endif
#if canImport(PDFKit)
import PDFKit
#endif
#if canImport(AVFoundation)
import AVFoundation
#endif
#if canImport(CoreMedia)
import CoreMedia
#endif

// MARK: - Wire constants

nonisolated public enum InlyFileSliceWire {
    public static let version = "inly-file-slice/v1"
    public static let toolNames = ["inly_file_skim", "inly_file_search", "inly_file_zoom"]
    public static let minMaxChars = 768
    public static let hardMaxChars = 50_000
    public static let maxTopK = 20
    public static let indexVersion = 1
}

nonisolated public enum InlyFileSliceProfile: String, CaseIterable, Sendable {
    case phone3b = "phone_3b"
    case mind10gb = "mind_10gb"

    public var maxChars: Int { self == .phone3b ? 2400 : 6000 }
    public var topK: Int { self == .phone3b ? 5 : 8 }
}

nonisolated public struct InlyFileSliceError: Error, Equatable, CustomStringConvertible, Sendable {
    public enum Code: String, Sendable {
        case pathRejected = "path_rejected"
        case fileTooLarge = "file_too_large"
        case unsupportedFile = "unsupported_file"
        case invalidSelector = "invalid_selector"
        case unknownFile = "unknown_file"
        case staleIndex = "stale_index"
        case toolUnavailable = "tool_unavailable"
        case budget = "budget"
        case invalidArguments = "invalid_arguments"
        case unknownTool = "unknown_tool"
    }
    public let code: Code
    public let message: String
    public init(_ code: Code, _ message: String) { self.code = code; self.message = message }
    public var description: String { "\(code.rawValue): \(message)" }
}

// MARK: - Ordered JSON value (deterministic, Python-compatible compact encoding)

nonisolated public struct JSONField: Sendable, Equatable {
    public var key: String
    public var value: JSONValue
}

nonisolated public indirect enum JSONValue: Sendable, Equatable {
    case null
    case bool(Bool)
    case int(Int)
    case double(Double)
    case string(String)
    case array([JSONValue])
    case object([JSONField])

    public static func obj(_ pairs: KeyValuePairs<String, JSONValue>) -> JSONValue {
        .object(pairs.map { JSONField(key: $0.key, value: $0.value) })
    }

    public subscript(key: String) -> JSONValue? {
        if case .object(let fields) = self { return fields.first(where: { $0.key == key })?.value }
        return nil
    }

    public var intValue: Int? {
        switch self {
        case .int(let i): return i
        case .double(let d) where d == d.rounded() && abs(d) < 1e15: return Int(d)
        default: return nil
        }
    }
    public var doubleValue: Double? {
        switch self {
        case .int(let i): return Double(i)
        case .double(let d): return d
        default: return nil
        }
    }
    public var stringValue: String? { if case .string(let s) = self { return s }; return nil }
    public var boolValue: Bool? { if case .bool(let b) = self { return b }; return nil }
    public var arrayValue: [JSONValue]? { if case .array(let a) = self { return a }; return nil }
    public var fields: [JSONField]? { if case .object(let f) = self { return f }; return nil }

    func setting(_ key: String, _ value: JSONValue) -> JSONValue {
        guard case .object(var f) = self else { return self }
        if let i = f.firstIndex(where: { $0.key == key }) { f[i].value = value } else { f.append(JSONField(key: key, value: value)) }
        return .object(f)
    }

    func removing(_ keys: Set<String>) -> JSONValue {
        guard case .object(let f) = self else { return self }
        return .object(f.filter { !keys.contains($0.key) })
    }

    /// Compact encoding equivalent to Python `json.dumps(ensure_ascii=False, separators=(",", ":"))`.
    public var compact: String {
        var out = ""
        encode(into: &out)
        return out
    }

    /// Budget length: Unicode scalars, which matches Python `len(str)`.
    public var budgetLength: Int { compact.unicodeScalars.count }

    private func encode(into out: inout String) {
        switch self {
        case .null: out += "null"
        case .bool(let b): out += b ? "true" : "false"
        case .int(let i): out += String(i)
        case .double(let d):
            if !d.isFinite { out += "null" } else if d == d.rounded() && abs(d) < 1e16 { out += String(format: "%.1f", d) } else { out += "\(d)" }
        case .string(let s): JSONValue.encodeString(s, into: &out)
        case .array(let a):
            out += "["
            for (i, v) in a.enumerated() { if i > 0 { out += "," }; v.encode(into: &out) }
            out += "]"
        case .object(let f):
            out += "{"
            for (i, field) in f.enumerated() {
                if i > 0 { out += "," }
                JSONValue.encodeString(field.key, into: &out)
                out += ":"
                field.value.encode(into: &out)
            }
            out += "}"
        }
    }

    static func encodeString(_ s: String, into out: inout String) {
        out += "\""
        for scalar in s.unicodeScalars {
            switch scalar {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            case "\u{08}": out += "\\b"
            case "\u{0C}": out += "\\f"
            default:
                if scalar.value < 0x20 {
                    out += String(format: "\\u%04x", scalar.value)
                } else {
                    out.unicodeScalars.append(scalar)
                }
            }
        }
        out += "\""
    }

    /// Convert JSONSerialization output (cache reads, tool arguments) into JSONValue. Keys sorted for determinism.
    public init(any: Any?) {
        switch any {
        case nil, is NSNull: self = .null
        case let s as String: self = .string(s)
        case let n as NSNumber:
            let objc = String(cString: n.objCType)
            if isBoolNumber(n) { self = .bool(n.boolValue) }
            else if objc == "d" || objc == "f" { self = .double(n.doubleValue) }
            else { self = .int(n.intValue) }
        case let a as [Any]: self = .array(a.map { JSONValue(any: $0) })
        case let d as [String: Any]:
            self = .object(d.keys.sorted().map { JSONField(key: $0, value: JSONValue(any: d[$0])) })
        default: self = .null
        }
    }

    public var anyValue: Any {
        switch self {
        case .null: return NSNull()
        case .bool(let b): return b
        case .int(let i): return i
        case .double(let d): return d
        case .string(let s): return s
        case .array(let a): return a.map { $0.anyValue }
        case .object(let f):
            var d: [String: Any] = [:]
            for field in f { d[field.key] = field.value.anyValue }
            return d
        }
    }
}

/// True when an NSNumber holds a Bool (CFBoolean on Apple, __NSCFBoolean in swift-corelibs-foundation).
nonisolated private func isBoolNumber(_ n: NSNumber) -> Bool {
    #if canImport(Darwin)
    return CFGetTypeID(n) == CFBooleanGetTypeID()
    #else
    return String(describing: type(of: n)) == "__NSCFBoolean"
    #endif
}

// MARK: - Ordered JSON parser (keeps key order, so cached toc/stats round-trip exactly)

nonisolated extension JSONValue {
    public static func parse(_ text: String) -> JSONValue? {
        var p = OrderedJSONParser(Array(text.unicodeScalars))
        guard let v = p.value() else { return nil }
        p.skipWS()
        return p.i == p.s.count ? v : nil
    }
}

nonisolated private struct OrderedJSONParser {
    let s: [Unicode.Scalar]
    var i = 0
    init(_ s: [Unicode.Scalar]) { self.s = s }

    mutating func skipWS() { while i < s.count, [" ", "\n", "\r", "\t"].contains(s[i]) { i += 1 } }

    mutating func value() -> JSONValue? {
        skipWS()
        guard i < s.count else { return nil }
        switch s[i] {
        case "{":
            i += 1
            var fields: [JSONField] = []
            skipWS()
            if i < s.count, s[i] == "}" { i += 1; return .object(fields) }
            while true {
                skipWS()
                guard let k = string() else { return nil }
                skipWS()
                guard i < s.count, s[i] == ":" else { return nil }
                i += 1
                guard let v = value() else { return nil }
                fields.append(JSONField(key: k, value: v))
                skipWS()
                guard i < s.count else { return nil }
                if s[i] == "," { i += 1; continue }
                if s[i] == "}" { i += 1; return .object(fields) }
                return nil
            }
        case "[":
            i += 1
            var items: [JSONValue] = []
            skipWS()
            if i < s.count, s[i] == "]" { i += 1; return .array(items) }
            while true {
                guard let v = value() else { return nil }
                items.append(v)
                skipWS()
                guard i < s.count else { return nil }
                if s[i] == "," { i += 1; continue }
                if s[i] == "]" { i += 1; return .array(items) }
                return nil
            }
        case "\"":
            return string().map { .string($0) }
        case "t": return literal("true", .bool(true))
        case "f": return literal("false", .bool(false))
        case "n": return literal("null", .null)
        default: return number()
        }
    }

    mutating func literal(_ word: String, _ v: JSONValue) -> JSONValue? {
        let w = Array(word.unicodeScalars)
        guard i + w.count <= s.count, Array(s[i ..< i + w.count]) == w else { return nil }
        i += w.count
        return v
    }

    mutating func number() -> JSONValue? {
        let start = i
        var isDouble = false
        while i < s.count, "+-0123456789.eE".unicodeScalars.contains(s[i]) {
            if [".", "e", "E"].contains(s[i]) { isDouble = true }
            i += 1
        }
        let text = String(String.UnicodeScalarView(s[start ..< i]))
        if !isDouble, let n = Int(text) { return .int(n) }
        return Double(text).map { .double($0) }
    }

    mutating func string() -> String? {
        guard i < s.count, s[i] == "\"" else { return nil }
        i += 1
        var out = String.UnicodeScalarView()
        while i < s.count {
            let c = s[i]
            i += 1
            if c == "\"" { return String(out) }
            if c == "\\" {
                guard i < s.count else { return nil }
                let e = s[i]
                i += 1
                switch e {
                case "n": out.append("\n")
                case "r": out.append("\r")
                case "t": out.append("\t")
                case "b": out.append("\u{08}")
                case "f": out.append("\u{0C}")
                case "u":
                    guard i + 4 <= s.count, var code = UInt32(String(String.UnicodeScalarView(s[i ..< i + 4])), radix: 16) else { return nil }
                    i += 4
                    if (0xD800 ..< 0xDC00).contains(code), i + 6 <= s.count, s[i] == "\\", s[i + 1] == "u",
                       let low = UInt32(String(String.UnicodeScalarView(s[i + 2 ..< i + 6])), radix: 16), (0xDC00 ..< 0xE000).contains(low) {
                        code = 0x10000 + ((code - 0xD800) << 10) + (low - 0xDC00)
                        i += 6
                    }
                    out.append(Unicode.Scalar(code) ?? "\u{FFFD}")
                default: out.append(e)
                }
            } else {
                out.append(c)
            }
        }
        return nil
    }
}

// MARK: - SHA-256

nonisolated public enum InlySHA256 {
    public static func hex(of data: Data) -> String {
        #if canImport(CryptoKit)
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        #else
        return PureSHA256.hash(data).map { String(format: "%02x", $0) }.joined()
        #endif
    }

    public static func hex(ofFile url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        #if canImport(CryptoKit)
        var hasher = SHA256()
        while true {
            let chunk = handle.readData(ofLength: 1 << 20)
            if chunk.isEmpty { break }
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
        #else
        var hasher = PureSHA256()
        while true {
            let chunk = handle.readData(ofLength: 1 << 20)
            if chunk.isEmpty { break }
            hasher.update(chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
        #endif
    }
}

#if !canImport(CryptoKit)
/// Pure-Swift SHA-256 used only where CryptoKit is missing (Linux test harness).
nonisolated struct PureSHA256 {
    private static let k: [UInt32] = [
        0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
        0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
        0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
        0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
        0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
        0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
        0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
        0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
    ]
    private var h: [UInt32] = [0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19]
    private var buffer: [UInt8] = []
    private var length: UInt64 = 0

    static func hash(_ data: Data) -> [UInt8] { var s = PureSHA256(); s.update(data); return s.finalize() }

    mutating func update(_ data: Data) {
        length += UInt64(data.count)
        buffer.append(contentsOf: data)
        var offset = 0
        while buffer.count - offset >= 64 {
            process(buffer[offset ..< offset + 64])
            offset += 64
        }
        buffer.removeFirst(offset)
    }

    mutating func finalize() -> [UInt8] {
        let bitLen = length &* 8
        var pad: [UInt8] = [0x80]
        while (buffer.count + pad.count) % 64 != 56 { pad.append(0) }
        for i in (0 ..< 8).reversed() { pad.append(UInt8((bitLen >> (UInt64(i) * 8)) & 0xff)) }
        buffer.append(contentsOf: pad)
        var offset = 0
        while offset < buffer.count { process(buffer[offset ..< offset + 64]); offset += 64 }
        buffer = []
        return h.flatMap { v in (0 ..< 4).reversed().map { UInt8((v >> (UInt32($0) * 8)) & 0xff) } }
    }

    private mutating func process(_ chunk: ArraySlice<UInt8>) {
        var w = [UInt32](repeating: 0, count: 64)
        let base = chunk.startIndex
        for i in 0 ..< 16 {
            w[i] = UInt32(chunk[base + 4 * i]) << 24 | UInt32(chunk[base + 4 * i + 1]) << 16
                | UInt32(chunk[base + 4 * i + 2]) << 8 | UInt32(chunk[base + 4 * i + 3])
        }
        func rotr(_ x: UInt32, _ n: UInt32) -> UInt32 { (x >> n) | (x << (32 - n)) }
        for i in 16 ..< 64 {
            let s0 = rotr(w[i - 15], 7) ^ rotr(w[i - 15], 18) ^ (w[i - 15] >> 3)
            let s1 = rotr(w[i - 2], 17) ^ rotr(w[i - 2], 19) ^ (w[i - 2] >> 10)
            w[i] = w[i - 16] &+ s0 &+ w[i - 7] &+ s1
        }
        var a = h[0], b = h[1], c = h[2], d = h[3], e = h[4], f = h[5], g = h[6], hh = h[7]
        for i in 0 ..< 64 {
            let s1 = rotr(e, 6) ^ rotr(e, 11) ^ rotr(e, 25)
            let ch = (e & f) ^ (~e & g)
            let t1 = hh &+ s1 &+ ch &+ PureSHA256.k[i] &+ w[i]
            let s0 = rotr(a, 2) ^ rotr(a, 13) ^ rotr(a, 22)
            let maj = (a & b) ^ (a & c) ^ (b & c)
            let t2 = s0 &+ maj
            hh = g; g = f; f = e; e = d &+ t1; d = c; c = b; b = a; a = t1 &+ t2
        }
        h[0] = h[0] &+ a; h[1] = h[1] &+ b; h[2] = h[2] &+ c; h[3] = h[3] &+ d
        h[4] = h[4] &+ e; h[5] = h[5] &+ f; h[6] = h[6] &+ g; h[7] = h[7] &+ hh
    }
}
#endif

// MARK: - Small text helpers

nonisolated enum SliceText {
    static let stopwords: Set<String> = Set(
        "a an and are as at be by for from has have in is it its of on or that the this to was were will with".split(separator: " ").map(String.init)
    )

    static func tokenize(_ text: String) -> [String] {
        var out: [String] = []
        var cur = ""
        for ch in text.lowercased() {
            if ch.isLetter || ch.isNumber { cur.append(ch) } else if !cur.isEmpty { out.append(cur); cur = "" }
        }
        if !cur.isEmpty { out.append(cur) }
        return out.filter { !stopwords.contains($0) }
    }

    /// Collapse whitespace and cut to n Unicode scalars, ending with "…" if cut.
    static func clip(_ text: String, _ n: Int) -> String {
        let flat = text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        let scalars = Array(flat.unicodeScalars)
        if scalars.count <= n { return flat }
        var s = String(String.UnicodeScalarView(scalars.prefix(max(0, n - 1))))
        while s.last?.isWhitespace == true { s.removeLast() }
        return s + "…"
    }

    static func prefix(_ text: String, scalars n: Int) -> String {
        String(String.UnicodeScalarView(text.unicodeScalars.prefix(n)))
    }

    /// Same line model as Python: CRLF/CR -> LF, split on LF, drop one trailing empty line.
    static func lines(_ text: String) -> [String] {
        let norm = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        var parts = norm.components(separatedBy: "\n")
        if parts.last == "" { parts.removeLast() }
        return parts
    }

    static func snippet(_ text: String, query: String, width: Int = 160) -> String {
        let flat = text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        let scalars = Array(flat.unicodeScalars)
        let low = Array(flat.lowercased().unicodeScalars)
        var pos = 0
        outer: for t in tokenize(query) {
            let ts = Array(t.unicodeScalars)
            guard !ts.isEmpty, ts.count <= low.count else { continue }
            for i in 0 ... (low.count - ts.count) where Array(low[i ..< i + ts.count]) == ts {
                pos = i
                break outer
            }
        }
        var start = max(0, pos - width / 3)
        let end = min(scalars.count, start + width)
        start = max(0, end - width)
        var out = String(String.UnicodeScalarView(scalars[start ..< end]))
        if start > 0 { out = "…" + out }
        if end < scalars.count { out += "…" }
        return out
    }

    static func formatTimestamp(_ sec: Double) -> String {
        let ms = Int((sec * 1000).rounded())
        return String(format: "%02d:%02d:%02d.%03d", ms / 3_600_000, (ms / 60_000) % 60, (ms / 1000) % 60, ms % 1000)
    }

    static func round3(_ x: Double) -> Double { (x * 1000).rounded() / 1000 }
}

// MARK: - BM25

nonisolated enum SliceBM25 {
    static func rank(_ docs: [String], query: String, topK: Int, k1: Double = 1.2, b: Double = 0.75) -> ([(Int, Double)], Int) {
        var seen = Set<String>()
        let terms = SliceText.tokenize(query).filter { seen.insert($0).inserted }
        guard !terms.isEmpty, !docs.isEmpty else { return ([], 0) }
        let tfs: [[String: Int]] = docs.map { d in
            var tf: [String: Int] = [:]
            for t in SliceText.tokenize(d) { tf[t, default: 0] += 1 }
            return tf
        }
        let lengths = tfs.map { Double($0.values.reduce(0, +)) }
        let n = Double(docs.count)
        let avg = max(lengths.reduce(0, +) / n, 1)
        var df: [String: Double] = [:]
        for t in terms { df[t] = Double(tfs.filter { $0[t] != nil }.count) }
        var scored: [(Int, Double)] = []
        for (i, tf) in tfs.enumerated() {
            var score = 0.0
            for t in terms {
                guard let f = tf[t].map(Double.init) else { continue }
                let d = df[t] ?? 0
                let idf = log(1 + (n - d + 0.5) / (d + 0.5))
                score += idf * (f * (k1 + 1)) / (f + k1 * (1 - b + b * lengths[i] / avg))
            }
            if score > 0 { scored.append((i, score)) }
        }
        scored.sort { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0 < $1.0 }
        return (Array(scored.prefix(topK)), scored.count)
    }
}

// MARK: - Parsers (pure Swift)

nonisolated enum SliceParsers {
    /// RFC 4180-style CSV/TSV parser (quoted fields, doubled quotes, embedded newlines).
    static func csvRows(_ text: String, delimiter: Character) -> [[String]] {
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var inQuotes = false
        var it = Array(text.hasPrefix("\u{FEFF}") ? String(text.dropFirst()) : text)
        it.append("\n")
        var i = 0
        while i < it.count {
            let c = it[i]
            if inQuotes {
                if c == "\"" {
                    if i + 1 < it.count && it[i + 1] == "\"" { field.append("\""); i += 1 } else { inQuotes = false }
                } else { field.append(c) }
            } else if c == "\"" && field.isEmpty {
                inQuotes = true
            } else if c == delimiter {
                row.append(field); field = ""
            } else if c == "\n" || c == "\r\n" || c == "\r" {
                row.append(field); field = ""
                if !(row.count == 1 && row[0].isEmpty && i == it.count - 1) { rows.append(row) }
                row = []
            } else {
                field.append(c)
            }
            i += 1
        }
        return rows
    }

    struct Cue: Equatable { var start: Double; var end: Double; var text: String }

    static func parseTimestamp(_ raw: String) -> Double? {
        let s = raw.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        let main = s.split(separator: " ").first.map(String.init) ?? s
        let parts = main.split(separator: ":").map(String.init)
        guard parts.count == 2 || parts.count == 3 else { return nil }
        let secParts = parts.last!.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        guard let secs = Int(secParts[0]) else { return nil }
        var frac = 0.0
        if secParts.count > 1 {
            let f = String(secParts[1].prefix(3)).padding(toLength: 3, withPad: "0", startingAt: 0)
            guard let fi = Int(f) else { return nil }
            frac = Double(fi) / 1000
        }
        guard let mins = Int(parts[parts.count - 2]) else { return nil }
        let hours = parts.count == 3 ? (Int(parts[0]) ?? 0) : 0
        return Double(hours * 3600 + mins * 60 + secs) + frac
    }

    static func stripTags(_ s: String) -> String {
        var out = ""
        var depth = 0
        for ch in s {
            if ch == "<" { depth += 1 } else if ch == ">" && depth > 0 { depth -= 1 } else if depth == 0 { out.append(ch) }
        }
        return out
    }

    static func parseSrtVtt(_ text: String) -> [Cue] {
        var cues: [Cue] = []
        var t = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        if t.hasPrefix("\u{FEFF}") { t.removeFirst() }
        for block in t.components(separatedBy: "\n\n") {
            let lines = block.components(separatedBy: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            guard let first = lines.first, !["WEBVTT", "NOTE", "STYLE", "REGION"].contains(where: { first.hasPrefix($0) }) else { continue }
            for (i, line) in lines.enumerated() where line.contains("-->") {
                let sides = line.components(separatedBy: "-->")
                if sides.count == 2, let s = parseTimestamp(sides[0]), let e = parseTimestamp(sides[1]), e >= s {
                    let body = lines[(i + 1)...].map { stripTags($0).trimmingCharacters(in: .whitespaces) }.joined(separator: " ")
                        .trimmingCharacters(in: .whitespaces)
                    if !body.isEmpty { cues.append(Cue(start: SliceText.round3(s), end: SliceText.round3(e), text: body)) }
                }
                break
            }
        }
        return cues.sorted { ($0.start, $0.end) < ($1.start, $1.end) }
    }

    static func parseJSONTranscript(_ data: Data) -> [Cue]? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) else { return nil }
        let segs: [Any]? = (obj as? [String: Any])?["segments"] as? [Any] ?? obj as? [Any]
        guard let list = segs, !list.isEmpty else { return nil }
        var cues: [Cue] = []
        for item in list {
            guard let d = item as? [String: Any], let start = (d["start"] as? NSNumber)?.doubleValue, let text = d["text"] else { return nil }
            let end = (d["end"] as? NSNumber)?.doubleValue ?? start
            if start >= 0, end >= start, start.isFinite, end.isFinite {
                cues.append(Cue(start: SliceText.round3(start), end: SliceText.round3(end), text: "\(text)".split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")))
            }
        }
        return cues.sorted { ($0.start, $0.end) < ($1.start, $1.end) }
    }

    static let codeKeywords: Set<String> = [
        "def", "class", "func", "struct", "enum", "protocol", "extension", "actor", "fn", "impl", "trait",
        "interface", "function", "module", "type",
    ]
    static let codeModifiers: Set<String> = [
        "public", "private", "internal", "fileprivate", "open", "final", "static", "export", "async", "pub", "override",
    ]

    /// (lineNo, title, level)
    static func headings(_ lines: [String], ext: String) -> [(Int, String, Int)] {
        var out: [(Int, String, Int)] = []
        var inFence = false
        let md: Set<String> = [".md", ".markdown", ".mdx"]
        let code: Set<String> = [".py", ".swift", ".rs", ".js", ".ts", ".tsx", ".jsx", ".go", ".rb", ".java", ".kt", ".c", ".h", ".m", ".mm", ".cpp", ".hpp", ".cs", ".sh", ".sql"]
        for (idx, line) in lines.enumerated() {
            let no = idx + 1
            if md.contains(ext) {
                if line.trimmingCharacters(in: .whitespaces).hasPrefix("```") { inFence.toggle(); continue }
                guard !inFence else { continue }
                let hashes = line.prefix(while: { $0 == "#" }).count
                if (1 ... 6).contains(hashes), line.dropFirst(hashes).first == " " {
                    var title = String(line.dropFirst(hashes)).trimmingCharacters(in: .whitespaces)
                    while title.hasSuffix("#") { title.removeLast() }
                    title = title.trimmingCharacters(in: .whitespaces)
                    if !title.isEmpty { out.append((no, title, hashes)) }
                }
            } else if code.contains(ext) {
                let words = line.split(separator: " ").map(String.init)
                var i = 0
                while i < words.count, words[i].hasPrefix("@") || codeModifiers.contains(words[i]) { i += 1 }
                if i + 1 < words.count, codeKeywords.contains(words[i]) {
                    let indent = line.prefix(while: { $0 == " " }).count
                    var title = line.trimmingCharacters(in: .whitespaces)
                    while let last = title.last, last == "{" || last == ":" { title.removeLast() }
                    out.append((no, title.trimmingCharacters(in: .whitespaces), 1 + indent / 4))
                }
            }
        }
        return out
    }
}

// MARK: - Stored index

nonisolated struct StoredSegment: Codable {
    var selector: [String: Double]  // numeric selector parts
    var sheet: String?
    var columns: [String]?
    var text: String
}

nonisolated struct StoredIndex: Codable {
    var version: Int
    var fileId: String
    var sha256: String
    var name: String
    var ext: String
    var sizeBytes: Int
    var kind: String
    var indexedAt: String
    var sourcePath: String
    var sourceSize: Int
    var sourceMtime: Double
    var statsJSON: String
    var tocJSON: [String]
    var tocTotal: Int
    var segments: [StoredSegment]
    var sidecarPath: String?
    var sidecarSha: String?
}

nonisolated private struct Built {
    var kind: String
    var stats: JSONValue
    var toc: [JSONValue]
    var tocTotal: Int
    var segments: [StoredSegment]
    var sidecar: URL?
}

// MARK: - The slicer

nonisolated public final class InlyLocalFileSlicer: Sendable {
    public static let mediaExtensions: Set<String> = [".mp3", ".m4a", ".wav", ".aac", ".flac", ".ogg", ".opus", ".mp4", ".mov", ".m4v", ".mkv", ".webm"]
    public static let transcriptExtensions: Set<String> = [".srt", ".vtt"]
    public static let tableExtensions: Set<String> = [".csv", ".tsv"]
    public static let textExtensions: Set<String> = [
        ".txt", ".text", ".md", ".markdown", ".mdx", ".json", ".jsonl", ".ndjson", ".log", ".yaml", ".yml", ".toml",
        ".ini", ".cfg", ".conf", ".html", ".htm", ".css", ".xml", ".rst", ".tex",
        ".py", ".swift", ".rs", ".js", ".ts", ".tsx", ".jsx", ".go", ".rb", ".java", ".kt", ".c", ".h", ".m", ".mm",
        ".cpp", ".hpp", ".cs", ".sh", ".sql",
    ]
    static let maxTocInSkim = 200
    static let compactDrop: Set<String> = ["summary", "preview", "headings", "types"]
    static let maxZoomPages = 50, maxZoomRows = 5000, maxZoomLines = 20_000
    static let maxZoomSeconds = 3600.0

    public let cacheDirectory: URL
    public let allowedRoots: [URL]?
    public let maxFileBytes: Int
    public let defaultProfile: InlyFileSliceProfile

    public init(
        cacheDirectory: URL,
        allowedRoots: [URL]? = nil,
        maxFileBytes: Int = 64 * 1024 * 1024,
        defaultProfile: InlyFileSliceProfile = .phone3b
    ) throws {
        self.cacheDirectory = cacheDirectory.standardizedFileURL
        self.allowedRoots = try allowedRoots.map { roots in
            try roots.map { root -> URL in
                let r = root.resolvingSymlinksInPath().standardizedFileURL
                var isDir: ObjCBool = false
                guard FileManager.default.fileExists(atPath: r.path, isDirectory: &isDir), isDir.boolValue else {
                    throw InlyFileSliceError(.pathRejected, "allowed root is not a directory: \(root.path)")
                }
                return r
            }
        }
        self.maxFileBytes = maxFileBytes
        self.defaultProfile = defaultProfile
        #if os(iOS)
        try FileManager.default.createDirectory(at: self.cacheDirectory, withIntermediateDirectories: true,
                                                attributes: [.protectionKey: FileProtectionType.complete])
        #else
        try FileManager.default.createDirectory(at: self.cacheDirectory, withIntermediateDirectories: true)
        #endif
        try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: self.cacheDirectory.path)
        #if os(iOS)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true  // COMSEC: never ship the index to iCloud backup
        var dir = self.cacheDirectory
        try? dir.setResourceValues(values)
        #endif
    }

    // MARK: Budget

    public static func resolveBudget(profile: InlyFileSliceProfile, maxChars: Int?) throws -> Int {
        let limit = maxChars ?? profile.maxChars
        guard limit >= InlyFileSliceWire.minMaxChars, limit <= InlyFileSliceWire.hardMaxChars else {
            throw InlyFileSliceError(.budget, "max_chars must be between \(InlyFileSliceWire.minMaxChars) and \(InlyFileSliceWire.hardMaxChars)")
        }
        return limit
    }

    // MARK: Paths and ids

    static func isFileId(_ s: String) -> Bool {
        guard s.count == 26, s.hasPrefix("f_") else { return false }
        return s.dropFirst(2).allSatisfy { ("0" ... "9").contains($0) || ("a" ... "f").contains($0) }
    }

    func safeSource(_ url: URL) throws -> URL {
        let path = url.path
        guard !path.isEmpty, !path.contains("\u{0}") else { throw InlyFileSliceError(.pathRejected, "empty path") }
        let real = url.resolvingSymlinksInPath().standardizedFileURL
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: real.path, isDirectory: &isDir) else {
            throw InlyFileSliceError(.pathRejected, "path does not exist: \(path)")
        }
        if let roots = allowedRoots {
            let rp = real.path
            guard roots.contains(where: { rp == $0.path || rp.hasPrefix($0.path.hasSuffix("/") ? $0.path : $0.path + "/") }) else {
                throw InlyFileSliceError(.pathRejected, "path resolves outside the allowed roots")
            }
        }
        guard !isDir.boolValue else { throw InlyFileSliceError(.pathRejected, "not a regular file") }
        let attrs = try FileManager.default.attributesOfItem(atPath: real.path)
        guard (attrs[.type] as? FileAttributeType) == .typeRegular else { throw InlyFileSliceError(.pathRejected, "not a regular file") }
        let size = (attrs[.size] as? NSNumber)?.intValue ?? 0
        guard size <= maxFileBytes else { throw InlyFileSliceError(.fileTooLarge, "file is \(size) bytes; limit is \(maxFileBytes)") }
        return real
    }

    func indexURL(_ fileId: String) throws -> URL {
        guard Self.isFileId(fileId) else { throw InlyFileSliceError(.unknownFile, "file_id must look like f_<24 hex>") }
        return cacheDirectory.appendingPathComponent("\(fileId).json")
    }

    func loadIndex(_ fileId: String) throws -> StoredIndex {
        let url = try indexURL(fileId)
        guard let data = try? Data(contentsOf: url) else { throw InlyFileSliceError(.unknownFile, "no index for \(fileId); index the file first") }
        return try JSONDecoder().decode(StoredIndex.self, from: data)
    }

    func save(_ index: StoredIndex) throws {
        let url = try indexURL(index.fileId)
        let data = try JSONEncoder().encode(index)
        #if os(iOS)
        try data.write(to: url, options: [.atomic, .completeFileProtection])
        #else
        try data.write(to: url, options: [.atomic])
        #endif
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    static func mtime(_ url: URL) -> Double {
        ((try? FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate]) as? Date)?.timeIntervalSince1970 ?? 0
    }

    // MARK: Index once

    public struct IndexInfo: Sendable {
        public let fileId: String
        public let sha256: String
        public let kind: String
        public let cacheHit: Bool
        public let stats: JSONValue
    }

    @discardableResult
    public func index(_ url: URL) throws -> IndexInfo {
        let src = try safeSource(url)
        let sha = try InlySHA256.hex(ofFile: src)
        let fileId = "f_" + sha.prefix(24)
        let size = ((try FileManager.default.attributesOfItem(atPath: src.path))[.size] as? NSNumber)?.intValue ?? 0
        if var cached = try? loadIndex(fileId), cached.version == InlyFileSliceWire.indexVersion, cached.sha256 == sha, sidecarOK(cached) {
            cached.sourcePath = src.path
            cached.sourceSize = size
            cached.sourceMtime = Self.mtime(src)
            try save(cached)
            return IndexInfo(fileId: fileId, sha256: sha, kind: cached.kind, cacheHit: true, stats: Self.decode(cached.statsJSON))
        }
        let built = try build(src)
        if let sc = built.sidecar, allowedRoots != nil { _ = try safeSource(sc) }
        let stored = StoredIndex(
            version: InlyFileSliceWire.indexVersion, fileId: fileId, sha256: sha,
            name: SliceText.clip(src.lastPathComponent, 120), ext: "." + src.pathExtension.lowercased(),
            sizeBytes: size, kind: built.kind, indexedAt: ISO8601DateFormatter().string(from: Date()),
            sourcePath: src.path, sourceSize: size, sourceMtime: Self.mtime(src),
            statsJSON: built.stats.compact, tocJSON: built.toc.map { $0.compact }, tocTotal: built.tocTotal,
            segments: built.segments, sidecarPath: built.sidecar?.path,
            sidecarSha: try built.sidecar.map { try InlySHA256.hex(ofFile: $0) }
        )
        try save(stored)
        return IndexInfo(fileId: fileId, sha256: sha, kind: built.kind, cacheHit: false, stats: built.stats)
    }

    static func decode(_ json: String) -> JSONValue {
        JSONValue.parse(json) ?? .null
    }

    func sidecarOK(_ idx: StoredIndex) -> Bool {
        guard idx.kind == "media" else { return true }
        let current = Self.findSidecar(URL(fileURLWithPath: idx.sourcePath))
        guard let path = idx.sidecarPath else { return current == nil }
        guard let cur = current, cur.path == path, let sha = try? InlySHA256.hex(ofFile: cur) else { return false }
        return sha == idx.sidecarSha
    }

    func resolve(_ ref: String) throws -> StoredIndex {
        if Self.isFileId(ref) { return try loadIndex(ref) }
        if ref.hasPrefix("f_") && !ref.contains("/") { throw InlyFileSliceError(.unknownFile, "malformed file_id") }
        let info = try index(URL(fileURLWithPath: ref))
        return try loadIndex(info.fileId)
    }

    func verifySource(_ idx: StoredIndex) throws -> URL {
        let src = try safeSource(URL(fileURLWithPath: idx.sourcePath))
        let size = ((try FileManager.default.attributesOfItem(atPath: src.path))[.size] as? NSNumber)?.intValue ?? -1
        if size != idx.sourceSize || Self.mtime(src) != idx.sourceMtime {
            if try InlySHA256.hex(ofFile: src) != idx.sha256 {
                throw InlyFileSliceError(.staleIndex, "source file changed since it was indexed; re-index it")
            }
        }
        return src
    }

    // MARK: Builders

    private func build(_ src: URL) throws -> Built {
        let ext = "." + src.pathExtension.lowercased()
        if ext == ".pdf" { return try buildPDF(src) }
        if Self.tableExtensions.contains(ext) { return try buildTable(src, ext: ext) }
        if Self.transcriptExtensions.contains(ext) { return try buildTranscript(src, mediaStats: nil, cues: Self.loadTranscript(src) ?? []) }
        if Self.mediaExtensions.contains(ext) { return try buildMedia(src) }
        if ext == ".json", let data = try? Data(contentsOf: src), let cues = SliceParsers.parseJSONTranscript(data), !cues.isEmpty {
            return try buildTranscript(src, mediaStats: nil, cues: cues)
        }
        if Self.textExtensions.contains(ext) { return try buildText(src, ext: ext) }
        throw InlyFileSliceError(.unsupportedFile, "unsupported file type \(ext)")
    }

    static func readText(_ url: URL) throws -> (String, Int) {
        let data = try Data(contentsOf: url)
        if data.prefix(8192).contains(0) { throw InlyFileSliceError(.unsupportedFile, "file looks binary (NUL bytes); not indexed as text") }
        return (String(decoding: data, as: UTF8.self), data.count)
    }

    private func buildText(_ src: URL, ext: String) throws -> Built {
        let (text, bytes) = try Self.readText(src)
        let lines = SliceText.lines(text)
        let heads = SliceParsers.headings(lines, ext: ext)
        var sections: [(Int, Int, String, Int)] = []
        if !heads.isEmpty {
            if heads[0].0 > 1 { sections.append((1, heads[0].0 - 1, "(preamble)", 0)) }
            for (j, h) in heads.enumerated() {
                sections.append((h.0, j + 1 < heads.count ? heads[j + 1].0 - 1 : lines.count, h.1, h.2))
            }
        } else if !lines.isEmpty {
            let step = [".jsonl", ".ndjson", ".log"].contains(ext) ? 50 : 40
            for s in stride(from: 1, through: lines.count, by: step) { sections.append((s, min(lines.count, s + step - 1), "", 0)) }
        }
        var toc: [JSONValue] = []
        var segs: [StoredSegment] = []
        for (s, e, title, lvl) in sections {
            if toc.count < 400 {
                var fields = [JSONField(key: "line_start", value: .int(s)), JSONField(key: "line_end", value: .int(e))]
                if !title.isEmpty {
                    fields.append(JSONField(key: "heading", value: .string(SliceText.clip(title, 80))))
                    fields.append(JSONField(key: "level", value: .int(lvl)))
                }
                let body = title.isEmpty ? lines[(s - 1) ..< e].joined(separator: "\n") : lines[min(s, e) ..< e].joined(separator: "\n")
                fields.append(JSONField(key: "preview", value: .string(SliceText.clip(body, 100))))
                toc.append(.object(fields))
            }
            for cs in stride(from: s, through: e, by: 80) {
                let ce = min(e, cs + 79)
                let chunk = (title.isEmpty ? "" : title + "\n") + lines[(cs - 1) ..< ce].joined(separator: "\n")
                segs.append(StoredSegment(selector: ["line_start": Double(cs), "line_end": Double(ce)], text: SliceText.prefix(chunk, scalars: 4000)))
            }
        }
        let stats = JSONValue.obj([
            "lines": .int(lines.count), "bytes": .int(bytes), "chars": .int(text.unicodeScalars.count),
            "ext": .string(ext), "sections": .int(sections.count), "headings": .int(heads.count),
        ])
        return Built(kind: "text", stats: stats, toc: toc, tocTotal: sections.count, segments: segs, sidecar: nil)
    }

    static func inferType(_ values: [String]) -> String {
        let vals = values.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        if vals.isEmpty { return "empty" }
        func isInt(_ v: String) -> Bool { var s = Substring(v); if s.first == "+" || s.first == "-" { s = s.dropFirst() }; return !s.isEmpty && s.allSatisfy(\.isASCII) && s.allSatisfy(\.isNumber) }
        if vals.allSatisfy(isInt) { return "int" }
        if vals.allSatisfy({ Double($0) != nil && !$0.lowercased().contains("n") }) { return "float" }
        if vals.allSatisfy({ ["true", "false", "yes", "no"].contains($0.lowercased()) }) { return "bool" }
        if vals.allSatisfy({ v in
            let c = Array(v)
            return c.count >= 10 && c[4] == "-" && c[7] == "-" && c[0 ..< 4].allSatisfy(\.isNumber) && c[5 ..< 7].allSatisfy(\.isNumber) && c[8 ..< 10].allSatisfy(\.isNumber)
        }) { return "date" }
        return "string"
    }

    static func tableRows(_ src: URL, ext: String) throws -> [[String]] {
        let (text, _) = try readText(src)
        return SliceParsers.csvRows(text, delimiter: ext == ".tsv" ? "\t" : ",")
    }

    private func buildTable(_ src: URL, ext: String) throws -> Built {
        let rows = try Self.tableRows(src, ext: ext)
        let sheet = src.deletingPathExtension().lastPathComponent
        var header = (rows.first ?? []).enumerated().map { $0.element.trimmingCharacters(in: .whitespaces).isEmpty ? "col\($0.offset + 1)" : $0.element.trimmingCharacters(in: .whitespaces) }
        let data = Array(rows.dropFirst())
        let width = max(header.count, data.map(\.count).max() ?? 0)
        while header.count < width { header.append("col\(header.count + 1)") }
        let sample = Array(data.prefix(500))
        var types: [JSONField] = []
        var segs: [StoredSegment] = []
        for (r, vals) in data.prefix(50_000).enumerated() {
            segs.append(StoredSegment(selector: ["row_start": Double(r + 1), "row_end": Double(r + 1)], sheet: sheet,
                                      text: SliceText.prefix(vals.filter { !$0.isEmpty }.joined(separator: " | "), scalars: 600)))
        }
        for (i, h) in header.enumerated() {
            let t = Self.inferType(sample.map { i < $0.count ? $0[i] : "" })
            types.append(JSONField(key: SliceText.clip(h, 40), value: .string(t)))
            let vals = sample.prefix(5).compactMap { i < $0.count && !$0[i].isEmpty ? $0[i] : nil }
            segs.append(StoredSegment(selector: ["row_start": 1, "row_end": Double(max(1, min(data.count, 20)))], sheet: sheet, columns: [h],
                                      text: "column \(h) (\(t)): " + SliceText.prefix(vals.joined(separator: ", "), scalars: 300)))
        }
        let preview: [JSONValue] = data.prefix(3).map { .array($0.prefix(12).map { .string(SliceText.clip($0, 40)) }) }
        let toc: [JSONValue] = [.obj([
            "sheet": .string(sheet), "rows": .int(data.count), "columns": .int(header.count),
            "headers": .array(header.map { .string(SliceText.clip($0, 40)) }), "types": .object(types), "preview": .array(preview),
        ])]
        let stats = JSONValue.obj(["sheets": .int(1), "total_rows": .int(data.count), "search_rows_indexed": .int(min(data.count, 50_000))])
        return Built(kind: "table", stats: stats, toc: toc, tocTotal: 1, segments: segs, sidecar: nil)
    }

    static func pdfPages(_ src: URL) throws -> [String] {
        #if canImport(PDFKit)
        guard let doc = PDFDocument(url: src) else { throw InlyFileSliceError(.unsupportedFile, "PDFKit could not open the PDF") }
        if doc.isLocked { throw InlyFileSliceError(.unsupportedFile, "PDF is locked") }
        return (0 ..< doc.pageCount).map { doc.page(at: $0)?.string ?? "" }
        #else
        throw InlyFileSliceError(.toolUnavailable, "PDFKit is not available on this platform")
        #endif
    }

    private func buildPDF(_ src: URL) throws -> Built {
        let head = try FileHandle(forReadingFrom: src)
        let magic = head.readData(ofLength: 5)
        try? head.close()
        guard magic.starts(with: Data("%PDF".utf8)) else { throw InlyFileSliceError(.unsupportedFile, "file has .pdf extension but no %PDF header") }
        let pages = try Self.pdfPages(src)
        var toc: [JSONValue] = []
        var segs: [StoredSegment] = []
        var chars = 0, words = 0
        for (i, text) in pages.enumerated() {
            let w = text.split(whereSeparator: { $0.isWhitespace }).count
            chars += text.unicodeScalars.count
            words += w
            let first = SliceText.lines(text).map { $0.trimmingCharacters(in: .whitespaces) }.first(where: { !$0.isEmpty }) ?? ""
            toc.append(.obj([
                "page": .int(i + 1), "heading": .string(SliceText.clip(first, 80)), "headings": .array([]),
                "chars": .int(text.unicodeScalars.count), "words": .int(w), "summary": .string(SliceText.clip(text, 160)),
            ]))
            segs.append(StoredSegment(selector: ["page_start": Double(i + 1), "page_end": Double(i + 1)], text: SliceText.prefix(text, scalars: 20_000)))
        }
        let stats = JSONValue.obj(["pages": .int(pages.count), "total_chars": .int(chars), "total_words": .int(words), "extractor": .string("pdfkit")])
        return Built(kind: "pdf", stats: stats, toc: toc, tocTotal: toc.count, segments: segs, sidecar: nil)
    }

    static func loadTranscript(_ url: URL) -> [SliceParsers.Cue]? {
        guard let data = try? Data(contentsOf: url), data.count <= 32 * 1024 * 1024 else { return nil }
        let ext = "." + url.pathExtension.lowercased()
        if transcriptExtensions.contains(ext) { return SliceParsers.parseSrtVtt(String(decoding: data, as: UTF8.self)) }
        return SliceParsers.parseJSONTranscript(data)
    }

    static func findSidecar(_ media: URL) -> URL? {
        let base = media.deletingPathExtension()
        let candidates = [
            base.appendingPathExtension("srt"), base.appendingPathExtension("vtt"),
            media.deletingLastPathComponent().appendingPathComponent(base.lastPathComponent + ".transcript.json"),
            base.appendingPathExtension("json"),
        ]
        return candidates.first { FileManager.default.fileExists(atPath: $0.path) && $0 != media }
    }

    static func buckets(_ cues: [SliceParsers.Cue], duration: Double) -> [JSONValue] {
        guard duration > 0 else { return [] }
        let size = max(30.0, (duration / 12 / 30).rounded(.up) * 30)
        var out: [JSONValue] = []
        var t = 0.0
        while t < duration {
            let end = min(duration, t + size)
            let inside = cues.filter { $0.start < end && $0.end >= t }
            out.append(.obj([
                "start_sec": .double(SliceText.round3(t)), "end_sec": .double(SliceText.round3(end)), "cues": .int(inside.count),
                "preview": .string(SliceText.clip(inside.map(\.text).joined(separator: " "), 120)),
            ]))
            t = end
        }
        return out
    }

    private func buildTranscript(_ src: URL, mediaStats: [JSONField]?, cues: [SliceParsers.Cue], sidecar: URL? = nil) throws -> Built {
        var fields = mediaStats ?? []
        let probed = fields.first(where: { $0.key == "duration_sec" })?.value.doubleValue ?? 0
        let duration = max(probed, cues.map(\.end).max() ?? 0)
        fields.removeAll { $0.key == "duration_sec" }
        let toc = Self.buckets(cues, duration: duration)
        let bucketSec = toc.first.map { ($0["end_sec"]?.doubleValue ?? 0) - ($0["start_sec"]?.doubleValue ?? 0) } ?? 0
        fields.append(JSONField(key: "duration_sec", value: .double(SliceText.round3(duration))))
        fields.append(JSONField(key: "duration", value: .string(SliceText.formatTimestamp(duration))))
        fields.append(JSONField(key: "cues", value: .int(cues.count)))
        fields.append(JSONField(key: "bucket_sec", value: .double(SliceText.round3(bucketSec))))
        let segs = cues.map { StoredSegment(selector: ["start_sec": $0.start, "end_sec": $0.end], text: SliceText.prefix($0.text, scalars: 2000)) }
        return Built(kind: mediaStats == nil ? "transcript" : "media", stats: .object(fields), toc: toc, tocTotal: toc.count, segments: segs, sidecar: sidecar)
    }

    private func buildMedia(_ src: URL) throws -> Built {
        var fields: [JSONField] = []
        #if canImport(AVFoundation)
        if #available(iOS 16.0, macOS 13.0, tvOS 16.0, watchOS 9.0, *) {
            let probe = Self.probeMedia(src)
            fields.append(contentsOf: probe)
        } else {
            fields.append(JSONField(key: "probe", value: .string("unavailable")))
        }
        #else
        fields.append(contentsOf: [
            JSONField(key: "streams", value: .array([])), JSONField(key: "chapters", value: .array([])),
            JSONField(key: "probe", value: .string("unavailable")),
        ])
        #endif
        let sidecar = Self.findSidecar(src)
        let cues = sidecar.flatMap { Self.loadTranscript($0) }
        fields.append(JSONField(key: "transcript", value: (sidecar != nil && cues != nil) ? .string(sidecar!.lastPathComponent) : .null))
        return try buildTranscript(src, mediaStats: fields, cues: cues ?? [], sidecar: cues != nil ? sidecar : nil)
    }

    #if canImport(AVFoundation)
    private final class ProbeBox: @unchecked Sendable { var fields: [JSONField] = [] }

    /// Reads duration, tracks and chapters with the modern async AVAsset loaders,
    /// bridged synchronously so the tool call stays a plain function. Never call on the main thread.
    @available(iOS 16.0, macOS 13.0, tvOS 16.0, watchOS 9.0, *)
    static func probeMedia(_ url: URL) -> [JSONField] {
        let box = ProbeBox()
        let sem = DispatchSemaphore(value: 0)
        Task.detached {
            defer { sem.signal() }
            let asset = AVURLAsset(url: url)
            do {
                let (duration, tracks) = try await asset.load(.duration, .tracks)
                var streams: [JSONValue] = []
                for track in tracks.prefix(8) {
                    let type = track.mediaType == .audio ? "audio" : track.mediaType == .video ? "video" : track.mediaType.rawValue
                    var f = [JSONField(key: "type", value: .string(type))]
                    if track.mediaType == .video, let size = try? await track.load(.naturalSize) {
                        f.append(JSONField(key: "width", value: .int(Int(size.width))))
                        f.append(JSONField(key: "height", value: .int(Int(size.height))))
                    }
                    streams.append(.object(f))
                }
                var chapters: [JSONValue] = []
                if let groups = try? await asset.loadChapterMetadataGroups(bestMatchingPreferredLanguages: ["en"]) {
                    for g in groups.prefix(50) {
                        let title = (try? await g.items.first?.load(.stringValue)) ?? nil
                        chapters.append(.obj([
                            "start_sec": .double(SliceText.round3(g.timeRange.start.seconds)),
                            "end_sec": .double(SliceText.round3(g.timeRange.end.seconds)),
                            "title": .string(SliceText.clip(title ?? "", 60)),
                        ]))
                    }
                }
                let secs = duration.seconds.isFinite ? SliceText.round3(duration.seconds) : 0
                box.fields = [
                    JSONField(key: "duration_sec", value: .double(secs)),
                    JSONField(key: "streams", value: .array(streams)),
                    JSONField(key: "chapters", value: .array(chapters)),
                    JSONField(key: "probe", value: .string("avfoundation")),
                ]
            } catch {
                box.fields = [JSONField(key: "streams", value: .array([])), JSONField(key: "chapters", value: .array([])),
                              JSONField(key: "probe", value: .string("unavailable"))]
            }
        }
        _ = sem.wait(timeout: .now() + 30)
        return box.fields
    }
    #endif

    // MARK: Skim

    public func skim(_ ref: String, profile: InlyFileSliceProfile? = nil, maxChars: Int? = nil) throws -> JSONValue {
        let prof = profile ?? defaultProfile
        let limit = try Self.resolveBudget(profile: prof, maxChars: maxChars)
        let idx = try resolve(ref)
        var toc = idx.tocJSON.prefix(Self.maxTocInSkim).map { Self.decode($0) }
        var stats = Self.decode(idx.statsJSON)
        var detail = "full"
        var truncated = toc.count < idx.tocTotal
        func make(_ returned: Int) -> JSONValue {
            .obj([
                "tool": .string("inly_file_skim"), "file_id": .string(idx.fileId), "sha256": .string(idx.sha256),
                "name": .string(idx.name), "kind": .string(idx.kind), "size_bytes": .int(idx.sizeBytes),
                "profile": .string(prof.rawValue), "stats": stats, "toc_total": .int(idx.tocTotal),
                "toc_detail": .string(detail), "toc": .array(toc), "truncated": .bool(truncated), "max_chars": .int(limit),
                "toc_returned": .int(returned),
            ])
        }
        let widest = toc.count
        if make(widest).budgetLength > limit {
            truncated = true
            detail = "compact"
            toc = toc.map { $0.removing(Self.compactDrop) }
            if make(widest).budgetLength > limit {
                let all = toc
                func pick(_ n: Int) -> [JSONValue] {
                    if n <= 0 { return [] }
                    if n == 1 { return [all[0]] }
                    let idxs = Set((0 ..< n).map { Int((Double($0) * Double(all.count - 1) / Double(n - 1)).rounded()) }).sorted()
                    return idxs.map { all[$0] }
                }
                var lo = 0, hi = all.count
                while lo < hi {
                    let mid = (lo + hi + 1) / 2
                    toc = pick(mid)
                    if make(widest).budgetLength <= limit { lo = mid } else { hi = mid - 1 }
                }
                toc = pick(lo)
            }
        }
        // last resort: drop stats lists / whole stats
        if make(widest).budgetLength > limit, case .object(var f) = stats {
            f.removeAll { if case .array = $0.value { return true }; return false }
            stats = .object(f)
        }
        if make(widest).budgetLength > limit { stats = .object([]) }
        let out = make(toc.count)
        guard out.budgetLength <= limit else { throw InlyFileSliceError(.budget, "max_chars too small for result metadata") }
        return out
    }

    // MARK: Search

    static func selectorJSON(_ seg: StoredSegment) -> JSONValue {
        let s = seg.selector
        if let a = s["page_start"], let b = s["page_end"] { return .obj(["pages": .array([.int(Int(a)), .int(Int(b))])]) }
        if let a = s["line_start"], let b = s["line_end"] { return .obj(["line_start": .int(Int(a)), "line_end": .int(Int(b))]) }
        if let a = s["row_start"], let b = s["row_end"] {
            var f = [JSONField(key: "sheet", value: .string(seg.sheet ?? "")), JSONField(key: "row_start", value: .int(Int(a))), JSONField(key: "row_end", value: .int(Int(b)))]
            if let cols = seg.columns { f.append(JSONField(key: "columns", value: .array(cols.map { .string($0) }))) }
            return .object(f)
        }
        return .obj(["start_sec": .double(s["start_sec"] ?? 0), "end_sec": .double(s["end_sec"] ?? 0)])
    }

    public func search(_ ref: String, query: String, topK: Int? = nil, profile: InlyFileSliceProfile? = nil, maxChars: Int? = nil) throws -> JSONValue {
        let prof = profile ?? defaultProfile
        let limit = try Self.resolveBudget(profile: prof, maxChars: maxChars)
        guard !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw InlyFileSliceError(.invalidSelector, "query must be a non-empty string") }
        guard query.unicodeScalars.count <= 500 else { throw InlyFileSliceError(.invalidSelector, "query longer than 500 chars") }
        let k = topK ?? prof.topK
        guard (1 ... InlyFileSliceWire.maxTopK).contains(k) else { throw InlyFileSliceError(.invalidSelector, "top_k must be 1..\(InlyFileSliceWire.maxTopK)") }
        let idx = try resolve(ref)
        let (ranked, total) = SliceBM25.rank(idx.segments.map(\.text), query: query, topK: k)
        var hits: [JSONValue] = ranked.enumerated().map { rank, item in
            let seg = idx.segments[item.0]
            return .obj([
                "rank": .int(rank + 1), "score": .double((item.1 * 10_000).rounded() / 10_000),
                "selector": Self.selectorJSON(seg), "snippet": .string(SliceText.snippet(seg.text, query: query)),
            ])
        }
        var truncated = false
        func make() -> JSONValue {
            .obj([
                "tool": .string("inly_file_search"), "file_id": .string(idx.fileId), "sha256": .string(idx.sha256),
                "name": .string(idx.name), "kind": .string(idx.kind), "profile": .string(prof.rawValue),
                "query": .string(SliceText.clip(query, 200)), "total_matches": .int(total), "hits": .array(hits),
                "truncated": .bool(truncated), "max_chars": .int(limit),
            ])
        }
        while make().budgetLength > limit && hits.count > 1 { hits.removeLast(); truncated = true }
        while make().budgetLength > limit, let first = hits.first, let snip = first["snippet"]?.stringValue, snip.unicodeScalars.count > 20 {
            hits[0] = first.setting("snippet", .string(SliceText.prefix(snip, scalars: snip.unicodeScalars.count / 2) + "…"))
            truncated = true
        }
        if make().budgetLength > limit { hits = []; truncated = true }
        let out = make()
        guard out.budgetLength <= limit else { throw InlyFileSliceError(.budget, "max_chars too small for search metadata") }
        return out
    }

    // MARK: Zoom

    enum Unit { case none, int(Int), time(Double, Double) }

    public func zoom(_ ref: String, selector: JSONValue, profile: InlyFileSliceProfile? = nil, maxChars: Int? = nil) throws -> JSONValue {
        let prof = profile ?? defaultProfile
        let limit = try Self.resolveBudget(profile: prof, maxChars: maxChars)
        let idx = try resolve(ref)
        guard let sel = selector.fields, !sel.isEmpty else { throw InlyFileSliceError(.invalidSelector, "selector must be a non-empty object") }
        let keys = Set(sel.map(\.key))
        let stats = Self.decode(idx.statsJSON)
        var clamped = false
        var citation: [JSONField] = [JSONField(key: "file_id", value: .string(idx.fileId)), JSONField(key: "sha256", value: .string(idx.sha256)), JSONField(key: "name", value: .string(idx.name))]
        var blocks: [(Unit, String)] = []
        func intArg(_ key: String) throws -> Int {
            guard let v = selector[key], case .int(let i) = v else { throw InlyFileSliceError(.invalidSelector, "\(key) must be an integer") }
            return i
        }
        func numArg(_ key: String) throws -> Double {
            guard let v = selector[key] else { throw InlyFileSliceError(.invalidSelector, "\(key) must be a number") }
            switch v {
            case .int(let i): return Double(i)
            case .double(let d) where d.isFinite: return d
            default: throw InlyFileSliceError(.invalidSelector, "\(key) must be a finite number")
            }
        }
        var rangeKind = ""
        var sheetName = ""
        switch idx.kind {
        case "pdf":
            guard keys == ["pages"], let p = selector["pages"]?.arrayValue, p.count == 2, case .int(let s) = p[0], case .int(var e) = p[1] else {
                throw InlyFileSliceError(.invalidSelector, "pdf selector must be {\"pages\": [start, end]}")
            }
            let n = stats["pages"]?.intValue ?? 0
            guard s >= 1, s <= n, e >= s else { throw InlyFileSliceError(.invalidSelector, "page range must satisfy 1 <= start <= end, start <= \(n)") }
            if e > n { e = n; clamped = true }
            guard e - s + 1 <= Self.maxZoomPages else { throw InlyFileSliceError(.invalidSelector, "at most \(Self.maxZoomPages) pages per zoom") }
            let src = try verifySource(idx)
            let pages = try Self.pdfPages(src)
            for p in s ... e { blocks.append((.int(p), "--- page \(p) ---\n" + (p - 1 < pages.count ? pages[p - 1] : "").trimmingCharacters(in: .whitespacesAndNewlines))) }
            citation.append(JSONField(key: "pages", value: .array([.int(s), .int(e)])))
            rangeKind = "pages"
        case "table":
            guard keys.isSubset(of: ["sheet", "row_start", "row_end", "columns"]), keys.isSuperset(of: ["row_start", "row_end"]) else {
                throw InlyFileSliceError(.invalidSelector, "table selector is {sheet, row_start, row_end, columns?}")
            }
            let s = try intArg("row_start")
            var e = try intArg("row_end")
            let tocSheet = Self.decode(idx.tocJSON.first ?? "{}")
            sheetName = tocSheet["sheet"]?.stringValue ?? ""
            if let sh = selector["sheet"] {
                guard sh.stringValue == sheetName else { throw InlyFileSliceError(.invalidSelector, "unknown sheet") }
            }
            let rows = tocSheet["rows"]?.intValue ?? 0
            guard s >= 1, e >= s, s <= max(rows, 1) else { throw InlyFileSliceError(.invalidSelector, "row range must satisfy 1 <= row_start <= row_end, row_start <= \(rows)") }
            if e > rows { e = rows; clamped = true }
            guard e - s + 1 <= Self.maxZoomRows else { throw InlyFileSliceError(.invalidSelector, "at most \(Self.maxZoomRows) rows per zoom") }
            let src = try verifySource(idx)
            let all = try Self.tableRows(src, ext: idx.ext)
            let header = (all.first ?? []).enumerated().map { $0.element.trimmingCharacters(in: .whitespaces).isEmpty ? "col\($0.offset + 1)" : $0.element.trimmingCharacters(in: .whitespaces) }
            var picks: [Int]? = nil
            var colNames: [JSONValue] = []
            if let cols = selector["columns"] {
                guard let list = cols.arrayValue, !list.isEmpty, list.count <= 128 else { throw InlyFileSliceError(.invalidSelector, "columns must be a non-empty list (max 128)") }
                picks = try list.map { c in
                    if case .int(let i) = c, i >= 1 { return i - 1 }
                    if let name = c.stringValue, let i = header.firstIndex(of: name) { return i }
                    throw InlyFileSliceError(.invalidSelector, "unknown column \(c.compact)")
                }
                colNames = list
            }
            let names = picks.map { $0.map { $0 < header.count ? header[$0] : "col\($0 + 1)" } } ?? header
            blocks.append((.none, "row\t" + names.joined(separator: "\t")))
            if s <= e {
                for r in s ... e where r < all.count {
                    let vals = all[r]
                    let picked = picks.map { $0.map { $0 < vals.count ? vals[$0] : "" } } ?? vals
                    blocks.append((.int(r), "\(r)\t" + picked.map { $0.replacingOccurrences(of: "\t", with: " ").replacingOccurrences(of: "\n", with: " ") }.joined(separator: "\t")))
                }
            }
            citation.append(contentsOf: [JSONField(key: "sheet", value: .string(sheetName)), JSONField(key: "row_start", value: .int(s)), JSONField(key: "row_end", value: .int(e))])
            if !colNames.isEmpty { citation.append(JSONField(key: "columns", value: .array(colNames))) }
            rangeKind = "rows"
        case "text":
            guard keys == ["line_start", "line_end"] else { throw InlyFileSliceError(.invalidSelector, "text selector must be {line_start, line_end}") }
            let s = try intArg("line_start")
            var e = try intArg("line_end")
            let n = stats["lines"]?.intValue ?? 0
            guard s >= 1, e >= s, s <= max(n, 1) else { throw InlyFileSliceError(.invalidSelector, "line range must satisfy 1 <= line_start <= line_end, line_start <= \(n)") }
            if e > n { e = n; clamped = true }
            guard e - s + 1 <= Self.maxZoomLines else { throw InlyFileSliceError(.invalidSelector, "at most \(Self.maxZoomLines) lines per zoom") }
            let src = try verifySource(idx)
            let lines = SliceText.lines(try Self.readText(src).0)
            if s <= e { for no in s ... e where no <= lines.count { blocks.append((.int(no), "\(no)| \(lines[no - 1])")) } }
            citation.append(contentsOf: [JSONField(key: "line_start", value: .int(s)), JSONField(key: "line_end", value: .int(e))])
            rangeKind = "lines"
        case "transcript", "media":
            guard keys == ["start_sec", "end_sec"] else { throw InlyFileSliceError(.invalidSelector, "time selector must be {start_sec, end_sec}") }
            let s = try numArg("start_sec")
            var e = try numArg("end_sec")
            let dur = stats["duration_sec"]?.doubleValue ?? 0
            guard s >= 0, e > s, dur == 0 || s < dur else { throw InlyFileSliceError(.invalidSelector, "time range must satisfy 0 <= start_sec < end_sec, start_sec < \(dur)") }
            if dur > 0 && e > dur { e = dur; clamped = true }
            guard e - s <= Self.maxZoomSeconds else { throw InlyFileSliceError(.invalidSelector, "at most 3600 seconds per zoom") }
            if idx.kind == "media" && (stats["cues"]?.intValue ?? 0) == 0 {
                throw InlyFileSliceError(.invalidSelector, "media has no transcript; audio clips are not cut on the phone")
            }
            _ = try verifySource(idx)
            for seg in idx.segments {
                let cs = seg.selector["start_sec"] ?? 0, ce = seg.selector["end_sec"] ?? 0
                if (cs < e && ce > s) || (cs == ce && s <= cs && cs <= e) {
                    blocks.append((.time(cs, ce), "[\(SliceText.formatTimestamp(cs)) --> \(SliceText.formatTimestamp(ce))] \(seg.text)"))
                }
            }
            citation.append(contentsOf: [JSONField(key: "start_sec", value: .double(s)), JSONField(key: "end_sec", value: .double(e))])
            rangeKind = "time"
        default:
            throw InlyFileSliceError(.invalidSelector, "zoom not supported for kind \(idx.kind)")
        }

        func returnedRange(_ full: Int) -> JSONValue {
            var ints: [Int] = []
            var times: [(Double, Double)] = []
            for (u, _) in blocks.prefix(full) {
                if case .int(let i) = u { ints.append(i) }
                if case .time(let a, let b) = u { times.append((a, b)) }
            }
            switch rangeKind {
            case "pages": return .obj(["pages": .array(ints.isEmpty ? [] : [.int(ints.first!), .int(ints.last!)])])
            case "rows": return .obj(["sheet": .string(sheetName), "row_start": ints.first.map { .int($0) } ?? .null, "row_end": ints.last.map { .int($0) } ?? .null])
            case "lines": return .obj(["line_start": ints.first.map { .int($0) } ?? .null, "line_end": ints.last.map { .int($0) } ?? .null])
            default:
                return .obj(["start_sec": times.first.map { .double($0.0) } ?? .null, "end_sec": times.map(\.1).max().map { .double($0) } ?? .null])
            }
        }
        func fullBlocks(_ kept: Int) -> Int {
            var used = 0, full = 0
            for (_, text) in blocks {
                let need = used + text.unicodeScalars.count + (full > 0 ? 1 : 0)
                if need > kept { break }
                used = need; full += 1
            }
            return full
        }
        let content = blocks.map(\.1).joined(separator: "\n")
        let scalars = Array(content.unicodeScalars)
        var returned = returnedRange(blocks.count)
        var returnedChars = scalars.count
        var truncated = false
        func make(_ n: Int) -> JSONValue {
            .obj([
                "tool": .string("inly_file_zoom"), "file_id": .string(idx.fileId), "sha256": .string(idx.sha256),
                "kind": .string(idx.kind), "profile": .string(prof.rawValue), "citation": .object(citation),
                "returned": returned, "clamped": .bool(clamped), "total_chars": .int(scalars.count),
                "returned_chars": .int(returnedChars), "truncated": .bool(truncated), "max_chars": .int(limit),
                "content": .string(String(String.UnicodeScalarView(scalars.prefix(n)))),
            ])
        }
        func fit() throws -> Int {
            guard make(0).budgetLength <= limit else { throw InlyFileSliceError(.budget, "max_chars too small for result metadata") }
            if make(scalars.count).budgetLength <= limit { return scalars.count }
            var lo = 0, hi = scalars.count
            while lo < hi {
                let mid = (lo + hi + 1) / 2
                if make(mid).budgetLength <= limit { lo = mid } else { hi = mid - 1 }
            }
            return lo
        }
        var kept = try fit()
        if kept < scalars.count {
            truncated = true
            for _ in 0 ..< 4 {
                returned = returnedRange(fullBlocks(kept))
                returnedChars = kept
                let next = try fit()
                if next == kept { break }
                kept = next
            }
            returned = returnedRange(fullBlocks(kept))
            returnedChars = kept
            let final = try fit()
            if final < kept {
                kept = final
                returned = returnedRange(fullBlocks(kept))
                returnedChars = kept
            }
        }
        let out = make(kept)
        guard out.budgetLength <= limit else { throw InlyFileSliceError(.budget, "internal: zoom result exceeded max_chars") }
        return out
    }

    // MARK: Tool dispatch (same names/arguments as Mind)

    /// `arguments` is the decoded JSON object from the model's tool call. Always returns a JSON object.
    public func callTool(name: String, arguments: JSONValue) -> JSONValue {
        guard InlyFileSliceWire.toolNames.contains(name) else {
            return .obj(["tool": .string(name), "error": .string("unknown tool \(name)"), "code": .string("unknown_tool")])
        }
        let allowed: Set<String> = name == "inly_file_skim" ? ["file", "profile", "max_chars"]
            : name == "inly_file_search" ? ["file", "profile", "max_chars", "query", "top_k"] : ["file", "profile", "max_chars", "selector"]
        let required: Set<String> = name == "inly_file_skim" ? ["file"] : name == "inly_file_search" ? ["file", "query"] : ["file", "selector"]
        let keys = Set(arguments.fields?.map(\.key) ?? [])
        guard arguments.fields != nil, keys.isSubset(of: allowed), keys.isSuperset(of: required), let file = arguments["file"]?.stringValue else {
            return .obj(["tool": .string(name), "error": .string("bad arguments"), "code": .string("invalid_arguments")])
        }
        do {
            let profile = try arguments["profile"].map { v -> InlyFileSliceProfile in
                guard let s = v.stringValue, let p = InlyFileSliceProfile(rawValue: s) else { throw InlyFileSliceError(.budget, "unknown profile") }
                return p
            }
            let maxChars = arguments["max_chars"]?.intValue
            switch name {
            case "inly_file_skim": return try skim(file, profile: profile, maxChars: maxChars)
            case "inly_file_search":
                return try search(file, query: arguments["query"]?.stringValue ?? "", topK: arguments["top_k"]?.intValue, profile: profile, maxChars: maxChars)
            default: return try zoom(file, selector: arguments["selector"] ?? .null, profile: profile, maxChars: maxChars)
            }
        } catch let e as InlyFileSliceError {
            return .obj(["tool": .string(name), "error": .string(e.message), "code": .string(e.code.rawValue)])
        } catch {
            return .obj(["tool": .string(name), "error": .string("\(error)"), "code": .string("unsupported_file")])
        }
    }

    /// Convenience for a tool-call JSON string from InlySICore's agent loop.
    public func callTool(name: String, argumentsJSON: String) -> String {
        return callTool(name: name, arguments: JSONValue.parse(argumentsJSON) ?? .null).compact
    }
}
#endif // !INLY_ADMIN
