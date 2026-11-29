import Foundation

/// Dense decoder: pre-norm, RMSNorm, grouped-query attention, half-split rotary, SwiGLU.
/// Weights are float32 after an exact dequant. No biases. The input and output embeddings are tied.
public struct InlyModel: Sendable {
    public let config: Config
    public let weights: [String: [Float]]

    public struct Config: Sendable {
        public var modelID: String
        public var vocab: Int
        public var dModel: Int
        public var layers: Int
        public var heads: Int
        public var kvHeads: Int
        public var headDim: Int
        public var ffn: Int
        public var maxSeq: Int
        public var eps: Float
        public var ropeTheta: Double
        public var format: String
        public var groupSize: Int
        public var bits: Int
        public var embedBits: Int
        public var bos: Int
        public var eos: Int
        public var endToken: Int
    }

    /// Built only from bytes `verify` already hashed. Nothing here reads the bundle again.
    public init(verified: InlyVerifiedBundle) throws {
        guard let configData = verified.files["config.json"],
              let tokenizerListed = verified.files["tokenizer.json"], !tokenizerListed.isEmpty else {
            throw InlyLoadError.configInvalid
        }
        let parsed = try Self.parseConfig(configData)
        guard let weightData = verified.files[parsed.weightsName] else { throw InlyLoadError.checksumMismatch }
        let tensors = try InlySafetensors.read(weightData).tensors
        let weights = try Self.materialize(tensors, config: parsed.config)
        try Self.validate(weights, config: parsed.config, stored: Set(tensors.keys))
        self.config = parsed.config
        self.weights = weights
    }

    public func dequantHex() -> [String: String] {
        var out: [String: String] = [:]
        for (name, values) in weights { out[name] = InlyF32.hex(values) }
        return out
    }

    public func forward(_ ids: [Int], cache: inout Cache) throws -> [[Float]] {
        let c = config
        guard !ids.isEmpty else { throw InlyLoadError.loadFailed }
        let tCount = ids.count
        let p0 = cache.length
        guard p0 + tCount <= c.maxSeq else { throw InlyLoadError.loadFailed }
        for id in ids where id < 0 || id >= c.vocab { throw InlyLoadError.loadFailed }
        let embed = try weight("tok_embeddings.weight")
        var x = [Float](repeating: 0, count: tCount * c.dModel)
        for (t, id) in ids.enumerated() {
            let row = id * c.dModel
            for i in 0..<c.dModel { x[t * c.dModel + i] = embed[row + i] }
        }
        let rope = ropeRows(from: p0, count: tCount)
        let scale = Float(1.0 / Double(c.headDim).squareRoot())
        let group = c.heads / c.kvHeads
        for layer in 0..<c.layers {
            let prefix = "layers.\(layer)."
            let h = rmsnorm(x, weight: try weight(prefix + "attn_norm.weight"), width: c.dModel, count: tCount)
            var q = project(h, matrix: try weight(prefix + "attn.q_proj.weight"), rows: c.heads * c.headDim, cols: c.dModel, count: tCount)
            var k = project(h, matrix: try weight(prefix + "attn.k_proj.weight"), rows: c.kvHeads * c.headDim, cols: c.dModel, count: tCount)
            let v = project(h, matrix: try weight(prefix + "attn.v_proj.weight"), rows: c.kvHeads * c.headDim, cols: c.dModel, count: tCount)
            ropeApply(&q, heads: c.heads, dim: c.headDim, count: tCount, rope: rope)
            ropeApply(&k, heads: c.kvHeads, dim: c.headDim, count: tCount, rope: rope)
            for t in 0..<tCount {
                for kv in 0..<c.kvHeads {
                    for d in 0..<c.headDim {
                        cache.k[cache.index(layer, kv, p0 + t, d)] = k[(t * c.kvHeads + kv) * c.headDim + d]
                        cache.v[cache.index(layer, kv, p0 + t, d)] = v[(t * c.kvHeads + kv) * c.headDim + d]
                    }
                }
            }
            var mixed = [Float](repeating: 0, count: tCount * c.heads * c.headDim)
            let seen = p0 + tCount
            for head in 0..<c.heads {
                let kv = head / group
                for t in 0..<tCount {
                    var scores = [Float](repeating: 0, count: seen)
                    let qBase = (t * c.heads + head) * c.headDim
                    var maxScore = -Float.infinity
                    for j in 0..<seen {
                        if j > p0 + t {
                            scores[j] = -Float.infinity
                            continue
                        }
                        var dot: Float = 0
                        for d in 0..<c.headDim {
                            dot += q[qBase + d] * cache.k[cache.index(layer, kv, j, d)]
                        }
                        let score = dot * scale
                        scores[j] = score
                        if score > maxScore { maxScore = score }
                    }
                    var denom: Float = 0
                    var exps = [Float](repeating: 0, count: seen)
                    for j in 0..<seen {
                        let e = exp(scores[j] - maxScore)
                        exps[j] = e
                        denom += e
                    }
                    let outBase = (t * c.heads + head) * c.headDim
                    for d in 0..<c.headDim {
                        var acc: Float = 0
                        for j in 0..<seen {
                            acc += (exps[j] / denom) * cache.v[cache.index(layer, kv, j, d)]
                        }
                        mixed[outBase + d] = acc
                    }
                }
            }
            let attended = project(mixed, matrix: try weight(prefix + "attn.o_proj.weight"), rows: c.dModel, cols: c.heads * c.headDim, count: tCount)
            for i in x.indices { x[i] += attended[i] }
            let ffnIn = rmsnorm(x, weight: try weight(prefix + "ffn_norm.weight"), width: c.dModel, count: tCount)
            let gate = project(ffnIn, matrix: try weight(prefix + "ffn.gate_proj.weight"), rows: c.ffn, cols: c.dModel, count: tCount)
            let up = project(ffnIn, matrix: try weight(prefix + "ffn.up_proj.weight"), rows: c.ffn, cols: c.dModel, count: tCount)
            var hidden = [Float](repeating: 0, count: tCount * c.ffn)
            for i in hidden.indices { hidden[i] = silu(gate[i]) * up[i] }
            let down = project(hidden, matrix: try weight(prefix + "ffn.down_proj.weight"), rows: c.dModel, cols: c.ffn, count: tCount)
            for i in x.indices { x[i] += down[i] }
        }
        cache.length = p0 + tCount
        x = rmsnorm(x, weight: try weight("final_norm.weight"), width: c.dModel, count: tCount)
        var logits = [[Float]](repeating: [], count: tCount)
        let table = embed
        for t in 0..<tCount {
            var row = [Float](repeating: 0, count: c.vocab)
            let base = t * c.dModel
            for v in 0..<c.vocab {
                var acc: Float = 0
                let ebase = v * c.dModel
                for i in 0..<c.dModel { acc += x[base + i] * table[ebase + i] }
                row[v] = acc
            }
            logits[t] = row
        }
        return logits
    }

