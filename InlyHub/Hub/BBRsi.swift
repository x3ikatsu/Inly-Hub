import Foundation

/// On-device Terminal-RSI for Bloodbook (arXiv:2610.22192).
/// A rewrite is Stay, Deeper, or Enough. It is not code. It stays on the phone.
enum BBAct: String, Codable {
    case stay, deeper, enough
}

enum BBStage: String, Codable {
    case base, rsr1, rpr1, rsr2, rpr2
}

struct BBTurn: Codable, Equatable {
    var depth: Int
    var action: BBAct
}

struct BBBook: Codable {
    var stage: BBStage
    var logits: [[Double]]
    var critic: [Double]
    var clean: [[BBTurn]]

    static func fresh() -> BBBook {
        BBBook(
            stage: .base,
            logits: [
                [1.1, 0.4, -0.6],
                [0.2, 0.8, 0.0],
                [-0.4, -0.2, 1.0],
            ],
            critic: [0.1, 0.2, 0.35],
            clean: []
        )
    }
}

enum BBRsi {
    private static let key = InlySettingsKey.bbRsi.rawValue
    private static let acts: [BBAct] = [.stay, .deeper, .enough]
    private static let df = 3.0
    private static let gamma = 0.9
    private static let lambda = 0.95
    private static let criticLr = 0.2
    private static let rsrLr = 0.18

    static func load() -> BBBook {
        guard let data = InlyProtectedPrefs.data(forKey: key) ?? UserDefaults.standard.data(forKey: key),
              let book = try? JSONDecoder().decode(BBBook.self, from: data),
              book.logits.count == 3, book.critic.count == 3
        else { return .fresh() }
        return book
    }

    static func save(_ book: BBBook) {
        guard let data = try? JSONEncoder().encode(book) else { return }
        InlyProtectedPrefs.setData(data, forKey: key)
    }

    static func finish(_ book: BBBook, turns raw: [BBTurn], verified: Bool) -> BBBook {
        // The book has three depth rows (0...2). Public Deeper has no cap (GB-33), so a session can log depth 3+.
        // Those turns used to reach policyRefine unfiltered and index critic/logits out of range on Enough (crash).
        // Deeper layers past 2 count as the deepest row.
        let turns = raw.map { BBTurn(depth: min(max($0.depth, 0), 2), action: $0.action) }
        guard !turns.isEmpty else { return book }
        let clean = rewrite(turns)
        let ok = verified && !clean.isEmpty && clean.last?.action == .enough
        if ok && (book.stage == .base || book.stage == .rpr1 || book.stage == .rpr2) {
            return selfRewrite(book, clean)
        }
        if book.stage == .rsr1 || book.stage == .rsr2 || book.stage == .rpr1 || book.stage == .rpr2 {
            let spr = book.stage == .rsr2 || book.stage == .rpr2
            return policyRefine(book, clean.isEmpty ? turns : clean, verified: verified, spr: spr)
        }
        return book
    }

    private static func rewrite(_ turns: [BBTurn]) -> [BBTurn] {
        var clean: [BBTurn] = []
        for turn in turns {
            guard (0...2).contains(turn.depth) else { return [] }
            if let prev = clean.last, prev.depth == turn.depth, prev.action == turn.action, turn.action == .stay {
                continue
            }
            clean.append(turn)
        }
        return clean
    }

    private static func selfRewrite(_ book: BBBook, _ clean: [BBTurn]) -> BBBook {
        var logits = book.logits
        for turn in clean {
            let p = softmax(logits[turn.depth])
            let taken = acts.firstIndex(of: turn.action) ?? 0
            for i in 0..<3 {
                logits[turn.depth][i] += rsrLr * ((i == taken ? 1.0 : 0.0) - p[i])
            }
        }
        var next = book
        next.logits = logits
        if book.stage == .base { next.stage = .rsr1 }
        if book.stage == .rpr1 { next.stage = .rsr2 }
        next.clean = Array(([clean] + book.clean).prefix(8))
        return next
    }

