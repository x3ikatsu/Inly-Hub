import Foundation

/// A season is one Bloodbook film. Port of bb-season.ts. New film every open.
struct BBSeason: Equatable {
    var seed: Double
    var span: Double
    var kind: Double
    var born: Double
}

enum BBSeasons {
    private static let key = InlySettingsKey.bbSeasons.rawValue
    private static let kindKey = InlySettingsKey.bbKinds.rawValue
    private static let kinds = 72
    private static let life = 20.0 * 60 * 1000
    private static var current: BBSeason?

    static func open() -> BBSeason {
        current = nil
        return mint()
    }

    static func currentSeason() -> BBSeason {
        if let s = current, Date().timeIntervalSince1970 * 1000 - s.born < life { return s }
        return mint()
    }

    private static func mint() -> BBSeason {
        var used = loadList(key)
        var banned = Set(loadList(kindKey).suffix(kinds - 1).map { Int($0) })
        var kind = Int.random(in: 0..<kinds)
        var i = 0
        while banned.contains(kind), i < kinds {
            kind = (kind + 1) % kinds
            i += 1
        }
        var seed = Double.random(in: 0..<1)
        for _ in 0..<8 where used.contains(where: { abs($0 - seed) < 1e-15 }) {
            seed = Double.random(in: 0..<1)
        }
        used.append(seed)
        let season = BBSeason(seed: seed, span: 18 + floor(seed * 17), kind: Double(kind), born: Date().timeIntervalSince1970 * 1000)
        current = season
        saveList(key, used.suffix(4000).map { $0 })
        saveList(kindKey, (loadList(kindKey) + [Double(kind)]).suffix(kinds).map { $0 })
        return season
    }

    private static func loadList(_ key: String) -> [Double] {
        guard let data = InlyProtectedPrefs.data(forKey: key) ?? UserDefaults.standard.data(forKey: key),
              let parsed = try? JSONDecoder().decode([Double].self, from: data)
        else { return [] }
        return parsed
    }

    private static func saveList(_ key: String, _ values: [Double]) {
        if let data = try? JSONEncoder().encode(values) {
            InlyProtectedPrefs.setData(data, forKey: key)
        }
    }
}

struct FilmPatch: Equatable {
    var tear: Double
    var filament: Double
    var hold: Double
    var red: Double
    var core: Double

    static let fresh = FilmPatch(tear: 1, filament: 1, hold: 1, red: 0, core: 0.35)
}

enum BBFilm {
    private static let key = InlySettingsKey.handBb.rawValue

    static func read() -> FilmPatch {
        guard let data = InlyProtectedPrefs.data(forKey: key) ?? UserDefaults.standard.data(forKey: key),
              let raw = try? JSONDecoder().decode([String: Double].self, from: data)
        else { return .fresh }
        var p = FilmPatch.fresh
        p.tear = raw["tear"] ?? p.tear
        p.filament = raw["filament"] ?? p.filament
        p.hold = raw["hold"] ?? p.hold
        p.red = raw["red"] ?? p.red
        p.core = raw["core"] ?? p.core
        return p
    }

    static func revise(_ act: BBAct, depth: Int, pass: Int) -> FilmPatch {
        let prev = read()
        let spread = act == .deeper ? 0.34 + Double(depth) * 0.06 : 0.1
        var genes: [(patch: FilmPatch, mass: Double)] = []
        for i in 0..<24 {
            let mass = 0.12 + unit(Double(pass) * 19 + Double(i) * 2.7 + Double(depth)) * 0.88
            let stayBias = act == .stay
            genes.append((
                FilmPatch(
                    tear: clamp(prev.tear + (unit(Double(i) + 1.3) - 0.5) * spread, 0.15, 1.8),
                    filament: clamp(prev.filament + (unit(Double(i) + 4.1) - 0.5) * spread, 0.2, 1.8),
                    hold: clamp(prev.hold + (unit(Double(i) + 8.2) - (stayBias ? 0.2 : 0.65)) * spread, 0.55, 1.8),
                    red: clamp(prev.red + (unit(Double(i) + 11.7) - (stayBias ? 0.65 : 0.25)) * spread, 0, 1),
                    core: 0
                ),
                mass
            ))
        }
        var kept: [(patch: FilmPatch, mass: Double)] = []
        for gene in genes {
            if kept.allSatisfy({ far($0.patch, gene.patch) }) { kept.append(gene) }
        }
        if kept.isEmpty { kept = Array(genes.prefix(1)) }
        var weight = 0.0
        var acc = (tear: 0.0, filament: 0.0, hold: 0.0, red: 0.0)
        for gene in kept {
            let w = 1 / gene.mass
            weight += w
            acc.tear += gene.patch.tear * w
            acc.filament += gene.patch.filament * w
            acc.hold += gene.patch.hold * w
            acc.red += gene.patch.red * w
        }
        let next = FilmPatch(
            tear: acc.tear / weight,
            filament: acc.filament / weight,
            hold: acc.hold / weight,
            red: acc.red / weight,
            core: 0
        )
        if let data = try? JSONEncoder().encode([
            "tear": next.tear, "filament": next.filament, "hold": next.hold, "red": next.red, "core": next.core
        ]) {
            InlyProtectedPrefs.setData(data, forKey: key)
        }
        return next
    }

    private static func unit(_ n: Double) -> Double {
        let x = sin(n * 127.1) * 43758.5453
        return x - floor(x)
    }

    private static func clamp(_ n: Double, _ lo: Double, _ hi: Double) -> Double {
        min(hi, max(lo, n))
    }

    private static func far(_ a: FilmPatch, _ b: FilmPatch) -> Bool {
        let d = pow(a.tear - b.tear, 2) + pow(a.filament - b.filament, 2) + pow(a.hold - b.hold, 2) + pow(a.red - b.red, 2)
        return sqrt(d) > 0.11
    }
}
