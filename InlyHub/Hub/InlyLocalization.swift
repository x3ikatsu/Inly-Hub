// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).

import Foundation

/// Which language Hub's screens are in, and the locale its dates and times follow.
///
/// English is the source language. Russian is set up in the String Catalog but stays hidden in
/// public builds until Ry ships it: only a Debug build launched with "-InlyRussianPreview YES"
/// (and the iPhone or scheme language set to Russian) shows it.
nonisolated enum InlyLanguage {
    /// Debug-only preview switch for Russian. Always off in public (Release) builds.
    static var russianEnabled: Bool {
        #if DEBUG
        return UserDefaults.standard.bool(forKey: "InlyRussianPreview")
        #else
        return false
        #endif
    }

    /// The language the screens are showing ("en" unless a shipped or previewed translation applies).
    static var uiLanguage: String {
        screenLanguage(resolved: Bundle.main.preferredLocalizations.first ?? "en", russianEnabled: russianEnabled)
    }

    /// Russian resolves to English unless the preview switch is on (public builds: always English).
    static func screenLanguage(resolved: String, russianEnabled: Bool) -> String {
        if resolved.hasPrefix("ru"), !russianEnabled { return "en" }
        return resolved
    }

    static var uiIsEnglish: Bool { uiLanguage.hasPrefix("en") || uiLanguage == "Base" }

    /// Dates and times follow the screen language with the user's region (so month names never
    /// mix languages), and the user's own settings when the iPhone's language matches.
    static var displayLocale: Locale {
        let current = Locale.autoupdatingCurrent
        let ui = uiIsEnglish ? "en" : uiLanguage
        if current.identifier.hasPrefix(ui) { return current }
        if let region = current.region?.identifier { return Locale(identifier: ui + "_" + region) }
        return Locale(identifier: ui)
    }

    /// English keeps its exact current format (so English screens don't change by a byte); other
    /// languages get the same fields in their own order from a template ("13 декабря 2026").
    static func dateFormatter(english format: String, englishLocale: Locale? = nil, template: String,
                              calendar: Calendar? = nil, timeZone: TimeZone? = nil) -> DateFormatter {
        let f = DateFormatter()
        if let calendar { f.calendar = calendar }
        if let timeZone { f.timeZone = timeZone }
        if uiIsEnglish {
            if let englishLocale { f.locale = englishLocale }
            f.dateFormat = format
        } else {
            f.locale = displayLocale
            f.setLocalizedDateFormatFromTemplate(template)
        }
        return f
    }

    /// Clock time in the screen language: English keeps "9 PM" / "9:30 PM"; Russian gets 21:00 / 21:30.
    static func clock(hour: Int, minute: Int, english: () -> String) -> String {
        if uiIsEnglish { return english() }
        var parts = DateComponents()
        parts.calendar = Calendar(identifier: .gregorian)
        parts.year = 2026; parts.month = 1; parts.day = 5; parts.hour = hour; parts.minute = minute
        guard let date = parts.calendar?.date(from: parts) else { return english() }
        let f = DateFormatter()
        f.locale = displayLocale
        f.setLocalizedDateFormatFromTemplate("jmm")
        return f.string(from: date)
    }
}

// Linux test harnesses only (TESTING/unit, HubSuite): swift-corelibs Foundation has no
// String(localized:). On Apple platforms this compiles to nothing and the real API is used.
#if !canImport(Darwin)
extension String {
    init(localized key: String, comment: StaticString? = nil) { self = key }
}
#endif
