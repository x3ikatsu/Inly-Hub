// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Bloodbook's invisible pins (Ry, Nov 30 2026). Nothing about a pin is ever drawn: no marks, no count, no menu.
// Each pin is a direction in the world that drifts and reshuffles all the time. How close you are (0...1) comes
// from where you look and how deep you are; it drives the sound (tenser), a slow world flash and Zoey's distance.
// Super close opens a book in the world. The first pin comes at a seeded Deeper count in 67...186 per player.
// After it, the body is permanent. Stay is a hidden save of how close you were; Stay again resumes from it.
// Everything here stays on the phone (UserDefaults). Pure logic: Foundation only, so it runs in unit tests.
// Kept identical in Hub/BBSI/Sources/BBSI and InlyHub/Hub/BBSI by hand.

#if !INLY_ADMIN
import Foundation

/// Zoey's four distances (plus not there at all).
public nonisolated enum BBSIZoeyTier: Int, Comparable, Sendable, CaseIterable {
    case none, far, close, superClose, inYourEar
    public static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
}

/// The hidden Stay save: how close you were, and to which pin, kept on the phone.
public nonisolated struct BBSIHuntSave: Codable, Equatable, Sendable {
    public var progress: Double
    public var pinIndex: Int
    public var lifetimeDeepers: Int
    public var savedAt: Date
}

/// What a Stay press did. No text ever says it; the host plays a haptic at most.
public nonisolated enum BBSIStayResult: Equatable, Sendable { case saved, resumed }

