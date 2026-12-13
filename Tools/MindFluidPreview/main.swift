// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Mind fluid preview driver (CONCEPT). Runs the SAME InlyMindFluidSim the phone runs and dumps every
// 60 fps frame (2 sim steps at 120 Hz) for the offline renderer and metrics. The inputs below stand in for
// a person and for Mind (finger path, one logo tap, a speech-like amplitude); the sim itself has no timeline.
import Foundation

let args = CommandLine.arguments
let out = args.count > 1 ? args[1] : "/tmp/mindfluid.bin"
let seed = UInt64(args.count > 2 ? args[2] : "606") ?? 606
let duration: Double = Double(args.count > 3 ? args[3] : "27") ?? 27
let noTouch = args.contains("--no-touch")

let sim = InlyMindFluidSim(seed: seed)
let n = sim.count
let fps = 60.0
let nf = Int(duration * fps)

func sm(_ a: Double) -> Double { let t = min(max(a, 0), 1); return t * t * (3 - 2 * t) }
func bez(_ u: Double, _ p: [(Double, Double)]) -> (Double, Double) {
    let a = (1 - u) * (1 - u) * (1 - u), b = 3 * (1 - u) * (1 - u) * u, c = 3 * (1 - u) * u * u, d = u * u * u
    return (a * p[0].0 + b * p[1].0 + c * p[2].0 + d * p[3].0, a * p[0].1 + b * p[1].1 + c * p[2].1 + d * p[3].1)
}
// Finger path in LH (cloud-centred), like the v6 reference path.
let fpath: [(Double, Double)] = [(-0.55, 0.26), (-0.24, -0.19), (0.12, 0.31), (0.52, -0.17)]
let touchT = (1.6, 5.0)
let tapT = 6.5
let logo: (x: Float, y: Float) = (0, -1.18)   // top-centre Inly logo, in LH relative to the cloud centre
let endTalkT = 12.2
// Speech-like amplitude (two phrases of syllable bumps), seeded; Mind's voice stand-in. Not audio.
var rs = SplitMixLite(606 &+ 7)
var bumps: [(Double, Double, Double)] = []
for (a, b) in [(7.2, 9.4), (9.9, 11.8)] {
    var t = a
    while t < b { let d = rs.range(0.16, 0.30); bumps.append((t + d / 2, d / 2.6, rs.range(0.55, 1.0))); t += d + rs.range(0.02, 0.10) }
}
@MainActor func voice(_ t: Double) -> Float {
    var e = 0.0
    for (c, s, a) in bumps { let z = (t - c) / s; e += a * exp(-0.5 * z * z) }
    return Float(min(1, e))
}
@MainActor func mindEnergy(_ t: Double) -> Float {
    // Mind's own activity stand-in: awake after appearing, quiet, then a second wake later.
    if t < 0.3 { return 0 }
    if t < 6.0 { return 0.75 }
    if t >= 16.5 && t < 20.5 { return 0.8 }
    return 0
}

var fh = FileHandle(forWritingAtPath: out) ?? { FileManager.default.createFile(atPath: out, contents: nil); return FileHandle(forWritingAtPath: out)! }()
fh.truncateFile(atOffset: 0)
@MainActor func w32(_ v: [Float]) { v.withUnsafeBufferPointer { fh.write(Data(buffer: $0)) } }
// Header: n, nf, then isWhite (as float), depth.
w32([Float(n), Float(nf)])
w32(sim.isWhite.map { $0 ? 1 : 0 })
w32(sim.depth)
var talked = false, ended = false
var stepMs: [Double] = []
var meta: [Float] = []
var pressed = false
for f in 0..<nf {
    let t = Double(f) / fps
    // Inputs for this frame.
    sim.input.mindEnergy = mindEnergy(t)
    if !noTouch && t >= touchT.0 && t <= touchT.1 {
        let u = sm((t - touchT.0) / (touchT.1 - touchT.0))
        let p = bez(u, fpath); sim.touchMoved(to: (Float(p.0), Float(p.1)), dt: Float(1 / fps)); pressed = true
    } else if pressed && t > touchT.1 { sim.touchEnded(); pressed = false }
    // A drag attempted during the talk must be ignored.
    if t >= 8.4 && t <= 9.6 { let u = (t - 8.4) / 1.2; sim.touchMoved(to: (Float(-0.4 + 0.8 * u), 0.1), dt: Float(1 / fps)) }
    if t > 9.6 && t < 9.62 { sim.touchEnded() }
    if !talked && t >= tapT { sim.logoTapped(at: logo); talked = true }
    if talked && !ended && t >= endTalkT { sim.endTalk(); ended = true }
    sim.input.voiceAmplitude = voice(t)
    let t0 = Date()
    sim.step(); sim.step()
    stepMs.append(Date().timeIntervalSince(t0) * 1000 / 2)
    var buf = [Float](repeating: 0, count: n * 4)
    for i in 0..<n {
        let p = sim.perspective(i)
        buf[4 * i] = sim.rx[i] * p; buf[4 * i + 1] = sim.ry[i] * p; buf[4 * i + 2] = sim.radiusLH(i); buf[4 * i + 3] = 0
    }
    w32(buf)
    let fpPos: (Double, Double) = (!noTouch && t >= touchT.0 && t <= touchT.1) ? bez(sm((t - touchT.0) / (touchT.1 - touchT.0)), fpath) : (.nan, .nan)
    meta += [sim.energy, sim.isTalking ? 1 : 0, Float(sim.settleCount), sim.wakeMax, Float(fpPos.0), Float(fpPos.1), Float(sim.currentSeed % 100000), sim.isSettled ? 1 : 0]
}
w32(meta)
let sortedMs = stepMs.sorted()
let msg = String(format: "frames %d  dots %d  step ms (x86 Linux, -O) avg %.3f p95 %.3f max %.3f  settles %d\n", nf, n,
                 stepMs.reduce(0, +) / Double(stepMs.count), sortedMs[Int(Double(sortedMs.count - 1) * 0.95)], sortedMs.last!, sim.settleCount)
FileHandle.standardError.write(msg.data(using: .utf8)!)

struct SplitMixLite {
    var s: UInt64
    init(_ seed: UInt64) { s = seed }
    mutating func next() -> UInt64 { s &+= 0x9E3779B97F4A7C15; var z = s; z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9; z = (z ^ (z >> 27)) &* 0x94D049BB133111EB; return z ^ (z >> 31) }
    mutating func range(_ a: Double, _ b: Double) -> Double { a + (b - a) * Double(next() >> 11) / Double(1 << 53) }
}
