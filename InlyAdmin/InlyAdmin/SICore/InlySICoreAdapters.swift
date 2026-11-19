// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Pull adapters: read what finished features already keep on this iPhone and mirror it into InlySICore.
// They never edit the features' own stores. When a feature deletes something, reconcile() makes the core forget it.
// Chat, journal and Future Self text never enter the event log; only short summaries and confirmed notes do.

#if !INLY_ADMIN
#error("InlyAdmin/ code is admin-only: it must be built by the InlyAdmin target with INLY_ADMIN defined.")
#endif

import Foundation
import SwiftData
import InlySICore

@MainActor
enum InlySICoreAdapters {
    static func harvestAll(into core: InlySICore, goals: [Goal], queue: [QueueEntry]) {
        let context = ModelContext(InlyStore.container)
        memoryNotes(core, context)
        companionNotes(core, context)
        futureSelf(core, context)
        sessions(core)
        engineAndGate(core)
        maps(core)
        forYou(core)
        bloodbook(core)
        goalsAndQueue(core, goals: goals, queue: queue)
        checkIns(core)
        memoryTidy(core)
    }

    // Memory notes: confirmed by the person, so they never fade. Syncable to their own devices only with the opt-in.
    static func memoryNotes(_ core: InlySICore, _ context: ModelContext) {
        let notes = MemoryNoteStore.all(in: context)
        var refs = Set<String>()
        // Focus on me notes are filed by Focus on me itself (source focus:<session>), so they aren't counted twice.
        for n in notes where !n.sourceRef.hasPrefix("focus:") {
            let ref = "note:\(n.id.uuidString)"
            refs.insert(ref)
            let snap = MemoryNoteSnapshot(id: n.id, text: n.text, sourceRef: n.sourceRef, createdAt: n.createdAt, lastConfirmedAt: n.lastConfirmedAt)
            let sal = MemoryTidyEngine.salience(snap, now: .now)
            _ = try? core.remember(n.text, feature: .memoryNotes, kind: "memory.note", confidence: n.isStale ? 0.6 : 0.9,
                                   salience: min(1, max(0.2, sal)), ref: ref, userConfirmed: true, syncable: true, at: n.lastConfirmedAt)
        }
        core.reconcile(feature: .memoryNotes, keepRefs: refs)
    }

    // What Inly SI noticed in chats (preferences, what helped). Confidence grows with how often it came up.
    static func companionNotes(_ core: InlySICore, _ context: ModelContext) {
        var refs = Set<String>()
        for n in NoteKeeper.all(in: context) {
            let ref = "cnote:\(n.id.uuidString)"
            refs.insert(ref)
            let prefix = n.kind == .whatHelped ? "What helped: " : n.kind == .preference ? "Prefers: " : "Often brings up: "
            _ = try? core.remember(prefix + n.text, feature: .companionNotes, kind: "memory.noticed",
                                   confidence: min(0.9, 0.45 + 0.08 * Double(n.count)), salience: 0.45, ref: ref, at: n.lastSeenAt)
        }
        core.reconcile(feature: .companionNotes, keepRefs: refs)
    }

    // Future Self: that an entry exists, and tomorrow's small step as a goal that expires after that day.
    static func futureSelf(_ core: InlySICore, _ context: ModelContext) {
        var refs = Set<String>()
        for e in FutureSelfStore.all(in: context).prefix(30) {
            _ = try? core.record(.futureSelf, "futureself.entry", summary: "Wrote a Future Self entry", sourceRef: "fs:\(e.id.uuidString)", at: e.date)
            if let step = e.step, !step.isEmpty, let day = e.stepFor {
                let ref = "fsstep:\(e.id.uuidString)"
                refs.insert(ref)
                _ = try? core.remember("Planned small step: \(step)", feature: .futureSelf, kind: "futureself.entry", confidence: 0.9,
                                       salience: 0.7, ref: ref, expiresAt: Calendar.current.date(byAdding: .day, value: 1, to: day), at: e.date)
            }
        }
        core.reconcile(feature: .futureSelf, keepRefs: refs)
    }

    // Calm, Bloodbook and chat sessions from the sealed session log: kind and length only.
    static func sessions(_ core: InlySICore) {
        for s in InlySessionLog.load().suffix(200) {
            let mins = max(1, Int((s.duration / 60).rounded()))
            let ref = "session:\(s.id.uuidString)"
            switch s.kind {
            case .calm:
                _ = try? core.record(.calm, "calm.session", summary: "Calm session, \(mins) min", values: ["minutes": .int(mins)], sourceRef: ref, at: s.start)
            case .bloodbook:
                _ = try? core.record(.bloodbook, "bb.session", summary: "Bloodbook, \(mins) min", values: ["minutes": .int(mins)], sourceRef: ref, at: s.start)
            case .chat, .journal, .futureSelf:
                _ = try? core.record(.sessions, "session.logged", summary: "\(s.kind.title), \(mins) min", values: ["kind": .string(s.kind.rawValue)], sourceRef: ref, at: s.start)
            }
        }
    }

