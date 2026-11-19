// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// pub-inlysi-adaptive-red: pure math for inferring a dark room and lifting Inly's reds a little.
// No UIKit, no camera, no network. Safe to unit-test on a Mac.

import Foundation

/// Tokens in Inly's crimson family. Hexes match the base `InlyPalette` values.
nonisolated public enum InlyRedToken: String, CaseIterable, Sendable {
    case mark, deep, caret, hot, core

    /// sRGB 0...1, the base (unlifted) color.
    public var base: (r: Double, g: Double, b: Double) {
        switch self {
        case .mark: return (139 / 255, 13 / 255, 22 / 255)   // #8B0D16
        case .deep: return (77 / 255, 6 / 255, 11 / 255)
        case .caret: return (179 / 255, 32 / 255, 32 / 255)
        case .hot: return (199 / 255, 56 / 255, 56 / 255)
        case .core: return (255 / 255, 227 / 255, 224 / 255)
        }
    }
}

/// How the estimate was forced in a debug or test preview. Never shown as user copy.
nonisolated public enum InlyAdaptiveRedForce: String, Sendable {
    case dark, light
}

nonisolated public struct InlyAdaptiveRedInput: Sendable {
    public var brightness: Double
    public var now: Date
    public var timeZone: TimeZone
    public var enabled: Bool
    public var reduceTransparency: Bool
    public var increaseContrast: Bool
    /// Living worlds' own night flag, when that feature has already read the room.
    public var livingWorldsNight: Bool?
    /// Civil sunset for this local day, when a better estimate is already available.
    public var sunset: Date?
    /// Civil sunrise for this local day, when available.
    public var sunrise: Date?
    public var force: InlyAdaptiveRedForce?

    public init(brightness: Double, now: Date = Date(), timeZone: TimeZone = .current, enabled: Bool = true,
                reduceTransparency: Bool = false, increaseContrast: Bool = false, livingWorldsNight: Bool? = nil,
                sunset: Date? = nil, sunrise: Date? = nil, force: InlyAdaptiveRedForce? = nil) {
        self.brightness = min(1, max(0, brightness))
        self.now = now
        self.timeZone = timeZone
        self.enabled = enabled
        self.reduceTransparency = reduceTransparency
        self.increaseContrast = increaseContrast
        self.livingWorldsNight = livingWorldsNight
        self.sunset = sunset
        self.sunrise = sunrise
        self.force = force
    }
}

nonisolated public struct InlyAdaptiveRedOutput: Sendable, Equatable {
    public var isDark: Bool
    /// 0...1, how much of the capped lift to apply.
    public var boost: Double
    /// 0...1 extra glow (opacity only, never radius). Always 0 when Reduce Transparency or Increase Contrast is on.
    public var glow: Double
    public var source: String
    public var confidence: Double
    public var confidenceWord: String
    public var sourceLine: String
}

