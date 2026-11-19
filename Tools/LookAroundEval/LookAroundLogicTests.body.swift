// Test body for gen.py (pub-her-look-around). The generated file lives in /tmp.
var fails = 0
func check(_ name: String, _ ok: Bool) { print((ok ? "PASS " : "FAIL ") + name); if !ok { fails += 1 } }
let inp = HerWorldInputs(hour: 21, weather: "storm", moonAgeTenths: 147, worldSeed: 271_058, worldStep: 40, tensionPct: 55, minutesAway: 300, credulityPct: 30, skepticismPct: 10, visit: 7)
var inp2 = inp; inp2.visit = 8
check("seed deterministic", inp.seed == inp.seed)
check("seed changes per visit", inp.seed != inp2.seed)
var inp3 = inp; inp3.weather = "clear"
check("seed follows weather", inp.seed != inp3.seed)
let a = HerWorld.build(.bloodbook, seed: inp.seed, inputs: inp, stormy: true, rainy: false, night: true, moonEdge: false, tension: 0.55, credulity: 0.3, at: Date(timeIntervalSince1970: 0))
let b = HerWorld.build(.bloodbook, seed: inp.seed, inputs: inp, stormy: true, rainy: false, night: true, moonEdge: false, tension: 0.55, credulity: 0.3, at: Date(timeIntervalSince1970: 0))
check("same seed same world (pins)", a.pins == b.pins && a.framing == b.framing && a.skySeed == b.skySeed)
let c = HerWorld.build(.bloodbook, seed: inp2.seed, inputs: inp2, stormy: true, rainy: false, night: true, moonEdge: false, tension: 0.55, credulity: 0.3)
check("different seed different world", c.pins.map(\.position) != a.pins.map(\.position))
check("layer1 2-4 pins", (2...4).contains(a.pins.filter { $0.layer == 1 }.count))
check("layer2 2-4 pins (storm adds)", (3...4).contains(a.pins.filter { $0.layer == 2 }.count))
check("pins inside artwork", a.pins.allSatisfy { $0.position.x > 0.05 && $0.position.x < 0.95 && $0.position.y > 0.08 && $0.position.y < 0.9 })
check("framing inside", a.framing.x >= 0.28 && a.framing.x <= 0.72 && a.framing.y >= 0.28 && a.framing.y <= 0.58)
check("unique pin ids", Set(a.pins.map(\.id)).count == a.pins.count)
// Over many seeds: deeper pins less reliable, credulous reader sees more misleading pins.
var r1 = 0.0, r2 = 0.0, n1 = 0.0, n2 = 0.0, misLo = 0, misHi = 0
for s in 1...400 {
  let w = HerWorld.build(.bloodbook, seed: UInt64(s) &* 0x9E37, inputs: nil, stormy: false, rainy: false, night: false, moonEdge: false, tension: 0.3, credulity: 0)
  for p in w.pins { if p.layer == 1 { r1 += p.report.reliability; n1 += 1 } else { r2 += p.report.reliability; n2 += 1 } }
  misLo += w.misleadingCount
  misHi += HerWorld.build(.bloodbook, seed: UInt64(s) &* 0x9E37, inputs: nil, stormy: false, rainy: false, night: false, moonEdge: false, tension: 0.3, credulity: 1).misleadingCount
}
check("layer 2 less reliable (\(String(format: "%.2f", r1/n1)) vs \(String(format: "%.2f", r2/n2)))", r2/n2 < r1/n1)
check("credulity raises misleading (\(misLo) -> \(misHi))", misHi > misLo)
check("RR builds framing, no pins", HerWorld.build(.rr, seed: 5, inputs: nil, stormy: false, rainy: false, night: false, moonEdge: false, tension: 0.3, credulity: 0).pins.isEmpty)
check("glitch seed deterministic", HerWorld.glitchSeed(after: 42, count: 1) == HerWorld.glitchSeed(after: 42, count: 1) && HerWorld.glitchSeed(after: 42, count: 1) != HerWorld.glitchSeed(after: 42, count: 2))
check("glitch only Bloodbook", HerWorld.build(.rr, seed: 5, inputs: nil, stormy: true, rainy: false, night: false, moonEdge: false, tension: 1, credulity: 0).glitchPerMinute == 0)
// Look-around
let f = LAC.dragFocus(start: SIMD2(0.5, 0.4), translation: SIMD2(0.1, 0), zoom: 1.14)
check("drag right moves view left (focus x down)", f.x < 0.5)
check("drag clamps", LAC.dragFocus(start: SIMD2(0.5, 0.4), translation: SIMD2(5, -5), zoom: 1.14) == SIMD2(0.02, 0.98))
// finger-locked: screen point of an artwork point under the finger moves with it
let z: Float = 1.36, start = SIMD2<Float>(0.5, 0.4), t = SIMD2<Float>(0.02, 0.01)
let art = SIMD2<Float>(0.45, 0.42)
func screen(_ p: SIMD2<Float>, _ focus: SIMD2<Float>) -> SIMD2<Float> { focus + (p - focus) * z }
let moved = screen(art, LAC.dragFocus(start: start, translation: t, zoom: z)) - screen(art, start)
check("finger-locked drag (\(moved) vs \(t))", abs(moved.x - t.x) < 0.001 && abs(moved.y - t.y) < 0.001)
var prev: SIMD2<Float>? = nil
var m = SIMD2<Float>(0.5, 0.4)
for _ in 0..<60 { m = LAC.motionFocus(base: SIMD2(0.5, 0.4), yaw: -0.2, pitch: 0, reduceMotion: false, previous: &prev) }
check("turn right looks right (\(m.x))", m.x > 0.65)
prev = nil
for _ in 0..<200 { m = LAC.motionFocus(base: SIMD2(0.5, 0.4), yaw: -3, pitch: 3, reduceMotion: false, previous: &prev) }
check("motion clamped to edges", m.x <= 0.98 && m.y <= 0.98 && m.x >= 0.02)
prev = nil
for _ in 0..<200 { m = LAC.motionFocus(base: SIMD2(0.5, 0.4), yaw: -0.45, pitch: 0, reduceMotion: true, previous: &prev) }
check("reduce motion subtle (\(m.x))", m.x < 0.61)
// window stays inside artwork for any clamped focus
var inside = true
for fx in stride(from: Float(0.02), through: 0.98, by: 0.08) { for zz in [Float(1.14), 1.36, 1.76] {
  let lo = fx + (0 - fx) / zz, hi = fx + (1 - fx) / zz; if lo < 0 || hi > 1 { inside = false } } }
