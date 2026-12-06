// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Overnight queue and night runner. Ry adds items (or a goal breaks into items) during the day.
// At 1:00 AM America/New_York, or when he taps Run tonight and it is already night, the relay
// works through them one at a time, with a step budget. Hard gates still apply.

import Foundation

final class OvernightStore {
    let root: URL
    private let fm = FileManager.default
    private let lock = NSLock()
    /// Armed by "Run tonight": start at the next 1:00 AM window (or now, if we are already in it).
    var runTonightArmed: Bool = false
    var lastRunSummary: String?
    var phoneBuild: String?
    var listeningNote: String = "Bonjour _inlyadmin._tcp, local and private addresses only"

    var goalsDir: URL { root.appendingPathComponent("goals") }
    var nightFile: URL { root.appendingPathComponent("overnight.json") }

    init(root: URL) {
        self.root = root
        try? fm.createDirectory(at: goalsDir, withIntermediateDirectories: true)
    }

    func loadGoals() -> [Goal] {
        lock.lock(); defer { lock.unlock() }
        let names = (try? fm.contentsOfDirectory(atPath: goalsDir.path)) ?? []
        return names.filter { $0.hasSuffix(".json") }.sorted().compactMap { n in
            guard let d = try? Data(contentsOf: goalsDir.appendingPathComponent(n)) else { return nil }
            return try? AdminCoding.decode(Goal.self, d)
        }
    }

    func save(_ goal: Goal) {
        lock.lock(); defer { lock.unlock() }
        try? fm.createDirectory(at: goalsDir, withIntermediateDirectories: true)
        if let d = try? AdminCoding.encode(goal) {
            try? d.write(to: goalsDir.appendingPathComponent("\(goal.id).json"), options: .atomic)
        }
    }

    func goal(_ id: String) -> Goal? { loadGoals().first { $0.id == id } }

    func updateGoal(_ id: String, _ fn: (inout Goal) -> Void) {
        guard var g = goal(id) else { return }
        fn(&g); save(g)
    }
}

final class OvernightScheduler {
    let pipeline: Pipeline
    let store: OvernightStore
    private let q = DispatchQueue(label: "inlyadmin.overnight")
    private var timer: DispatchSourceTimer?
    /// Night window in America/New_York: 1:00 AM – 6:00 AM.
    var startHour = 1
    var endHour = 6
    private var running = false
    private var usedTonight: [String: Int] = [:] // goalId -> steps started this window
    private var windowStamp: String = ""

    init(pipeline: Pipeline, store: OvernightStore) {
        self.pipeline = pipeline
        self.store = store
    }

    func start() {
        let t = DispatchSource.makeTimerSource(queue: q)
        t.schedule(deadline: .now() + 15, repeating: 60)
        t.setEventHandler { [weak self] in self?.tick() }
        t.resume()
        timer = t
        log("overnight scheduler on; window \(startHour):00–\(endHour):00 America/New_York")
    }

    func armRunTonight() {
        store.runTonightArmed = true
        if inWindow() { q.async { self.tick() } }
        log("Run tonight armed")
    }

    func inWindow(_ now: Date = Date()) -> Bool {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "America/New_York") ?? .current
        let hour = cal.component(.hour, from: now)
        return hour >= startHour && hour < endHour
    }

    private func stamp(_ now: Date = Date()) -> String {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "America/New_York") ?? .current
        let f = DateFormatter(); f.timeZone = cal.timeZone; f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        // A window that starts at 1 AM belongs to that calendar date.
        return f.string(from: now)
    }

    private func tick() {
        if !store.runTonightArmed && !inWindow() { return }
        if !inWindow() && store.runTonightArmed { return } // wait until 1 AM
        if running { return }
        let st = stamp()
        if st != windowStamp { windowStamp = st; usedTonight = [:] }
        running = true
        pipeline.runOvernightBatch(budget: self) { [weak self] summary in
            self?.store.lastRunSummary = summary
            self?.store.runTonightArmed = false
            self?.running = false
        }
    }

    func remainingBudget(for goalId: String?, defaultBudget: Int) -> Int {
        let key = goalId ?? "ungrouped"
        let used = usedTonight[key] ?? 0
        return max(0, defaultBudget - used)
    }

    func consume(goalId: String?) {
        let key = goalId ?? "ungrouped"
        usedTonight[key, default: 0] += 1
    }
}

extension Pipeline {
    /// Hook set by main.swift so handle() can arm the night run and list goals.
    static var overnight: OvernightScheduler?

