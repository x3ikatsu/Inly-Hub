# Daily feature integration

These files are additive. They were not registered in the Xcode project, and no existing Swift file was edited, because other work was in flight on `HubRootView`, the tab bar, music and security.

`InlyHub` is a `PBXFileSystemSynchronizedRootGroup`. Once this folder is on disk at `InlyHub/Daily/`, Xcode will automatically compile the production Swift and bundle the JSON into the app target. Do not hand-edit `project.pbxproj` just to add the feature sources.

Do not add `Package.swift` inside `InlyHub/Daily/`. A scratch package was used only on the side for typechecking and tests.

## Safety

Nothing existing was copied, deleted, or modified. See `SAFETY-COPY.md`.

## 1. Exclude test sources from the app target

`Tests/DailyStoreTests.swift` and `Tests/DailyTestMain.swift` are wrapped in `#if INLY_DAILY_UNIT_TESTS` / `#if INLY_DAILY_TEST_MAIN`, so they compile to nothing in the app. Still exclude them from the app target so a future flag cannot create a second `@main`.

In `InlyHub.xcodeproj/project.pbxproj`, extend the existing exception set. Current block, as of the 16 Nov 2026 evening tree:

```
		A10000000000000000000011 /* Exceptions for "InlyHub" folder in "InlyHub" target */ = {
			isa = PBXFileSystemSynchronizedBuildFileExceptionSet;
			membershipExceptions = (
				Info.plist,
				InlyHub-DeviceTest.entitlements,
				InlyHub.entitlements,
				PrivacyInfo.xcprivacy,
			);
			target = A10000000000000000000005 /* InlyHub */;
		};
```

Replace with:

```
		A10000000000000000000011 /* Exceptions for "InlyHub" folder in "InlyHub" target */ = {
			isa = PBXFileSystemSynchronizedBuildFileExceptionSet;
			membershipExceptions = (
				Info.plist,
				InlyHub-DeviceTest.entitlements,
				InlyHub.entitlements,
				PrivacyInfo.xcprivacy,
				Daily/Tests/DailyStoreTests.swift,
				Daily/Tests/DailyTestMain.swift,
				Daily/INTEGRATION.md,
				Daily/SAFETY-COPY.md,
				Daily/README.md,
			);
			target = A10000000000000000000005 /* InlyHub */;
		};
```

A later test target can include `Daily/Tests/DailyStoreTests.swift` with `INLY_DAILY_UNIT_TESTS` defined, and can share the two JSON resources.

## 2. Home feed entry

`HomeFeed` in `InlyHub/Hub/Panes.swift` is currently empty on purpose (“the canvas is empty except the red mark and the dock”). The daily cards belong there, under the mark, inside the existing home `ScrollView`.

Current code:

```swift
struct HomeFeed: View {
    var onOpen: (FigureID) -> Void
    /// Web `loadPosts()` is [] without localStorage "inly-posts".
    /// After ENTER the canvas is empty except the red mark and the dock.
    var body: some View {
        Color.clear
            .frame(maxWidth: .infinity, minHeight: 1)
            .accessibilityHidden(true)
    }
}
```

Proposed replacement:

```swift
struct HomeFeed: View {
    var onOpen: (FigureID) -> Void
    var onOpenDaily: (DailyKind) -> Void = { _ in }
    /// Web `loadPosts()` is [] without localStorage "inly-posts".
    /// After ENTER the canvas is empty except the red mark and the dock.
    var body: some View {
        DailyFeedCards(onOpen: onOpenDaily)
    }
}
```

If the mark must remain the only hero, keep a `Color.clear` spacer above the cards rather than overlaying the mark.

## 3. Navigation from `HubRootView`

`HubRootView` already sits in a `NavigationStack`. Other agents may have edited this file since it was read (home pane around the `HomeFeed { model.figure = $0 }` call, then about line 332). Adapt the names if the file has moved.

Add state near the other `@State` properties:

```swift
    @State private var dailyKind: DailyKind?
```

Replace the `HomeFeed` call:

```swift
                HomeFeed(
                    onOpen: { model.figure = $0 },
                    onOpenDaily: { dailyKind = $0 }
                )
                .navigationDestination(item: $dailyKind) { kind in
                    DailyHubView(initial: kind, onClose: { dailyKind = nil })
                }
```

`DailyKind` is already `Identifiable`. If the project is older than `navigationDestination(item:)`, present a sheet instead:

```swift
        .sheet(item: $dailyKind) { kind in
            DailyHubView(initial: kind, onClose: { dailyKind = nil })
                .hubSheetBackground()
        }
```

Optional journal hook, when Notes or Future Self should receive the Word prompt:

```swift
DailyHubView(
    initial: kind,
    onClose: { dailyKind = nil },
    onReflect: { prompt in
        dailyKind = nil
        // Route `prompt` into the existing journal / Notes sheet.
    }
)
```

Do not add a network lookup. `DailyStore` reads only bundled JSON and uses `Calendar.current` (the user’s time zone).

## 4. Widget hooks

`InlyHubWidgets` is a separate synchronized group. Widget sources must be added under `InlyHubWidgets/`, not under `InlyHub/Daily/`.

`DailyWidgetSnapshot` (in `DailyShareCard.swift`) is the shared model. To use it in the widget extension, also add these files to the widget target, or copy the JSON into a shared group:

