// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Mind fluid (v6 motion reference, native port). Pure Swift + Foundation so the same logic runs on the
// phone and in the Linux HubSuite. CONCEPT: not wired into Home.
//
// What it does
// - 5,120 dots, all solid Inly Red #690008 at full opacity (Ry, 13 Dec 2026: "Mind's only logo color is Inly Red now").
//   Was 2,560 #690008 and 2,560 #FFFFFF. No white, no alpha dimming, no greys; depth still comes from dot size only.
// - A Milky Way swirl: a Lamb–Oseen core vortex (angular speed falls with radius, so inner dots orbit faster),
//   a few slow seeded satellite vortices and a slow tidal strain. Every velocity term comes from a
//   streamfunction, so the swirl itself is incompressible (no clumping or tearing from the field).
// - Nothing is scripted. There is no keyframe timeline: swirl strength, satellites, breathing and settling
//   are driven only by Mind's own energy input, the finger, Mind's voice amplitude and a fresh seed.
//   When the energy dies out the cloud comes to rest in whatever form it reached, then reseeds, so every
//   settle is a new free-flowing shape. No target shape, no outline, no logo template anywhere.
// - A finger drags through the cloud: dots are partly carried along and part around the fingertip. The
//   parting lives in a separate offset field that relaxes back with tau = wakeTau, so the wake closes in
//   well under a second.
// - Tapping the Inly logo (the host passes the tap) is the ONLY way to start talking to Mind. It sends a
//   ripple through the cloud; after that the cloud ignores the finger and reacts only to Mind's voice
//   amplitude, as soft breathing waves that travel outward from the core.
// - Outer arms stay continuous: a short-range spacing pass spreads beads along thin arms, and an
//   anti-stray pass eases isolated dots back to their neighbourhood. Both are smooth (no switching).
// - Every rendered dot moves at most ~maxStepLH logo heights per 1/60 s (smooth saturating limiter).
//
// Units: LH = logo height. The cloud is ~1.8 LH across at rest. y grows downward (screen convention).

import Foundation

nonisolated struct InlyMindFluidConfig: Sendable {
    var redCount = 2560
    /// The former white half. Now drawn in Inly Red too; kept so the dot count and the seeded layout stay the same.
    var whiteCount = 2560
    /// Largest rendered move per 1/60 s, in logo heights (Ry's limit ~0.014).
    var maxMovePer60LH: Float = 0.0132
    /// Wake (parting) relaxation time. The wake reads closed after ~3 tau.
    var wakeTau: Float = 0.24
    /// Fixed internal step. 120 Hz; the view sub-steps to it.
    var stepHz: Float = 120
    var total: Int { redCount + whiteCount }
}

nonisolated extension InlyMindFluidConfig {
    /// Same cloud with a chosen dot count (2 x each) and step rate. Every dot is still Inly Red.
    static func dots(each: Int, stepHz: Float) -> InlyMindFluidConfig {
        var c = InlyMindFluidConfig()
        c.redCount = each
        c.whiteCount = each
        c.stepHz = stepHz
        return c
    }
}

/// Inputs from the host. Everything that moves the cloud comes in through here.
nonisolated struct InlyMindFluidInput: Sendable {
    /// Mind's own activity, 0...1. Mind decides; the view never invents it.
    var mindEnergy: Float = 0
    /// Mind's voice amplitude, 0...1. Ignored unless a talk was started by a logo tap.
    var voiceAmplitude: Float = 0
}

