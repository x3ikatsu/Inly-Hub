// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Retired weights code kept so the Admin target still builds. Not the public Inly SI engine.
// Public line: Inly SI runs on your iPhone using IBM's open Granite 4.0 Micro model. When the model isn't available, Inly SI uses its built-in replies.
// Layer code follows an upstream MLX language-model file (MIT), with one addition: it can return the
// hidden state after the first N blocks, which the value probe (UnsureGate) reads.

#if canImport(MLX)
import Foundation
import MLX
import MLXNN

nonisolated struct InlySIQwen3Config: Codable, Sendable {
    struct Quant: Codable, Sendable {
        var groupSize: Int
        var bits: Int
        enum CodingKeys: String, CodingKey { case groupSize = "group_size", bits }
    }
    var hiddenSize: Int
    var hiddenLayers: Int
    var intermediateSize: Int
    var attentionHeads: Int
    var kvHeads: Int
    var headDim: Int
    var rmsNormEps: Float
    var vocabularySize: Int
    var ropeTheta: Float
    var tieWordEmbeddings: Bool
    var quantization: Quant?
    enum CodingKeys: String, CodingKey {
        case hiddenSize = "hidden_size", hiddenLayers = "num_hidden_layers", intermediateSize = "intermediate_size"
        case attentionHeads = "num_attention_heads", kvHeads = "num_key_value_heads", headDim = "head_dim"
        case rmsNormEps = "rms_norm_eps", vocabularySize = "vocab_size", ropeTheta = "rope_theta"
        case tieWordEmbeddings = "tie_word_embeddings", quantization
    }
}

nonisolated final class InlySIKVCache {
    var keys: MLXArray?
    var values: MLXArray?
    var offset = 0
    func update(_ k: MLXArray, _ v: MLXArray) -> (MLXArray, MLXArray) {
        if let pk = keys, let pv = values {
            keys = concatenated([pk, k], axis: 2)
            values = concatenated([pv, v], axis: 2)
        } else {
            keys = k
            values = v
        }
        offset += k.dim(2)
        return (keys!, values!)
    }
}

nonisolated final class InlySIAttention: Module {
    let heads: Int
    let kvHeads: Int
    let scale: Float
    @ModuleInfo(key: "q_proj") var wq: Linear
    @ModuleInfo(key: "k_proj") var wk: Linear
    @ModuleInfo(key: "v_proj") var wv: Linear
    @ModuleInfo(key: "o_proj") var wo: Linear
    @ModuleInfo(key: "q_norm") var qNorm: RMSNorm
    @ModuleInfo(key: "k_norm") var kNorm: RMSNorm
    let rope: RoPE

    init(_ c: InlySIQwen3Config) {
        heads = c.attentionHeads
        kvHeads = c.kvHeads
        scale = pow(Float(c.headDim), -0.5)
        _wq.wrappedValue = Linear(c.hiddenSize, heads * c.headDim, bias: false)
        _wk.wrappedValue = Linear(c.hiddenSize, kvHeads * c.headDim, bias: false)
        _wv.wrappedValue = Linear(c.hiddenSize, kvHeads * c.headDim, bias: false)
        _wo.wrappedValue = Linear(heads * c.headDim, c.hiddenSize, bias: false)
        _qNorm.wrappedValue = RMSNorm(dimensions: c.headDim, eps: c.rmsNormEps)
        _kNorm.wrappedValue = RMSNorm(dimensions: c.headDim, eps: c.rmsNormEps)
        rope = RoPE(dimensions: c.headDim, traditional: false, base: c.ropeTheta)
        super.init()
    }

    func callAsFunction(_ x: MLXArray, cache: InlySIKVCache) -> MLXArray {
        let b = x.dim(0), l = x.dim(1)
        var q = qNorm(wq(x).reshaped(b, l, heads, -1)).transposed(0, 2, 1, 3)
        var k = kNorm(wk(x).reshaped(b, l, kvHeads, -1)).transposed(0, 2, 1, 3)
        var v = wv(x).reshaped(b, l, kvHeads, -1).transposed(0, 2, 1, 3)
        q = rope(q, offset: cache.offset)
        k = rope(k, offset: cache.offset)
        (k, v) = cache.update(k, v)
        let o = MLXFast.scaledDotProductAttention(
            queries: q, keys: k, values: v, scale: scale, mask: l > 1 ? .causal : .none)
        return wo(o.transposed(0, 2, 1, 3).reshaped(b, l, -1))
    }
}

nonisolated final class InlySIMLP: Module, UnaryLayer {
    @ModuleInfo(key: "gate_proj") var gate: Linear
    @ModuleInfo(key: "down_proj") var down: Linear
    @ModuleInfo(key: "up_proj") var up: Linear
    init(_ c: InlySIQwen3Config) {
        _gate.wrappedValue = Linear(c.hiddenSize, c.intermediateSize, bias: false)
        _down.wrappedValue = Linear(c.intermediateSize, c.hiddenSize, bias: false)
        _up.wrappedValue = Linear(c.hiddenSize, c.intermediateSize, bias: false)
        super.init()
    }
    func callAsFunction(_ x: MLXArray) -> MLXArray { down(silu(gate(x)) * up(x)) }
}