- `InlyHub/Daily/DailyModels.swift`
- `InlyHub/Daily/DailyStore.swift`
- `InlyHub/Daily/DailyValidation.swift`
- `InlyHub/Daily/Resources/WordOfTheDay.json`
- `InlyHub/Daily/Resources/PersonOfTheDay.json`

Then, in `InlyHubWidgets/InlyHubWidgets.swift`, add the widgets to the bundle:

```swift
    var body: some Widget {
        CalmSessionLiveActivity()
        DailyWordWidget()
        DailyPersonWidget()
    }
```

New file `InlyHubWidgets/DailyWidgets.swift` (copy when ready; do not place this under `InlyHub/Daily/`):

```swift
import SwiftUI
import WidgetKit

struct DailyWidgetProvider: TimelineProvider {
    let kind: DailyKind

    func placeholder(in context: Context) -> DailyWidgetEntry {
        DailyWidgetEntry(date: .now, snapshot: nil, kind: kind)
    }

    func getSnapshot(in context: Context, completion: @escaping (DailyWidgetEntry) -> Void) {
        completion(makeEntry(for: .now))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<DailyWidgetEntry>) -> Void) {
        let now = Date()
        let entry = makeEntry(for: now)
        let calendar = Calendar.current
        let next = calendar.nextDate(
            after: now,
            matching: DateComponents(hour: 0, minute: 0, second: 1),
            matchingPolicy: .nextTime
        ) ?? now.addingTimeInterval(60 * 60 * 24)
        completion(Timeline(entries: [entry], policy: .after(next)))
    }

    @MainActor
    private func makeEntry(for date: Date) -> DailyWidgetEntry {
        let store = DailyStore.shared
        let calendar = Calendar.current
        let snapshot = kind == .word
            ? DailyWidgetSnapshot.word(on: date, calendar: calendar, store: store)
            : DailyWidgetSnapshot.person(on: date, calendar: calendar, store: store)
        return DailyWidgetEntry(date: date, snapshot: snapshot, kind: kind)
    }
}

struct DailyWidgetEntry: TimelineEntry {
    let date: Date
    let snapshot: DailyWidgetSnapshot?
    let kind: DailyKind
}

struct DailyWidgetView: View {
    var entry: DailyWidgetEntry
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(entry.snapshot?.kicker ?? entry.kind.title)
                .font(.system(size: 10, weight: .semibold))
                .tracking(1.2)
                .textCase(.uppercase)
                .foregroundStyle(Color(red: 179 / 255, green: 32 / 255, blue: 32 / 255))
            Text(entry.snapshot?.title ?? "Inly")
                .font(.system(.title2, design: .serif))
                .foregroundStyle(.white)
                .minimumScaleFactor(0.7)
            Text(entry.snapshot?.detail ?? "")
                .font(.system(size: 13))
                .foregroundStyle(.white.opacity(0.7))
                .lineLimit(3)
            Spacer()
        }
        .padding()
        .containerBackground(for: .widget) { Color.black }
    }
}

struct DailyWordWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "InlyDailyWord", provider: DailyWidgetProvider(kind: .word)) { entry in
            DailyWidgetView(entry: entry)
        }
        .configurationDisplayName("Word of the Day")
        .description("Today’s word, chosen on this iPhone from an on-device catalog.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct DailyPersonWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "InlyDailyPerson", provider: DailyWidgetProvider(kind: .person)) { entry in
            DailyWidgetView(entry: entry)
        }
        .configurationDisplayName("Person of the Day")
        .description("Today’s person, chosen on this iPhone from an on-device catalog.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}
```

Reload at local midnight so everyone in the same time zone sees the same entry for that civil date. No network.

## 5. Resource loading

`DailyResource` already searches `WordOfTheDay.json` / `PersonOfTheDay.json` at the bundle root and under `Daily/`, `Resources/`, and `Daily/Resources/`. After a clean build, confirm the JSON is in the app bundle. If a build system flattens resources, the root-level lookup still works.

## 6. Standalone tests

From a scratch directory that contains the production sources, the test driver, and the JSON:

```
swiftc -parse-as-library \
  -DINLY_DAILY_TEST_MAIN \
  -o /tmp/InlyDailyTests \
  DailyModels.swift DailyStore.swift DailyValidation.swift DailyTestMain.swift \
  ../Hub/InlyLocalization.swift

/tmp/InlyDailyTests --words WordOfTheDay.json --people PersonOfTheDay.json
```

iOS typecheck of the UI (stubs on, app types off):

```
xcrun swiftc -typecheck -sdk iphonesimulator \
  -target arm64-apple-ios17.0-simulator \
  -DINLY_DAILY_STANDALONE \
  DailyModels.swift DailyStore.swift DailyValidation.swift \
  DailyStandaloneStubs.swift DailyViews.swift DailyShareCard.swift \
  ../Hub/InlyLocalization.swift
```

## Weekly Bloodbook check-in (17 Nov 2026)

The Daily catalogs stay daily. They are not a check-in and were not switched to weekly. On Monday only, `DailyFeedCards` shows one extra card, "This week's check-in" / Bloodbook, which posts `inlyOpenWeeklyCheckIn`. `WeeklyCheckInHost` on `HubRootView` opens the short sheet and, when it is time, the Live Activity. Mid-week the card is hidden. See `CHANGELOG-BIGPUSH/pub-weekly-bloodbook-checkin.md`.

