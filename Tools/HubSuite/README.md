# Inly Hub suite

One remodelable Hub test suite. When Zoey evolves, add or rewrite a section; do not discard past results, logs, or research records.

## Layout

- `HubSuiteLinuxTests.swift` — Linux-runnable pure logic (lookbook/nav, Bloodbook pin-hunt, online squares, opt-in). One file, one class per section.
- `HubSuiteIOSTests.swift` — iOS-only cases (XCTest / app module): engine routing, settings keys, onboarding, phone erase, Bloodbook engine Enough/Stay, BBRsi depth, standalone hosts. Drop into the `InlyHubTests` target after the old files on the delete list are approved for removal.
- `run.sh` — builds a throwaway SwiftPM package and runs the Linux file with Swift 6.2 (defaults to `/workspace/swift-toolchain/swift-6.2.3-RELEASE-debian12/usr/bin/swift`).
- `mutate.sh` — break-it-on-purpose checks against throwaway source copies.

## Adding a section (Zoey evolves)

1. Add a `// MARK: - Section: …` class to `HubSuiteLinuxTests.swift` (Linux-pure) or `HubSuiteIOSTests.swift` (app/XCTest).
2. If new production sources are needed on Linux, copy them in `run.sh` into `Sources/HubSuiteCore`.
3. Add a matching mutation in `mutate.sh` for any new break the old tests would have caught.
4. Leave results, logs, and research records where they are. They are never on the delete list.

## Run

```
SWIFT=/workspace/swift-toolchain/swift-6.2.3-RELEASE-debian12/usr/bin/swift \
  Tools/HubSuite/run.sh
```