    public func greedy(prompt: [Int], count: Int) throws -> [Int] {
        var cache = Cache(config)
        var logits = try forward(prompt, cache: &cache).last ?? []
        var out: [Int] = []
        for _ in 0..<count {
            let next = InlySampler.token(logits: logits, temperature: 0, topP: 1, u: 0)
            out.append(next)
            logits = try forward([next], cache: &cache).last ?? []
        }
        return out
    }

    public func sample(prompt: [Int], count: Int, temperature: Double, topP: Double, seed: UInt64) throws -> [Int] {
        var cache = Cache(config)
        var rng = InlySplitMix64(seed: seed)
        var logits = try forward(prompt, cache: &cache).last ?? []
        var out: [Int] = []
        for _ in 0..<count {
            let u = temperature == 0 ? 0 : rng.nextUnit()
            let next = InlySampler.token(logits: logits, temperature: temperature, topP: topP, u: u)
            out.append(next)
            logits = try forward([next], cache: &cache).last ?? []
        }
        return out
    }

    public struct Cache {
        var k: [Float]
        var v: [Float]
        var length: Int
        let layers: Int
        let kv: Int
        let maxSeq: Int
        let dim: Int

        init(_ config: Config) {
            layers = config.layers
            kv = config.kvHeads
            maxSeq = config.maxSeq
            dim = config.headDim
            let n = layers * kv * maxSeq * dim
            k = [Float](repeating: 0, count: n)
            v = [Float](repeating: 0, count: n)
            length = 0
        }

        func index(_ layer: Int, _ head: Int, _ pos: Int, _ dimIndex: Int) -> Int {
            (((layer * kv + head) * maxSeq + pos) * dim) + dimIndex
        }
    }

    private func weight(_ name: String) throws -> [Float] {
        guard let values = weights[name] else { throw InlyLoadError.tensorInvalid }
        return values
    }

    private func rmsnorm(_ x: [Float], weight: [Float], width: Int, count: Int) -> [Float] {
        var out = [Float](repeating: 0, count: x.count)
        let eps = config.eps
        for t in 0..<count {
            var mean: Float = 0
            let base = t * width
            for i in 0..<width { mean += x[base + i] * x[base + i] }
            mean /= Float(width)
            let scale = 1 / (mean + eps).squareRoot()
            for i in 0..<width { out[base + i] = (x[base + i] * scale) * weight[i] }
        }
        return out
    }

