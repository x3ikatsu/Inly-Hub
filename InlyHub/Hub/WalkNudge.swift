// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Move-10 walk nudge. Observational copy only. On-device. At most once a day. Silent during crisis.

import Foundation

enum WalkNudge: Sendable {
    static let dayKey = InlySettingsKey.walkNudgeDay.rawValue

    /// Zhang & Chen, Journal of Happiness Studies (2019). Observational; a link, not a cause.
    static let body = String(localized: "If you want a change of scene, a short walk is one option. A 2019 observational review (Zhang & Chen) found that as little as 10 minutes of activity a week was linked to people reporting higher happiness. That's a link, not proof it will change how you feel.")

    static let citation = String(localized: "Zhang & Chen, Journal of Happiness Studies, 2019 (observational).")

    static func isStressedCheckIn(_ message: String) -> Bool {
        let text = CrisisDetector.normalize(message)
        let cues = [
            "stress", "stressed", "overwhelm", "overwhelmed", "too much in my head",
            "burning out", "burned out", "under pressure", "tension",
            "can't cope", "cant cope", "too much on",
        ]
        return cues.contains(where: { text.contains($0) })
    }

    static func shouldOffer(message: String, crisis: Bool) -> Bool {
        guard !crisis else { return false }
        return isStressedCheckIn(message)
    }

    static func offeredToday(now: Date = Date(), calendar: Calendar = .current) -> Bool {
        let today = calendar.startOfDay(for: now).timeIntervalSince1970
        let stored = UserDefaults.standard.double(forKey: dayKey)
        return stored > 0 && calendar.isDate(Date(timeIntervalSince1970: stored), inSameDayAs: now) || stored == today
    }

    static func canOfferToday(now: Date = Date()) -> Bool {
        !offeredToday(now: now)
    }

    static func markOffered(now: Date = Date()) {
        UserDefaults.standard.set(now.timeIntervalSince1970, forKey: dayKey)
    }

    static func resetForTests() {
        UserDefaults.standard.removeObject(forKey: dayKey)
    }

    /// Extra line only when Health actually returned minutes this week. Never invented.
    static func healthLine(weekMinutes: Int?) -> String? {
        guard let minutes = weekMinutes, minutes > 0 else { return nil }
        return minutes == 1
            ? String(localized: "This week, Apple Health shows 1 minute of exercise.")
            : String(localized: "This week, Apple Health shows \(minutes) minutes of exercise.",
                     comment: "Walk nudge. Plural: needs one/few/many/other in Russian.")
    }

    /// Safety net for copy reviews and evals.
    static func copyIsObservational(_ text: String) -> Bool {
        let n = CrisisDetector.normalize(text)
        let causal = [
            "will make you happier", "will make you happy",
            "makes you happier", "make you happier",
            "will improve your happiness", "will raise your happiness",
        ]
        return !causal.contains(where: { n.contains($0) }) && n.contains("linked to")
    }
}
