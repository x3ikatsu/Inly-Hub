# InlySICore — the one on-device core of Inly SI

Schema **v1** · Swift API **1.0.0** · portable spec: [`spec/inly-si-core.v1.json`](spec/inly-si-core.v1.json)

Every Inly SI feature reads from and writes to this one core, so the features feed each other instead of working alone.
It runs on the device only, keeps no server copy, and the person can see and delete everything it holds
("What Inly SI knows" in Inly Admin).

## The idea in plain words

Before: each feature kept its own little memory. The chat didn't know about tomorrow's Future Self step, Goals didn't
know what helped during Calm, and Bloodbook learned on its own.

Now: every feature drops what happened into **one event log** and what it learned into **one memory**. When any
feature asks the model something, **one context assembler** builds the picture from all of them, but only from the
kinds of knowledge that feature declared it needs and the person agreed to share. A **capability registry** is the
map of who gives what and who reads what.

```
            ┌───────────── features (Inly SI, Bloodbook, RR, Goals, Maps, Music, Focus on me, Live picture …) ─────────────┐
            │  record(event)                         remember(fact)                       context(for: feature)           │
            ▼                                          ▼                                          ▲                         │
   ┌──────────────────┐                     ┌────────────────────┐                     ┌──────────────────────┐           │
   │  EVENT LOG       │                     │  MEMORY            │                     │  CONTEXT ASSEMBLER   │───────────┘
   │  append-only     │──── summaries ─────▶│  facts: source,    │──── ranked facts ──▶│  only declared +     │
   │  typed, JSONL    │                     │  confidence,       │                     │  shared domains,     │
   │  encrypted at    │                     │  salience, expiry  │◀── nightly tidy     │  walls + bridges,    │
   │  rest (iOS DP)   │                     │                    │                     │  never crisis        │
   └──────────────────┘                     └────────────────────┘                     └──────────────────────┘
            ▲                                          ▲                                          ▲
            └──────────── CAPABILITY REGISTRY: each feature declares produces (kind → domain) and consumes ────────────┘
                                    PERMISSIONS: what the person shares, bridges, pause, per-feature off
```

## Pieces