    private func project(_ x: [Float], matrix: [Float], rows: Int, cols: Int, count: Int) -> [Float] {
        var y = [Float](repeating: 0, count: count * rows)
        for t in 0..<count {
            for row in 0..<rows {
                var acc: Float = 0
                let wbase = row * cols
                let xbase = t * cols
                for col in 0..<cols { acc += matrix[wbase + col] * x[xbase + col] }
                y[t * rows + row] = acc
            }
        }
        return y
    }

    private func silu(_ z: Float) -> Float { z / (1 + exp(-z)) }

    private func ropeRows(from start: Int, count: Int) -> (cos: [Float], sin: [Float]) {
        let half = config.headDim / 2
        var cosTable = [Float](repeating: 0, count: count * half)
        var sinTable = [Float](repeating: 0, count: count * half)
        for t in 0..<count {
            let position = Double(start + t)
            for i in 0..<half {
                let inv = pow(config.ropeTheta, Double(-2 * i) / Double(config.headDim))
                let angle = position * inv
                cosTable[t * half + i] = Float(cos(angle))
                sinTable[t * half + i] = Float(sin(angle))
            }
        }
        return (cosTable, sinTable)
    }

    private func ropeApply(_ x: inout [Float], heads: Int, dim: Int, count: Int, rope: (cos: [Float], sin: [Float])) {
        let half = dim / 2
        for t in 0..<count {
            for head in 0..<heads {
                let base = (t * heads + head) * dim
                for i in 0..<half {
                    let c = rope.cos[t * half + i]
                    let s = rope.sin[t * half + i]
                    let a = x[base + i]
                    let b = x[base + half + i]
                    x[base + i] = a * c - b * s
                    x[base + half + i] = b * c + a * s
                }
            }
        }
    }

