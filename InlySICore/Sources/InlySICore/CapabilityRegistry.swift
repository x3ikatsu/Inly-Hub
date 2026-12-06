// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Capability registry: every feature declares what it produces (event kinds + domains) and what it consumes.
// The log refuses kinds a feature did not declare, and the context assembler only hands a feature the domains
// it declared, so nothing reaches a feature by accident.

import Foundation

public enum CoreWiring: String, Codable, Sendable {
    /// An adapter feeds the core today.
    case wired
    /// Feeds the core, or reads from it, but not both yet.
    case partial
    /// Declared; the feature is still being built. A stub adapter is ready for it.
    case pending
}

public struct CoreProduce: Codable, Hashable, Sendable {
    public var kind: String
    public var domain: CoreDomain
    public init(_ kind: String, _ domain: CoreDomain) { self.kind = kind; self.domain = domain }
}

public struct CoreCapability: Codable, Hashable, Sendable, Identifiable {
    public var id: CoreFeature { feature }
    public var feature: CoreFeature
    public var title: String
    /// Where it lives today: "hub" (shared public + Admin source), "admin", "relay", or a future product id.
    public var product: String
    /// The domain the feature mainly works in. Walled-domain rules use it.
    public var home: CoreDomain
    public var produces: [CoreProduce]
    public var consumes: [CoreDomain]
    public var wiring: CoreWiring
    public var note: String

    public init(_ feature: CoreFeature, _ title: String, product: String = "hub", home: CoreDomain,
                produces: [CoreProduce], consumes: [CoreDomain] = [], wiring: CoreWiring, note: String = "") {
        self.feature = feature; self.title = title; self.product = product; self.home = home
        self.produces = produces; self.consumes = consumes; self.wiring = wiring; self.note = note
    }

    public func declares(kind: String) -> CoreProduce? { produces.first { $0.kind == kind } }
}

public final class CapabilityRegistry: @unchecked Sendable {
    private let lock = NSLock()
    private var map: [CoreFeature: CoreCapability] = [:]

    public init(_ caps: [CoreCapability] = CapabilityRegistry.standard) {
        for c in caps { map[c.feature] = c }
        // The core always declares its own receipts.
        if map[.core] == nil { map[.core] = CapabilityRegistry.coreSelf }
    }

    /// Adds or replaces a feature's declaration (a feature that lands later registers itself here).
    public func register(_ cap: CoreCapability) {
        lock.lock(); defer { lock.unlock() }
        map[cap.feature] = cap
    }

    public func capability(_ f: CoreFeature) -> CoreCapability? {
        lock.lock(); defer { lock.unlock() }
        return map[f]
    }

    public var all: [CoreCapability] {
        lock.lock(); defer { lock.unlock() }
        return map.values.sorted { $0.feature < $1.feature }
    }

    /// Who produces a domain, who consumes it. Used for the "talks to" graph in Admin and the README diagram.
    public func links() -> [(from: CoreFeature, to: CoreFeature, domain: CoreDomain)] {
        let caps = all
        var out: [(CoreFeature, CoreFeature, CoreDomain)] = []
        for p in caps {
            for d in Set(p.produces.map(\.domain)).sorted() {
                for c in caps where c.feature != p.feature && c.consumes.contains(d) {
                    out.append((p.feature, c.feature, d))
                }
            }
        }
        return out.map { (from: $0.0, to: $0.1, domain: $0.2) }
    }

    static let coreSelf = CoreCapability(.core, "Inly SI Core", home: .device,
        produces: [CoreProduce("core.forgot", .device), CoreProduce("core.tidied", .device), CoreProduce("core.permissions", .device)],
        wiring: .wired, note: "Receipts only: counts, never what was forgotten.")

