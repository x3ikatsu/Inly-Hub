// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Inly SI's next step: one local suggestion at a time. Nothing runs until OK.
// Signals stay on this iPhone. No network.

#if !INLY_ADMIN
import Foundation
import Observation

/// Something that just happened on this iPhone. The engine turns it into an offer. It never leaves the device.
enum NextStepSignal: Equatable, Sendable {
    case chatEnded(id: String)
    case photoAdded(id: String)
    case backupDue
}

/// What OK is allowed to start. `work` only reports progress; it does not touch the network.
@MainActor
protocol NextStepProgress: AnyObject {
    func report(_ fraction: Double, subtitle: String?)
}

struct NextStepOffer: Identifiable {
    var id: String
    var title: String
    var reason: String
    var bannerTitle: String
    var bannerSubtitle: String
    var work: @MainActor (any NextStepProgress) async -> Void
}

/// Turns a local signal into one offer. Returning a value does not run the action.
@MainActor
protocol SuggestionEngine {
    func offer(for signal: NextStepSignal) -> NextStepOffer?
}

/// Sample engine. The three offers are the on-device cases: a chat just ended, a photo was added, a backup is due.
struct LocalSuggestionEngine: SuggestionEngine {
    var clock: @MainActor (any NextStepProgress) async -> Void

    init(clock: @escaping @MainActor (any NextStepProgress) async -> Void = LocalSuggestionEngine.steady) {
        self.clock = clock
    }

    /// Immediate fractions for tests and for a caller that has not supplied its own pace.
    static func steady(_ progress: any NextStepProgress) async {
        progress.report(0.33, subtitle: nil)
        progress.report(0.66, subtitle: nil)
        progress.report(1, subtitle: nil)
    }

    func offer(for signal: NextStepSignal) -> NextStepOffer? {
        switch signal {
        case .chatEnded:
            #if DEBUG && !INLY_ADMIN
            return make(
                id: "save-chat",
                title: "Save this chat to a house?",
                reason: "The conversation just ended on this iPhone.",
                bannerTitle: "Saving to your house",
                bannerSubtitle: "Keeping the conversation…"
            )
            #else
            return nil
            #endif
        case .photoAdded:
            #if DEBUG && !INLY_ADMIN
            return make(
                id: "step-inside",
                title: "Step Inside?",
                reason: "A photo was just added on this iPhone.",
                bannerTitle: "Stepping inside",
                bannerSubtitle: "Working…"
            )
            #else
            return nil
            #endif
        case .backupDue:
            #if DEBUG && !INLY_ADMIN
            // Demo only. The public Release app has no live backup offer, and this progress is not a real backup.
            return make(
                id: "backup-now",
                title: "Back it up now?",
                reason: "A backup is due on this iPhone.",
                bannerTitle: "Backing up",
                bannerSubtitle: "Working…"
            )
            #else
            return nil
            #endif
        }
    }

    #if DEBUG && !INLY_ADMIN
    private func make(id: String, title: String, reason: String, bannerTitle: String, bannerSubtitle: String) -> NextStepOffer {
        let clock = clock
        return NextStepOffer(
            id: id,
            title: title,
            reason: reason,
            bannerTitle: bannerTitle,
            bannerSubtitle: bannerSubtitle,
            work: { progress in await clock(progress) }
        )
    }
    #endif
}

#if !DEBUG
@MainActor
private final class ReleaseProgress: NextStepProgress {
    func report(_ fraction: Double, subtitle: String?) {}
}
#endif

@MainActor
final class ActivityProgressRelay: NextStepProgress {
    private let center: ActivityCenter
    private let id: UUID

    init(center: ActivityCenter, id: UUID) {
        self.center = center
        self.id = id
    }

    func report(_ fraction: Double, subtitle: String?) {
        center.report(id, progress: fraction, subtitle: subtitle)
    }
}

/// Connects the engine, the inline card, and the activity banner.
/// One card at a time. A suggestion dismissed or accepted in this session is not offered again.
@MainActor
@Observable
final class NextStepCoordinator {
    enum Phase: Equatable {
        case idle
        case offering
        case running
        case finished
    }

    private(set) var offer: NextStepOffer?
    private(set) var phase: Phase = .idle

    @ObservationIgnored private var blocked: Set<String> = []
    @ObservationIgnored private var pending: NextStepSignal?
    @ObservationIgnored private let engine: any SuggestionEngine
    @ObservationIgnored private let center: ActivityCenter

    init(engine: any SuggestionEngine, center: ActivityCenter) {
        self.engine = engine
        self.center = center
    }

    /// Offer the next step, or hold it if a card is already up or an action is running.
    /// Does not start the action.
    func consider(_ signal: NextStepSignal) {
        guard let next = engine.offer(for: signal) else { return }
        if blocked.contains(next.id) { return }
        if offer != nil || phase == .running {
            pending = signal
            return
        }
        offer = next
        phase = .offering
    }

    /// The person set this one aside. It stays aside for the rest of the session.
    func dismiss() {
        if let id = offer?.id {
            blocked.insert(id)
        }
        offer = nil
        if phase != .running {
            phase = .idle
        }
        promote()
    }

    /// OK. This is the only path that starts the action and its banner.
    func accept() async {
        guard let current = offer, phase != .running else { return }
        blocked.insert(current.id)
        offer = nil
        phase = .running
        #if DEBUG && !INLY_ADMIN
        let banner = center.present(title: current.bannerTitle, subtitle: "Working…")
        let relay = ActivityProgressRelay(center: center, id: banner)
        await current.work(relay)
        center.complete(banner, subtitle: "Done")
        #else
        await current.work(ReleaseProgress())
        #endif
        phase = .finished
        promote()
    }

    private func promote() {
        guard offer == nil, phase != .running, let signal = pending else { return }
        pending = nil
        consider(signal)
    }
}
#endif