/// Civil sunrise and sunset with no location permission: timezone meridian + a mid-latitude for that zone.
/// Living worlds can supply a better pair; when they do, those dates win.
nonisolated public enum InlyDaylight {
    /// Seconds from local midnight to sunrise and sunset.
    public static func civilSun(on day: Date, timeZone: TimeZone) -> (sunrise: Date, sunset: Date) {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        let start = cal.startOfDay(for: day)
        let doy = Double(cal.ordinality(of: .day, in: .year, for: day) ?? 1)
        let gamma = 2 * Double.pi / 365 * (doy - 1)
        // Solar declination (radians), compact NOAA-style approximation.
        let decl = 0.006918 - 0.399912 * cos(gamma) + 0.070257 * sin(gamma)
            - 0.006758 * cos(2 * gamma) + 0.000907 * sin(2 * gamma)
            - 0.002697 * cos(3 * gamma) + 0.00148 * sin(3 * gamma)
        let lat = defaultLatitude(for: timeZone) * Double.pi / 180
        // Equation of time (minutes).
        let eot = 229.18 * (0.000075 + 0.001868 * cos(gamma) - 0.032077 * sin(gamma)
            - 0.014615 * cos(2 * gamma) - 0.040849 * sin(2 * gamma))
        let arg = -tan(lat) * tan(decl)
        let ha: Double
        if arg <= -1 { ha = Double.pi }
        else if arg >= 1 { ha = 0 }
        else { ha = acos(max(-1, min(1, arg))) }
        // Solar noon in minutes from local midnight at the zone meridian, then ± hour angle.
        // (4 minutes per degree; ha is radians.) Without a location, the zone meridian is the only honest guess.
        let noon = 720 - eot - (Double(timeZone.secondsFromGMT(for: day)) / 60 - defaultLongitudeHours(for: timeZone) * 60)
        let half = (ha * 180 / Double.pi) * 4
        let riseMin = noon - half
        let setMin = noon + half
        return (start.addingTimeInterval(riseMin * 60), start.addingTimeInterval(setMin * 60))
    }

    /// Mid-latitude for a timezone. America/New_York uses 38° N (Virginia), where Inly, Inc. is being formed.
    public static func defaultLatitude(for timeZone: TimeZone) -> Double {
        let id = timeZone.identifier
        if id.contains("New_York") || id.contains("Detroit") || id.contains("Indiana") { return 38 }
        if id.contains("Chicago") || id.contains("Menominee") { return 41 }
        if id.contains("Denver") || id.contains("Phoenix") || id.contains("Boise") { return 39 }
        if id.contains("Los_Angeles") || id.contains("Vancouver") { return 37 }
        if id.contains("Anchorage") { return 61 }
        if id.contains("Honolulu") { return 21 }
        if id.contains("London") || id.contains("Berlin") || id.contains("Paris") { return 51 }
        if id.hasPrefix("America/") { return 38 }
        return 40
    }

    public static func defaultLongitudeHours(for timeZone: TimeZone) -> Double {
        // Standard meridian for the zone, in hours west (negative) or east of Greenwich.
        Double(timeZone.secondsFromGMT(for: Date(timeIntervalSince1970: 0))) / 3600
    }

    public static func isNight(_ now: Date, timeZone: TimeZone, sunrise: Date?, sunset: Date?) -> Bool {
        let sun = (sunrise != nil && sunset != nil) ? (sunrise: sunrise!, sunset: sunset!) : civilSun(on: now, timeZone: timeZone)
        // Night is after sunset and before sunrise (sunrise may be the following morning).
        if sun.sunset > sun.sunrise {
            return now < sun.sunrise || now >= sun.sunset
        }
        return now >= sun.sunset && now < sun.sunrise
    }

    /// 0 at midday, 1 well after sunset / before sunrise. A short shoulder around sunset so it doesn't flip at the minute.
    public static func nightWeight(_ now: Date, timeZone: TimeZone, sunrise: Date?, sunset: Date?) -> Double {
        let sun = (sunrise != nil && sunset != nil) ? (sunrise: sunrise!, sunset: sunset!) : civilSun(on: now, timeZone: timeZone)
        let shoulder: TimeInterval = 20 * 60
        if now >= sun.sunset {
            let t = (now.timeIntervalSince(sun.sunset)) / shoulder
            return min(1, max(0, t))
        }
        if now <= sun.sunrise {
            let t = (sun.sunrise.timeIntervalSince(now)) / shoulder
            return min(1, max(0, t))
        }
        let toSet = sun.sunset.timeIntervalSince(now)
        if toSet <= shoulder {
            return min(1, max(0, 1 - toSet / shoulder)) * 0.45
        }
        return 0
    }
}

