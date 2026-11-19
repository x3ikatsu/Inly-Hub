import Foundation
import simd

/// Compact session log: seed/params, a weather snapshot every 2 s, and
/// touch events. Any step can be re-rendered exactly by replaying from the nearest
/// snapshot. No pixels are stored.
public nonisolated struct BBSITimeline: Codable, Equatable, Sendable {
    public static let snapshotEvery = 120

    public internal(set) var params: BBSIParams
    var snapshots: [BBSIState]
    var events: [BBSIEvent]
    public internal(set) var head: BBSIState

    public init(params: BBSIParams) {
        self.params = params
        let s0 = BBSISim.initial(params)
        snapshots = [s0]
        events = []
        head = s0
    }

    public var seconds: Double { head.seconds }
    public var first: BBSIState { snapshots[0] }
    public var snapshotCount: Int { snapshots.count }

    func events(at step: Int) -> [BBSIEvent] { events.filter { $0.step == step } }

    public mutating func stepForward() {
        BBSISim.advance(&head, params, events: events(at: head.step))
        if head.step % Self.snapshotEvery == 0 { snapshots.append(head) }
    }

    public mutating func step(count: Int) { for _ in 0..<count { stepForward() } }

    /// Touch at sim coords; applied on the next step, and on every replay.
    public mutating func inject(x: Float, y: Float) {
        events.append(BBSIEvent(step: head.step, x: x, y: y))
    }

    /// Music signal (bass hit or song mood); applied on the next step and on every replay.
    public mutating func inject(_ kind: BBSIEvent.Kind, x: Float, y: Float = 0) {
        events.append(BBSIEvent(step: head.step, x: x, y: y, kind: kind))
    }

    public var musicEventCount: Int { events.filter { $0.kind == .bass || $0.kind == .mood }.count }

    /// Exact state at any recorded step, replayed from the nearest snapshot.
    public func state(atStep n: Int) -> BBSIState {
        let n = max(0, min(n, head.step))
        if n == head.step { return head }
        let k = min(n / Self.snapshotEvery, snapshots.count - 1)
        var s = snapshots[k]
        while s.step < n { BBSISim.advance(&s, params, events: events(at: s.step)) }
        return s
    }

    /// Cut the log back to step n (used when an Enough is stopped partway:
    /// time already given back stays given back).
    public mutating func truncate(toStep n: Int) {
        let s = state(atStep: n)
        head = s
        snapshots = snapshots.filter { $0.step <= s.step }
        events = events.filter { $0.step < s.step }
    }
}

/// Caches 2-second segments of states so reverse playback, which moves
/// slowly through each segment, replays each segment once instead of per
/// frame. The next-older segment is built a few steps per frame ahead of
/// time (`prefetch`), so crossing a segment boundary never hitches.
final class BBSIRewindCache {
    private(set) var timeline: BBSITimeline
    private var segs: [Int: [BBSIState]] = [:]
    private var building: (k: Int, states: [BBSIState])?
    private(set) var replayedSteps = 0
    static let prefetchBudget = 24

    init(_ timeline: BBSITimeline) { self.timeline = timeline }

    private func end(of k: Int) -> Int { min((k + 1) * BBSITimeline.snapshotEvery, timeline.head.step) }

    private func extend(_ states: inout [BBSIState], to end: Int, budget: Int) {
        var s = states[states.count - 1]
        var n = 0
        while s.step < end, n < budget {
            BBSISim.advance(&s, timeline.params, events: timeline.events(at: s.step))
            states.append(s)
            replayedSteps += 1
            n += 1
        }
    }

    private func segment(_ k: Int) -> [BBSIState] {
        if let seg = segs[k] { return seg }
        var states: [BBSIState]
        if let b = building, b.k == k { states = b.states; building = nil } else { states = [timeline.snapshots[k]] }
        extend(&states, to: end(of: k), budget: .max)
        segs = segs.filter { abs($0.key - k) <= 1 }
        segs[k] = states
        return states
    }

    func state(atStep n: Int) -> BBSIState {
        let n = max(0, min(n, timeline.head.step))
        if n == timeline.head.step { return timeline.head }
        let k = min(n / BBSITimeline.snapshotEvery, timeline.snapshots.count - 1)
        return segment(k)[n - k * BBSITimeline.snapshotEvery]
    }

    /// Spend a small, fixed budget building the segment before step n.
    func prefetch(below n: Int) {
        let k = min(max(n, 0) / BBSITimeline.snapshotEvery, timeline.snapshots.count - 1) - 1
        guard k >= 0, segs[k] == nil else { return }
        if building?.k != k { building = (k, [timeline.snapshots[k]]) }
        guard var b = building else { return }
        extend(&b.states, to: end(of: k), budget: Self.prefetchBudget)
        if b.states.last?.step == end(of: k) {
            segs[k] = b.states
            building = nil
        } else {
            building = b
        }
    }
}
