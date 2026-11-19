// Logic tests for pub-inlysi-adaptive-red. Compiles InlyAdaptiveRedMath.swift only.
import Foundation

var failed = 0
func expect(_ cond: @autoclosure () -> Bool, _ name: String) {
    if cond() { print("  ok  \(name)") }
    else { failed += 1; print("  FAIL  \(name)") }
}

func almost(_ a: Double, _ b: Double, eps: Double = 0.02) -> Bool { abs(a - b) < eps }

let ny = TimeZone(identifier: "America/New_York")!

// --- Sunset estimate for mid-November in Virginia / Eastern Time is late afternoon ---
var cal = Calendar(identifier: .gregorian)
cal.timeZone = ny
var parts = DateComponents(calendar: cal, timeZone: ny, year: 2026, month: 11, day: 17, hour: 12)
let midday = cal.date(from: parts)!
let sun = InlyDaylight.civilSun(on: midday, timeZone: ny)
let setHour = Double(cal.component(.hour, from: sun.sunset)) + Double(cal.component(.minute, from: sun.sunset)) / 60
let riseHour = Double(cal.component(.hour, from: sun.sunrise)) + Double(cal.component(.minute, from: sun.sunrise)) / 60
print("civil sun 17 Nov 2026 ET: sunrise \(sun.sunrise)  sunset \(sun.sunset)  (rise \(riseHour), set \(setHour))")
expect(setHour >= 16.0 && setHour <= 17.75, "sunset in New York mid-November is between 4:00 and 5:45 PM")
expect(riseHour >= 6.0 && riseHour <= 7.75, "sunrise in New York mid-November is between 6:00 and 7:45 AM")
expect(InlyDaylight.isNight(midday, timeZone: ny, sunrise: sun.sunrise, sunset: sun.sunset) == false, "noon is not night")
parts.hour = 20
let evening = cal.date(from: parts)!
expect(InlyDaylight.isNight(evening, timeZone: ny, sunrise: sun.sunrise, sunset: sun.sunset), "8 PM is night")

// --- Lift is modest, hue-locked, and contrast stays AA ---
let mark0 = InlyRedToken.mark.base
let mark1 = InlyAdaptiveRedColor.lifted(.mark, boost: 1)
let y0 = InlyAdaptiveRedColor.luminance(mark0)
let y1 = InlyAdaptiveRedColor.luminance(mark1)
print(String(format: "mark base Y=%.4f lifted Y=%.4f  rgb (%.0f,%.0f,%.0f) -> (%.0f,%.0f,%.0f)",
             y0, y1, mark0.r*255, mark0.g*255, mark0.b*255, mark1.r*255, mark1.g*255, mark1.b*255))
expect(y1 > y0, "full boost raises mark luminance")
expect(y1 <= y0 * 1.28, "mark lift is capped well below 30 percent")
expect((mark1.g / max(mark1.r, 0.001)) < 0.22, "lifted mark is still a deep red, not orange or pink")
expect(InlyAdaptiveRedColor.contrast(mark1, InlyAdaptiveRedColor.white) >= 4.5, "white on lifted mark is WCAG AA")
expect(InlyAdaptiveRedColor.contrast(mark1, InlyRedToken.core.base) >= 4.5, "core on lifted mark is WCAG AA")
let core1 = InlyAdaptiveRedColor.lifted(.core, boost: 1)
expect(InlyAdaptiveRedColor.contrast(core1, mark1) >= 4.5, "lifted core on lifted mark is WCAG AA")
let hot1 = InlyAdaptiveRedColor.lifted(.hot, boost: 1)
expect(hot1.r <= 1 && hot1.g <= 1 && hot1.b <= 1, "hot never blows out past 1")
expect(InlyAdaptiveRedColor.lifted(.mark, boost: 0) == mark0, "boost 0 returns the base mark")

// Every boost step keeps AA contrast.
var contrastOk = true
var maxDelta = 0.0
for i in 0...10 {
    let b = Double(i) / 10
    let m = InlyAdaptiveRedColor.lifted(.mark, boost: b)
    let c = InlyAdaptiveRedColor.lifted(.core, boost: b)
    if InlyAdaptiveRedColor.contrast(m, InlyAdaptiveRedColor.white) < 4.5 { contrastOk = false }
    if InlyAdaptiveRedColor.contrast(m, c) < 4.5 { contrastOk = false }
    maxDelta = max(maxDelta, abs(m.r - mark0.r) + abs(m.g - mark0.g) + abs(m.b - mark0.b))
}
expect(contrastOk, "every 0.1 boost step keeps WCAG AA for white and core on mark")
expect(maxDelta < 0.18, "channel travel stays small (not a new color)")

// --- Fade curve ---
expect(InlyAdaptiveRedColor.easeInOut(0) == 0 && InlyAdaptiveRedColor.easeInOut(1) == 1, "ease starts at 0 and ends at 1")
expect(InlyAdaptiveRedColor.easeInOut(0.5) == 0.5, "ease is symmetric")
expect(InlyAdaptiveRedColor.easeInOut(0.25) < 0.25, "ease starts slowly")
expect(almost(InlyAdaptiveRedColor.fadeDuration, 1.8), "fade is 1.8 seconds")