/// Color science: lift luminance only, keep chromaticity, cap so the red never blows out or fails contrast.
nonisolated public enum InlyAdaptiveRedColor {
    public static let fadeDuration: Double = 1.8

    /// Relative luminance lift at full boost, by token. Small on purpose, like a display calibration, not a new paint.
    public static func maxRelativeLift(for token: InlyRedToken) -> Double {
        switch token {
        case .mark: return 0.22
        case .deep: return 0.18
        case .caret: return 0.18
        case .hot: return 0.10
        case .core: return 0.03
        }
    }

    public static func srgbToLinear(_ c: Double) -> Double {
        c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
    }

    public static func linearToSrgb(_ c: Double) -> Double {
        let x = min(1, max(0, c))
        return x <= 0.0031308 ? 12.92 * x : 1.055 * pow(x, 1 / 2.4) - 0.055
    }

    public static func luminance(_ srgb: (r: Double, g: Double, b: Double)) -> Double {
        0.2126 * srgbToLinear(srgb.r) + 0.7152 * srgbToLinear(srgb.g) + 0.0722 * srgbToLinear(srgb.b)
    }

    public static func contrast(_ a: (r: Double, g: Double, b: Double), _ b: (r: Double, g: Double, b: Double)) -> Double {
        let la = luminance(a), lb = luminance(b)
        let hi = max(la, lb), lo = min(la, lb)
        return (hi + 0.05) / (lo + 0.05)
    }

    public static let black = (r: 0.0, g: 0.0, b: 0.0)
    public static let white = (r: 1.0, g: 1.0, b: 1.0)

    /// Lifted sRGB for a token at boost 0...1. Hue stays put; channels are scaled together in linear light.
    public static func lifted(_ token: InlyRedToken, boost: Double) -> (r: Double, g: Double, b: Double) {
        let amount = min(1, max(0, boost))
        let base = token.base
        if amount <= 0.0001 { return base }
        let lin = (r: srgbToLinear(base.r), g: srgbToLinear(base.g), b: srgbToLinear(base.b))
        let y = 0.2126 * lin.r + 0.7152 * lin.g + 0.0722 * lin.b
        guard y > 0.00001 else { return base }
        // Relative lift, plus a tiny absolute cap so already-bright tokens (hot, core) barely move.
        let absoluteCap: Double
        switch token {
        case .core: absoluteCap = 0.012
        case .hot: absoluteCap = 0.018
        default: absoluteCap = 0.016
        }
        let targetY = min(y * (1 + maxRelativeLift(for: token) * amount), y + absoluteCap, token == .core ? 0.86 : 0.20)
        var scale = targetY / y
        let peak = max(lin.r, max(lin.g, lin.b)) * scale
        if peak > 1 { scale /= peak }
        let out = (r: lin.r * scale, g: lin.g * scale, b: lin.b * scale)
        var srgb = (r: linearToSrgb(out.r), g: linearToSrgb(out.g), b: linearToSrgb(out.b))
        // Never let white (or core) on this red drop below WCAG AA (4.5:1). Graphics vs black stay readable.
        srgb = clampedForContrast(token, srgb)
        return srgb
    }

    public static func clampedForContrast(_ token: InlyRedToken, _ srgb: (r: Double, g: Double, b: Double)) -> (r: Double, g: Double, b: Double) {
        switch token {
        case .core:
            // Core sits on mark; keep it a highlight, not white, and keep contrast with mark ≥ 4.5:1.
            if contrast(srgb, InlyRedToken.mark.base) < 4.5 { return token.base }
            return srgb
        case .mark, .deep, .caret, .hot:
            let current = srgb
            // White text on mark/caret, and core on mark, must stay AA. If a lift would break that, ease it back.
            let partner = token == .mark ? InlyRedToken.core.base : white
            if contrast(current, partner) < 4.5 || contrast(current, white) < 4.5 {
                return token.base
            }
            // Also keep contrast of core (lifted a little) against lifted mark.
            if token == .mark, contrast(current, liftedWithoutRecurse(.core, 1)) < 4.5 {
                return token.base
            }
            return current
        }
    }

    /// Lift without the mark↔core recursion.
    private static func liftedWithoutRecurse(_ token: InlyRedToken, _ boost: Double) -> (r: Double, g: Double, b: Double) {
        let amount = min(1, max(0, boost))
        let base = token.base
        let lin = (r: srgbToLinear(base.r), g: srgbToLinear(base.g), b: srgbToLinear(base.b))
        let y = 0.2126 * lin.r + 0.7152 * lin.g + 0.0722 * lin.b
        guard y > 0.00001 else { return base }
        let targetY = min(y * (1 + maxRelativeLift(for: token) * amount), y + 0.012)
        let scale = targetY / y
        return (linearToSrgb(lin.r * scale), linearToSrgb(lin.g * scale), linearToSrgb(lin.b * scale))
    }

    public static func easeInOut(_ t: Double) -> Double {
        let x = min(1, max(0, t))
        return x < 0.5 ? 2 * x * x : 1 - pow(-2 * x + 2, 2) / 2
    }
}