    static func parseConfig(_ data: Data) throws -> (config: Config, weightsName: String) {
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              json["architecture"] as? String == "inly-dense-v0",
              json["rope_style"] as? String == "half_split",
              json["activation"] as? String == "silu",
              json["tie_embeddings"] as? Bool == true,
              json["attention_bias"] as? Bool == false,
              json["mlp_bias"] as? Bool == false,
              let modelID = json["model_id"] as? String,
              let vocab = int(json["vocab_size"]),
              let dModel = int(json["d_model"]),
              let layers = int(json["n_layers"]),
              let heads = int(json["n_heads"]),
              let kv = int(json["n_kv_heads"]),
              let headDim = int(json["head_dim"]),
              let ffn = int(json["ffn_dim"]),
              let maxSeq = int(json["max_seq_len"]),
              let format = json["weights_format"] as? String,
              let weightsName = json["weights"] as? String,
              weightsName == "model.safetensors",
              heads % kv == 0, dModel == heads * headDim else {
            throw InlyLoadError.configInvalid
        }
        let version = modelID.dropFirst("inly-scratch-".count)
        guard modelID.hasPrefix("inly-scratch-"), !version.isEmpty,
              version.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" || $0 == "." }) else {
            throw InlyLoadError.configInvalid
        }
        let quant = json["quant"] as? [String: Any]
        if format == "int4" || format == "int8" {
            guard quant?["scheme"] as? String == "inly-affine-gs-v1", int(quant?["group_size"]) == 64 else {
                throw InlyLoadError.configInvalid
            }
        }
        let bos = int(json["bos_token_id"]) ?? 1
        let eos = int(json["eos_token_id"]) ?? 2
        let pad = int(json["pad_token_id"]) ?? 0
        let endToken = int(json["end_token_id"]) ?? 6
        guard bos == 1, eos == 2, pad == 0, endToken == 6 else { throw InlyLoadError.configInvalid }
        let config = Config(
            modelID: modelID, vocab: vocab, dModel: dModel, layers: layers, heads: heads, kvHeads: kv,
            headDim: headDim, ffn: ffn, maxSeq: maxSeq, eps: float(json["rms_norm_eps"]) ?? 1e-5,
            ropeTheta: Double(float(json["rope_theta"]) ?? 10000), format: format,
            groupSize: int(quant?["group_size"]) ?? 64, bits: int(quant?["bits"]) ?? 0,
            embedBits: int(quant?["embed_bits"]) ?? 0, bos: bos, eos: eos, endToken: endToken
        )
        return (config, weightsName)
    }

    private static func materialize(_ tensors: [String: InlyTensor], config c: Config) throws -> [String: [Float]] {
        var out: [String: [Float]] = [:]
        for (name, shape) in logicalShapes(c) {
            if let tensor = tensors[name] {
                let values = try InlySafetensors.f32(tensor)
                guard values.count == shape.reduce(1, *) else { throw InlyLoadError.tensorInvalid }
                out[name] = values
            } else {
                let base = String(name.dropLast(".weight".count))
                guard let packed = tensors[base + ".qweight"], let scales = tensors[base + ".scales"], let zeros = tensors[base + ".zeros"] else {
                    throw InlyLoadError.tensorInvalid
                }
                let bits = name == "tok_embeddings.weight" ? c.embedBits : c.bits
                out[name] = try dequant(packed: packed, scales: scales, zeros: zeros, bits: bits, group: c.groupSize, shape: shape)
            }
        }
        return out
    }

    private static func validate(_ weights: [String: [Float]], config: Config, stored: Set<String>) throws {
        let names = Set(logicalShapes(config).map(\.0))
        guard Set(weights.keys) == names else { throw InlyLoadError.tensorInvalid }
        var allowed = names
        if config.format == "int8" || config.format == "int4" {
            allowed = []
            for name in names {
                if name.hasSuffix("norm.weight") {
                    allowed.insert(name)
                } else {
                    let base = String(name.dropLast(".weight".count))
                    allowed.formUnion([base + ".qweight", base + ".scales", base + ".zeros"])
                }
            }
        }
        guard stored.isSubset(of: allowed) else { throw InlyLoadError.tensorInvalid }
    }

    private static func logicalShapes(_ c: Config) -> [(String, [Int])] {
        var names: [(String, [Int])] = [("tok_embeddings.weight", [c.vocab, c.dModel])]
        for layer in 0..<c.layers {
            let p = "layers.\(layer)."
            names += [
                (p + "attn_norm.weight", [c.dModel]),
                (p + "attn.q_proj.weight", [c.heads * c.headDim, c.dModel]),
                (p + "attn.k_proj.weight", [c.kvHeads * c.headDim, c.dModel]),
                (p + "attn.v_proj.weight", [c.kvHeads * c.headDim, c.dModel]),
                (p + "attn.o_proj.weight", [c.dModel, c.heads * c.headDim]),
                (p + "ffn_norm.weight", [c.dModel]),
                (p + "ffn.gate_proj.weight", [c.ffn, c.dModel]),
                (p + "ffn.up_proj.weight", [c.ffn, c.dModel]),
                (p + "ffn.down_proj.weight", [c.dModel, c.ffn]),
            ]
        }
        names.append(("final_norm.weight", [c.dModel]))
        return names
    }

    /// w = Float32(scale_f16) * Float32(q - zero). One binary32 multiply.
    private static func dequant(packed: InlyTensor, scales: InlyTensor, zeros: InlyTensor, bits: Int, group: Int, shape: [Int]) throws -> [Float] {
        guard shape.count == 2 else { throw InlyLoadError.tensorInvalid }
        let rows = shape[0]
        let cols = shape[1]
        let q = try unpack(packed, bits: bits, rows: rows, cols: cols)
        let scaleF = try InlySafetensors.f32(scales)
        let zeroB = try InlySafetensors.u8(zeros)
        let groups = cols / group
        guard q.count == rows * cols, scaleF.count == rows * groups, zeroB.count == rows * groups else {
            throw InlyLoadError.tensorInvalid
        }
        var out = [Float](repeating: 0, count: rows * cols)
        for row in 0..<rows {
            for col in 0..<cols {
                let g = col / group
                let scale = scaleF[row * groups + g]
                let zero = Int(zeroB[row * groups + g])
                let code = Int(q[row * cols + col])
                out[row * cols + col] = scale * Float(code - zero)
            }
        }
        return out
    }

    private static func unpack(_ tensor: InlyTensor, bits: Int, rows: Int, cols: Int) throws -> [UInt8] {
        let raw = try InlySafetensors.u8(tensor)
        if bits == 8 {
            guard raw.count == rows * cols else { throw InlyLoadError.tensorInvalid }
            return raw
        }
        guard bits == 4, raw.count == rows * (cols / 2) else { throw InlyLoadError.tensorInvalid }
        var out = [UInt8](repeating: 0, count: rows * cols)
        for row in 0..<rows {
            for pair in 0..<(cols / 2) {
                let byte = raw[row * (cols / 2) + pair]
                out[row * cols + pair * 2] = byte & 0x0F
                out[row * cols + pair * 2 + 1] = byte >> 4
            }
        }
        return out
    }

    private static func int(_ value: Any?) -> Int? {
        if let n = value as? Int { return n }
        if let n = value as? NSNumber { return n.intValue }
        return nil
    }

    private static func float(_ value: Any?) -> Float? {
        if let n = value as? Double { return Float(n) }
        if let n = value as? NSNumber { return n.floatValue }
        return nil
    }
}