    private static func policyRefine(_ book: BBBook, _ turns: [BBTurn], verified: Bool, spr: Bool) -> BBBook {
        let reward = spr ? successPrior(turns, verified) : familyDense(turns, verified)
        var critic = book.critic
        var traced = advantages(turns, critic, reward)
        for _ in 0..<4 {
            for (j, turn) in turns.enumerated() {
                let target = traced.gain[j] + traced.value[j]
                critic[turn.depth] += criticLr * (target - critic[turn.depth])
            }
            traced = advantages(turns, critic, reward)
        }
        var logits = book.logits
        let rate = spr ? 0.03 : 0.08
        for (j, turn) in turns.enumerated() {
            let taken = acts.firstIndex(of: turn.action) ?? 0
            let before = softmax(logits[turn.depth])
            var row = logits[turn.depth]
            for i in 0..<3 {
                row[i] += rate * traced.gain[j] * ((i == taken ? 1.0 : 0.0) - before[i])
            }
            let after = softmax(row)
            for i in 0..<3 where before[i] > 1e-6 {
                let ratio = after[i] / before[i]
                if ratio < 0.7 || ratio > 6 { row[i] = logits[turn.depth][i] }
            }
            logits[turn.depth] = row
        }
        var next = book
        next.logits = logits
        next.critic = critic
        if book.stage == .rsr1 { next.stage = .rpr1 }
        if book.stage == .rsr2 { next.stage = .rpr2 }
        return next
    }

    private static func familyDense(_ turns: [BBTurn], _ verified: Bool) -> Double {
        guard !turns.isEmpty else { return verified ? 1 : 0 }
        return Double(checks(turns)) / df
    }

    private static func successPrior(_ turns: [BBTurn], _ verified: Bool) -> Double {
        let strict = verified ? 1.0 : 0.0
        guard !turns.isEmpty else { return strict }
        let passed = Double(checks(turns))
        return strict + passed / (passed + df)
    }

    private static func checks(_ turns: [BBTurn]) -> Int {
        var passed = 0
        if !turns.isEmpty { passed += 1 }
        if turns.contains(where: { $0.action == .stay || $0.action == .deeper }) { passed += 1 }
        if turns.contains(where: { $0.depth == 2 || $0.action == .enough }) { passed += 1 }
        return min(3, passed)
    }

    private static func advantages(_ turns: [BBTurn], _ critic: [Double], _ reward: Double) -> (gain: [Double], value: [Double]) {
        let n = turns.count
        let value = turns.map { critic[$0.depth] }
        var gain = Array(repeating: 0.0, count: n)
        if n == 0 { return (gain, value) }
        for j in stride(from: n - 1, through: 0, by: -1) {
            let done = j == n - 1
            let next = done ? 0.0 : value[j + 1]
            let g = done ? 0.0 : gamma
            let delta = (done ? reward : 0) + g * (next - value[j])
            let weight = done ? 0.0 : gamma * lambda
            gain[j] = delta + weight * (done ? 0 : gain[j + 1])
        }
        return (gain, value)
    }

    private static func softmax(_ row: [Double]) -> [Double] {
        let m = row.max() ?? 0
        let ex = row.map { exp($0 - m) }
        let z = ex.reduce(0, +)
        return ex.map { $0 / (z == 0 ? 1 : z) }
    }

    static func sample(_ book: BBBook, depth: Int) -> BBAct {
        let row = book.logits[min(max(depth, 0), book.logits.count - 1)]
        let p = softmax(row)
        var ticket = Double.random(in: 0..<1)
        for i in 0..<acts.count {
            ticket -= p[i]
            if ticket <= 0 { return acts[i] }
        }
        return acts[p.enumerated().max(by: { $0.element < $1.element })?.offset ?? 0]
    }
}