check("visible window never leaves artwork", inside)
check("pins faint far/shallow", HX.strength(screen: SIMD2(0.95, 0.95), zoom: 1.14) < 0.2)
check("pins strong near/deep", HX.strength(screen: SIMD2(0.5, 0.5), zoom: 1.76) > 0.95)
check("glitch rare (<1.5% per check calm)", HX.glitchChance(perMinute: 0.05, stormy: false, secondsDeeper: 30) < 0.015)
check("storm + long deeper raises glitch", HX.glitchChance(perMinute: 0.05, stormy: true, secondsDeeper: 400) > HX.glitchChance(perMinute: 0.05, stormy: false, secondsDeeper: 30))
check("glitch chance capped", HX.glitchChance(perMinute: 1, stormy: true, secondsDeeper: 9999) <= 0.35 / 12 + 1e-9)
// RR scroll overlap: a look-around drag locks the page scroll only past 8 pt, only in Drag mode, only when enabled.
check("scroll lock: tap-size move does not lock", !HLG.shouldLock(enabled: true, dragEnabled: true, translation: CGSize(width: 3, height: 4)))
check("scroll lock: 8 pt drag on art locks", HLG.shouldLock(enabled: true, dragEnabled: true, translation: CGSize(width: 0, height: 8)))
check("scroll lock: Motion mode never locks (page scrolls)", !HLG.shouldLock(enabled: true, dragEnabled: false, translation: CGSize(width: 0, height: 120)))
check("scroll lock: off-art/disabled never locks", !HLG.shouldLock(enabled: false, dragEnabled: true, translation: CGSize(width: 0, height: 120)))
print(fails == 0 ? "ALL PASSED" : "\(fails) FAILED")
exit(fails == 0 ? 0 : 1)
