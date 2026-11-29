// Next step: one suggestion at a time, nothing runs until OK, dismissed ids stay down for the session.
// Run: TESTING/unit/run-next-step-tests.sh
import Foundation

@MainActor
final class RecordingEngine: SuggestionEngine {
    var workStarts = 0
    var phases: [ActivityPhase] = []
    weak var center: ActivityCenter?
    var onWork: (() -> Void)?

    func offer(for signal: NextStepSignal) -> NextStepOffer? {
        let id: String
        let title: String
        switch signal {
        case .chatEnded: id = "save-chat"; title = "Save this chat to a house?"
        case .photoAdded: id = "step-inside"; title = "Step Inside?"
        case .backupDue: id = "backup-now"; title = "Back it up now?"
        }
        return NextStepOffer(
            id: id,
            title: title,
            reason: "Because.",
            bannerTitle: title,
            bannerSubtitle: "Working…",
            work: { progress in
                self.workStarts += 1
                if let phase = self.center?.items.first?.phase { self.phases.append(phase) }
                self.onWork?()
                progress.report(0.4, subtitle: "Halfway")
                if let phase = self.center?.items.first?.phase { self.phases.append(phase) }
                progress.report(1, subtitle: nil)
            }
        )
    }
}

@MainActor
@main
struct NextStepCoordinatorTests {
    static var failures = 0

    static func check(_ name: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") {
        print((ok ? "PASS " : "FAIL ") + name + (ok ? "" : "  " + detail()))
        if !ok { failures += 1 }
    }

    static func main() async {
        await testOffersDoNotRun()
        await testRateLimit()
        await testAcceptSequence()
        print(failures == 0 ? "ALL PASS" : "\(failures) FAILED")
        exit(failures == 0 ? 0 : 1)
    }

    static func testOffersDoNotRun() async {
        var ran = false
        let engine = LocalSuggestionEngine { _ in ran = true }
        let chat = engine.offer(for: .chatEnded(id: "1"))
        let photo = engine.offer(for: .photoAdded(id: "2"))
        let backup = engine.offer(for: .backupDue)
        #if DEBUG
        let offers = [chat, photo, backup]
        check("three local signals each offer a step", offers.allSatisfy { $0 != nil })
        check("suggestion ids are distinct", Set(offers.compactMap(\.?.id)).count == 3)
        check("backup now", backup?.id == "backup-now" && backup?.title == "Back it up now?")
        #else
        let offers = [chat, photo]
        check("release offers the two real steps", offers.allSatisfy { $0 != nil })
        check("backup is not in the release app", backup == nil)
        #endif
        check("titles are questions", offers.allSatisfy { $0?.title.hasSuffix("?") == true })
        check("reasons are one line", offers.allSatisfy { ($0?.reason.contains("\n") == false) && ($0?.reason.isEmpty == false) })
        check("building an offer does not run it", ran == false)
        check("save chat", chat?.id == "save-chat" && chat?.title == "Save this chat to a house?")
        check("step inside", photo?.id == "step-inside" && photo?.title == "Step Inside?")
    }

    static func testRateLimit() async {
        let engine = RecordingEngine()
        let center = ActivityCenter()
        let coordinator = NextStepCoordinator(engine: engine, center: center)
        engine.center = center

        coordinator.consider(.chatEnded(id: "a"))
        check("a chat ending offers the card", coordinator.offer?.id == "save-chat" && coordinator.phase == .offering)
        check("the offer does not start the banner", center.items.isEmpty && engine.workStarts == 0)

        coordinator.consider(.photoAdded(id: "p"))
        check("a second signal waits", coordinator.offer?.id == "save-chat")
        coordinator.dismiss()
        check("dismissing reveals the waiting suggestion", coordinator.offer?.id == "step-inside" && coordinator.phase == .offering)
        coordinator.dismiss()
        check("dismiss clears the card", coordinator.offer == nil)

        coordinator.consider(.chatEnded(id: "b"))
        check("the same suggestion stays down for the session", coordinator.offer == nil)
        coordinator.consider(.photoAdded(id: "p2"))
        check("a dismissed photo suggestion stays down too", coordinator.offer == nil)
        coordinator.consider(.backupDue)
        check("a different suggestion can still appear", coordinator.offer?.id == "backup-now")
        check("still nothing has run", engine.workStarts == 0 && center.items.isEmpty)
    }

    static func testAcceptSequence() async {
        let engine = RecordingEngine()
        let center = ActivityCenter()
        let coordinator = NextStepCoordinator(engine: engine, center: center)
        engine.center = center
        engine.onWork = {
            coordinator.consider(.photoAdded(id: "during"))
            check("no second card while the action is running", coordinator.offer == nil && coordinator.phase == .running)
        }

        coordinator.consider(.chatEnded(id: "a"))
        check("OK has not run yet", engine.workStarts == 0)
        await coordinator.accept()
        check("OK runs the action once", engine.workStarts == 1)
        #if DEBUG
        check("the banner went working, then progress", engine.phases == [.working, .progress])
        check("the banner finishes at Done",
              center.items.first?.phase == .done
                && center.items.first?.progress == 1
                && center.items.first?.subtitle == "Done"
                && center.items.first?.title == "Save this chat to a house?")
        #else
        check("release does not show the demo progress banner", center.items.isEmpty && engine.phases.isEmpty)
        #endif
        check("the waiting suggestion is offered after the action",
              coordinator.phase == .offering && coordinator.offer?.id == "step-inside")
        let progressed = center.changes.compactMap { change -> Double? in
            if case .progressed(_, let value) = change { return value }
            return nil
        }
        #if DEBUG
        check("progress was reported before Done", progressed == [0.4, 1])
        #else
        check("release does not record demo progress", progressed.isEmpty)
        #endif
        coordinator.dismiss()
        await coordinator.accept()
        #if DEBUG
        check("OK with no card does not run", engine.workStarts == 1 && coordinator.offer == nil && center.items.count == 1)
        #else
        check("OK with no card does not run", engine.workStarts == 1 && coordinator.offer == nil && center.items.isEmpty)
        #endif
    }
}
