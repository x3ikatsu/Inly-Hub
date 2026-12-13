// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// The on-device index: keyword (BM25) plus an optional on-device embedding, over passages of masked records.
// Rebuilt in memory from the records folder. Nothing is sent anywhere, and no outside model is used.

#if !INLY_ADMIN
#error("InlyAdmin/ code is admin-only: it must be built by the InlyAdmin target with INLY_ADMIN defined.")
#endif

import Foundation

/// A tiny deterministic embedding (hashed word and word-pair features). A stand-in that proves the embedding path works
/// end to end; Research's own on-device model can replace it behind the same protocol.
public struct HashingEmbedder: RecordsEmbedder {
    public let dimensions: Int
    public init(dimensions: Int = 256) { self.dimensions = max(16, dimensions) }

    public func embed(_ text: String) -> [Float] {
        var v = [Float](repeating: 0, count: dimensions)
        let toks = RecordsText.indexTokens(text)
        func add(_ s: String, _ w: Float) {
            // FNV-1a: stable across launches, unlike Swift's randomly seeded hasher.
            var h: UInt64 = 0xcbf29ce484222325
            for b in s.utf8 { h ^= UInt64(b); h = h &* 0x100000001b3 }
            let idx = Int(h % UInt64(dimensions))
            v[idx] += ((h >> 33) & 1) == 0 ? w : -w
        }
        for (i, t) in toks.enumerated() {
            add(t, 1)
            if i + 1 < toks.count { add(t + " " + toks[i + 1], 0.5) }
        }
        let norm = v.reduce(0) { $0 + $1 * $1 }.squareRoot()
        if norm > 0 { for i in v.indices { v[i] /= norm } }
        return v
    }
}

public struct LocalRecordsIndex: RecordsIndex {
    private struct Passage: Sendable {
        var recordIndex: Int
        var lines: [String]
        var tf: [String: Int]
        var length: Int
        var vector: [Float]
    }

    private let records: [Record]
    private let passages: [Passage]
    private let docFreq: [String: Int]
    private let avgLength: Double
    private let embedder: (any RecordsEmbedder)?
    private let recordTokens: [Set<String>]

    public var recordCount: Int { records.count }

    /// Minimum score for a keyword hit to count when the index also ranks by embedding.
    private static let k1 = 1.2
    private static let b = 0.75

    public init(records input: [Record], embedder: (any RecordsEmbedder)? = nil) {
        // Secrets are masked before anything is indexed: the index never holds a full card number or token.
        // The same text stored twice (a copied file) is one record, so an answer never cites two identical sources.
        var seenBodies = Set<String>()
        var recs: [Record] = []
        for r in input.map({ $0.masked }) where seenBodies.insert(r.kind.rawValue + "\u{1}" + r.body).inserted { recs.append(r) }
        var passages: [Passage] = []
        var recTokens: [Set<String>] = []
        for (ri, r) in recs.enumerated() {
            let titleTokens = RecordsText.indexTokens(r.title + " " + r.kind.phrase)
            var all = Set(titleTokens)
            for block in LocalRecordsIndex.blocks(of: r.body) {
                var tf: [String: Int] = [:]
                for t in RecordsText.indexTokens(block.joined(separator: " ")) + titleTokens { tf[t, default: 0] += 1 }
                all.formUnion(tf.keys)
                let vec = embedder?.embed(r.title + " " + block.joined(separator: " ")) ?? []
                passages.append(Passage(recordIndex: ri, lines: block, tf: tf, length: tf.values.reduce(0, +), vector: vec))
            }
            recTokens.append(all)
        }
        var df: [String: Int] = [:]
        for p in passages { for k in p.tf.keys { df[k, default: 0] += 1 } }
        self.records = recs
        self.passages = passages
        self.docFreq = df
        self.avgLength = passages.isEmpty ? 1 : max(1, Double(passages.reduce(0) { $0 + $1.length }) / Double(passages.count))
        self.embedder = embedder
        self.recordTokens = recTokens
    }

