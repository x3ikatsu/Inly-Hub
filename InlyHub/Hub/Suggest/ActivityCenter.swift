// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// In-app activity banner state. No network, no ActivityKit, no system notification.
// Inly Admin compiles this folder too; the type stays out of that target.

#if !INLY_ADMIN
import Foundation
import Observation

/// Working, then a reported fraction, then Done. The banner view reads this.
enum ActivityPhase: String, Equatable, Sendable {
    case working
    case progress
    case done
}

/// A new banner can take the place of whatever is up, or sit above it.
enum ActivityPlacement: Equatable, Sendable {
    case stack
    case replace
}

struct ActivityBannerState: Identifiable, Equatable, Sendable {
    var id: UUID
    var title: String
    var subtitle: String
    var phase: ActivityPhase
    /// Nil until a fraction is reported. 1 when the activity is done.
    var progress: Double?
    var updatedAt: Date
}

enum ActivityChange: Equatable, Sendable {
    case presented(id: UUID, title: String)
    case progressed(id: UUID, progress: Double)
    case completed(id: UUID, title: String)
    case dismissed(id: UUID)
    case reaped(ids: [UUID])
}

/// Named timing for the banner. A finished banner leaves after 2.5 s. Nil keeps one until the circled check dismisses it.
enum ActivityBannerTiming {
    static let autoDismissAfter: Duration = .milliseconds(2500)
    /// The demo films this same 2.5 s leave.
    static let demoAutoDismiss: Duration = autoDismissAfter
}

/// One in-app activity stack. MainActor because the banner host and the coordinator both write it from the UI.
@MainActor
@Observable
final class ActivityCenter {
    private(set) var items: [ActivityBannerState] = []
    private(set) var announcement: String?
    private(set) var announcementTick: Int = 0
    private(set) var changes: [ActivityChange] = []

    /// How long a finished banner stays. Nil means it stays until `dismiss`.
    var autoDismissAfter: Duration? = ActivityBannerTiming.autoDismissAfter
    var stackLimit: Int = 3

    @ObservationIgnored private let makeID: () -> UUID
    @ObservationIgnored private let now: () -> Date

    init(makeID: @escaping () -> UUID = { UUID() }, now: @escaping () -> Date = { Date() }) {
        self.makeID = makeID
        self.now = now
    }

    /// Newest first, so the latest activity sits closest to the Dynamic Island.
    @discardableResult
    func present(title: String, subtitle: String, placement: ActivityPlacement = .replace) -> UUID {
        if placement == .replace {
            items.removeAll()
        }
        let item = ActivityBannerState(
            id: makeID(),
            title: title,
            subtitle: subtitle,
            phase: .working,
            progress: nil,
            updatedAt: now()
        )
        items.insert(item, at: 0)
        if items.count > stackLimit {
            items.removeLast(items.count - stackLimit)
        }
        changes.append(.presented(id: item.id, title: title))
        speak(Self.line(title, subtitle))
        return item.id
    }

    /// Moves a working banner into determinate progress. Ignored once it is done, and for an unknown id.
    func report(_ id: UUID, progress: Double, subtitle: String? = nil) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        guard items[index].phase != .done else { return }
        guard let fraction = Self.clamped(progress) else { return }
        var item = items[index]
        item.progress = fraction
        if fraction > 0 {
            item.phase = .progress
        }
        if let subtitle, !subtitle.isEmpty {
            item.subtitle = subtitle
        }
        item.updatedAt = now()
        items[index] = item
        changes.append(.progressed(id: id, progress: fraction))
    }

    /// Ring completes. The banner leaves after `autoDismissAfter` once `reap` runs. Nil keeps it up.
    func complete(_ id: UUID, title: String? = nil, subtitle: String? = nil) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        guard items[index].phase != .done else { return }
        var item = items[index]
        if let title, !title.isEmpty { item.title = title }
        if let subtitle, !subtitle.isEmpty { item.subtitle = subtitle }
        item.phase = .done
        item.progress = 1
        item.updatedAt = now()
        items[index] = item
        changes.append(.completed(id: id, title: item.title))
        speak(Self.line(item.title, item.subtitle))
    }

    func dismiss(_ id: UUID) {
        guard items.contains(where: { $0.id == id }) else { return }
        items.removeAll { $0.id == id }
        changes.append(.dismissed(id: id))
    }

    /// Removes finished banners whose dwell has elapsed. Does nothing when `autoDismissAfter` is nil.
    @discardableResult
    func reap(at date: Date? = nil) -> [UUID] {
        guard let dwell = autoDismissAfter else { return [] }
        let moment = date ?? now()
        let seconds = Self.seconds(dwell)
        let gone = items.filter { item in
            item.phase == .done && moment.timeIntervalSince(item.updatedAt) >= seconds
        }.map(\.id)
        guard !gone.isEmpty else { return [] }
        items.removeAll { gone.contains($0.id) }
        changes.append(.reaped(ids: gone))
        return gone
    }

    /// Joined identity of finished banners. The host restarts its dwell task when this changes.
    var doneStamp: String {
        items.filter { $0.phase == .done }.map { "\($0.id.uuidString)@\($0.updatedAt.timeIntervalSinceReferenceDate)" }.joined(separator: "|")
    }

    /// One spoken line. An empty detail is left off, so an upload is just its title.
    private static func line(_ title: String, _ subtitle: String) -> String {
        let detail = subtitle.trimmingCharacters(in: .whitespacesAndNewlines)
        if detail.isEmpty { return title }
        return "\(title). \(detail)"
    }

    private func speak(_ text: String) {
        announcement = text
        announcementTick += 1
    }

    private static func clamped(_ value: Double) -> Double? {
        guard value.isFinite else { return nil }
        return min(1, max(0, value))
    }

    private static func seconds(_ duration: Duration) -> TimeInterval {
        let parts = duration.components
        return TimeInterval(parts.seconds) + TimeInterval(parts.attoseconds) / 1e18
    }
}

/// The circled dismiss mark stays hidden while an upload is still saying "Uploading".
enum ActivityBannerDismiss {
    static func showsCheckmark(title: String, phase: ActivityPhase) -> Bool {
        if title == "Uploading" { return false }
        if title == "Uploaded" { return phase == .done }
        return true
    }
}
#endif
