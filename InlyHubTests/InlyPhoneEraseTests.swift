// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Phone-level erase. Simulator only. Seeds the real stores and runs InlyLocalWipe.erase without calling iCloud.
// A no-op step leaves its store full.

import Foundation
import Security
import SwiftData
import UserNotifications
import XCTest
#if targetEnvironment(simulator)
import UIKit
#endif
@testable import InlyHub

#if targetEnvironment(simulator)
nonisolated final class InlyPhoneEraseTests: XCTestCase {
    override func setUp() async throws {
        try XCTSkipUnless(Self.onSimulator, "Inly erase tests run only in the simulator.")
    }

    private static var onSimulator: Bool {
        ProcessInfo.processInfo.environment["SIMULATOR_UDID"] != nil
    }

    func testRealEraseEmptiesPhoneStores() async throws {
        try XCTSkipUnless(Self.onSimulator, "Inly erase tests run only in the simulator.")
        try await Self.seedAndErase()
    }

    @MainActor
    private static func seedAndErase() async throws {
        let context = InlyStore.container.mainContext
        let defaults = UserDefaults.standard
        let keys = [
            InlySettingsKey.seenOpen.rawValue,
            InlySettingsKey.pendingStartCalm.rawValue,
            InlySettingsKey.chatReaction.rawValue,
            InlySettingsKey.agePassed.rawValue,
        ]
        for key in keys { defaults.set("probe", forKey: key) }
        defaults.set(true, forKey: InlySettingsKey.ageStopped.rawValue)

        let account = "inly.erase.probe"
        let service = InlyVault.service
        let secret = Data("probe-secret".utf8)
        let existing: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(existing as CFDictionary)
        var add = existing
        add[kSecValueData as String] = secret
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let added = SecItemAdd(add as CFDictionary, nil)
        // An unsigned simulator build has no keychain entitlement, so the seed
        // cannot land. The erase must report that instead of claiming success.
        let keychainUsable = added == errSecSuccess
        if !keychainUsable {
            XCTAssertEqual(added, errSecMissingEntitlement)
        }

        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let file = docs.appendingPathComponent("inly-erase-probe.txt")
        try FileManager.default.createDirectory(at: docs, withIntermediateDirectories: true)
        try Data("a journal line that should leave".utf8).write(to: file)
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))

        let importedDir = InlyHubFileTools.filesDirectory()
        try FileManager.default.createDirectory(at: importedDir, withIntermediateDirectories: true)
        let imported = importedDir.appendingPathComponent("inly-erase-import.txt")
        try Data("imported page".utf8).write(to: imported)
        XCTAssertTrue(FileManager.default.fileExists(atPath: imported.path))

        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 32, height: 32))
        let image = renderer.image { ctx in
            UIColor.black.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 32, height: 32))
        }
        XCTAssertNotNil(IntroMemory.savePhoto(image))
        XCTAssertTrue(IntroMemory.hasPhoto)

        let journalText = "Can this stay between us?"
        AccessLog.record(.journal, detail: journalText, in: context)
        let chat = ChatSession(title: "probe chat")
        context.insert(chat)
        context.insert(ChatMessage(role: .me, text: "hello from the probe", session: chat.id))
        context.insert(JournalEntry(text: "a probe page", source: .manual))
        try context.save()
        XCTAssertFalse(AccessLog.all(in: context).filter { $0.detail.contains(journalText) }.isEmpty)

        InlyOutboundLog.record(capability: "shazam", purpose: "Identifying this song", host: "shazam.apple.com", allowed: true)
        XCTAssertFalse(InlyOutboundLog.features().isEmpty)

        let center = UNUserNotificationCenter.current()
        let content = UNMutableNotificationContent()
        content.title = "Erase probe"
        content.body = "This notice should not stay."
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 3600, repeats: false)
        let request = UNNotificationRequest(identifier: "com.inly.hub.erase-probe", content: content, trigger: trigger)
        var noticeScheduled = false
        do {
            try await center.add(request)
            noticeScheduled = true
        } catch {
            // A fresh simulator can refuse the request. The rest of the erase is still checked.
        }

        let outcome = await InlyLocalWipe.erase(in: context, options: InlyEraseOptions(includeICloud: false))
        if keychainUsable {
            XCTAssertTrue(outcome.failures.isEmpty, "local erase failed: \(outcome.failures.map(\.store))")
        } else {
            let reported = Set(outcome.failures.map(\.store))
            XCTAssertEqual(reported, [InlyDataErase.Store.nameAndBio.rawValue, InlyDataErase.Store.keychain.rawValue])
        }
        XCTAssertEqual(outcome.skipped, [.iCloud])

        for key in keys {
            XCTAssertNil(defaults.object(forKey: key), "\(key) is still stored")
        }
        XCTAssertTrue(defaults.bool(forKey: InlySettingsKey.ageStopped.rawValue))
        if keychainUsable {
            var out: CFTypeRef?
            let status = SecItemCopyMatching(existing as CFDictionary, &out)
            XCTAssertEqual(status, errSecItemNotFound)
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: imported.path))
        XCTAssertFalse(IntroMemory.hasPhoto)
        XCTAssertTrue(InlyOutboundLog.features().isEmpty)
        XCTAssertTrue(AccessLog.all(in: context).filter { $0.detail.contains(journalText) }.isEmpty)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<AccessLogEntry>()), 0)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<ChatMessage>()), 0)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<ChatSession>()), 0)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<JournalEntry>()), 0)
        if noticeScheduled {
            let pending = await center.pendingNotificationRequests()
            XCTAssertFalse(pending.contains { $0.identifier == "com.inly.hub.erase-probe" })
            let delivered = await center.deliveredNotifications()
            XCTAssertFalse(delivered.contains { $0.request.identifier == "com.inly.hub.erase-probe" })
        }
    }
}
#else
nonisolated final class InlyPhoneEraseTests: XCTestCase {
    override func setUp() async throws {
        throw XCTSkip("Inly erase tests run only in the simulator.")
    }

    func testRealEraseEmptiesPhoneStores() throws {
        throw XCTSkip("Inly erase tests run only in the simulator.")
    }
}
#endif