nonisolated final class InlySIBlock: Module {
    @ModuleInfo(key: "self_attn") var attention: InlySIAttention
    let mlp: InlySIMLP
    @ModuleInfo(key: "input_layernorm") var inputNorm: RMSNorm
    @ModuleInfo(key: "post_attention_layernorm") var postNorm: RMSNorm
    init(_ c: InlySIQwen3Config) {
        _attention.wrappedValue = InlySIAttention(c)
        mlp = InlySIMLP(c)
        _inputNorm.wrappedValue = RMSNorm(dimensions: c.hiddenSize, eps: c.rmsNormEps)
        _postNorm.wrappedValue = RMSNorm(dimensions: c.hiddenSize, eps: c.rmsNormEps)
        super.init()
    }
    func callAsFunction(_ x: MLXArray, cache: InlySIKVCache) -> MLXArray {
        let h = x + attention(inputNorm(x), cache: cache)
        return h + mlp(postNorm(h))
    }
}

nonisolated final class InlySIInner: Module {
    @ModuleInfo(key: "embed_tokens") var embed: Embedding
    let layers: [InlySIBlock]
    let norm: RMSNorm
    init(_ c: InlySIQwen3Config) {
        _embed.wrappedValue = Embedding(embeddingCount: c.vocabularySize, dimensions: c.hiddenSize)
        layers = (0..<c.hiddenLayers).map { _ in InlySIBlock(c) }
        norm = RMSNorm(dimensions: c.hiddenSize, eps: c.rmsNormEps)
        super.init()
    }
}

nonisolated final class InlySIQwen3: Module {
    let config: InlySIQwen3Config
    let model: InlySIInner

    init(_ c: InlySIQwen3Config) {
        config = c
        model = InlySIInner(c)
        super.init()
    }

    func makeCache() -> [InlySIKVCache] { (0..<config.hiddenLayers).map { _ in InlySIKVCache() } }

    /// Next-token logits for `tokens` (shape [1, L]), advancing `cache`.
    func logits(_ tokens: MLXArray, cache: [InlySIKVCache]) -> MLXArray {
        var h = model.embed(tokens)
        for (i, layer) in model.layers.enumerated() { h = layer(h, cache: cache[i]) }
        h = model.norm(h)
        return model.embed.asLinear(h)
    }

    /// Hidden state of the last token after the first `blocks` decoder blocks (HF `hidden_states[blocks]`).
    func hiddenState(_ tokens: [Int], blocks: Int) -> [Float] {
        let n = max(0, min(blocks, config.hiddenLayers))
        var h = model.embed(MLXArray(tokens.map { Int32($0) }).reshaped(1, tokens.count))
        let caches = (0..<n).map { _ in InlySIKVCache() }
        for i in 0..<n { h = model.layers[i](h, cache: caches[i]) }
        let last = h[0, tokens.count - 1].asType(.float32)
        eval(last)
        return last.asArray(Float.self)
    }

    static func load(directory: URL) throws -> InlySIQwen3 {
        let cfg = try JSONDecoder().decode(InlySIQwen3Config.self, from: Data(contentsOf: directory.appendingPathComponent("config.json")))
        let m = InlySIQwen3(cfg)
        var weights: [String: MLXArray] = [:]
        let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "safetensors" }
        for f in files { for (k, v) in try loadArrays(url: f) { weights[k] = v } }
        weights = weights.filter { !$0.key.contains("rotary_emb") && !$0.key.hasPrefix("lm_head") }
        if let q = cfg.quantization {
            quantize(model: m, groupSize: q.groupSize, bits: q.bits) { path, _ in weights[path + ".scales"] != nil }
        }
        try m.update(parameters: ModuleParameters.unflattened(weights), verify: [.all])
        eval(m)
        return m
    }
}

/// Small sampler: temperature + top-p, as in the offline rollouts that trained the probe.
nonisolated enum InlySISampler {
    static func sample(_ logits: MLXArray, temperature: Float, topP: Float) -> Int {
        let l = logits.reshaped(-1).asType(.float32)
        if temperature <= 0 { return argMax(l).item(Int.self) }
        let probs = softmax(l / temperature, axis: -1)
        let order = argSort(-probs, axis: -1)
        let sorted = probs[order]
        let cum = cumsum(sorted, axis: -1)
        let keep = (cum - sorted) .< topP
        let filtered = MLX.where(keep, sorted, MLXArray(Float(0)))
        let pick = MLXRandom.categorical(log(filtered + 1e-12)).item(Int.self)
        return order[pick].item(Int.self)
    }
}
#endif