    func handleOvernight(_ msg: AdminMessage) -> Bool {
        switch msg.type {
        case "enqueue":
            guard let r = msg.request, Self.safeId(r.id), r.text.count <= 4000, !r.text.isEmpty else { return true }
            if load(r.id) != nil { log("duplicate request \(r.id) ignored"); return true }
            var s = RunState(request: r, state: "overnight", detail: "Queued for tonight", attempt: 0, files: [], safetyCopies: [])
            s.overnight = true
            s.goalId = msg.goal?.id
            save(s)
            var ack = AdminMessage(type: "ack")
            ack.status = StatusUpdate(id: r.id, state: "overnight", detail: "Queued for tonight. The Mac will take it in the 1:00 AM window, or sooner if you tap Run tonight and it is already night.")
            send(ack)
            pushBoard()
            return true
        case "goal":
            guard let text = msg.goal?.text ?? msg.request?.text, !text.isEmpty else { return true }
            let g = GoalPlanner.makeGoal(text: text, budget: msg.goal?.stepBudget, definition: msg.goal?.definitionOfDone)
            Self.overnight?.store.save(g)
            for item in g.items {
                let req = ChangeRequest.from(text: item.text)
                // Preserve the planner's stable lowercase id.
                var r = req; r.id = item.id; r.text = item.text
                if !Self.safeId(r.id) { continue }
                var s = RunState(request: r, state: "overnight", detail: "Queued for tonight, part of goal \(g.id)", attempt: 0, files: [], safetyCopies: [])
                s.overnight = true
                s.goalId = g.id
                save(s)
            }
            var out = AdminMessage(type: "goals"); out.goals = Self.overnight?.store.loadGoals()
            send(out)
            var note = AdminMessage(type: "ack")
            note.status = StatusUpdate(id: g.id, state: "overnight", detail: "Goal queued in \(g.items.count) steps. Budget \(g.stepBudget) a night.")
            send(note)
            pushBoard()
            return true
        case "goal-edit":
            guard let g = msg.goal, Self.safeId(g.id) else { return true }
            Self.overnight?.store.updateGoal(g.id) { cur in
                let done = g.definitionOfDone.trimmingCharacters(in: .whitespacesAndNewlines)
                if !done.isEmpty { cur.definitionOfDone = done }
                if g.stepBudget > 0 { cur.stepBudget = max(1, min(g.stepBudget, 8)) }
            }
            var out = AdminMessage(type: "goals"); out.goals = Self.overnight?.store.loadGoals()
            send(out)
            return true
        case "run-tonight":
            Self.overnight?.armRunTonight()
            let when = Self.overnight?.inWindow() == true ? "Starting now (inside the night window)." : "Armed. It will start at 1:00 AM Eastern."
            var ack = AdminMessage(type: "ack")
            ack.status = StatusUpdate(id: "run-tonight", state: "overnight", detail: when)
            send(ack)
            pushBoard()
            return true
        case "goals", "queue", "health":
            if let b = msg.phoneBuild, !b.isEmpty { Self.overnight?.store.phoneBuild = b }
            pushBoard()
            return true
        default:
            return false
        }
    }

    func pushBoard() {
        var g = AdminMessage(type: "goals"); g.goals = Self.overnight?.store.loadGoals() ?? []; send(g)
        let entries: [QueueEntry] = allStatuses().compactMap { s in
            guard let st = load(s.id) else { return nil }
            if st.overnight || st.state == "overnight" || st.state == "held" || st.state == "preview-ready" || st.state == "queued" {
                return QueueEntry(id: s.id, text: st.request.text, state: s.state, goalId: st.goalId, createdAt: st.request.createdAt)
            }
            return nil
        }
        var q = AdminMessage(type: "queue"); q.queue = entries; send(q)
        var h = AdminMessage(type: "health")
        let pair = Store.loadPairing()
        h.health = RelayHealth(
            paired: pair != nil,
            fingerprint: pair.map { AdminWire.fingerprint($0.key) },
            listening: true,
            bind: Self.overnight?.store.listeningNote ?? "local only",
            lastRun: Self.overnight?.store.lastRunSummary,
            phoneBuild: Self.overnight?.store.phoneBuild
        )
        send(h)
    }

    /// Called by the scheduler. Works through overnight items one at a time, then re-plans goals.
    func runOvernightBatch(budget sched: OvernightScheduler, done: @escaping (String) -> Void) {
        work.async {
            var ran = 0
            var held = 0
            var blocked = false
            let pending = self.allStatuses().compactMap { s -> RunState? in
                guard let st = self.load(s.id), st.overnight, st.state == "overnight" else { return nil }
                return st
            }
            for st in pending {
                if blocked { break }
                let goal = st.goalId.flatMap { Pipeline.overnight?.store.goal($0) }
                let budget = goal?.stepBudget ?? GoalPlanner.defaultBudget
                guard sched.remainingBudget(for: st.goalId, defaultBudget: budget) > 0 else { continue }
                sched.consume(goalId: st.goalId)
                self.update(st.request.id, "queued", "Tonight's run started this step.")
                self.run(st.request.id)
                ran += 1
                if let after = self.load(st.request.id), after.state == "held" || after.state == "needs-ry" || after.state == "failed" {
                    held += 1
                    blocked = after.state == "held" || after.state == "needs-ry"
                    if blocked, let gid = st.goalId {
                        Pipeline.overnight?.store.updateGoal(gid) { g in
                            g.blockedReason = after.holdReason ?? after.detail
                        }
                    }
                }
            }
            // Re-plan each goal from this night's results.
            var results: [String: StatusUpdate] = [:]
            for s in self.allStatuses() { results[s.id] = s }
            for var g in Pipeline.overnight?.store.loadGoals() ?? [] {
                g = GoalPlanner.replan(g, results: results)
                Pipeline.overnight?.store.save(g)
            }
            let summary = "Last run: \(ran) step\(ran == 1 ? "" : "s"), \(held) held or blocked. " + (blocked ? "Stopped and waiting for you." : "Ready for your review.")
            self.pushBoard()
            done(summary)
        }
    }
}
