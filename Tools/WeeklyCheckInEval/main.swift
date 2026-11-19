// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Standalone logic tests for WeeklyCheckInTiming. Compile with Tools/WeeklyCheckInEval/run.sh when disk allows.

import Foundation

@main
enum WeeklyCheckInEval {
    static func main() {
        var failed = 0
        func expect(_ cond: Bool, _ name: String) {
            if cond { print("ok  \(name)") }
            else { print("FAIL \(name)"); failed += 1 }
        }

        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "America/New_York")!
        cal.firstWeekday = 2

        func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int, _ min: Int) -> Date {
            var c = DateComponents()
            c.year = y; c.month = m; c.day = d; c.hour = h; c.minute = min; c.second = 0
            return cal.date(from: c)!
        }

        // Monday 16 Nov 2026 is a Monday in America/New_York.
        let mondayMorning = date(2026, 11, 16, 10, 0)
        expect(cal.component(.weekday, from: mondayMorning) == 2, "16 Nov 2026 is Monday")
        let plan = WeeklyCheckInTiming.plan(now: mondayMorning, calendar: cal, signals: WeeklyCheckInSignals())
        expect(plan.usedDefault, "default window when there is no history")
        expect(cal.component(.hour, from: plan.fireAt) == 18 && cal.component(.minute, from: plan.fireAt) == 30, "default 6:30 PM")
        expect(plan.source == "Default Monday evening window", "default source line")
        expect(!WeeklyCheckInTiming.shouldOffer(now: mondayMorning, plan: plan, completed: false, calendar: cal), "not before the window")
        expect(WeeklyCheckInTiming.shouldOffer(now: date(2026, 11, 16, 18, 35), plan: plan, completed: false, calendar: cal), "offer in the window")
        expect(WeeklyCheckInTiming.shouldOffer(now: date(2026, 11, 16, 20, 0), plan: plan, completed: false, calendar: cal), "still offer later Monday")
        expect(!WeeklyCheckInTiming.shouldOffer(now: date(2026, 11, 17, 18, 35), plan: plan, completed: false, calendar: cal), "no mid-week offer")
        expect(!WeeklyCheckInTiming.shouldOffer(now: date(2026, 11, 16, 18, 35), plan: plan, completed: true, calendar: cal), "no offer after done")

        let tuesday = date(2026, 11, 17, 9, 0)
        let next = WeeklyCheckInTiming.plan(now: tuesday, calendar: cal, signals: WeeklyCheckInSignals())
        expect(cal.component(.day, from: next.monday) == 23, "missed Monday rolls to next Monday")
        expect(!WeeklyCheckInTiming.shouldOffer(now: tuesday, plan: next, completed: false, calendar: cal), "Tuesday is not an offer day")

        var unlocks: [Date] = []
        for week in 0..<5 {
            unlocks.append(date(2026, 10, 12, 19, 5).addingTimeInterval(TimeInterval(week * 7 * 86_400)))
        }
        let monday = WeeklyCheckInTiming.monday(for: mondayMorning, calendar: cal)
        let y = cal.component(.year, from: monday)
        let mo = cal.component(.month, from: monday)
        let d = cal.component(.day, from: monday)
        let busy = [WeeklyCheckInBusy(start: date(y, mo, d, 18, 0), end: date(y, mo, d, 19, 0))]
        let learned = WeeklyCheckInTiming.plan(
            now: mondayMorning, calendar: cal,
            signals: WeeklyCheckInSignals(unlocks: unlocks, busy: busy, quietMinutes: (start: 23 * 60, end: 7 * 60))
        )
        expect(!learned.usedDefault, "enough Monday samples leave the default")
        expect(!(busy[0].start..<busy[0].end).contains(learned.fireAt), "avoids the calendar meeting")
        expect(cal.component(.hour, from: learned.fireAt) >= WeeklyCheckInTiming.earliestHour, "not before 10 AM")
        expect(cal.component(.hour, from: learned.fireAt) < WeeklyCheckInTiming.latestHour, "not after 9 PM")

        let banned = "stead" + "y"
        for s in [plan.source, learned.source, "A short check-in for this week. Take a minute when you're ready.", "Your time is yours.", "This is meant to be short. Your time is yours."] {
            expect(!s.lowercased().contains(banned), "copy is clean: \(s)")
        }

        if failed == 0 {
            print("All WeeklyCheckInTiming checks passed.")
        } else {
            fputs("\(failed) check(s) failed.\n", stderr)
            exit(1)
        }
    }
}
