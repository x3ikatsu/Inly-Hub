// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
//
// Hub Wrapped, on-phone storage and the one place the real counters are fed. The ledger (InlyWrappedModel.swift) is
// counts and seconds only, sealed with the same key as the session log, never sent anywhere, erased with the session log.

import Foundation
import SwiftData

enum InlyWrappedStore {
    static func load() -> InlyWrappedLedger {
        guard let data = InlySealedStore.read(.wrapped),
              let ledger = try? JSONDecoder().decode(InlyWrappedLedger.self, from: data),
              ledger.version == InlyWrappedLedger.currentVersion
        else { return InlyWrappedLedger() }
        return ledger
    }

    static func save(_ ledger: InlyWrappedLedger) {
        guard let data = try? JSONEncoder().encode(ledger) else { return }
        InlySealedStore.write(.wrapped, data: data)
    }

    static func clear() { InlySealedStore.remove(.wrapped) }

    /// Feed a real counter: `InlyWrappedStore.record { $0.recordLuvLookSaved() }`. Read, change, write; no network.
    static func record(_ change: (inout InlyWrappedLedger) -> Void) {
        var ledger = load()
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

/// Counts the time in each house while the app is on screen. Fed by the Hub root: the tab that is showing, and whether
/// the app is active. Touches no clock but the phone's own.
@MainActor
final class InlyHouseTracker {
    static let shared = InlyHouseTracker()

    private var clock = InlyHouseClock()
    private var ledger: InlyWrappedLedger?

    private func current() -> InlyWrappedLedger { ledger ?? InlyWrappedStore.load() }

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

    /// The house and world on screen (also called when the app becomes active, so the stay restarts).
    func show(_ tab: HubTab, herSplit: HerPick? = nil, now: Date = Date()) {
        var l = current()
        clock.enter(Self.house(for: tab), world: Self.world(for: tab, herSplit: herSplit), at: now, into: &l)
        commit(l)
    }

    /// The app left the screen (inactive or background): the stay ends here.
    func leave(now: Date = Date()) {
        var l = current()
        clock.pause(at: now, into: &l)
        commit(l)
    }

    private func commit(_ l: InlyWrappedLedger) {
        if l != ledger { InlyWrappedStore.save(l) }
        ledger = l
    }

    /// After an erase: forget the in-memory copy so the next stay starts a clean ledger.
    func reset() { ledger = nil; clock = InlyHouseClock() }
}