/// Smooth darkness estimate with hysteresis so Auto-Brightness never flickers the reds.
nonisolated public struct InlyAdaptiveRedHysteresis: Sendable {
    public var latchedDark: Bool
    public var smoothedBrightness: Double
    public var lastUpdate: Date?

    public init(latchedDark: Bool = false, smoothedBrightness: Double = 0.6, lastUpdate: Date? = nil) {
        self.latchedDark = latchedDark
        self.smoothedBrightness = min(1, max(0, smoothedBrightness))
        self.lastUpdate = lastUpdate
    }

    public mutating func update(_ input: InlyAdaptiveRedInput) -> InlyAdaptiveRedOutput {
        if let force = input.force {
            latchedDark = (force == .dark) && input.enabled
            let boost: Double = latchedDark ? 1 : 0
            return makeOutput(input: input, brightnessScore: force == .dark ? 1 : 0, timeScore: force == .dark ? 1 : 0, boost: boost, forced: true)
        }

        let dt: TimeInterval
        if let last = lastUpdate { dt = min(2, max(0.05, input.now.timeIntervalSince(last))) }
        else { dt = 0.4 }
        lastUpdate = input.now
        // Exponential moving average, ~0.8 s time constant, so a brief Auto-Brightness dip never shows.
        let tau = 0.8
        let alpha = 1 - exp(-dt / tau)
        smoothedBrightness += (input.brightness - smoothedBrightness) * alpha

        let brightnessScore = 1 - smoothstep(0.18, 0.42, smoothedBrightness)
        var timeScore = InlyDaylight.nightWeight(input.now, timeZone: input.timeZone, sunrise: input.sunrise, sunset: input.sunset)
        if let night = input.livingWorldsNight {
            timeScore = night ? max(timeScore, 0.85) : min(timeScore, 0.4)
        }
        // Very dim screens still count in the daytime (a dark room with the blinds closed).
        var combined = 0.65 * brightnessScore + 0.35 * timeScore
        if smoothedBrightness <= 0.14 { combined = max(combined, 0.72) }

        // Schmitt trigger plus a dead zone around the latch, so it never chatters.
        if latchedDark {
            if combined <= 0.40 { latchedDark = false }
        } else {
            if combined >= 0.58 { latchedDark = true }
        }

        guard input.enabled, latchedDark else {
            return makeOutput(input: input, brightnessScore: brightnessScore, timeScore: timeScore, boost: 0, forced: false)
        }
        // Once latched, the boost follows how dark it still looks, with a floor so it doesn't pulse.
        let boost = min(1, 0.55 + 0.45 * max(0, (combined - 0.40) / 0.60))
        return makeOutput(input: input, brightnessScore: brightnessScore, timeScore: timeScore, boost: boost, forced: false)
    }

    private func makeOutput(input: InlyAdaptiveRedInput, brightnessScore: Double, timeScore: Double, boost: Double, forced: Bool) -> InlyAdaptiveRedOutput {
        let isDark = boost > 0.001
        let glow: Double
        if !isDark || input.reduceTransparency || input.increaseContrast {
            glow = 0
        } else {
            // Opacity only, and tiny — a hint of life, not a bloom.
            glow = 0.55 * boost
        }
        let src: String
        let conf: Double
        if forced {
            src = "Screen brightness"
            conf = 1
        } else if brightnessScore >= 0.55 && timeScore >= 0.55 {
            src = "Screen brightness + local time"
            conf = 0.82 + 0.1 * min(brightnessScore, timeScore)
        } else if brightnessScore >= 0.55 {
            src = "Screen brightness"
            conf = 0.58 + 0.2 * brightnessScore
        } else if timeScore >= 0.55 {
            src = "Local time"
            conf = 0.5 + 0.15 * timeScore
        } else {
            src = "Screen brightness"
            conf = 0.4
        }
        let word: String
        if conf >= 0.8 { word = "Sure" }
        else if conf >= 0.7 { word = "Fairly sure" }
        else if conf >= 0.55 { word = "Likely" }
        else if conf >= 0.45 { word = "Somewhat sure" }
        else { word = "Not sure" }
        return InlyAdaptiveRedOutput(
            isDark: isDark,
            boost: isDark ? boost : 0,
            glow: glow,
            source: src,
            confidence: min(1, conf),
            confidenceWord: word,
            sourceLine: "\(src) · \(word)"
        )
    }

    private func smoothstep(_ edge0: Double, _ edge1: Double, _ x: Double) -> Double {
        let t = min(1, max(0, (x - edge0) / (edge1 - edge0)))
        return t * t * (3 - 2 * t)
    }
}
