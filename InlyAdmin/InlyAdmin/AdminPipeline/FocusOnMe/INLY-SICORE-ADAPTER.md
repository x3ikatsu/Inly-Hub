# Focus on me → InlySICore adapter notes

InlySICore already declares this feature:

- `CoreFeature.focusOnMe` (`si.focus-on-me`)
- produces: `focus.note` (domain `.voice`), `focus.session` (domain `.usage`)
- “Writes notes (never audio) as facts with source `focus:<session>`.”
- wiring is still `.pending` in CapabilityRegistry until the Admin target links the package

## Landed hook

`FocusOnMeCoreAdapter` now calls the official `InlySICoreHooks.focusOnMeNotes(_:session:minutes:at:)` against `InlySICoreRuntime.shared`. It does not construct a second `InlySICore()`. Notes only, never audio. The hook's source refs are `focus:<session>` (session event) and `focus:<session>:<i>` (each note).

## What Focus on me publishes today

`FocusOnMeCoreAdapter.publish` always:

1. Saves confirmed notes to `MemoryNoteStore` with `sourceRef` `focus:<sessionID>` (never raw audio, never a second memory store).
2. Posts `Notification.Name("InlySICore.event")` — the same name as `InlySICoreBridge` — with:
   - `event`: `"focusOnMeSession"` or `"focusOnMeNote"`
   - `fields`: `[String: String]` already reduced (session id, counts, confidence, note text, excerpt; no audio, no file paths)
   - `at`: `Date`
3. Calls `FocusOnMeCoreAdapter.livePicture?(contribution)` if the live picture worker sets that hook, so pub-inlysi-live-picture can merge instead of us inventing a second board.
4. Calls `FocusOnMeCoreAdapter.ingest?(contribution)` for tests or a future wrapper.

## Direct core calls (when the package is linked)

The adapter is wrapped in `#if canImport(InlySICore)`. Until InlyAdmin links `../InlySICore`, that branch is compiled out.

When it is linked, set the single shared instance once (do not let this feature construct a second `InlySICore()`):

```swift
FocusOnMeCoreAdapter.core = theAppInlySICore
```

The adapter then:

- `record(.focusOnMe, "focus.session", …, sourceRef: "focus:<session>")` with minutes, note count, and whether audio was kept (a bool only; never the file)
- `remember(note.text, feature: .focusOnMe, kind: "focus.note", confidence: …, ref: "focus:<session>")` for each note
- crisis sessions are recorded with `CoreSensitivity.crisis` on the session event; note facts stay `.sensitive` and are never marked `syncable`

Please flip `CoreCapability(.focusOnMe, …).wiring` from `.pending` to `.wired` once the package is linked and this hook is set.

## What we never write to the core

- Raw audio or file URLs
- Full transcripts as a fact (notes only, already shortened)
- Health or Bloodbook data
