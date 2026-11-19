// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Public app and Inly Admin. The value probe from "Sparse Reward Subsystem in Large Language Models"
// (Xu, Yuksekgonul, Zou, NeurIPS 2026; code MIT, zou-group/reward_subsystem): a two-layer MLP
// (hidden -> 1024 -> ReLU -> 1) on one layer's hidden state, trained offline on the Mac with the paper's
// TD loss on a synthetic conversation set. It predicts whether the bundled model's answer will be good.
// Pure Swift, no MLX, so the evals can run it on the Mac.

import Foundation

nonisolated struct InlySIValueProbe: Sendable {
    struct Meta: Codable, Sendable {
        var model: String
        var layer: Int
        var inputDim: Int
        var hiddenDim: Int
        var threshold: Float
        var gamma: Float
        var validAUC: Float
        var testAUC: Float
        var trainedOn: String
    }

    let meta: Meta
    private let w1: [Float]   // hiddenDim x inputDim, row-major
    private let b1: [Float]
    private let w2: [Float]
    private let b2: Float

    enum LoadError: Error { case size(Int, Int) }

    /// `value_probe.json` (meta) and `value_probe.f16` (W1, b1, W2, b2 as little-endian Float16).
    init(directory: URL) throws {
        meta = try JSONDecoder().decode(Meta.self, from: Data(contentsOf: directory.appendingPathComponent("value_probe.json")))
        let raw = try Data(contentsOf: directory.appendingPathComponent("value_probe.f16"))
        let d = meta.inputDim, h = meta.hiddenDim
        let want = (h * d + h + h + 1) * 2
        guard raw.count == want else { throw LoadError.size(raw.count, want) }
        var all = [Float](repeating: 0, count: h * d + h + h + 1)
        raw.withUnsafeBytes { buf in
            let p = buf.bindMemory(to: UInt16.self)
            for i in 0..<all.count { all[i] = Float(Float16(bitPattern: UInt16(littleEndian: p[i]))) }
        }
        w1 = Array(all[0..<(h * d)])
        b1 = Array(all[(h * d)..<(h * d + h)])
        w2 = Array(all[(h * d + h)..<(h * d + 2 * h)])
        b2 = all[h * d + 2 * h]
    }

    /// V(s0): the value at the last token of the probe prompt. Higher means the answer is more likely good.
    func score(_ hidden: [Float]) -> Float {
        let d = meta.inputDim, h = meta.hiddenDim
        guard hidden.count == d else { return 0 }
        var out = b2
        hidden.withUnsafeBufferPointer { x in
            w1.withUnsafeBufferPointer { w in
                for j in 0..<h {
                    var acc = b1[j]
                    let row = j * d
                    for i in 0..<d { acc += w[row + i] * x[i] }
                    if acc > 0 { out += acc * w2[j] }
                }
            }
        }
        return out
    }
}