    /// Every Inly SI feature as of 17 Nov 2026. Keep in step with INTEGRATION.md.
    public static let standard: [CoreCapability] = [
        coreSelf,
        CoreCapability(.engine, "Engine choice (Apple Intelligence, then Qwen3 on MLX, then Basic)", home: .device,
            produces: [CoreProduce("engine.routed", .device), CoreProduce("engine.answered", .device)],
            wiring: .wired, note: "Pulled from Admin engine diagnostics. Route and timing only, never text."),
        CoreCapability(.unsureGate, "\"I'm unsure\" gate", home: .conversation,
            produces: [CoreProduce("gate.unsure", .conversation), CoreProduce("gate.answered", .conversation)],
            wiring: .wired, note: "Crisis and racism routes are never recorded as content."),
        CoreCapability(.chat, "Inly SI chat", home: .conversation,
            produces: [CoreProduce("chat.session", .usage)],
            consumes: [.memory, .goals, .music, .location, .calendar, .usage, .story, .voice],
            wiring: .wired, note: "Reads core context into the prompt (Admin build). Health stays on its own Health switch."),
        CoreCapability(.memoryNotes, "Memory notes", home: .memory,
            produces: [CoreProduce("memory.note", .memory)], wiring: .wired,
            note: "Confirmed notes become facts with source, confidence and salience."),
        CoreCapability(.companionNotes, "What Inly SI noticed (preferences, what helped)", home: .memory,
            produces: [CoreProduce("memory.noticed", .memory)], wiring: .wired),
        CoreCapability(.futureSelf, "Future Self", home: .goals,
            produces: [CoreProduce("futureself.entry", .goals)], consumes: [.memory, .goals], wiring: .wired,
            note: "Only that an entry exists and when. The entry text stays in the journal."),
        CoreCapability(.forYou, "For you", home: .usage,
            produces: [CoreProduce("foryou.dismissed", .usage)],
            consumes: [.memory, .goals, .calendar, .location, .music, .usage], wiring: .partial,
            note: "Dismissals feed the core. Reading core context for card choice is pending the refresh."),
        CoreCapability(.maps, "Maps travel times", home: .location,
            produces: [CoreProduce("maps.place", .location)], consumes: [.calendar], wiring: .wired,
            note: "Saved place names only, behind the opt-in Apple Maps switch."),
        CoreCapability(.calmMap, "Calm map", home: .location,
            produces: [CoreProduce("calmmap.opened", .location)], consumes: [.wellbeing], wiring: .pending,
            note: "Needs a one-line push hook in CompanionSession; adapter stub ready."),
        CoreCapability(.calm, "Calm breathing", home: .wellbeing,
            produces: [CoreProduce("calm.session", .wellbeing)], wiring: .wired,
            note: "From the sealed session log: length only."),
        CoreCapability(.calmWhisper, "Whispered voice", home: .voice,
            produces: [CoreProduce("whisper.played", .voice)], consumes: [.wellbeing], wiring: .pending),
        CoreCapability(.liveActivity, "Calm Live Activity", home: .wellbeing,
            produces: [CoreProduce("liveactivity.shown", .usage)], wiring: .pending,
            note: "Widget process; reported through the calm session instead."),
        CoreCapability(.sessions, "Your sessions", home: .usage,
            produces: [CoreProduce("session.logged", .usage)], consumes: [.usage], wiring: .wired),
        CoreCapability(.health, "Apple Health snapshot", home: .wellbeing,
            produces: [CoreProduce("health.snapshot", .wellbeing)], wiring: .pending,
            note: "Stays on the chat's own Health switch; never stored in the core until the live picture lands."),
        CoreCapability(.goals, "Goals", product: "admin", home: .goals,
            produces: [CoreProduce("goals.goal", .goals)], consumes: [.memory, .usage], wiring: .wired),
        CoreCapability(.overnightQueue, "Overnight queue", product: "admin", home: .goals,
            produces: [CoreProduce("queue.item", .goals)], wiring: .wired),
        CoreCapability(.music, "Music and Shazam", home: .music,
            produces: [CoreProduce("music.mood", .music), CoreProduce("music.recognized", .music)], wiring: .pending,
            note: "Opt-in state is read; play/mood events wait for a push hook in InlyMusic."),
        CoreCapability(.daily, "Daily (Word and Person of the Day)", home: .usage,
            produces: [CoreProduce("daily.opened", .usage)], wiring: .pending),
        CoreCapability(.bloodbook, "Bloodbook (Stay, Deeper, Enough learning)", home: .story,
            produces: [CoreProduce("bb.choice-pattern", .story), CoreProduce("bb.session", .story), CoreProduce("bb.stay-point", .story)],
            consumes: [.music], wiring: .wired,
            note: "Story domain: never flows into wellbeing without the story-to-wellbeing bridge."),
        CoreCapability(.rr, "RR", home: .story, produces: [CoreProduce("rr.choice", .story)], consumes: [.music], wiring: .pending),
        CoreCapability(.headlineCheckIns, "Headline check-ins", product: "admin", home: .goals,
            produces: [CoreProduce("checkin.headline", .goals)], consumes: [.goals, .memory, .usage], wiring: .pending),
        CoreCapability(.memoryTidy, "Nightly memory tidy", product: "admin", home: .memory,
            produces: [CoreProduce("tidy.ran", .memory)], wiring: .wired,
            note: "The tidy summary is recorded; the core tidies its own facts on the same schedule."),
        CoreCapability(.checkInTracking, "Check-in follow-through", product: "admin", home: .usage,
            produces: [CoreProduce("checkin.action", .usage)], wiring: .wired),
        CoreCapability(.livePicture, "Live picture of you", home: .wellbeing,
            produces: [CoreProduce("picture.signal", .wellbeing), CoreProduce("picture.snapshot", .wellbeing),
                       CoreProduce("picture.observation", .wellbeing), CoreProduce("picture.focus", .wellbeing)],
            consumes: [.wellbeing, .calendar, .location, .memory, .conversation, .goals, .usage, .story], wiring: .wired,
            note: "Posts reduced events on the InlySICore.event bus; reads core context for Summarize. Story only through the bridge."),
        CoreCapability(.livingWorlds, "Living worlds (Bloodbook and RR)", home: .story,
            produces: [CoreProduce("world.report", .story), CoreProduce("world.visit", .story), CoreProduce("world.choice", .story),
                       CoreProduce("world.belief", .story)], consumes: [.story, .location, .device], wiring: .wired,
            note: "Reads coarse time/weather/place only through the location opt-in."),
        CoreCapability(.sourceConfidence, "Source and confidence", home: .device,
            produces: [CoreProduce("claim.shown", .usage)], consumes: CoreDomain.allCases, wiring: .wired,
            note: "Every core fact already carries source and confidence; the UI pass is pending."),
        CoreCapability(.shapedAnswers, "Answers that shape themselves", home: .conversation,
            produces: [CoreProduce("shaped.used", .conversation)], consumes: [.memory, .location, .calendar, .goals, .music], wiring: .wired,
            note: "ShapedEngine calls InlySICoreHooks.shapedAnswerUsed directly; shapedAnswerContext(query:) is ready for it to read."),
        CoreCapability(.focusOnMe, "Focus on me time", home: .voice,
            produces: [CoreProduce("focus.note", .voice), CoreProduce("focus.session", .usage)],
            consumes: [.memory, .goals], wiring: .wired,
            note: "Writes notes (never audio) as facts with source focus:<session>."),
        CoreCapability(.sync, "Cross-device sync", product: "relay", home: .device,
            produces: [CoreProduce("sync.applied", .device)], wiring: .pending,
            note: "Only syncable facts, under si.core.fact:<id>, only with the sync opt-in. Events never sync."),
        CoreCapability(.screenSearch, "Find on this screen", product: "admin", home: .usage,
            produces: [CoreProduce("search.used", .usage)], wiring: .pending,
            note: "Counts only, never the search text."),
        CoreCapability(.adaptiveRed, "Brighter reds in the dark", product: "admin", home: .device,
            produces: [CoreProduce("ambient.darkness", .device)], consumes: [.device], wiring: .wired,
            note: "A context signal from screen brightness, local time and the living-worlds sunset estimate. Never the camera. Boost only, never a photo."),
        CoreCapability(.networkLedger, "What left your phone", product: "admin", home: .device,
            produces: [CoreProduce("network.left", .device)], wiring: .wired,
            note: "On-device ledger of outbound requests: time, host, feature, purpose, bytes, and whether the person opted in. Never the payload."),
        CoreCapability(.inlyDoctor, "Inly Doctor", product: "admin", home: .device,
            produces: [CoreProduce("doctor.run", .device), CoreProduce("doctor.findings", .device)],
            consumes: [.device], wiring: .wired,
            note: "Health-check receipts: pass/warn/fail counts and check ids. Detail stays on the Doctor screen."),
        CoreCapability(.weeklyCheckIn, "Weekly Bloodbook check-in", home: .wellbeing,
            produces: [
                CoreProduce("checkin.scheduled", .usage),
                CoreProduce("checkin.offered", .usage),
                CoreProduce("checkin.opened", .usage),
                CoreProduce("checkin.completed", .wellbeing)
            ],
            consumes: [.usage, .calendar, .device, .wellbeing], wiring: .wired,
            note: "One Monday Bloodbook check-in. Inly SI picks the moment on this iPhone from unlock and free times, calendar if granted, learned quiet hours, and the dark-room signal. Default is Monday 6:30 PM local when there is not enough data. Never mid-week."),
        CoreCapability(.workFocus, "Work Focus", home: .usage,
            produces: [
                CoreProduce("work.focus.on", .usage),
                CoreProduce("work.focus.off", .usage),
                CoreProduce("work.focus.held-checkin", .usage)
            ],
            consumes: [.usage, .device], wiring: .wired,
            note: "On-device Focus filter. When Work Focus is on, Inly SI stays practical; Bloodbook waits until after hours; the Monday Live Activity is held until Work Focus ends."),
    ]
}
