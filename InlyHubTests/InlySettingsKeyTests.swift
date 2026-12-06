// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// One settings-key list: no duplicate stored strings, and delete-all can walk every key.

import Foundation
import XCTest
@testable import InlyHub

nonisolated final class InlySettingsKeyTests: XCTestCase {
    func testNoDuplicateValues() {
        let values = InlySettingsKey.allCases.map(\.rawValue)
        let dupes = Dictionary(grouping: values, by: { $0 }).filter { $0.value.count > 1 }.map(\.key).sorted()
        XCTAssertEqual(dupes, [], "duplicate UserDefaults values: \(dupes)")
        XCTAssertEqual(Set(values).count, values.count)
        XCTAssertEqual(values.count, InlySettingsKey.allCases.count)
    }

    func testDeleteAllCanEnumerateEveryKey() {
        let enumerated = InlySettingsKey.deleteAllKeys
        let cleared = InlySettingsKey.allCases
            .filter { !InlySettingsKey.preservedOnDelete.contains($0) }
            .map(\.rawValue)
        XCTAssertEqual(enumerated, cleared)
        XCTAssertEqual(Set(enumerated), Set(cleared))
        XCTAssertTrue(enumerated.contains(InlySettingsKey.agePassed.rawValue))
        XCTAssertFalse(enumerated.contains(InlySettingsKey.ageStopped.rawValue))
        for key in InlySettingsKey.allCases where key != .ageStopped {
            XCTAssertTrue(enumerated.contains(key.rawValue), key.rawValue)
        }
        // Keys clearLocalPreferences still names by hand. They have to be in the list it can walk.
        let namedByClearLocalPreferences = [
            "inlyLearningPaused",
            "inlyCurrentSession",
            "inlyLearnedThrough",
            "inly-bb-rsi",
            "inly-bb-seasons",
            "inly-bb-kinds",
            "inly-hand-bb",
            "inly.recentPoems",
        ]
        for key in namedByClearLocalPreferences {
            XCTAssertTrue(enumerated.contains(key), key)
        }
    }

    func testDeleteAllEnumerationClearsEveryStoredKey() {
        let suite = "inly.settings.keys.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)
        XCTAssertNotNil(defaults)
        guard let defaults else { return }
        defer { defaults.removePersistentDomain(forName: suite) }
        for key in InlySettingsKey.allCases {
            defaults.set("kept", forKey: key.rawValue)
        }
        for stored in InlySettingsKey.deleteAllKeys {
            defaults.removeObject(forKey: stored)
        }
        for key in InlySettingsKey.allCases where key != .ageStopped {
            XCTAssertNil(defaults.object(forKey: key.rawValue), key.rawValue)
        }
        XCTAssertNil(defaults.object(forKey: InlySettingsKey.agePassed.rawValue))
        XCTAssertEqual(defaults.string(forKey: InlySettingsKey.ageStopped.rawValue), "kept")
    }

    func testDeleteAllClearsAgePassedAndKeepsAgeStopped() {
        XCTAssertTrue(InlyDataErase.flagKeys.contains(InlySettingsKey.agePassed.rawValue))
        XCTAssertFalse(InlyDataErase.flagKeys.contains(InlySettingsKey.ageStopped.rawValue))
        XCTAssertTrue(InlySettingsKey.deleteAllKeys.contains(InlySettingsKey.agePassed.rawValue))
        XCTAssertFalse(InlySettingsKey.deleteAllKeys.contains(InlySettingsKey.ageStopped.rawValue))

        var phone = InlyDataErase.seeded()
        XCTAssertEqual(phone.flags[InlySettingsKey.agePassed.rawValue], "1")
        XCTAssertEqual(phone.flags[InlySettingsKey.ageStopped.rawValue], "1")
        let failures = InlyDataErase.eraseAll(&phone)
        XCTAssertTrue(failures.isEmpty)
        XCTAssertNil(phone.flags[InlySettingsKey.agePassed.rawValue])
        XCTAssertEqual(phone.flags[InlySettingsKey.ageStopped.rawValue], "1")
        XCTAssertTrue(InlyDataErase.isEmpty(phone, .flags))
    }

    func testStoredStringsStayByteIdentical() {
        XCTAssertEqual(InlySettingsKey.profileName.rawValue, "inly.profileName")
        XCTAssertEqual(InlySettingsKey.profileBio.rawValue, "inly.profileBio")
        XCTAssertEqual(InlySettingsKey.openRoute.rawValue, "inlyOpen")
        XCTAssertEqual(InlySettingsKey.seenOpen.rawValue, "inly.seenOpen")
        XCTAssertEqual(InlySettingsKey.seenInlySI.rawValue, "inly.seenInlySI")
        XCTAssertEqual(InlySettingsKey.workFocusActive.rawValue, "inly.workFocus.active")
        XCTAssertEqual(InlySettingsKey.bbsiReduceFlashing.rawValue, "bbsi.reduceFlashing")
        XCTAssertEqual(InlySettingsKey.networkLedgerReset.rawValue, "inlyNetworkLedgerReset")
        XCTAssertEqual(InlySettingsKey.accessHealth.rawValue, "inly.access.health")
        XCTAssertEqual(InlySettingsKey.accessPhotos.rawValue, "inly.access.photos")
        XCTAssertEqual(InlySettingsKey.accessCamera.rawValue, "inly.access.camera")
        XCTAssertEqual(InlySettingsKey.accessMicrophone.rawValue, "inly.access.microphone")
        XCTAssertEqual(InlySettingsKey.accessJournal.rawValue, "inly.access.journal")
        XCTAssertEqual(InlySettingsKey.accessPhotosDefaultAskV1.rawValue, "inly.access.photosDefaultAsk.v1")
        XCTAssertEqual(InlySettingsKey.agePassed.rawValue, "inly.agePassed")
        XCTAssertEqual(InlySettingsKey.ageStopped.rawValue, "inly.ageStopped")
        XCTAssertEqual(InlySettingsKey.pendingStartCalm.rawValue, "inly.pendingStartCalm")
        XCTAssertEqual(InlyOnboardingMemory.seenKey, InlySettingsKey.seenOpen.rawValue)
        XCTAssertEqual(InlyOnboardingMemory.legacyNameKey, InlySettingsKey.profileName.rawValue)
        XCTAssertEqual(InlyAgeGate.passKey, InlySettingsKey.agePassed.rawValue)
        XCTAssertEqual(InlyAgeGate.stoppedKey, InlySettingsKey.ageStopped.rawValue)
        XCTAssertEqual(InlySIIntroMemory.seenKey, InlySettingsKey.seenInlySI.rawValue)
    }
}
