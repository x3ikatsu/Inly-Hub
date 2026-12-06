// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Unit tests for HeavyRunKeeper (Admin heavy-run Live Activity, 19 Nov 2026). Run: TESTING/unit/run-heavy-run-keeper-tests.sh
// Injected clock: a simulated 30 h heavy run is stepped through in seconds, no real waiting.
import Foundation

@main
struct HeavyRunKeeperTests {
    typealias K = HeavyRunKeeper

    /// Fake ActivityKit: applies the keeper's actions the way TestRunLiveController does (renew = start new, then end old).
    struct Fake {
        var live: [K.Live] = []
        var ended: [(id: String, final: Bool)] = []
        var started = 0
        var maxAlive = 0
        var maxAge: TimeInterval = 0
        var n = 0
        mutating func apply(_ actions: [K.Action], now: Date) {
            for a in actions {
                switch a {
                case .start(let run): n += 1; live.append(.init(id: "a\(n)", runId: run, startedAt: now)); started += 1
                case .renew(let old, let run):
                    n += 1; live.append(.init(id: "a\(n)", runId: run, startedAt: now)); started += 1
                    live.removeAll { $0.id == old }; ended.append((old, false))
                case .update: break
                case .endExtra(let id): live.removeAll { $0.id == id }; ended.append((id, false))
                case .endFinal(let id): live.removeAll { $0.id == id }; ended.append((id, true))
                }
            }
            maxAlive = max(maxAlive, live.count)
            for l in live { maxAge = max(maxAge, now.timeIntervalSince(l.startedAt)) }
        }
        /// iOS: an activity older than 8 h is ended by the system.
        mutating func iosEnforce(now: Date) -> Bool {
            let before = live.count
            live.removeAll { now.timeIntervalSince($0.startedAt) >= 8 * 3600 }
            return live.count != before
        }
    }

    static func main() {
        var passed = 0, failed = 0
        func check(_ n: String, _ ok: Bool) { if ok { passed += 1; print("PASS \(n)") } else { failed += 1; print("FAIL \(n)") } }
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)

        // Kinds
        check("three heavy kinds exactly", HeavyRunKind.allCases.map(\.rawValue) == ["big-push", "overnight-queue", "full-rigorous"])
        check("unknown kind is light", HeavyRunKind.from("quick") == nil && HeavyRunKind.from(nil) == nil && HeavyRunKind.from("") == nil)
        check("big push title", HeavyRunKind.from("big-push")?.title == "The big push")
        check("renew before 8 h", K.renewAfter < 8 * 3600 && K.renewAfter == 7.5 * 3600)
        check("push-to-start is off", K.pushToStartEnabled == false)

        // Light runs: the keeper never starts or renews anything.
        let light = K.Status(runId: "r1", heavy: nil, ended: false, updatedAt: t0)
        check("light run, nothing live -> no start", K.decide(now: t0, status: light, activities: []).isEmpty)
        let old = K.Live(id: "x", runId: "r1", startedAt: t0)
        check("light run at 7 h 45 -> no renew", K.decide(now: t0 + 7.75 * 3600, status: light, activities: [old]).isEmpty)
        check("no status -> nothing", K.decide(now: t0, status: nil, activities: [old]).isEmpty)

