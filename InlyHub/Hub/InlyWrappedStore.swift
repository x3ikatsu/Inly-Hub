// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
//
// Hub Wrapped, on-phone storage and the one place the real counters are fed. The ledger (InlyWrappedModel.swift) is
// counts and seconds only. It is sealed with the vault key, written with NSFileProtectionComplete, excluded from every
// backup, never synced or sent anywhere, and erased with the session log and with "Delete all my data".
// Counting happens only while Hub is on screen, so nothing here ever needs to read the file in the background.

import Foundation
import SwiftData

enum InlyWrappedStore {
    /// What a read found. `unavailable` means the phone is locked or the key did not answer: never treated as empty.
    enum Loaded: Equatable {
        case ledger(InlyWrappedLedger)
        case unavailable
    }

    static func loadResult() -> Loaded {
        switch InlySealedStore.readResult(.wrapped) {
        case .missing: return .ledger(InlyWrappedLedger())
        case .unavailable: return .unavailable
        case .data(let data):
            guard let ledger = try? JSONDecoder().decode(InlyWrappedLedger.self, from: data),
                  ledger.version == InlyWrappedLedger.currentVersion else { return .ledger(InlyWrappedLedger()) }
            return .ledger(ledger)
        }
    }

    static func load() -> InlyWrappedLedger {
        if case .ledger(let l) = loadResult() { return l }
        return InlyWrappedLedger()
    }

    /// Seals and writes the ledger, then hardens the file (Complete, no backup). False when it could not be written.
    @discardableResult
    static func save(_ ledger: InlyWrappedLedger) -> Bool {
        guard let data = try? JSONEncoder().encode(ledger), InlySealedStore.write(.wrapped, data: data) else { return false }
        InlyWrappedFiles.protect(InlySealedStore.fileURL(.wrapped))
        return true
    }

    /// Erases the counters and every rendered picture.
    static func clear() {
        InlySealedStore.remove(.wrapped)
        InlyWrappedFiles.clearTemp()
    }

    /// Feed a real counter: `InlyWrappedStore.record { $0.recordLuvLookSaved() }`. Read, change, write; no network.
    /// If the file cannot be read right now (locked), the count is skipped rather than written over.
    static func record(_ change: (inout InlyWrappedLedger) -> Void) {
        guard case .ledger(var ledger) = loadResult() else { return }
        change(&ledger)
        save(ledger)
    }

    /// Everything the story is built from, read from this phone: the session log, the hunt's pin counter, the ledger.
    /// Never uses the simulator demo sessions, so the story only ever shows what was really counted.
    static func facts(in context: ModelContext, now: Date = Date(), calendar: Calendar = .current) -> InlyWrappedFacts {
        let year = calendar.component(.year, from: now)
        let sessions = InlySessionLog.collect(in: context, now: now, allowDemo: false).compactMap { e -> InlyWrappedSession? in
            let kind: InlyWrappedSession.Kind
            switch e.kind {
            case .chat: kind = .chat
            case .calm: kind = .calm
            case .bloodbook: kind = .bloodbook
            case .journal: kind = .journal
            case .futureSelf: kind = .futureSelf
            }
            return InlyWrappedSession(kind: kind, start: e.start, duration: e.duration)
        }
        return InlyWrappedFacts(year: year, sessions: sessions, pinsFound: BBSIHuntStore.standard.pinsFound,
                                ledger: load().year(year))
    }
}

/// Counts the time in each house and world while the app is on screen. Fed by the Hub root: the tab that is showing and
/// whether the app is active. Touches no clock but the phone's own. The ledger is held in memory while counting; a write
/// that cannot happen (the phone just locked) stays pending and is retried the next time the app is on screen.
@MainActor
final class InlyHouseTracker {
    static let shared = InlyHouseTracker()

    private var clock = InlyHouseClock()
    private var ledger: InlyWrappedLedger?
    private var pending = false

    static func house(for tab: HubTab) -> InlyWrappedHouse {
        switch tab {
        case .home: return .inly
        case .luv: return .luv
        case .her: return .h3r
        }
    }

    /// Which world a tab shows right now: the H3r slot holds H3r, Bloodbook or REDROOM; LUV is one world; Inly's home
    /// is a house but not a world.
    static func world(for tab: HubTab, herSplit: HerPick?) -> InlyWrappedWorld? {
        switch tab {
        case .home: return nil
        case .luv: return .luv
        case .her:
            switch herSplit {
            case nil: return .h3r
            case .bb?: return .bloodbook
            case .rr?: return .redroom
            }
        }
    }

    /// The ledger to count into: the one in memory, else the file. Nil when the file cannot be opened right now, so
    /// nothing is ever written over a ledger that could not be read.
    private func current() -> InlyWrappedLedger? {
        if let ledger { return ledger }
        guard case .ledger(let l) = InlyWrappedStore.loadResult() else { return nil }
        ledger = l
        return l
    }

    /// The house and world on screen (also called when the app becomes active, so the stay restarts).
    func show(_ tab: HubTab, herSplit: HerPick? = nil, now: Date = Date()) {
        guard var l = current() else { return }
        clock.enter(Self.house(for: tab), world: Self.world(for: tab, herSplit: herSplit), at: now, into: &l)
        commit(l)
    }

    /// The app left the screen (inactive or background): the stay ends here.
    func leave(now: Date = Date()) {
        guard var l = current() else { return }
        clock.pause(at: now, into: &l)
        commit(l)
    }

    private func commit(_ l: InlyWrappedLedger) {
        if l != ledger || pending { pending = !InlyWrappedStore.save(l) }
        ledger = l
    }

    /// After an erase: forget the in-memory copy so the next stay starts a clean ledger.
    func reset() { ledger = nil; clock = InlyHouseClock(); pending = false }
}