| Piece | File | What it does |
|---|---|---|
| Schema | `Sources/InlySICore/Schema.swift` | `CoreFeature`, `CoreDomain`, `CoreSensitivity`, `CoreStamp` (same shape as the sync protocol's `SyncStamp {ms,c,d}`), `CoreEvent`, `CoreFact`, `CoreValue` |
| Event log | `EventLog.swift` | Append-only JSONL. Same `sourceRef` recorded once. Damaged lines skipped. Cap 5,000 (compacts at 6,000, oldest first). Rewrites only for the person's own deletions. |
| Memory | `MemoryStore.swift` | Facts keyed by domain + normalized text, reinforced not duplicated. Nightly tidy: past `expiresAt` goes, unconfirmed salience halves every 30 days and fades under 0.05, near-duplicates (word overlap ≥ 0.8) merge. Tidy removals are backed up and reversible. |
| Context assembler | `ContextAssembler.swift` | Ranks facts (salience, confidence, recency, overlap with the question) and last-48 h event summaries; bounded lines/chars; every line keeps source + confidence; reports what was held back and why. |
| Registry | `CapabilityRegistry.swift` | 30 declared features (plus the core itself) with `produces`, `consumes`, `home` domain and `wiring` (wired / partial / pending). Undeclared kinds are refused. `links()` gives the talks-to graph. |
| Permissions | `Permissions.swift` | Sensitive domains (wellbeing, location, calendar, story, voice) start private. Walled pair wellbeing↔story needs an explicit bridge. Crisis records never leave their feature. Pause learning; switch off one feature. |
| Storage | `CoreStorage.swift` | `Application Support/InlySICore/`, Data Protection `completeUntilFirstUserAuthentication` (so the nightly tidy can run while charging), excluded from backup. |
| Facade | `InlySICore.swift` | `record`, `remember`, `reconcile`, `context`, `knows`, `forgetFact/Event/feature/domain`, `eraseAll`, `tidy`, `restoreLastTidy`, `exportBundle`, `syncFields` |

## Rules that never bend

1. On device only. No network code in the package.
2. A feature sees what it wrote itself. Anything else: declared in `consumes` **and** shared by the person **and** (for wellbeing↔story) bridged.
3. Bloodbook and RR choices never reach a wellbeing reader (live picture, health) unless the person turns on "Let Bloodbook and RR choices inform your wellbeing picture".
4. Crisis records never leave the feature that wrote them and never sync.
5. Events never carry raw chat, journal, audio or transcripts: short summaries and small typed values only (strings ≤ 280).
6. The person can see everything and delete one fact, one moment, everything from one feature, one domain, or all of it. Deletion receipts record counts only.
7. Erasing the core never touches the features' own stores (chat, notes, journal).
8. No user copy uses the word "steady".

## API (v1, stable)

```swift
import InlySICore
let core = InlySICore()                                   // Application Support/InlySICore
try core.record(.calm, "calm.session", summary: "Calm session, 6 min", values: ["minutes": .int(6)], sourceRef: "session:<id>")
try core.remember("Walking by the water calms me.", feature: .memoryNotes, kind: "memory.note",
                  confidence: 0.9, salience: 0.8, ref: "note:<id>", userConfirmed: true)
let ctx = core.context(CoreContextRequest(feature: .chat, query: userMessage, maxLines: 5))
prompt += ctx.promptBlock                                 // lines with source + confidence
core.reconcile(feature: .memoryNotes, keepRefs: currentRefs) // the source deleted something: forget it too
let snap = core.knows()                                   // for "What Inly SI knows"
try core.tidy()                                           // nightly
```

New features declare themselves once with `registry.register(CoreCapability(...))` (or in `CapabilityRegistry.standard`)
and then only `record` / `remember` / `context`. Compatibility: additive fields only within v1; readers ignore unknown
fields; a breaking change bumps `InlySICoreSchema.version` and ships a migration.

## Portability (other products)

- **Spec:** `spec/inly-si-core.v1.json` (JSON Schema 2020-12) describes Event, Fact, Capability, Permissions, ContextLine and the export bundle, plus the default sharing table and the access rule, so the web build (the Android pre-build), Android, LUV, H3r and future neuromodulation or implant interfaces can implement the same core.
- **Sync alignment:** stamps are the sync protocol's hybrid logical clock `{ms, c, d}`. Only facts with `syncable = true`, in a shared domain, with the person's "Copy confirmed notes to my paired devices" switch on, travel as `si.core.fact:<uuid>` fields under the protocol's `si.` namespace. Events never sync. Every device assembles its own context; model calls never move.
- **Feature ids** are open: `luv.*`, `h3r.*`, `implant.*` can be added without changing the schema.

## Where it is linked

- **Inly Admin:** local Swift package reference `../InlySICore` in `InlyAdmin.xcodeproj`. Admin glue is in `InlyAdmin/InlyAdmin/SICore/`.
- **Public InlyHub:** not linked. The one shared-source hook (`CompanionSession.prepareContext`) is inside `#if INLY_ADMIN`, so public build 271054 compiles exactly as before.

## Tests

`cd ios/InlySICore && swift test` — 19 XCTest cases: persistence across launches, idempotent refs, undeclared kinds refused,
reinforcement, Bloodbook never reaching wellbeing without the bridge, sensitive domains private by default, crisis never
crossing, undeclared consumers get nothing, pause and per-feature off, forget-by-feature with content-free receipts,
erase all, tidy (expire, fade, merge, reversible), bounded ranked context with sources, registry has no isolated feature,
sync only with opt-in, export shape matches the spec, damaged log line tolerated, monotonic clock, reconcile and replace-by-ref.

See [`INTEGRATION.md`](INTEGRATION.md) for what is wired and what is pending.
