# MODEL-HOOK: Zoey's memory classifier (planned, not live)

Branch `cursor/hub-mind-memory`. This is how Research's on-phone memory classifier plugs into Hub. The default model
is lr-v4b (two-stage: a 6-way head, then a gate that can flip a memory label to `other` only when P(memory) < 0.10).
lr-v2 stays bundled and unchanged. Inly-written rules (`InlyMindMemoryRulesClassifier`) remain for tests and as a
fallback if the weight files are missing. Nothing here is live in public Hub: the chat hook and card build only with
`INLY_ADMIN` or `INLY_ZOEY_CHAT`.

## Protocol

`InlyHub/Hub/InlyMindMemory/InlyMindMemoryIntent.swift`

```swift
protocol InlyMindMemoryClassifier: Sendable {
    func classify(_ text: String) -> InlyMindMemoryClassification   // label + confidence
}
```

- **Input:** the user's own message text as one `String`, exactly as typed or dictated. Hub never passes attachments,
  file names, media descriptions or Zoey's replies, and never passes stored memories.
- **Output:** `InlyMindMemoryClassification(label, confidence:)`. `confidence` is 0...1 (clamped; NaN becomes 0).
- **Labels:** exactly six. The raw values are the model's label strings:

| label | Hub does |
|---|---|
| `remember` | keeps the words after the cue ("remember that …") in the sealed store |
| `list` | lists exactly what is stored, in store order, from the store (never the model) |
| `forget_last` | hard-deletes the item "that" means (the last one remembered, or the only one in the last list). Asks which one only if that's ambiguous |
| `forget_specific` | hard-deletes the one stored item the words match. Asks which one only if two or more match. Says so if none match |
| `forget_all` | **always** asks one clear confirm, then hard-deletes everything. No yes, no delete |
| `other` | not about memory; the normal chat answers |

- **Threshold:** a label below `InlyMindMemoryChat.minimumConfidence` (0.6) is treated as `other`.
- **Runs:** synchronously, on this iPhone, with no network. It must be Inly-made: no Granite, MLX or outside models.
- The model only labels. Hub extracts the text to keep, resolves "that", matches `forget_specific` and owns every
  confirm rule (a very sure `forget_all` still asks).

## Dropping the model in

`InlyMindMemoryLRClassifier` conforms to the hook. `InlyMindMemoryVault.chat` defaults to bundled lr-v4b
(`InlyMindMemoryLRClassifier.bundled(.v4b)`); pass `.v2` to use the earlier model. HubSuite's
`testLRV4bMatchesResearchReferencesIncludingGateFlips` checks Research's reference predictions, including gate flips,
and `testModelHookDropsInWithNoHubChanges` still shows a swap. A very sure `forget_all` still asks. It ships in
public Hub only after it passes on an iPhone and Ry says yes.

## What forget erases (all three labels)

The sealed file (rewritten, or removed when empty) and any quarantined copy of it. Also: chat lines, chat titles and
summaries holding the words (`ChatMessage` rows deleted, summaries rewritten), any learned or Memory note with the same
words (hard delete), the conversation's "that" pointer and any pending confirm, and the Spotlight domain (nothing is
ever indexed; the domain is deleted anyway). There is no search or embedding index. Matching is computed from the
store each time. The store is never exported, backed up or restored from a backup.

## Security-approved decisions (2026-12-06)

Security approved these for the flagged build (INLY_ADMIN / INLY_ZOEY_CHAT). Public Hub keeps its 30-day hold until Ry
decides otherwise and the privacy wording changes.

1. **Chat lines (spec section 3).** Security approved: forget deletes the chat lines holding the words, including the
   user's own "remember that" line. "Nothing remains" wins over the spec's "forgetting does not rewrite chat history".
2. **SQLite.** After each forget, off the main thread: checkpoint the WAL with TRUNCATE, then VACUUM when the chat/notes
   file is under 8 MB (this also turns on incremental auto-vacuum once, so no visible migration), or
   `incremental_vacuum` when it is larger and already incremental. Larger files without auto-vacuum get the checkpoint
   only (no stall is ever risked). A busy database keeps a flag and is retried on the next launch.
3. **iCloud copy.** On forget, any upload already in flight is dropped, a fresh copy without the words replaces the
   previous record, and if that can't be written the previous copy is deleted right away. If the phone is offline, a
   flag (a single bool, no memory text) stays set and the next launch finishes it. The same follow-up runs after a
   Settings Memory delete in these builds. Admin has no iCloud backup code, so only the SQLite step applies there.

## Security review follow-ups (c40904a)

- **The user's own remember/forget lines** are tagged `omitsBackup` before the memory hook runs, and so is Zoey's reply
  to them. Tagged lines are never backed up, never learned from (`learn()`), and never fed to the rolling summary
  (the fold in `prepareContext` skips them). `mine.id` and `mine.date` are read before the hook, because a forget can
  delete that very message.
- **Matching** in the chat-history purge ignores case, runs of whitespace (including line breaks and no-break spaces)
  and curly apostrophes, and is word-boundary: tokens are Unicode-aware runs of letters, numbers or apostrophes, and
  the memory must appear as a contiguous token sequence. A line that only contains the letters ("this" vs "hi",
  "jazzy" vs "jazz") is left alone. The same rule applies to titles, chat lines, summaries and notes. A very short
  memory (one token under 4 characters, such as "hi" or "cat") matches only a whole line or whole title, after
  stripping a leading remember/forget cue so the user's own "remember that hi" line is still deleted. It never
  retitles or deletes a chat that merely mentions the word. An emoji- or symbol-only memory (for example "😊" or
  "★"; also ZWJ sequences and skin tones) has no letter or number tokens, so it falls back to exact normalized
  equality after the same cue strip: "remember that 😊" is deleted, and a longer line that merely contains the
  symbol is not. An empty or whitespace-only needle never matches. Mixed text such as "I love 😊 cake" still
  matches via its letter tokens, unchanged. A chat title is otherwise the first line cut at 80
  characters: it is retitled when it holds all of the words as tokens, or when it was cut at that limit and is the
  start of the memory's first line or of "remember that " plus that line. A chat that merely opens with the same few
  words is left alone. (A long title cut after a different cue, such as "remember this:", is not caught by the cut
  rule.)
- **iCloud copy**: every forget schedules a fresh backup (or deletes the previous copy when nothing is left to back
  up). If that cannot finish, a flag with no memory text is kept and the next launch finishes it. If CloudKit reports a
  newer server copy (it may be another device's backup), nothing is deleted from here: the flag stays set. On launch
  the purge is awaited before a restore may run, and a restore is skipped while a purge is still owed, so a first-run
  restore cannot bring the stale copy back. The Recovery Key path (`restore(display:)`) uses the same hold: it awaits
  the purge first, even when the phone is online, and refuses if the flag is still set. A forever-offline phone still
  keeps the old iCloud copy. A restore from a
  copy that was never replaced could still bring old lines back; that gap is the offline window only.
- **User-facing wording** is "deleted from this iPhone". Nothing says "unrecoverable" or "for good".
- **Tests**: the Linux suite covers the rules; `InlyHubTests/InlyMindMemoryPurgeTests.swift` runs the real purge on an
  in-memory SwiftData container, file protection and backup exclusion, and the real SQLite scrub. It needs Xcode and
  has not been run.
- `Tools/HubSuite/run.sh` runs on this branch alone. The opt-in sharing tests are compiled only when their sources are
  present (`HUBSUITE_OPTIN`).
