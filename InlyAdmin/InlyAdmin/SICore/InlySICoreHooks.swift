// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Push hooks for features still being built today. Each is one call the feature makes when it lands; the kinds are
// already declared in the capability registry, so nothing else needs changing. See ios/InlySICore/INTEGRATION.md.
// Until a feature calls its hook, nothing is recorded for it.

#if !INLY_ADMIN
#error("InlyAdmin/ code is admin-only: it must be built by the InlyAdmin target with INLY_ADMIN defined.")
#endif

import Foundation
import InlySICore

@MainActor
enum InlySICoreHooks {
    private static var core: InlySICore { InlySICoreRuntime.shared }

    // Focus on me: notes only (never audio, never the full transcript). Each note keeps its session as the source.
    static func focusOnMeNotes(_ notes: [String], session: UUID, minutes: Int, at: Date = .now) {
        _ = try? core.record(.focusOnMe, "focus.session", summary: "Focus on me, \(minutes) min", values: ["minutes": .int(minutes)],
                             sourceRef: "focus:\(session.uuidString)", at: at)
        for (i, n) in notes.prefix(8).enumerated() {
            _ = try? core.remember(n, feature: .focusOnMe, kind: "focus.note", confidence: 0.75, salience: 0.6,
                                   ref: "focus:\(session.uuidString):\(i)", at: at)
        }
    }

    /// What the live picture is allowed to see right now (wellbeing reader; story only through the bridge).
    static func livePictureContext(focus: String?) -> CoreContext {
        core.context(CoreContextRequest(feature: .livePicture, query: focus, maxLines: 12, maxChars: 1_400))
    }

    static func livePictureSignal(_ text: String, confidence: Double, ref: String, expires: Date? = nil) {
        _ = try? core.remember(text, feature: .livePicture, kind: "picture.signal", confidence: confidence, salience: 0.6,
                               ref: ref, expiresAt: expires, replacesRef: true)
    }

    static func livingWorldReport(_ summary: String, world: String, ref: String) {
        _ = try? core.record(.livingWorlds, "world.report", summary: summary, values: ["world": .string(world)], sourceRef: ref)
    }

    static func livingWorldContext() -> CoreContext { core.context(for: .livingWorlds) }

    static func shapedAnswerUsed(_ control: String) {
        _ = try? core.record(.shapedAnswers, "shaped.used", values: ["control": .string(control)])
    }

    static func shapedAnswerContext(query: String) -> CoreContext { core.context(for: .shapedAnswers, query: query) }

    static func headlineCheckIn(_ headline: String, id: String) {
        _ = try? core.record(.headlineCheckIns, "checkin.headline", summary: headline, sourceRef: "headline:\(id)")
    }

    /// Counts only. The search text is never passed in.
    static func screenSearchUsed(screen: String) {
        _ = try? core.record(.screenSearch, "search.used", values: ["screen": .string(screen)])
    }

    static func sourceConfidenceShown(screen: String) {
        _ = try? core.record(.sourceConfidence, "claim.shown", values: ["screen": .string(screen)])
    }

    static func calmMapOpened(found: Int) {
        _ = try? core.record(.calmMap, "calmmap.opened", summary: "Opened the calm map", values: ["places": .int(found)])
    }

    static func whisperPlayed(lines: Int) {
        _ = try? core.record(.calmWhisper, "whisper.played", values: ["lines": .int(lines)])
    }

    static func dailyOpened(kind: String) {
        _ = try? core.record(.daily, "daily.opened", summary: "Opened \(kind) of the Day", values: ["kind": .string(kind)])
    }

    static func musicMood(_ label: String) {
        _ = try? core.record(.music, "music.mood", summary: "Music felt \(label)", values: ["mood": .string(label)])
    }

    static func rrChoice(_ act: String) {
        _ = try? core.record(.rr, "rr.choice", values: ["act": .string(act)])
    }

    /// Sync: facts the person allowed to travel to their own paired devices, as si.core.fact:<id> fields.
    static func syncFields() -> [String: Data] { core.syncFields() }

    static func syncApplied(fields: Int) {
        _ = try? core.record(.sync, "sync.applied", values: ["fields": .int(fields)])
    }

    /// Darkness context for other features. Screen brightness and time only; never a photo, never a number that identifies the person.
    static func adaptiveRedAmbient(_ out: InlyAdaptiveRedOutput, latchChanged: Bool) {
        if out.isDark {
            _ = try? core.remember("The room looks dark", feature: .adaptiveRed, kind: "ambient.darkness",
                                   confidence: out.confidence, salience: 0.35, ref: "ambient:darkness", replacesRef: true)
            if latchChanged {
                _ = try? core.record(.adaptiveRed, "ambient.darkness", summary: out.sourceLine,
                                     values: ["source": .string(out.source)], sourceRef: "ambient:latch:dark")
            }
        } else {
            _ = core.reconcile(feature: .adaptiveRed, keepRefs: [])
            if latchChanged {
                _ = try? core.record(.adaptiveRed, "ambient.darkness", summary: "Reds back to their usual brightness",
                                     sourceRef: "ambient:latch:light")
            }
        }
    }

    /// The on-device network ledger. Features should go through InlyNetwork, which calls this.
    static var network: NetworkLedger { core.network }

