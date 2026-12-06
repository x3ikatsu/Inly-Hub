# MODEL-HOOK: Zoey's memory classifier (planned, not live)

Branch `cursor/hub-mind-memory`. This is how Research's on-phone memory classifier plugs into Hub. Today Inly-written
rules (`InlyMindMemoryRulesClassifier`) fill in. The model drops in with no other Hub changes. Nothing here is live in
public Hub: the chat hook and card build only with `INLY_ADMIN` or `INLY_ZOEY_CHAT`.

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

Conform the model's wrapper to `InlyMindMemoryClassifier`, then set
`InlyMindMemoryVault.chat.classifier = <model>` in `InlyMindMemoryVault.swift`. HubSuite's
`testModelHookDropsInWithNoHubChanges` shows the swap. Run Research's on-phone eval before swapping. It ships only
after it passes on an iPhone and Ry says yes.

## What forget erases (all three labels)

The sealed file (rewritten, or removed when empty) and any quarantined copy of it. Also: chat lines, chat titles and
summaries holding the words (`ChatMessage` rows deleted, summaries rewritten), any learned or Memory note with the same
words (hard delete), the conversation's "that" pointer and any pending confirm, and the Spotlight domain (nothing is
ever indexed; the domain is deleted anyway). There is no search or embedding index. Matching is computed from the
store each time. The store is never exported, backed up or restored from a backup.
