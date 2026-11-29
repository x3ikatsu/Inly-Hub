import Foundation

/// SplitMix64. One draw per non-greedy token. Greedy does not consume the generator.
public struct InlySplitMix64: Sendable {
    public private(set) var state: UInt64

    public init(seed: UInt64) { state = seed }

    public mutating func nextU64() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }

    public mutating func nextUnit() -> Double {
        Double(nextU64() >> 11) * Double(1.0 / 9007199254740992.0) // 2^-53
    }
}

public enum InlySampler {
    /// temperature 0 is greedy (lowest id wins a tie). Otherwise temperature, then top-p, then `u`.
    public static func token(logits: [Float], temperature: Double, topP: Double, u: Double) -> Int {
        if temperature == 0 {
            var best = 0
            var bestValue = -Float.infinity
            for (index, value) in logits.enumerated() where value > bestValue {
                bestValue = value
                best = index
            }
            return best
        }
        var z = logits.map { Double($0) / temperature }
        let peak = z.max() ?? 0
        for index in z.indices { z[index] -= peak }
        var p = z.map { exp($0) }
        let sum = p.reduce(0, +)
        if sum > 0 { for index in p.indices { p[index] /= sum } }
        let order = p.indices.sorted { lhs, rhs in
            if p[lhs] == p[rhs] { return lhs < rhs }
            return p[lhs] > p[rhs]
        }
        var kept: [Int] = []
        var cumulative = 0.0
        for index in order {
            kept.append(index)
            cumulative += p[index]
            if cumulative >= topP { break }
        }
        if kept.isEmpty, let first = order.first { kept = [first] }
        let total = kept.reduce(0.0) { $0 + p[$1] }
        let mark = u * total
        var walked = 0.0
        for index in kept {
            walked += p[index]
            if mark < walked { return index }
        }
        return kept.last ?? 0
    }
}