// --- Hysteresis: no flicker around the threshold ---
var h = InlyAdaptiveRedHysteresis(smoothedBrightness: 0.6)
parts.hour = 15
let afternoon = cal.date(from: parts)!
var lastDark = false
var flips = 0
for i in 0..<40 {
    let b = 0.30 + 0.04 * sin(Double(i))  // oscillates around the mid band
    let out = h.update(InlyAdaptiveRedInput(brightness: b, now: afternoon.addingTimeInterval(Double(i) * 0.3), timeZone: ny, enabled: true))
    if i > 4, out.isDark != lastDark { flips += 1 }
    lastDark = out.isDark
}
expect(flips == 0, "auto-brightness jitter around 0.30 in the afternoon does not flip the latch (flips=\(flips))")

// Night + dim screen latches dark, then a brief bump does not drop it.
h = InlyAdaptiveRedHysteresis(smoothedBrightness: 0.5)
var night = evening
var out = h.update(InlyAdaptiveRedInput(brightness: 0.22, now: night, timeZone: ny, enabled: true, sunset: sun.sunset, sunrise: sun.sunrise))
// Seed the smoother with a few samples.
for i in 1...8 {
    out = h.update(InlyAdaptiveRedInput(brightness: 0.22, now: night.addingTimeInterval(Double(i) * 0.4), timeZone: ny, enabled: true, sunset: sun.sunset, sunrise: sun.sunrise))
}
expect(out.isDark, "dim screen after sunset latches dark")
expect(out.source.contains("Screen brightness"), "source mentions screen brightness")
expect(["Likely", "Fairly sure", "Sure"].contains(out.confidenceWord), "confidence word is one of the allowed set")
expect(out.sourceLine.contains("·"), "source line is 'source · word'")
expect(!out.sourceLine.lowercased().contains("steady"), "user-facing source line never says 'steady'")
let darkBoost = out.boost
expect(darkBoost >= 0.55 && darkBoost <= 1, "latched boost has a floor and a cap")

out = h.update(InlyAdaptiveRedInput(brightness: 0.35, now: night.addingTimeInterval(6), timeZone: ny, enabled: true, sunset: sun.sunset, sunrise: sun.sunrise))
expect(out.isDark, "a brief mid brightness at night does not drop the latch")

for i in 0..<10 {
    out = h.update(InlyAdaptiveRedInput(brightness: 0.85, now: night.addingTimeInterval(10 + Double(i) * 0.4), timeZone: ny, enabled: true, sunset: sun.sunset, sunrise: sun.sunrise))
}
expect(!out.isDark, "turning the screen up bright at night eventually releases the latch")
expect(out.boost == 0, "released latch has zero boost")

// Switch off always wins.
h = InlyAdaptiveRedHysteresis(latchedDark: true, smoothedBrightness: 0.1)
out = h.update(InlyAdaptiveRedInput(brightness: 0.1, now: evening, timeZone: ny, enabled: false, sunset: sun.sunset, sunrise: sun.sunrise))
expect(!out.isDark && out.boost == 0, "settings off produces no boost")

// Reduce Transparency and Increase Contrast: no extra glow.
h = InlyAdaptiveRedHysteresis(smoothedBrightness: 0.15)
for i in 0..<8 {
    out = h.update(InlyAdaptiveRedInput(brightness: 0.15, now: evening.addingTimeInterval(Double(i) * 0.4), timeZone: ny,
                                        enabled: true, reduceTransparency: true, increaseContrast: true,
                                        sunset: sun.sunset, sunrise: sun.sunrise))
}
expect(out.isDark, "dark room still lifts luminance with accessibility options on")
expect(out.glow == 0, "Reduce Transparency and Increase Contrast suppress extra glow")

// Force flags.
h = InlyAdaptiveRedHysteresis()
out = h.update(InlyAdaptiveRedInput(brightness: 1, now: midday, timeZone: ny, force: .dark))
expect(out.isDark && out.boost == 1, "debug force dark works even at noon with a bright screen")
out = h.update(InlyAdaptiveRedInput(brightness: 0.05, now: evening, timeZone: ny, force: .light))
expect(!out.isDark && out.boost == 0, "debug force light works even in a dark room")

// Living worlds night flag is used when present.
h = InlyAdaptiveRedHysteresis(smoothedBrightness: 0.25)
for i in 0..<8 {
    out = h.update(InlyAdaptiveRedInput(brightness: 0.25, now: afternoon.addingTimeInterval(Double(i) * 0.4), timeZone: ny,
                                        livingWorldsNight: true))
}
expect(out.isDark, "living-worlds night plus a dim screen can latch during the calendar afternoon")

print(failed == 0 ? "\nAll AdaptiveRedEval tests passed." : "\n\(failed) AdaptiveRedEval test(s) failed.")
exit(failed == 0 ? 0 : 1)