    // Weekly Bloodbook check-in (Monday only). Summaries stay short and content-free; notes stay in the local store.
    static func weeklyCheckInScheduled(source: String, fireAt: Date, usedDefault: Bool) {
        _ = try? core.record(.weeklyCheckIn, "checkin.scheduled",
                             summary: usedDefault ? "Monday check-in set for the default evening window" : "Monday check-in set from on-device patterns",
                             values: ["source": .string(String(source.prefix(120))), "default": .bool(usedDefault)],
                             sourceRef: "weekly-checkin:scheduled")
    }

    static func weeklyCheckInOffered(source: String) {
        _ = try? core.record(.weeklyCheckIn, "checkin.offered",
                             summary: "Offered this week's Bloodbook check-in",
                             values: ["source": .string(String(source.prefix(120)))],
                             sourceRef: "weekly-checkin:offered")
    }

    static func weeklyCheckInOpened() {
        _ = try? core.record(.weeklyCheckIn, "checkin.opened", summary: "Opened this week's Bloodbook check-in",
                             sourceRef: "weekly-checkin:opened")
    }

    static func weeklyCheckInCompleted() {
        _ = try? core.record(.weeklyCheckIn, "checkin.completed", summary: "Finished this week's Bloodbook check-in",
                             sourceRef: "weekly-checkin:completed")
    }

    /// Work Focus filter (pub-work-focus). Summaries stay short; no Focus name beyond "Work Focus".
    static func workFocusChanged(active: Bool) {
        let stamp = Int(Date().timeIntervalSince1970)
        if active {
            _ = try? core.remember(WorkFocusCopy.statusOn, feature: .workFocus, kind: "work.focus.on",
                                   confidence: 1, salience: 0.9, ref: "work-focus:active", replacesRef: true)
            _ = try? core.record(.workFocus, "work.focus.on", summary: WorkFocusCopy.eventOn,
                                 sourceRef: "work-focus:on:\(stamp)")
        } else {
            _ = core.reconcile(feature: .workFocus, keepRefs: [])
            _ = try? core.record(.workFocus, "work.focus.off", summary: WorkFocusCopy.eventOff,
                                 sourceRef: "work-focus:off:\(stamp)")
        }
    }

    static func workFocusHeldWeeklyCheckIn() {
        _ = try? core.record(.workFocus, "work.focus.held-checkin", summary: WorkFocusCopy.eventHeld,
                             sourceRef: "work-focus:held:\(Int(Date().timeIntervalSince1970))")
    }
}

#if DEBUG && targetEnvironment(simulator)
/// Simulator screenshot data only. Lives in a temp folder, never on a device, never mixed with real records.
nonisolated enum InlySICoreDemo {
    static func seed(_ c: InlySICore) {
        let now = Date()
        func ago(_ h: Double) -> Date { now.addingTimeInterval(-h * 3600) }
        _ = try? c.remember("Walking by the water calms me.", feature: .memoryNotes, kind: "memory.note", confidence: 0.9, salience: 0.8, ref: "note:demo1", userConfirmed: true, at: ago(30))
        _ = try? c.remember("Work starts at 9, about a 25 minute walk", feature: .memoryNotes, kind: "memory.note", confidence: 0.9, salience: 0.7, ref: "note:demo2", userConfirmed: true, at: ago(70))
        _ = try? c.remember("Prefers: short answers", feature: .companionNotes, kind: "memory.noticed", confidence: 0.77, salience: 0.5, ref: "cnote:demo", at: ago(5))
        _ = try? c.remember("What helped: rain sounds before sleep", feature: .companionNotes, kind: "memory.noticed", confidence: 0.61, salience: 0.45, ref: "cnote:demo2", at: ago(20))
        _ = try? c.remember("Planned small step: ten minutes outside before work", feature: .futureSelf, kind: "futureself.entry", confidence: 0.9, salience: 0.7, ref: "fsstep:demo", expiresAt: now.addingTimeInterval(86_400), at: ago(10))
        _ = try? c.remember("Working on: Inly SI Core", feature: .goals, kind: "goals.goal", confidence: 0.95, salience: 0.75, ref: "goal:demo", at: ago(3))
        _ = try? c.remember("Has a saved place called Work", feature: .maps, kind: "maps.place", confidence: 1, salience: 0.5, ref: "place:work", at: ago(48))
        _ = try? c.remember("In Bloodbook you most often choose Deeper", feature: .bloodbook, kind: "bb.choice-pattern", confidence: 0.72, salience: 0.4, ref: "bb:pattern", at: ago(8))
        _ = try? c.record(.calm, "calm.session", summary: "Calm session, 6 min", sourceRef: "session:d1", at: ago(2))
        _ = try? c.record(.bloodbook, "bb.session", summary: "Bloodbook, 14 min", sourceRef: "session:d2", at: ago(8))
        _ = try? c.record(.engine, "engine.answered", summary: "MLX · IBM Granite 4.0 Micro answered", values: ["route": .string("model answered")], sourceRef: "turn:d1", at: ago(1))
        _ = try? c.record(.unsureGate, "gate.unsure", summary: "Inly SI wasn't sure and asked instead of guessing", sourceRef: "turn:d2", at: ago(0.5))
        _ = try? c.record(.checkInTracking, "checkin.action", summary: "Opened a public-update check-in", sourceRef: "ci:d1", at: ago(4))
        _ = try? c.record(.memoryTidy, "tidy.ran", summary: "Tidied 12 notes. Nothing needed changing.", sourceRef: "tidy:d1", at: ago(14))
        _ = try? c.record(.sessions, "session.logged", summary: "Inly SI, 4 min", sourceRef: "session:d3", at: ago(1.5))
    }
}
#endif
