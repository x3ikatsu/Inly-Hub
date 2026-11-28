// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Retired tokenizer kept so the Admin target still builds. Not used by public Inly SI.
// Public line: Inly SI runs on your iPhone using IBM's open Granite 4.0 Micro model. When the model isn't available, Inly SI uses its built-in replies.
// Runs on this iPhone only. No network.

import Foundation

nonisolated final class InlySITokenizer: @unchecked Sendable {
    private let vocab: [String: Int]
    private let idToToken: [Int: String]
    private let ranks: [String: Int]          // "a b" -> merge rank
    private let special: [String: Int]        // added tokens, matched before BPE
    private let specialIDs: Set<Int>
    private let splitter: NSRegularExpression
    private let specialSplitter: NSRegularExpression?
    private let byteToChar: [Character]
    private let charToByte: [Character: UInt8]
    private var cache: [String: [Int]] = [:]
    private let lock = NSLock()

    let imStart: Int
    let imEnd: Int
    let endOfText: Int

    enum LoadError: Error { case badFile(String) }

    init(url: URL) throws {
        let data = try Data(contentsOf: url)
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let model = root["model"] as? [String: Any],
              let v = model["vocab"] as? [String: Int] else { throw LoadError.badFile("model.vocab") }
        vocab = v
        var rev: [Int: String] = [:]
        for (k, id) in v { rev[id] = k }
        var r: [String: Int] = [:]
        if let merges = model["merges"] as? [[String]] {
            for (i, m) in merges.enumerated() where m.count == 2 { r[m[0] + " " + m[1]] = i }
        } else if let merges = model["merges"] as? [String] {
            for (i, m) in merges.enumerated() { r[m] = i }
        }
        ranks = r
        var sp: [String: Int] = [:]
        for t in (root["added_tokens"] as? [[String: Any]]) ?? [] {
            if let c = t["content"] as? String, let id = t["id"] as? Int { sp[c] = id; rev[id] = c }
        }
        special = sp
        specialIDs = Set(sp.values)
        idToToken = rev
        // The split pattern comes from the file, so it always matches the model's own tokenizer.
        var pattern = #"(?i:'s|'t|'re|'ve|'m|'ll|'d)|[^\r\n\p{L}\p{N}]?\p{L}+|\p{N}| ?[^\s\p{L}\p{N}]+[\r\n]*|\s*[\r\n]+|\s+(?!\S)|\s+"#
        if let pre = root["pre_tokenizer"] as? [String: Any],
           let list = pre["pretokenizers"] as? [[String: Any]],
           let split = list.first(where: { ($0["type"] as? String) == "Split" }),
           let pat = split["pattern"] as? [String: Any], let rx = pat["Regex"] as? String {
            pattern = rx
        }
        splitter = try NSRegularExpression(pattern: pattern)
        let keys = sp.keys.sorted { $0.count > $1.count }.map { NSRegularExpression.escapedPattern(for: $0) }
        specialSplitter = keys.isEmpty ? nil : try NSRegularExpression(pattern: keys.joined(separator: "|"))
        // GPT-2 byte <-> unicode table.
        var bs: [Int] = Array(33...126) + Array(161...172) + Array(174...255)
        var cs = bs
        var n = 0
        for b in 0..<256 where !bs.contains(b) { bs.append(b); cs.append(256 + n); n += 1 }
        var table = [Character](repeating: " ", count: 256)
        var back: [Character: UInt8] = [:]
        for (b, c) in zip(bs, cs) {
            let ch = Character(UnicodeScalar(c)!)
            table[b] = ch
            back[ch] = UInt8(b)
        }
        byteToChar = table
        charToByte = back
        imStart = sp["<|im_start|>"] ?? 151644
        imEnd = sp["<|im_end|>"] ?? 151645
        endOfText = sp["<|endoftext|>"] ?? 151643
    }

    func isSpecial(_ id: Int) -> Bool { specialIDs.contains(id) }

    func encode(_ text: String) -> [Int] {
        var out: [Int] = []
        let ns = text as NSString
        var cursor = 0
        let matches = specialSplitter?.matches(in: text, range: NSRange(location: 0, length: ns.length)) ?? []
        for m in matches {
            if m.range.location > cursor {
                out += encodeOrdinary(ns.substring(with: NSRange(location: cursor, length: m.range.location - cursor)))
            }
            if let id = special[ns.substring(with: m.range)] { out.append(id) }
            cursor = m.range.location + m.range.length
        }
        if cursor < ns.length { out += encodeOrdinary(ns.substring(from: cursor)) }
        return out
    }

    private func encodeOrdinary(_ raw: String) -> [Int] {
        let text = raw.precomposedStringWithCanonicalMapping   // NFC, as in tokenizer.json
        let ns = text as NSString
        var out: [Int] = []
        for m in splitter.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            let piece = ns.substring(with: m.range)
            lock.lock(); let hit = cache[piece]; lock.unlock()
            if let hit { out += hit; continue }
            let mapped = String(piece.utf8.map { byteToChar[Int($0)] })
            let ids = bpe(mapped)
            lock.lock(); if cache.count < 20_000 { cache[piece] = ids }; lock.unlock()
            out += ids
        }
        return out
    }

    private func bpe(_ word: String) -> [Int] {
        var parts = word.map { String($0) }
        if parts.count > 1 {
            while true {
                var best = Int.max
                var at = -1
                for i in 0..<(parts.count - 1) {
                    if let r = ranks[parts[i] + " " + parts[i + 1]], r < best { best = r; at = i }
                }
                if at < 0 { break }
                let a = parts[at], b = parts[at + 1]
                var merged: [String] = []
                merged.reserveCapacity(parts.count)
                var i = 0
                while i < parts.count {
                    if i < parts.count - 1, parts[i] == a, parts[i + 1] == b {
                        merged.append(a + b); i += 2
                    } else {
                        merged.append(parts[i]); i += 1
                    }
                }
                parts = merged
                if parts.count == 1 { break }
            }
        }
        return parts.map { vocab[$0] ?? 0 }
    }

    func decode(_ ids: [Int], skipSpecial: Bool = true) -> String {
        var bytes: [UInt8] = []
        var out = ""
        for id in ids {
            if specialIDs.contains(id) {
                if !bytes.isEmpty { out += String(decoding: bytes, as: UTF8.self); bytes.removeAll() }
                if !skipSpecial, let t = idToToken[id] { out += t }
                continue
            }
            guard let t = idToToken[id] else { continue }
            for ch in t { if let b = charToByte[ch] { bytes.append(b) } }
        }
        if !bytes.isEmpty { out += String(decoding: bytes, as: UTF8.self) }
        return out
    }
}