    /// Paragraphs (blank-line separated); long paragraphs become overlapping windows of 6 lines.
    private static func blocks(of body: String) -> [[String]] {
        var out: [[String]] = []
        var cur: [String] = []
        func flush() {
            guard !cur.isEmpty else { return }
            let lines = RecordsText.lines(of: cur.joined(separator: "\n"))
            if lines.count <= 8 { out.append(lines) }
            else {
                var s = 0
                while s < lines.count {
                    out.append(Array(lines[s..<min(lines.count, s + 6)]))
                    if s + 6 >= lines.count { break }
                    s += 4
                }
            }
            cur = []
        }
        for raw in body.components(separatedBy: "\n") {
            if raw.trimmingCharacters(in: .whitespaces).isEmpty { flush() } else { cur.append(raw) }
        }
        flush()
        return out
    }

    private func idf(_ term: RecordsText.QueryTerm) -> Double {
        // Passages holding the term or any of its alternatives (the largest single count: a close lower bound, and fast).
        let df = term.alternatives.map { docFreq[$0] ?? 0 }.max() ?? 0
        let n = Double(max(passages.count, 1))
        return log(1 + (n - Double(df) + 0.5) / (Double(df) + 0.5))
    }

    public func search(_ question: String, limit: Int) -> [Retrieval] {
        let terms = RecordsText.queryTerms(question)
        guard !terms.isEmpty, !passages.isEmpty else { return [] }
        let weights = terms.map { idf($0) }
        let totalWeight = weights.reduce(0, +)
        guard totalWeight > 0 else { return [] }
        let topIndex = weights.indices.max(by: { weights[$0] < weights[$1] }) ?? 0
        let qVec = embedder?.embed(question) ?? []
        let intent = RecordsText.intent(question)

        var best: [Int: (passage: Int, rank: Double)] = [:]
        for (pi, p) in passages.enumerated() {
            var bm = 0.0
            for (ti, t) in terms.enumerated() {
                let tf = Double(t.alternatives.reduce(0) { $0 + (p.tf[$1] ?? 0) })
                if tf == 0 { continue }
                let norm = tf + LocalRecordsIndex.k1 * (1 - LocalRecordsIndex.b + LocalRecordsIndex.b * Double(p.length) / avgLength)
                bm += weights[ti] * (tf * (LocalRecordsIndex.k1 + 1)) / norm
            }
            var rank = bm
            if !qVec.isEmpty, qVec.count == p.vector.count {
                var dot: Float = 0
                for i in qVec.indices { dot += qVec[i] * p.vector[i] }
                // Meaning only reorders passages that already share words with the question.
                if bm > 0 { rank += 0.5 * Double(max(0, dot)) * totalWeight }
            }
            if rank <= 0 { continue }
            if let cur = best[p.recordIndex], cur.rank >= rank { continue }
            best[p.recordIndex] = (pi, rank)
        }

        var out: [Retrieval] = []
        for (ri, hit) in best {
            let p = passages[hit.passage]
            // Coverage: which question terms this record's passage (plus its title) accounts for.
            let covered = Set(p.tf.keys)
            var matched = 0.0
            var topMatched = false
            for (ti, t) in terms.enumerated() where t.alternatives.contains(where: { covered.contains($0) }) {
                matched += weights[ti]
                if ti == topIndex { topMatched = true }
            }
            var confidence = matched / totalWeight
            // The rarest thing asked about must be present, or the passage is only a lookalike.
            if !topMatched { confidence = min(confidence, 0.4) }
            let lineScores: [Double] = p.lines.map { line in
                let toks = Set(RecordsText.indexTokens(line))
                var s = 0.0
                for (ti, t) in terms.enumerated() where t.alternatives.contains(where: { toks.contains($0) }) { s += weights[ti] }
                return s
            }
            out.append(Retrieval(record: records[ri], lines: p.lines, lineScores: lineScores, rank: hit.rank, confidence: confidence, intent: intent))
        }
        // Rank by keyword score, favouring passages that cover more of the question.
        out.sort { $0.rank * (0.25 + $0.confidence) > $1.rank * (0.25 + $1.confidence) }
        return Array(out.prefix(limit))
    }
}