    // Engine order and the "I'm unsure" gate, from Admin's diagnostics. Crisis and racism routes are not recorded.
    static func engineAndGate(_ core: InlySICore) {
        for t in AdminEngineDiagnostics.shared.turns.reversed() {
            let route = t.route
            if route == "crisis flow" || route == "racism rule" { continue }
            let ref = "turn:\(Int(t.at.timeIntervalSince1970 * 1000)):\(t.engine.rawValue)"
            _ = try? core.record(.engine, "engine.answered", summary: "\(t.engine.adminName) answered",
                                 values: ["engine": .string(t.engine.rawValue), "route": .string(route), "ms": .int(Int(t.ms))], sourceRef: ref, at: t.at)
            if route.hasPrefix("unsure") {
                _ = try? core.record(.unsureGate, "gate.unsure", summary: "Inly SI wasn't sure and asked instead of guessing",
                                     values: ["route": .string(route)], sourceRef: ref + ":gate", at: t.at)
            } else if route == "model answered" {
                _ = try? core.record(.unsureGate, "gate.answered", values: ["score": .double(Double(t.score ?? 0))], sourceRef: ref + ":gate", at: t.at)
            }
        }
    }

    // Saved place names, only while the Apple Maps switch is on. Turning it off makes the core forget them.
    static func maps(_ core: InlySICore) {
        var refs = Set<String>()
        if InlyMapsPrefs.isOn {
            for p in SavedPlaces.all() {
                let ref = "place:\(CompanionTravel.key(p.name))"
                refs.insert(ref)
                _ = try? core.remember("Has a saved place called \(p.name)", feature: .maps, kind: "maps.place", confidence: 1, salience: 0.5, ref: ref)
            }
        }
        core.reconcile(feature: .maps, keepRefs: refs)
    }

    // For you dismissals: which kinds of card were waved away (the card text is not copied).
    static func forYou(_ core: InlySICore) {
        guard let data = UserDefaults.standard.data(forKey: ForYouPrefs.memoryKey),
              let mem = try? JSONDecoder().decode(ForYouMemory.self, from: data) else { return }
        for (id, at) in mem.dismissedAt {
            let kind = id.split(separator: ":").first.map(String.init) ?? "card"
            _ = try? core.record(.forYou, "foryou.dismissed", summary: "Dismissed a For you \(kind) card",
                                 values: ["kind": .string(kind)], sourceRef: "fy:\(id):\(Int(at.timeIntervalSince1970))", at: at)
        }
    }

    // Bloodbook's Stay / Deeper / Enough learning: the pattern only, in the story domain.
    static func bloodbook(_ core: InlySICore) {
        let turns = BBRsi.load().clean.flatMap { $0 }
        if turns.count >= 3 {
            var n: [String: Int] = [:]
            for t in turns { n[t.action.rawValue, default: 0] += 1 }
            if let top = n.max(by: { $0.value < $1.value }) {
                let share = Double(top.value) / Double(turns.count)
                _ = try? core.remember("In Bloodbook you most often choose \(top.key.capitalized)", feature: .bloodbook, kind: "bb.choice-pattern",
                                       confidence: min(0.95, 0.4 + share * 0.5), salience: 0.4, ref: "bb:pattern", replacesRef: true)
            }
        }
        if let s = BBSIStore.standard.load() {
            _ = try? core.record(.bloodbook, "bb.stay-point", summary: "Bloodbook kept your place",
                                 sourceRef: "bbstay:\(Int(s.savedAt.timeIntervalSince1970))", at: s.savedAt)
        }
    }

    // Goals and the overnight queue from the Mac relay link.
    static func goalsAndQueue(_ core: InlySICore, goals: [Goal], queue: [QueueEntry]) {
        guard !goals.isEmpty || !queue.isEmpty else { return }
        var refs = Set<String>()
        for g in goals {
            let ref = "goal:\(g.id)"
            refs.insert(ref)
            _ = try? core.remember("Working on: \(g.text)", feature: .goals, kind: "goals.goal", confidence: 0.95, salience: 0.75,
                                   ref: ref, replacesRef: true, at: g.createdAt)
        }
        core.reconcile(feature: .goals, keepRefs: refs)
        for q in queue.suffix(50) {
            _ = try? core.record(.overnightQueue, "queue.item", summary: "Overnight: \(String(q.text.prefix(60))) · \(q.state)",
                                 values: ["state": .string(q.state)], sourceRef: "q:\(q.id):\(q.state)", at: q.createdAt)
        }
    }

    static func checkIns(_ core: InlySICore) {
        for e in CheckInTracker.shared.events.suffix(200) {
            _ = try? core.record(.checkInTracking, "checkin.action", summary: "\(e.action.rawValue.capitalized) a \(e.family) check-in",
                                 values: ["action": .string(e.action.rawValue), "kind": .string(e.kind)], sourceRef: "ci:\(e.id.uuidString)", at: e.at)
        }
    }

    static func memoryTidy(_ core: InlySICore) {
        guard let s = MemoryTidyStore.shared.lastSummary else { return }
        _ = try? core.record(.memoryTidy, "tidy.ran", summary: s.line,
                             values: ["scanned": .int(s.scanned), "expired": .int(s.expired)], sourceRef: "tidy:\(s.runId.uuidString)", at: s.at)
    }
}