/// The numbers the rules use, in one place.
public nonisolated enum BBSIHuntRules {
    /// Ry (Dec 1): the Stay button only exists once the first pin's book has given the body. Before that it is
    /// hidden (not disabled), so nothing hints at it; after, it stays for good, like the body.
    public static func stayVisible(bodyUnlocked: Bool) -> Bool { bodyUnlocked }
    /// The first pin comes at a per-player Deeper count in this range (never before 67, always by 186).
    public static let firstPinRange: ClosedRange<Int> = 67...186
    /// Proximity at which the book opens.
    public static let open: Double = 0.97
    /// Before the first pin's Deeper count, proximity never reaches the book.
    public static let preFirstCap: Double = 0.9
    /// Tension starts building this many Deepers before the first pin.
    public static let firstApproach = 30
    /// Look cone: beyond this angle a pin gives no closeness.
    public static let cone: Double = 75 * .pi / 180
    /// Pins reshuffle on every Deeper and on this period (seconds).
    public static let reshufflePeriod: Double = 23
    /// A resumed Stay save fades with this time constant (s) while normal play takes over.
    public static let carryTau: Double = 25
    /// The book stays open this long (s) unless a button is pressed.
    public static let bookHold: Double = 12
    /// Photosensitivity: the world flash never goes above this rate (Hz). WCAG's limit is 3.
    public static let maxFlashHz: Double = 2.5
    /// Ry's wording is ambiguous on whether the look control only appears when super close to a pin.
    /// Off (default): the look control is always there. On: it shows only at super close.
    public static let lookControlOnlyWhenSuperClose = false

    /// Seeded first-pin Deeper count for one player, always in `firstPinRange`.
    public static func firstPinThreshold(playerSeed: UInt64) -> Int {
        var r = HuntRandom(state: playerSeed ^ 0xB10D_B00C)
        let span = UInt64(firstPinRange.count)
        return firstPinRange.lowerBound + Int(r.next() % span)
    }

    /// Closeness from the angle between the look and a pin: 1 dead on, 0 at the cone edge (smoothstep).
    public static func closeness(angle: Double) -> Double {
        let x = min(max(1 - angle / cone, 0), 1)
        return x * x * (3 - 2 * x)
    }

    /// Zoey's distance from how close the player is to a pin. Session depth alone no longer brings her in
    /// (Ry, Dec 18 2026: "i noticed that Zoey shows up way to much in BB").
    public static func zoeyTier(proximity p: Double, depth: Int) -> BBSIZoeyTier {
        let z = p
        switch z {
        case 0.9...: return .inYourEar
        case 0.7..<0.9: return .superClose
        case 0.4..<0.7: return .close
        case 0.15..<0.4: return .far
        default: return .none
        }
    }

    /// Sound tension 0...1 (pitch, filter, pulse) from proximity.
    public static func tension(proximity p: Double) -> Double { smooth(0.3, 1.0, p) }

    /// World flash rate (Hz) for a proximity. Always under `maxFlashHz`; slower still with Reduce Motion.
    public static func flashHz(proximity p: Double, reduce: Bool) -> Double {
        reduce ? 0.5 : min(0.6 + 1.8 * smooth(0.5, 1.0, p), maxFlashHz)
    }

    /// World flash depth 0...0.18 (a brightness lift, never a strobe). Quarter strength with Reduce Motion
    /// or Reduce Flashing.
    public static func flashAmp(proximity p: Double, reduce: Bool) -> Double {
        smooth(0.55, 0.97, p) * 0.18 * (reduce ? 0.25 : 1)
    }

    static func smooth(_ a: Double, _ b: Double, _ x: Double) -> Double {
        let t = min(max((x - a) / (b - a), 0), 1)
        return t * t * (3 - 2 * t)
    }

    /// Where a world direction lands on screen (0...1, top-left origin), using the sky renderer's own camera:
    /// ray = right * sx + up * sy + forward * 1.7, sx = (u - 0.5) * aspect * 2 / lens, sy = (0.5 - v) * 2 / lens.
    /// Nil when behind you.
    public static func project(_ d: SIMD3<Float>, right: SIMD3<Float>, up: SIMD3<Float>, forward: SIMD3<Float>,
                               aspect: Float, lens: Float = 1) -> SIMD2<Float>? {
        let z = dot(d, forward)
        guard z > 0.05 else { return nil }
        let sx = dot(d, right) / z * 1.7, sy = dot(d, up) / z * 1.7
        let l = max(lens, 1)
        return SIMD2(sx * l / (max(aspect, 0.01) * 2) + 0.5, 0.5 - sy * l / 2)
    }

    @inline(__always) static func dot(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> Float { a.x * b.x + a.y * b.y + a.z * b.z }

    /// Unit direction from yaw (0 = ahead, positive right) and pitch (up), the same frame as BBSILook360.
    public static func direction(yaw: Double, pitch: Double) -> SIMD3<Float> {
        SIMD3(Float(sin(yaw) * cos(pitch)), Float(sin(pitch)), Float(cos(yaw) * cos(pitch)))
    }
}

/// Everything the hunt keeps on the phone. A suite can be passed for tests.
public nonisolated final class BBSIHuntStore: @unchecked Sendable {
    public static let standard = BBSIHuntStore(defaults: .standard)
    static let prefix = "inly.bb.hunt."
    private let d: UserDefaults
    public init(defaults: UserDefaults) { d = defaults }

    /// One random seed per player, made once on this phone. Never leaves it.
    public var playerSeed: UInt64 {
        if let s = d.string(forKey: Self.prefix + "seed").flatMap(UInt64.init) { return s }
        let s = UInt64.random(in: 1...UInt64.max)
        d.set(String(s), forKey: Self.prefix + "seed")
        return s
    }
    /// Every Deeper ever pressed on this phone (the first pin counts these).
    public var lifetimeDeepers: Int {
        get { d.integer(forKey: Self.prefix + "deepers") }
        set { d.set(newValue, forKey: Self.prefix + "deepers") }
    }
    /// Set once by the first pin; the body is permanent from then on.
    public var bodyUnlocked: Bool {
        get { d.bool(forKey: Self.prefix + "body") }
        set { d.set(newValue, forKey: Self.prefix + "body") }
    }
    public var pinsFound: Int {
        get { d.integer(forKey: Self.prefix + "found") }
        set { d.set(newValue, forKey: Self.prefix + "found") }
    }
    /// DEBUG only (the host sets it from `-inlyBBFirstPinAt N`): replaces the seeded first-pin count.
    public var thresholdOverride: Int? {
        get { d.object(forKey: Self.prefix + "thresholdOverride") as? Int }
        set { if let v = newValue { d.set(v, forKey: Self.prefix + "thresholdOverride") } else { d.removeObject(forKey: Self.prefix + "thresholdOverride") } }
    }
    public var staySave: BBSIHuntSave? {
        get { d.data(forKey: Self.prefix + "stay").flatMap { try? JSONDecoder().decode(BBSIHuntSave.self, from: $0) } }
        set {
            if let v = newValue, let data = try? JSONEncoder().encode(v) { d.set(data, forKey: Self.prefix + "stay") }
            else { d.removeObject(forKey: Self.prefix + "stay") }
        }
    }
    public var firstPinThreshold: Int {
        #if DEBUG
        if let o = thresholdOverride { return o }
        #endif
        return BBSIHuntRules.firstPinThreshold(playerSeed: playerSeed)
    }

    /// DEBUG `-inlyBBHuntReset YES` and tests: forget everything (body included).
    public func reset() {
        for k in ["seed", "deepers", "body", "found", "thresholdOverride", "stay"] { d.removeObject(forKey: Self.prefix + k) }
    }
}

/// The live hunt for one session. The engine ticks it every forward frame (main actor, like the engine).
public final class BBSIHunt {
    public struct Pin: Equatable, Sendable {
        public var yaw: Double
        public var pitch: Double
        public var yawSpeed: Double
        public var pitchPhase: Double
        public var direction: SIMD3<Float> { BBSIHuntRules.direction(yaw: yaw, pitch: pitch) }
    }

    public let store: BBSIHuntStore
    public private(set) var pins: [Pin] = []
    /// Closeness from play alone (look + depth). Only this can open the book.
    public private(set) var live: Double = 0
    /// A resumed Stay save, fading.
    public private(set) var carry: Double = 0
    /// What the sound, flash and Zoey follow: max(live, carry), eased.
    public private(set) var proximity: Double = 0
    public private(set) var nearest: Int = 0
    public private(set) var zoey: BBSIZoeyTier = .none
    /// The open book, if any: which pin, and seconds left.
    public private(set) var bookPin: Int?
    public private(set) var bookLeft: Double = 0
    /// Where the book opened (world direction).
    public private(set) var bookDirection = SIMD3<Float>(0, 0, 1)
    public private(set) var time: Double = 0
    /// Fired when a pin is found (first: true for the very first pin on this phone).
    public var onFind: ((_ first: Bool) -> Void)?
    /// Zoey's affection (BBSIAffection), set once per visit by the host: the pins' count, drift, placement, how
    /// wide they answer your look, how often they move and how long the book stays open all follow it.
    /// A new value re-lays the current pins under the new rules (same shuffle, no extra move).
    public var affection: Float = 0.5 {
        didSet {
            guard affection != oldValue else { return }
            shuffle = shuffle > 0 ? shuffle - 1 : 0
            reshuffle()
        }
    }
    private var sessionSeed: UInt64
    private var shuffle: UInt64 = 0
    private var sinceShuffle: Double = 0
    private var depth = 0

    public init(store: BBSIHuntStore = .standard, sessionSeed: UInt64) {
        self.store = store
        self.sessionSeed = sessionSeed
        reshuffle()
    }

    public var bodyVisible: Bool { store.bodyUnlocked }
    /// Whether the Stay button is on screen (BBSIHuntRules.stayVisible). The hidden save itself is unchanged.
    public var stayVisible: Bool { BBSIHuntRules.stayVisible(bodyUnlocked: store.bodyUnlocked) }
    public var tension: Double { BBSIHuntRules.tension(proximity: proximity) }
    public var bookOpen: Bool { bookPin != nil }

    /// A new session (after Enough): new pins from the new seed. The body and lifetime count stay.
    public func newSession(seed: UInt64) {
        sessionSeed = seed
        shuffle = 0
        depth = 0
        live = 0; carry = 0; proximity = 0
        closeBook()
        reshuffle()
    }

    /// Pins change all the time: every Deeper and every `reshufflePeriod` seconds they move somewhere new.
    func reshuffle() {
        var r = HuntRandom(state: sessionSeed &+ shuffle &* 0x9E37_79B9_7F4A_7C15)
        shuffle &+= 1
        sinceShuffle = 0
        let pa = BBSIAffection.pins(affection)
        let n = pa.minCount + Int(r.next() % 3)
        let lo = pa.pitch.lowerBound, span = pa.pitch.upperBound - pa.pitch.lowerBound
        pins = (0..<n).map { _ in
            Pin(yaw: (r.unit() * 2 - 1) * .pi, pitch: (lo + r.unit() * span) * .pi / 180,
                yawSpeed: (r.unit() * 2 - 1) * 0.2 * pa.speed, pitchPhase: r.unit() * 2 * .pi)
        }
    }

    /// Deeper: one more on the lifetime count, and the pins move.
    public func noteDeeper(depth newDepth: Int) {
        depth = newDepth
        store.lifetimeDeepers += 1
        closeBook()
        reshuffle()
    }

    /// Stay: first press saves how close you are now (hidden). The next press resumes from that save.
    @discardableResult
    public func stayPress(at date: Date = Date()) -> BBSIStayResult {
        closeBook()
        if let s = store.staySave {
            carry = min(s.progress, BBSIHuntRules.preFirstCap)
            nearest = min(max(s.pinIndex, 0), max(pins.count - 1, 0))
            store.staySave = nil
            return .resumed
        }
        store.staySave = BBSIHuntSave(progress: max(live, carry), pinIndex: nearest,
                                      lifetimeDeepers: store.lifetimeDeepers, savedAt: date)
        return .saved
    }

    public func closeBook() { bookPin = nil; bookLeft = 0 }

    /// One frame. `forward` is where the camera looks (world frame).
    public func tick(dt: Double, forward: SIMD3<Float>, depth sessionDepth: Int) {
        let dt = min(max(dt, 0), 0.1)
        time += dt
        depth = sessionDepth
        if bookPin != nil {
            bookLeft -= dt
            if bookLeft <= 0 { closeBook() }
        }
        sinceShuffle += dt
        if sinceShuffle >= BBSIAffection.pins(affection).period { reshuffle() }
        for i in pins.indices {
            pins[i].yaw += pins[i].yawSpeed * dt
            if pins[i].yaw > .pi { pins[i].yaw -= 2 * .pi }
            if pins[i].yaw < -.pi { pins[i].yaw += 2 * .pi }
        }
        var best = 0.0, bestI = 0
        for i in pins.indices {
            let a = angles(of: i)
            let d = BBSIHuntRules.direction(yaw: a.x, pitch: a.y)
            let c = Double(BBSIHuntRules.dot(d, forward)) / max(Double(len(forward)), 1e-6)
            let k = BBSIHuntRules.closeness(angle: acos(min(max(c, -1), 1)) / BBSIAffection.pins(affection).cone)
            if k > best { best = k; bestI = i }
        }
        nearest = bestI
        live = Self.liveProximity(align: best, lifetimeDeepers: store.lifetimeDeepers,
                                  threshold: store.firstPinThreshold, bodyUnlocked: store.bodyUnlocked, depth: sessionDepth)
        carry *= exp(-dt / BBSIHuntRules.carryTau)
        let target = max(live, carry)
        proximity += (target - proximity) * (1 - exp(-dt / 0.35))
        if live >= BBSIHuntRules.open, bookPin == nil { find(bestI) }
        zoey = BBSIHuntRules.zoeyTier(proximity: proximity, depth: sessionDepth)
    }

    /// The proximity curve. Before the first pin: tension builds over the last `firstApproach` Deepers and is capped
    /// below the book; at the threshold it is 1 (the first pin finds you wherever you look). After: look alignment,
    /// a little stronger the deeper you are, so a find is rare but real.
    public static func liveProximity(align: Double, lifetimeDeepers L: Int, threshold T: Int, bodyUnlocked: Bool, depth: Int) -> Double {
        if !bodyUnlocked {
            if L >= T { return 1 }
            let ramp = min(max(Double(L - (T - BBSIHuntRules.firstApproach)) / Double(BBSIHuntRules.firstApproach), 0), 1)
            return min(ramp * (0.55 + 0.45 * align), BBSIHuntRules.preFirstCap)
        }
        let depthLift = 0.9 + 0.1 * min(Double(depth), 10) / 10
        return min(pow(align, 1.5) * depthLift, 1)
    }

    private func find(_ i: Int) {
        let first = !store.bodyUnlocked
        bookPin = i
        bookLeft = BBSIAffection.world(affection).bookHold
        bookDirection = pins.indices.contains(i) ? pins[i].direction : SIMD3(0, 0, 1)
        store.pinsFound += 1
        store.bodyUnlocked = true
        store.staySave = nil
        carry = 0
        onFind?(first)
        reshuffle()
    }

    /// A pin's yaw and pitch right now (radians, BBSILook360's frame), drift and wobble included.
    public func angles(of i: Int) -> SIMD2<Double> {
        guard pins.indices.contains(i) else { return SIMD2(0, 0) }
        let p = pins[i]
        return SIMD2(p.yaw, p.pitch + 0.12 * sin(time * 0.4 + p.pitchPhase))
    }

    /// Where Zoey stands: near the nearest pin, a little to its side, so following her leads you closer.
    public var zoeyDirection: SIMD3<Float> {
        guard pins.indices.contains(nearest) else { return SIMD3(0, 0, 1) }
        let p = pins[nearest]
        return BBSIHuntRules.direction(yaw: p.yaw + 0.35, pitch: max(p.pitch - 0.15, -0.05))
    }

    @inline(__always) private func len(_ v: SIMD3<Float>) -> Float { (v.x * v.x + v.y * v.y + v.z * v.z).squareRoot() }
}

/// SplitMix64, local to the hunt.
nonisolated struct HuntRandom {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
    mutating func unit() -> Double { Double(next() >> 11) / Double(1 << 53) }
}
#endif