nonisolated final class InlyMindFluidSim {
    let config: InlyMindFluidConfig
    let count: Int

    // Per-dot state (struct-of-arrays).
    private(set) var isWhite: [Bool]
    /// Depth 0 = far ... 1 = near. Fixed per dot.
    private(set) var depth: [Float]
    /// Fluid (base) positions in LH.
    private var bx: [Float], by: [Float]
    /// Wake offset (parting around the fingertip), relaxes to zero.
    private var wx: [Float], wy: [Float]
    /// Rendered positions in LH, centred on the cloud (what the renderer draws).
    private(set) var rx: [Float], ry: [Float]
    /// Smoothed local screen-space density (for dot size only).
    private(set) var density: [Float]

    // Global state.
    private(set) var time: Double = 0
    private(set) var energy: Float = 0
    private(set) var isTalking = false
    private(set) var settleCount = 0
    private(set) var currentSeed: UInt64
    private(set) var lastStepMaxMove: Float = 0
    /// Largest wake (parting) offset right now, LH. Zero means the wake has closed.
    private(set) var wakeMax: Float = 0
    private var phase: Float = 0             // advances only with energy (Mind's activity), never with wall time
    private var cenX: Float = 0, cenY: Float = 0
    private var touch: (x: Float, y: Float, vx: Float, vy: Float)?
    private var touchActivity: Float = 0
    private var talkGate: Float = 0
    private var voiceFast: Float = 0, voiceSlow: Float = 0
    private var voiceHistory: [Float]
    private var voiceHead = 0
    private var ripples: [(x: Float, y: Float, age: Float)] = []
    private var wasActive = false
    private var entropy: UInt64
    private var field: Field
    private var accumulator: Double = 0
    private var densityTick = 0
    /// How many dots (the first N) are simulated right now. The rest are dormant. Defaults to all of them.
    private(set) var activeCount: Int = 0
    private var scratchX: [Float] = [], scratchY: [Float] = []

    // Neighbour grid (counting sort, rebuilt each step).
    private let cell: Float = 0.016
    private let gridHalf: Float = 2.4
    private let gridN: Int
    private var cellStart: [Int32], cellCount: [Int32], sorted: [Int32], cellOf: [Int32]

    nonisolated struct Field {
        var spin: Float
        var coreGamma: Float
        var coreSigma: Float
        var sats: [(rho: Float, ph: Float, om: Float, sig: Float, g: Float, nu: Float, psi: Float)]
        var strain: Float
        var strainAngle: Float
        var strainOmega: Float
    }

    init(config: InlyMindFluidConfig = .init(), seed: UInt64? = nil) {
        self.config = config
        count = config.total
        let s = seed ?? UInt64.random(in: 1...UInt64.max)
        entropy = s
        currentSeed = s
        isWhite = .init(repeating: false, count: count)
        depth = .init(repeating: 0, count: count)
        bx = .init(repeating: 0, count: count); by = bx; wx = bx; wy = bx; rx = bx; ry = bx
        density = .init(repeating: 1, count: count)
        voiceHistory = .init(repeating: 0, count: Int(config.stepHz * 3))
        gridN = Int((2 * gridHalf / cell).rounded(.up))
        cellStart = .init(repeating: 0, count: gridN * gridN + 1)
        cellCount = .init(repeating: 0, count: gridN * gridN)
        sorted = .init(repeating: 0, count: count)
        cellOf = .init(repeating: 0, count: count)
        field = InlyMindFluidSim.makeField(seed: s)
        activeCount = count
        seedCloud(seed: s)
        for i in 0..<count { rx[i] = bx[i] - cenX; ry[i] = by[i] - cenY }
        updateDensity(alpha: 1)
    }

    // MARK: - Host inputs

    var input = InlyMindFluidInput()

    /// A finger is down or moving at `p` (LH, cloud-centred render space). Ignored while talking to Mind.
    func touchMoved(to p: (x: Float, y: Float), dt: Float) {
        guard !isTalking else { touch = nil; return }
        let wx0 = p.x + cenX, wy0 = p.y + cenY
        if let t = touch, dt > 0 {
            let vx = (wx0 - t.x) / dt, vy = (wy0 - t.y) / dt
            // Light smoothing of finger velocity so a jittery touch never kicks the fluid.
            touch = (wx0, wy0, t.vx + (vx - t.vx) * 0.35, t.vy + (vy - t.vy) * 0.35)
        } else {
            touch = (wx0, wy0, 0, 0)
        }
    }

    func touchEnded() { touch = nil }

    /// The Inly logo was tapped. This is the only way a talk with Mind starts.
    func logoTapped(at p: (x: Float, y: Float)) {
        touch = nil
        isTalking = true
        ripples.append((p.x + cenX, p.y + cenY, 0))
    }

    /// Mind finished talking; the cloud goes back to the finger and to Mind's own energy.
    func endTalk() { isTalking = false }

    // MARK: - Stepping

    /// Advance by wall time `dt` (any rate). Internally sub-steps at config.stepHz.
    func advance(by dt: Double) {
        accumulator += min(dt, 0.1)
        let h = 1.0 / Double(config.stepHz)
        var maxMove: Float = 0
        while accumulator >= h * 0.999 {
            step()
            maxMove = max(maxMove, lastStepMaxMove)
            accumulator -= h
        }
    }

    /// One fixed step (1 / stepHz).
    func step() {
        let dt = 1 / config.stepHz
        time += Double(dt)

        // Energy: Mind's own activity, the finger, or (only while talking) Mind's voice.
        voiceFast += ((isTalking ? clamp01(input.voiceAmplitude) : 0) - voiceFast) * (1 - exp(-dt / (input.voiceAmplitude > voiceFast ? 0.04 : 0.18)))
        voiceSlow += (voiceFast - voiceSlow) * (1 - exp(-dt / 1.0))
        touchActivity = touch != nil ? min(1, touchActivity + dt / 0.35) : touchActivity * exp(-dt / 1.6)
        talkGate += ((isTalking ? 1 : 0) - talkGate) * (1 - exp(-dt / 0.35))
        let target: Float = isTalking ? (0.22 + 0.6 * voiceSlow) : max(clamp01(input.mindEnergy), touchActivity)
        energy += (target - energy) * (1 - exp(-dt / (target > energy ? 0.6 : 2.2)))
        let drive = smooth(energy)
        phase += drive * dt

        voiceHistory[voiceHead] = voiceFast
        voiceHead = (voiceHead + 1) % voiceHistory.count

        integrateFluid(dt: dt, drive: drive)
        spacingPass(drive: drive)
        relaxWake(dt: dt)
        followCentre(dt: dt)
        for k in ripples.indices { ripples[k].age += dt }
        ripples.removeAll { $0.age > 3.0 }
        composeRender(dt: dt)
        // Density only sizes dots and is smoothed over ~0.12 s, so it is refreshed every 4th step (same smoothing, 4x less work).
        densityTick += 1
        if densityTick % 4 == 0 { updateDensity(alpha: 1 - exp(-4 * dt / 0.12)) }

        // Settle: the energy died out with no finger and no talk. Rest where it is, then reseed so the
        // next wake winds a new form. Never a fixed shape.
        let active = drive > 0.02 || touch != nil || isTalking
        if wasActive && !active && energy < 0.004 && lastStepMaxMove < 0.0004 {
            settleCount += 1
            entropy = splitmix(&entropy)
            currentSeed = entropy ^ UInt64(settleCount) &* 0x9E3779B97F4A7C15
            field = InlyMindFluidSim.makeField(seed: currentSeed)
            wasActive = false
        } else if active {
            wasActive = true
        }
    }

    var isSettled: Bool { !wasActive && energy < 0.004 }

    // MARK: - Dynamic dot count (Ry, 14 Dec 2026)

    /// Simulate only the first k dots (dots are in a random order, so any prefix is an even sample of the cloud).
    func setActiveCount(_ k: Int) { activeCount = min(max(k, 0), count) }

    /// Wake dormant dot i at a small random offset from live dot j, so it grows in place instead of popping in elsewhere.
    func respawn(_ i: Int, near j: Int, jitterLH: Float, entropy e: UInt64) {
        var st = e &+ UInt64(i) &* 0x9E3779B97F4A7C15
        let a = Float(splitmix(&st) >> 40) / Float(1 << 24) * 2 * .pi
        let m = Float(splitmix(&st) >> 40) / Float(1 << 24) * jitterLH
        let dx = cos(a) * m, dy = sin(a) * m
        bx[i] = bx[j] + dx; by[i] = by[j] + dy
        wx[i] = 0; wy[i] = 0
        rx[i] = rx[j] + dx; ry[i] = ry[j] + dy
        density[i] = density[j]
    }

    // MARK: - Fluid

    private func integrateFluid(dt: Float, drive: Float) {
        let f = field
        let ph = phase
        let vmax: Float = 0.62   // LH/s ceiling on the fluid itself (soft)
        // Satellite centres move with Mind's phase, not with wall time.
        var sx = [Float](), sy = [Float](), sg = [Float](), ss = [Float]()
        for s in f.sats {
            let a = s.ph + s.om * ph
            sx.append(cenX + s.rho * cos(a)); sy.append(cenY + s.rho * sin(a))
            sg.append(s.g * drive * (0.5 + 0.5 * sin(s.nu * ph + s.psi))); ss.append(s.sig)
        }
        let ang = f.strainAngle + f.strainOmega * ph
        let ca = cos(ang), sa = sin(ang)
        let e = f.strain * drive * (0.6 + 0.4 * sin(0.7 * ph + f.strainAngle))
        let gCore = f.spin * f.coreGamma * drive
        let sig2 = f.coreSigma * f.coreSigma
        let tp = touch
        let tw: Float = touchActivity
        let rf2: Float = 2 * 0.047 * 0.047
        let rConf: Float = 0.92
        for i in 0..<activeCount {
            let x = bx[i], y = by[i]
            var u: Float = 0, v: Float = 0
            // Core vortex (Lamb–Oseen): u_theta = G/(2 pi r) (1 - exp(-r^2/s^2)).
            let dx = x - cenX, dy = y - cenY
            let r2 = dx * dx + dy * dy + 1e-8
            let k = gCore / (2 * .pi * r2) * (1 - exp(-r2 / sig2))
            u += -k * dy; v += k * dx
            for j in 0..<sx.count where sg[j] != 0 {
                let ex = x - sx[j], ey = y - sy[j]
                let q2 = ex * ex + ey * ey + 1e-8
                let kk = sg[j] / (2 * .pi * q2) * (1 - exp(-q2 / (ss[j] * ss[j])))
                u += -kk * ey; v += kk * ex
            }
            // Tidal strain (divergence free), slowly turning with Mind's phase.
            let pu = dx * ca + dy * sa, pv = -dx * sa + dy * ca
            let su = e * pu, sv = -e * pv
            u += su * ca - sv * sa; v += su * sa + sv * ca
            // Gentle radial containment of the far outskirts only (isotropic: no outline, no edge).
            let r = sqrt(r2)
            if r > rConf {
                let over = r - rConf
                let inward = 0.9 * over * over / (0.25 + over) * max(drive, 0.15)
                u -= inward * dx / r; v -= inward * dy / r
            }
            // Finger: carries nearby fluid partly along (no-slip disc, Brinkman-like).
            if let t = tp {
                let fx = x - t.x, fy = y - t.y
                let w = exp(-(fx * fx + fy * fy) / rf2) * 0.55 * tw
                u += w * (t.vx - u); v += w * (t.vy - v)
            }
            // Soft ceiling.
            let sp = sqrt(u * u + v * v)
            if sp > 1e-6 {
                let s = 1 / pow(1 + pow(sp / vmax, 4), 0.25)
                u *= s; v *= s
            }
            bx[i] = x + u * dt; by[i] = y + v * dt
        }
        // Parting around the fingertip goes into the wake offset (it relaxes back, closing the wake).
        if let t = tp {
            let rp: Float = 0.077, vp: Float = 0.62 * tw
            for i in 0..<activeCount {
                let px = bx[i] + wx[i] - t.x, py = by[i] + wy[i] - t.y
                let d = sqrt(px * px + py * py) + 1e-6
                if d < rp {
                    let q = 1 - d / rp
                    let pk = dt * vp * q * q
                    wx[i] += pk * px / d; wy[i] += pk * py / d
                }
            }
        }
    }

    private func relaxWake(dt: Float) {
        let k = exp(-dt / config.wakeTau)
        var m: Float = 0
        for i in 0..<activeCount { wx[i] *= k; wy[i] *= k; m = max(m, wx[i] * wx[i] + wy[i] * wy[i]) }
        wakeMax = sqrt(m)
    }

    private func followCentre(dt: Float) {
        var mx: Float = 0, my: Float = 0
        for i in 0..<activeCount { mx += bx[i]; my += by[i] }
        mx /= Float(max(activeCount, 1)); my /= Float(max(activeCount, 1))
        let a = dt / 1.5
        cenX += (mx - cenX) * a; cenY += (my - cenY) * a
    }

    // MARK: - Arm continuity (spacing + anti-stray), smooth, no switching

    private func buildGrid(xs: [Float], ys: [Float]) {
        for c in cellCount.indices { cellCount[c] = 0 }
        for i in 0..<activeCount {
            let c = cellIndex(xs[i] - cenX, ys[i] - cenY)
            cellOf[i] = Int32(c); cellCount[c] += 1
        }
        var acc: Int32 = 0
        for c in 0..<cellCount.count { cellStart[c] = acc; acc += cellCount[c] }
        cellStart[cellCount.count] = acc
        var fill = Array(cellStart.dropLast())
        for i in 0..<activeCount { let c = Int(cellOf[i]); sorted[Int(fill[c])] = Int32(i); fill[c] += 1 }
    }

    @inline(__always) private func cellIndex(_ x: Float, _ y: Float) -> Int {
        let cx = min(gridN - 1, max(0, Int((x + gridHalf) / cell)))
        let cy = min(gridN - 1, max(0, Int((y + gridHalf) / cell)))
        return cy * gridN + cx
    }

    private var dispX: [Float] = [], dispY: [Float] = []

    private func spacingPass(drive: Float) {
        buildGrid(xs: bx, ys: by)
        if dispX.count != count { dispX = .init(repeating: 0, count: count); dispY = dispX }
        for i in 0..<activeCount { dispX[i] = 0; dispY[i] = 0 }
        let s0Core: Float = 0.0045, s0Out: Float = 0.0105
        let kRep: Float = 0.22 * (0.35 + 0.65 * drive)
        let strayA: Float = 0.0105, strayB: Float = 0.0100, kStray: Float = 0.06
        let hStray: Float = 0.040
        for i in 0..<activeCount {
            let x = bx[i], y = by[i]
            let r = sqrt((x - cenX) * (x - cenX) + (y - cenY) * (y - cenY))
            let s0 = s0Core + (s0Out - s0Core) * smooth((r - 0.15) / 0.55)
            let c = Int(cellOf[i]); let cx = c % gridN, cy = c / gridN
            var nearest: Float = 1
            var px: Float = 0, py: Float = 0
            for yy in max(0, cy - 1)...min(gridN - 1, cy + 1) {
                for xx in max(0, cx - 1)...min(gridN - 1, cx + 1) {
                    let cc = yy * gridN + xx
                    var k = Int(cellStart[cc]); let end = Int(cellStart[cc + 1])
                    while k < end {
                        let j = Int(sorted[k]); k += 1
                        if j == i { continue }
                        let dx = x - bx[j], dy = y - by[j]
                        let d2 = dx * dx + dy * dy
                        if d2 < nearest * nearest { nearest = sqrt(d2) }
                        if d2 < s0 * s0 {
                            let d = sqrt(d2) + 1e-6
                            let push = (s0 - d) / d * 0.5
                            px += dx * push; py += dy * push
                        }
                    }
                }
            }
            dispX[i] += kRep * px; dispY[i] += kRep * py
            // Anti-stray: a dot whose nearest neighbour drifts away eases toward its neighbourhood.
            let g = kStray * smooth((nearest - strayA) / strayB)
            if g > 0 {
                let reach = Int((hStray / cell).rounded(.up))
                var sw: Float = 0, ax: Float = 0, ay: Float = 0
                for yy in max(0, cy - reach)...min(gridN - 1, cy + reach) {
                    for xx in max(0, cx - reach)...min(gridN - 1, cx + reach) {
                        let cc = yy * gridN + xx
                        var k = Int(cellStart[cc]); let end = Int(cellStart[cc + 1])
                        while k < end {
                            let j = Int(sorted[k]); k += 1
                            if j == i { continue }
                            let dx = bx[j] - x, dy = by[j] - y
                            let d2 = dx * dx + dy * dy
                            if d2 < hStray * hStray {
                                let q = 1 - d2 / (hStray * hStray); let w = q * q * q
                                sw += w; ax += w * dx; ay += w * dy
                            }
                        }
                    }
                }
                if sw > 0 { dispX[i] += g * ax / sw; dispY[i] += g * ay / sw }
            }
        }
        for i in 0..<activeCount { bx[i] += dispX[i]; by[i] += dispY[i] }
    }

    // MARK: - Render composition (wake + breathing + ripple), then the move limiter

    private func composeRender(dt: Float) {
        let limit = config.maxMovePer60LH * 60 / config.stepHz
        let aw: Float = 0.040 * talkGate      // breathing amplitude (LH)
        let c: Float = 0.65                   // breathing wave speed (LH/s)
        let hist = voiceHistory, n = hist.count, head = voiceHead, hz = config.stepHz
        var maxMove: Float = 0
        for i in 0..<activeCount {
            var tx = bx[i] + wx[i], ty = by[i] + wy[i]
            let dx = bx[i] - cenX, dy = by[i] - cenY
            let r = sqrt(dx * dx + dy * dy) + 1e-6
            if aw > 1e-5 {
                // Voice amplitude as it was r/c seconds ago -> waves travel outward from the core.
                let lag = r / c * hz
                let l0 = Int(lag), fr = lag - Float(l0)
                let i0 = ((head - 1 - l0) % n + n) % n, i1 = ((head - 2 - l0) % n + n) % n
                let a = l0 + 1 < n ? hist[i0] * (1 - fr) + hist[i1] * fr : 0
                let amp = aw * a * tanh(r / 0.12) * exp(-r / 1.06)
                tx += dx / r * amp; ty += dy / r * amp
            }
            for rp in ripples {
                let ex = bx[i] - rp.x, ey = by[i] - rp.y
                let d = sqrt(ex * ex + ey * ey) + 1e-6
                let front = 0.9 * rp.age
                let z = (d - front) / 0.07
                let amp = 0.018 * exp(-z * z) * exp(-rp.age / 0.7) * smooth(rp.age / 0.12)
                tx += ex / d * amp; ty += ey / d * amp
            }
            tx -= cenX; ty -= cenY
            var mx = tx - rx[i], my = ty - ry[i]
            let m = sqrt(mx * mx + my * my)
            if m > 1e-7 {
                let s = 1 / pow(1 + pow(m / limit, 6), 1.0 / 6.0)
                mx *= s; my *= s
            }
            rx[i] += mx; ry[i] += my
            maxMove = max(maxMove, m * (m > 1e-7 ? 1 / pow(1 + pow(m / limit, 6), 1.0 / 6.0) : 1))
        }
        lastStepMaxMove = maxMove
    }

    // MARK: - Density (dot size only)

    private func updateDensity(alpha: Float) {
        if scratchX.count != count { scratchX = .init(repeating: 0, count: count); scratchY = scratchX }
        for i in 0..<activeCount { scratchX[i] = rx[i] + cenX; scratchY[i] = ry[i] + cenY }
        buildGrid(xs: scratchX, ys: scratchY)
        let h: Float = 0.016
        for i in 0..<activeCount {
            let x = rx[i], y = ry[i]
            let c = Int(cellOf[i]); let cx = c % gridN, cy = c / gridN
            var s: Float = 0
            for yy in max(0, cy - 1)...min(gridN - 1, cy + 1) {
                for xx in max(0, cx - 1)...min(gridN - 1, cx + 1) {
                    let cc = yy * gridN + xx
                    var k = Int(cellStart[cc]); let end = Int(cellStart[cc + 1])
                    while k < end {
                        let j = Int(sorted[k]); k += 1
                        let dx = x - rx[j], dy = y - ry[j]
                        let d2 = dx * dx + dy * dy
                        if d2 < h * h { let q = 1 - d2 / (h * h); s += q * q * q }
                    }
                }
            }
            density[i] += (s - density[i]) * alpha
        }
    }

    /// Dot radius in LH. Depth reads from size only: near dots are bigger, far dots smaller; denser places
    /// get slightly larger dots so they read brighter. No alpha and no extra shades anywhere.
    func radiusLH(_ i: Int) -> Float {
        let dn = pow(depth[i], 0.85)
        let dq = min(1, density[i] / 9)
        return (0.0019 + (0.0056 - 0.0019) * dn) * (0.82 + 0.18 * dq)
    }

    /// Mild perspective so near dots sit a touch further from the centre.
    func perspective(_ i: Int) -> Float { 1 + 0.07 * (depth[i] - 0.5) }

    // MARK: - Seeding (no template: a fresh, free-flowing galaxy every time)

    static func makeField(seed: UInt64) -> Field {
        var g = SplitMix(seed: seed ^ 0xA5A5_5A5A_1234_5678)
        let spin: Float = g.unit() < 0.5 ? 1 : -1
        var sats: [(rho: Float, ph: Float, om: Float, sig: Float, g: Float, nu: Float, psi: Float)] = []
        for _ in 0..<3 {
            sats.append((rho: g.range(0.24, 0.48), ph: g.range(0, 2 * .pi), om: g.range(0.25, 0.6) * (g.unit() < 0.7 ? spin : -spin),
                         sig: g.range(0.12, 0.22), g: g.range(0.10, 0.22) * (g.unit() < 0.5 ? 1 : -1),
                         nu: g.range(0.25, 0.6), psi: g.range(0, 2 * .pi)))
        }
        return Field(spin: spin, coreGamma: g.range(0.52, 0.68), coreSigma: g.range(0.27, 0.34), sats: sats,
                     strain: g.range(0.06, 0.13) * (g.unit() < 0.5 ? 1 : -1), strainAngle: g.range(0, .pi),
                     strainOmega: g.range(-0.2, 0.2))
    }

    private func seedCloud(seed: UInt64) {
        var g = SplitMix(seed: seed)
        let arms = 2 + Int(g.unit() * 3)                // 2...4 arms
        let pitch = g.range(0.28, 0.48)                 // log-spiral pitch
        let armPh = g.range(0, 2 * .pi)
        let squash = g.range(0.72, 1.0), tilt = g.range(0, .pi)
        let lop = g.range(0.0, 0.25), lopA = g.range(0, 2 * .pi)
        var xs = [Float](repeating: 0, count: count), ys = xs
        for i in 0..<count {
            var x: Float, y: Float
            if g.unit() < 0.28 {
                let r = abs(g.gauss()) * 0.13, a = g.range(0, 2 * .pi)
                x = r * cos(a); y = r * sin(a)
            } else {
                let arm = Int(g.unit() * Float(arms))
                let r = 0.10 + 0.62 * pow(g.unit(), 0.9)
                let theta = armPh + 2 * .pi * Float(arm) / Float(arms) + log(r / 0.1) / tan(pitch)
                let spread = 0.035 + 0.06 * r
                let a = theta + g.gauss() * spread / r
                let rr = r * (1 + lop * cos(theta - lopA)) + g.gauss() * 0.012
                x = rr * cos(a); y = rr * sin(a)
            }
            y *= squash
            xs[i] = x * cos(tilt) - y * sin(tilt); ys[i] = x * sin(tilt) + y * cos(tilt)
            depth[i] = g.unit()
        }
        // Colour: every dot is Inly Red #690008 (Ry, 13 Dec 2026). The seeded field below still runs exactly as
        // before, so the random stream, the layout and all motion are unchanged; its result is no longer used.
        let k1 = g.range(2.0, 4.5), k2 = g.range(2.0, 4.5), p1 = g.range(0, 6.28), p2 = g.range(0, 6.28)
        let score = (0..<count).map { i -> Float in
            let r = sqrt(xs[i] * xs[i] + ys[i] * ys[i]), a = atan2(ys[i], xs[i])
            return sin(k1 * xs[i] + p1) + sin(k2 * ys[i] + p2) + 0.8 * cos(Float(arms) * a - 6 * r) + 0.3 * g.gauss()
        }
        let order = (0..<count).sorted { score[$0] > score[$1] }
        _ = order
        for i in 0..<count { isWhite[i] = false }
        for i in 0..<count { bx[i] = xs[i]; by[i] = ys[i] }
        cenX = xs.reduce(0, +) / Float(count); cenY = ys.reduce(0, +) / Float(count)
    }
}

// MARK: - Small helpers

@inline(__always) fileprivate nonisolated func smooth(_ a: Float) -> Float { let t = min(max(a, 0), 1); return t * t * (3 - 2 * t) }
@inline(__always) fileprivate nonisolated func clamp01(_ a: Float) -> Float { min(max(a, 0), 1) }

fileprivate nonisolated func splitmix(_ s: inout UInt64) -> UInt64 {
    s &+= 0x9E3779B97F4A7C15
    var z = s
    z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
    z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
    return z ^ (z >> 31)
}

fileprivate nonisolated struct SplitMix {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 { splitmix(&state) }
    mutating func unit() -> Float { Float(next() >> 40) / Float(1 << 24) }
    mutating func range(_ a: Float, _ b: Float) -> Float { a + (b - a) * unit() }
    mutating func gauss() -> Float {
        let u = max(unit(), 1e-7), v = unit()
        return sqrt(-2 * log(u)) * cos(2 * .pi * v)
    }
}