        // Heavy: start when missing, update when young, renew at 7 h 30.
        let heavy = K.Status(runId: "r1", heavy: .bigPush, ended: false, updatedAt: t0)
        check("heavy, missing -> start", K.decide(now: t0, status: heavy, activities: []) == [.start(runId: "r1")])
        check("heavy, other run's activity only -> start mine", K.decide(now: t0, status: heavy, activities: [.init(id: "o", runId: "r0", startedAt: t0)]) == [.start(runId: "r1")])
        check("heavy, 1 h old -> update", K.decide(now: t0 + 3600, status: .init(runId: "r1", heavy: .bigPush, ended: false, updatedAt: t0 + 3600), activities: [old]) == [.update(id: "x")])
        check("heavy, 7 h 29 -> update", K.decide(now: t0 + 7 * 3600 + 29 * 60, status: .init(runId: "r1", heavy: .bigPush, ended: false, updatedAt: t0 + 7 * 3600), activities: [old]) == [.update(id: "x")])
        check("heavy, 7 h 30 -> renew", K.decide(now: t0 + 7.5 * 3600, status: .init(runId: "r1", heavy: .bigPush, ended: false, updatedAt: t0 + 7 * 3600), activities: [old]) == [.renew(oldId: "x", runId: "r1")])
        let dupA = K.Live(id: "a", runId: "r1", startedAt: t0), dupB = K.Live(id: "b", runId: "r1", startedAt: t0 + 60)
        check("two live -> keep newest, end the other", K.decide(now: t0 + 120, status: .init(runId: "r1", heavy: .fullRigorous, ended: false, updatedAt: t0 + 120), activities: [dupA, dupB]) == [.endExtra(id: "a"), .update(id: "b")])
        check("ended -> final end, normal dismissal", K.decide(now: t0 + 60, status: .init(runId: "r1", heavy: .bigPush, ended: true, updatedAt: t0 + 60), activities: [old]) == [.endFinal(id: "x")])
        check("ended, nothing live -> no restart", K.decide(now: t0 + 60, status: .init(runId: "r1", heavy: .bigPush, ended: true, updatedAt: t0 + 60), activities: []).isEmpty)
        check("heavy but silent > 2 h -> treated as over", K.decide(now: t0 + 2 * 3600 + 1, status: heavy, activities: [old]) == [.endFinal(id: "x")])
        check("heavy but silent > 2 h, nothing live -> no start", K.decide(now: t0 + 2 * 3600 + 1, status: heavy, activities: []).isEmpty)

        // Simulated 30 h big push: Admin gets runtime every 10 min (foreground/relay/background refresh).
        var f = Fake(); var t = t0; var iosKills = 0
        while t < t0 + 30 * 3600 {
            if f.iosEnforce(now: t) { iosKills += 1 }
            f.apply(K.decide(now: t, status: .init(runId: "push", heavy: .bigPush, ended: false, updatedAt: t), activities: f.live), now: t)
            t += 600
        }
        check("30 h push: always exactly one live after each check", f.live.count == 1 && f.maxAlive == 1)
        check("30 h push: never reached iOS's 8 h cutoff", iosKills == 0 && f.maxAge < 8 * 3600)
        check("30 h push: renewed 3 times (4 activities)", f.started == 4)
        // Finish
        f.apply(K.decide(now: t, status: .init(runId: "push", heavy: .bigPush, ended: true, updatedAt: t), activities: f.live), now: t)
        check("finish: nothing left running, last end is final", f.live.isEmpty && f.ended.last?.final == true)
        check("after finish: no restart on later runtime", K.decide(now: t + 600, status: .init(runId: "push", heavy: .bigPush, ended: true, updatedAt: t), activities: f.live).isEmpty)

        // Restart after the activity disappears (user swiped it away, reboot, app killed): next runtime puts it back.
        var g = Fake(); g.apply(K.decide(now: t0, status: heavy, activities: []), now: t0)
        g.live.removeAll()
        g.apply(K.decide(now: t0 + 300, status: .init(runId: "r1", heavy: .bigPush, ended: false, updatedAt: t0 + 300), activities: g.live), now: t0 + 300)
        check("missing mid-run -> restarted at next runtime", g.live.count == 1 && g.started == 2)

        // Light run simulated 10 h: the keeper never acts.
        var l = Fake(); var u = t0
        while u < t0 + 10 * 3600 { l.apply(K.decide(now: u, status: .init(runId: "q", heavy: nil, ended: false, updatedAt: u), activities: l.live), now: u); u += 600 }
        check("10 h light run: keeper never started anything", l.started == 0)

        print("\(passed)/\(passed + failed) passed")
        exit(failed == 0 ? 0 : 1)
    }
}
