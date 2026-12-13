// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
//
// Research's on-phone memory classifier (Inly-made logistic regression). lr-v2 is kept and unchanged.
// The default is lr-v4b: a 6-way head plus a memory-vs-other gate that may flip a memory label to `other`
// only when P(memory) < 0.10. Inference is local (no network). Hub still owns every confirm, including forget_all.

import Foundation

/// Bundled weight sets. `v2` is the earlier head-only model and is not deleted. `v4b` is the default.
nonisolated enum InlyMindMemoryLRVersion: String, Sendable {
    case v2 = "lr-v2"
    case v4b = "lr-v4b"
}

/// One scored message: the head's six probabilities, P(memory) from the gate (1 for v2), and the label after the gate.
nonisolated struct InlyMindMemoryLRScore: Equatable, Sendable {
    let head: InlyMindMemoryLabel
    let label: InlyMindMemoryLabel
    let probs: [Double]
    let pMemory: Double
    let gateFlip: Bool
    let tau: Double
}

/// Hashed n-gram logistic regression, ported from Research's `feat.py`. Weights are fp16, scores accumulate in fp32.
nonisolated struct InlyMindMemoryLRClassifier: InlyMindMemoryClassifier {
    static let defaultVersion: InlyMindMemoryLRVersion = .v4b
    static let featureCount = 65536
    static let labelCount = 6
    /// Model output strings, in column order. Hub's `list` label is the model's `list_memories`.
    static let modelLabels = ["remember", "list_memories", "forget_last", "forget_specific", "forget_all", "other"]

    let version: InlyMindMemoryLRVersion
    private let W: [Float]
    private let b: [Float]
    private let G: [Float]?
    private let gb: Float
    let tau: Float

    init(version: InlyMindMemoryLRVersion, W: [Float], b: [Float], G: [Float]?, gb: Float, tau: Float) {
        precondition(W.count == Self.featureCount * Self.labelCount)
        precondition(b.count == Self.labelCount)
        if let G { precondition(G.count == Self.featureCount) }
        self.version = version
        self.W = W
        self.b = b
        self.G = G
        self.gb = gb
        self.tau = tau
    }

    init(version: InlyMindMemoryLRVersion = .v4b, root: URL? = nil) throws {
        let loaded = try Self.loadWeights(version, root: root)
        self.init(version: version, W: loaded.W, b: loaded.b, G: loaded.G, gb: loaded.gb, tau: loaded.tau)
    }

    /// Production default: lr-v4b from the app bundle or `INLY_HUB_ROOT`. Falls back to the rules classifier
    /// only if the weight files are missing (so the chat still opens).
    static func bundled(_ version: InlyMindMemoryLRVersion = .v4b) -> InlyMindMemoryClassifier {
        (try? InlyMindMemoryLRClassifier(version: version)) ?? InlyMindMemoryRulesClassifier()
    }

    func classify(_ text: String) -> InlyMindMemoryClassification {
        let s = score(text)
        let conf = s.gateFlip ? max(0, min(1, 1 - s.pMemory)) : s.probs[Self.index(s.label)]
        return .init(s.label, confidence: conf)
    }

    func score(_ text: String) -> InlyMindMemoryLRScore {
        let (idx, val) = Self.features(text)
        var logits = b
        for (i, v) in zip(idx, val) {
            let base = i * Self.labelCount
            for k in 0..<Self.labelCount { logits[k] += v * W[base + k] }
        }
        let probs = Self.softmax(logits)
        var headIdx = 0
        var best = probs[0]
        for k in 1..<Self.labelCount where probs[k] > best { best = probs[k]; headIdx = k }
        let head = Self.label(at: headIdx)
        var pMemory = 1.0
        var gateFlip = false
        var out = head
        if let G {
            var acc = gb
            for (i, v) in zip(idx, val) { acc += v * G[i] }
            pMemory = Double(1 / (1 + exp(-acc)))
            if head != .other && pMemory < Double(tau) {
                out = .other
                gateFlip = true
            }
        }
        return InlyMindMemoryLRScore(
            head: head, label: out,
            probs: probs.map(Double.init), pMemory: pMemory,
            gateFlip: gateFlip, tau: Double(tau)
        )
    }

    // MARK: Featurizer (feat.py)

    static func normalize(_ s: String) -> String {
        var t = s.lowercased()
            .replacingOccurrences(of: "'", with: "")
            .replacingOccurrences(of: "\u{2019}", with: "")
        var out = ""
        out.reserveCapacity(t.count)
        for ch in t.unicodeScalars {
            let v = ch.value
            let ok = (v >= 97 && v <= 122) || (v >= 48 && v <= 57) || v == 32
            out.append(ok ? Character(ch) : " ")
        }
        return out.split(whereSeparator: { $0 == " " }).joined(separator: " ")
    }

    static func fnv1a(_ bytes: [UInt8]) -> UInt32 {
        var h: UInt32 = 0x811C9DC5
        for c in bytes {
            h ^= UInt32(c)
            h = h &* 0x01000193
        }
        return h
    }

    /// Distinct hashed indices in ascending order, and their (1+ln count)/L2 values, matching `feat.sparse`.
    static func features(_ text: String) -> ([Int], [Float]) {
        let t = normalize(text)
        var grams: [String] = []
        let words = t.isEmpty ? [] : t.split(separator: " ").map(String.init)
        for w in words { grams.append("w:" + w) }
        if words.count >= 2 {
            for i in 0..<(words.count - 1) { grams.append("b:" + words[i] + " " + words[i + 1]) }
        }
        let padded = " " + t + " "
        let chars = Array(padded)
        for n in 2...5 where chars.count >= n {
            for i in 0...(chars.count - n) {
                grams.append("c:" + String(chars[i..<(i + n)]))
            }
        }
        var counts: [Int: Int] = [:]
        for g in grams {
            let i = Int(fnv1a(Array(g.utf8)) % UInt32(featureCount))
            counts[i, default: 0] += 1
        }
        let idx = counts.keys.sorted()
        var sum = 0.0
        var raw: [Float] = []
        raw.reserveCapacity(idx.count)
        for i in idx {
            let x = 1 + log(Double(counts[i]!))
            raw.append(Float(x))
            sum += x * x
        }
        let norm = Float(sum.squareRoot() == 0 ? 1 : sum.squareRoot())
        return (idx, raw.map { $0 / norm })
    }

    static func softmax(_ z: [Float]) -> [Float] {
        let m = z.max() ?? 0
        let e = z.map { exp($0 - m) }
        let s = e.reduce(0, +)
        return s == 0 ? e : e.map { $0 / s }
    }

    static func label(at i: Int) -> InlyMindMemoryLabel {
        switch i {
        case 0: return .remember
        case 1: return .list
        case 2: return .forgetLast
        case 3: return .forgetSpecific
        case 4: return .forgetAll
        default: return .other
        }
    }

    static func index(_ label: InlyMindMemoryLabel) -> Int {
        switch label {
        case .remember: return 0
        case .list: return 1
        case .forgetLast: return 2
        case .forgetSpecific: return 3
        case .forgetAll: return 4
        case .other: return 5
        }
    }

    static func hubLabel(_ model: String) -> InlyMindMemoryLabel {
        if model == "list_memories" { return .list }
        return InlyMindMemoryLabel(rawValue: model) ?? .other
    }

    // MARK: Weights

    private struct Loaded {
        var W: [Float]; var b: [Float]; var G: [Float]?; var gb: Float; var tau: Float
    }

    private static func loadWeights(_ version: InlyMindMemoryLRVersion, root: URL?) throws -> Loaded {
        let W = try loadFP16(named: "InlyMindMemoryLR-\(short(version))-W.fp16.bin", count: featureCount * labelCount, root: root)
        let b = try loadFP32(named: "InlyMindMemoryLR-\(short(version))-b.fp32.bin", count: labelCount, root: root)
        switch version {
        case .v2:
            return Loaded(W: W, b: b, G: nil, gb: 0, tau: 0)
        case .v4b:
            let G = try loadFP16(named: "InlyMindMemoryLR-v4b-G.fp16.bin", count: featureCount, root: root)
            let gate = try loadFP32(named: "InlyMindMemoryLR-v4b-gate.fp32.bin", count: 2, root: root)
            return Loaded(W: W, b: b, G: G, gb: gate[0], tau: gate[1])
        }
    }

    private static func short(_ v: InlyMindMemoryLRVersion) -> String {
        switch v { case .v2: return "v2"; case .v4b: return "v4b" }
    }

    static func resourceURL(_ name: String, root: URL?) -> URL? {
        if let root {
            let u = root.appendingPathComponent("InlyHub/Hub/InlyMindMemory/Resources/\(name)")
            if FileManager.default.fileExists(atPath: u.path) { return u }
        }
        if let env = ProcessInfo.processInfo.environment["INLY_HUB_ROOT"] {
            let u = URL(fileURLWithPath: env).appendingPathComponent("InlyHub/Hub/InlyMindMemory/Resources/\(name)")
            if FileManager.default.fileExists(atPath: u.path) { return u }
        }
        let n = (name as NSString).deletingPathExtension
        let ext = (name as NSString).pathExtension
        if let u = Bundle.main.url(forResource: n, withExtension: ext) { return u }
        if let u = Bundle.main.url(forResource: n, withExtension: ext, subdirectory: "InlyMindMemory/Resources") { return u }
        if let u = Bundle.main.url(forResource: n, withExtension: ext, subdirectory: "Resources") { return u }
        return nil
    }

    private static func loadFP16(named name: String, count: Int, root: URL?) throws -> [Float] {
        let url = try urlFor(name, root: root)
        let data = try Data(contentsOf: url)
        guard data.count == count * MemoryLayout<Float16>.size else {
            throw LRError.badSize(name: name, expected: count * 2, actual: data.count)
        }
        return data.withUnsafeBytes { raw in
            let src = raw.bindMemory(to: Float16.self)
            var out = [Float](repeating: 0, count: count)
            for i in 0..<count { out[i] = Float(src[i]) }
            return out
        }
    }

    private static func loadFP32(named name: String, count: Int, root: URL?) throws -> [Float] {
        let url = try urlFor(name, root: root)
        let data = try Data(contentsOf: url)
        guard data.count == count * MemoryLayout<Float>.size else {
            throw LRError.badSize(name: name, expected: count * 4, actual: data.count)
        }
        return data.withUnsafeBytes { raw in
            Array(raw.bindMemory(to: Float.self).prefix(count))
        }
    }

    private static func urlFor(_ name: String, root: URL?) throws -> URL {
        if let u = resourceURL(name, root: root) { return u }
        throw LRError.missing(name)
    }

    enum LRError: Error {
        case missing(String)
        case badSize(name: String, expected: Int, actual: Int)
    }
}
