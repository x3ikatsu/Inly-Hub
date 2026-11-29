// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Phone-level erase. Seeds the real stores and runs InlyLocalWipe.erase. A no-op step leaves its store full.

import Foundation
import Security
import UserNotifications
import XCTest
@testable import InlyHub

nonisolated final class InlyPhoneEraseTests: XCTestCase {
    func testRealEraseEmptiesPhoneStores() async {
        await Self.seedAndErase()
    }

    @MainActor
    private static func seedAndErase() async {
        let defaults = UserDefaults.standard
        let keys = ["inly.seenOpen", "inly.pendingStartCalm", "inlyChatReaction"]
        for key in keys { defaults.set("probe", forKey: key) }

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
        XCTAssertEqual(SecItemAdd(add as CFDictionary, nil), errSecSuccess)

        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let file = docs.appendingPathComponent("inly-erase-probe.txt")
        try? FileManager.default.createDirectory(at: docs, withIntermediateDirectories: true)
        XCTAssertNoThrow(try Data("a journal line that should leave".utf8).write(to: file))
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))

        InlyOutboundLog.record(capability: "shazam", purpose: "Identifying this song", host: "shazam.apple.com", allowed: true)
        XCTAssertFalse(InlyOutboundLog.features().isEmpty)

        let center = UNUserNotificationCenter.current()
        let content = UNMutableNotificationContent()
        content.title = "Erase probe"
        content.body = "This notice should not stay."
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 3600, repeats: false)
        let request = UNNotificationRequest(identifier: "com.inly.hub.erase-probe", content: content, trigger: trigger)
        do { try await center.add(request) } catch {
            XCTFail("could not schedule the probe notice: \(error)")
        }

        _ = await InlyLocalWipe.erase(in: InlyStore.container.mainContext)

        for key in keys {
            XCTAssertNil(defaults.object(forKey: key), "\(key) is still stored")
        }
        var out: CFTypeRef?
        let status = SecItemCopyMatching(existing as CFDictionary, &out)
        XCTAssertEqual(status, errSecItemNotFound)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        XCTAssertTrue(InlyOutboundLog.features().isEmpty)
        let pending = await center.pendingNotificationRequests()
        XCTAssertFalse(pending.contains { $0.identifier == "com.inly.hub.erase-probe" })
        let delivered = await center.deliveredNotifications()
        XCTAssertFalse(delivered.contains { $0.request.identifier == "com.inly.hub.erase-probe" })
    }
}
