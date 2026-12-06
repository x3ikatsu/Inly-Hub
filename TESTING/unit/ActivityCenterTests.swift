// Activity banner state: working, progress, done, replace, stack, and dwell.
// Run: TESTING/unit/run-activity-center-tests.sh
#if INLY_XCTEST_HOST
@testable import InlyHub
#endif
import Foundation

@MainActor
enum ActivityCenterChecks {
    static var failures = 0

    static func check(_ name: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") {
        print((ok ? "PASS " : "FAIL ") + name + (ok ? "" : "  " + detail()))
        if !ok { failures += 1 }
    }

    static func run() async -> Int {
        failures = 0
        var seq = 0
        func uid() -> UUID {
            seq += 1
            return UUID(uuidString: String(format: "00000000-0000-0000-0000-%012x", seq))!
        }
        var clock = Date(timeIntervalSince1970: 10_000)
        let center = ActivityCenter(makeID: { uid() }, now: { clock })

        let upload = center.present(title: "Uploading", subtitle: "")
        check("present starts working", center.items.first?.phase == .working && center.items.first?.progress == nil)
        check("present announces Uploading with no detail line",
              center.announcement == "Uploading" && center.items.first?.subtitle == "")
        check("present is recorded", center.changes == [.presented(id: upload, title: "Uploading")])

        center.report(upload, progress: 0)
        check("zero stays working", center.items.first?.phase == .working && center.items.first?.progress == 0)
        center.report(upload, progress: -0.4)
        check("negative clamps to zero and stays working", center.items.first?.progress == 0 && center.items.first?.phase == .working)

        let tick = center.announcementTick
        center.report(upload, progress: 0.2)
        check("under 25 percent does not announce", center.announcementTick == tick)
        center.report(upload, progress: 0.25, subtitle: "Still uploading…")
        check("progress does not announce a percentage", center.announcement == "Uploading" && center.announcementTick == tick)
        check("subtitle can update with progress", center.items.first?.subtitle == "Still uploading…")
        center.report(upload, progress: 0.3)
        let after25 = center.announcementTick
        center.report(upload, progress: 0.49)
        check("later progress is not spoken", center.announcementTick == after25 && center.announcement == "Uploading")
        center.report(upload, progress: 0.5)
        check("50 percent is not spoken", center.announcement == "Uploading")
        center.report(upload, progress: 0.75)
        check("75 percent is not spoken", center.announcement == "Uploading")
        check("progress phase", center.items.first?.phase == .progress)

        center.report(upload, progress: 1.8)
        check("progress clamps at 1 and does not finish by itself",
              center.items.first?.progress == 1 && center.items.first?.phase == .progress)
        center.report(upload, progress: .nan)
        check("non-finite progress is ignored", center.items.first?.progress == 1 && center.items.first?.phase == .progress)
        center.report(UUID(), progress: 0.2)
        center.complete(UUID())
        check("unknown id is ignored", center.items.count == 1 && center.items.first?.phase == .progress)

        center.complete(upload, subtitle: "Uploaded")
        check("complete fills the ring and marks done",
              center.items.first?.phase == .done && center.items.first?.progress == 1 && center.items.first?.subtitle == "Uploaded")
        check("complete is announced", center.announcement == "Uploading. Uploaded")
        let doneChanges = center.changes.filter {
            if case .completed = $0 { return true }
            return false
        }
        center.complete(upload)
        center.report(upload, progress: 0.2)
        check("done ignores a second complete and later progress",
              center.changes.filter { if case .completed = $0 { return true }; return false }.count == doneChanges.count
                && center.items.first?.phase == .done && center.items.first?.progress == 1)

        check("default dwell is 2.5s", center.autoDismissAfter == ActivityBannerTiming.autoDismissAfter && ActivityBannerTiming.autoDismissAfter == .milliseconds(2500))
        clock = center.items[0].updatedAt
        check("just under 2.5s stays", center.reap(at: clock.addingTimeInterval(2.49)).isEmpty && center.items.count == 1)
        let reaped = center.reap(at: clock.addingTimeInterval(2.5))
        check("2.5s dwell removes the finished banner", reaped == [upload] && center.items.isEmpty)

        let staying = ActivityCenter(makeID: { uid() }, now: { clock })
        staying.autoDismissAfter = nil
        let pinned = staying.present(title: "Stay", subtitle: "Stay")
        staying.complete(pinned)
        check("nil dwell never reaps", staying.reap(at: clock.addingTimeInterval(10_000)).isEmpty && staying.items.count == 1)

        let replaced = ActivityCenter(makeID: { uid() }, now: { clock })
        let working = replaced.present(title: "Working…", subtitle: "Working…")
        _ = replaced.present(title: "Other", subtitle: "Other", placement: .replace)
        check("replace leaves one banner", replaced.items.count == 1 && replaced.items[0].title == "Other")
        check("the replaced id is gone", replaced.items[0].id != working)

        let dwell = ActivityCenter(makeID: { uid() }, now: { clock })
        dwell.autoDismissAfter = .seconds(2)
        let older = dwell.present(title: "One", subtitle: "A", placement: .stack)
        dwell.complete(older)
        let kept = dwell.present(title: "Two", subtitle: "B", placement: .stack)
        clock = dwell.items.first { $0.id == older }!.updatedAt.addingTimeInterval(3)
        let gone = dwell.reap()
        check("reap removes finished banners and leaves a working one", gone == [older] && dwell.items.map(\.id) == [kept])

        let stack = ActivityCenter(makeID: { uid() }, now: { clock })
        let a = stack.present(title: "A", subtitle: "a", placement: .stack)
        let b = stack.present(title: "B", subtitle: "b", placement: .stack)
        let c = stack.present(title: "C", subtitle: "c", placement: .stack)
        let d = stack.present(title: "D", subtitle: "d", placement: .stack)
        check("stack is newest first and caps at 3", stack.items.map(\.id) == [d, c, b] && !stack.items.contains { $0.id == a })
        stack.dismiss(c)
        check("dismiss removes one", stack.items.map(\.id) == [d, b])
        stack.dismiss(UUID())
        check("dismiss of an unknown id is a no-op", stack.items.count == 2)
        stack.dismiss(d)
        stack.dismiss(b)
        check("dismiss can empty the stack", stack.items.isEmpty)

        check("checkmark is absent while uploading",
              !ActivityBannerDismiss.showsCheckmark(title: "Uploading", phase: .working)
                && !ActivityBannerDismiss.showsCheckmark(title: "Uploading", phase: .progress))
        check("checkmark shows only once the upload says Uploaded",
              ActivityBannerDismiss.showsCheckmark(title: "Uploaded", phase: .done)
                && !ActivityBannerDismiss.showsCheckmark(title: "Uploaded", phase: .working))

        print(failures == 0 ? "ALL PASS" : "\(failures) FAILED")
        return failures
    }
}

#if !INLY_XCTEST_HOST
@MainActor
@main
struct ActivityCenterTests {
    static func main() async {
        let failures = await ActivityCenterChecks.run()
        exit(failures == 0 ? 0 : 1)
    }
}
#endif
