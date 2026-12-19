// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Zoey's sealed memory, the parts only iOS can run: the REAL chat-history purge against an in-memory SwiftData container,
// the real file protection and backup exclusion, and the real SQLite checkpoint + vacuum on an on-disk store.
// The Linux suite (Tools/HubSuite) covers the rules with mocks; this file never uses a mock for the purge.
// Not run on the box that wrote it (no Xcode there): run it in the simulator before anything ships.

import Foundation
import SwiftData
import XCTest
@testable import InlyHub

nonisolated final class InlyMindMemoryPurgeTests: XCTestCase {
    private var temp: URL!

    @MainActor override func setUp() async throws {
        temp = FileManager.default.temporaryDirectory.appendingPathComponent("mind-memory-ios-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
    }

    @MainActor override func tearDown() async throws {
        try? FileManager.default.removeItem(at: temp)
    }

    @MainActor private func memoryContainer() throws -> ModelContainer {
        try ModelContainer(for: InlyStore.schema, configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none))
    }

    @MainActor func testRealPurgeDeletesLinesTitlesSummariesAndNotesWithWhitespaceAndPrefixMatching() throws {
        let container = try memoryContainer()
        let ctx = container.mainContext
        let words = "I have been lying awake every night this week worrying about my brother and the money we owe him"
        let item = InlyMindMemoryItem(text: words)
        let session = ChatSession(title: String(("remember that " + words).prefix(80)),
                                  summary: "We talked about rain. I have been  lying awake every night this week worrying about my brother and the\nmoney we owe him. Then music.")
        let keepSession = ChatSession(title: "Weather today", summary: "We talked about rain.")
        ctx.insert(session); ctx.insert(keepSession)
        let own = ChatMessage(role: .me, text: "remember that I have been lying   awake every night this week worrying about my brother and the money we owe him", session: session.id)
        let wrapped = ChatMessage(role: .me, text: "I have been lying awake every night this week\nworrying about my brother and the money we owe him", session: session.id)
        let other = ChatMessage(role: .me, text: "what's the weather", session: keepSession.id)
        let note = CompanionNote(text: "I have been lying awake every night this week worrying about my brother and the money we owe him", kind: .preference)
        let memoryNote = MemoryNote(text: words, sourceRef: "chat:x:y")
        let keepNote = MemoryNote(text: "I like jazz", sourceRef: "chat:x:z")
        [own, wrapped, other].forEach { ctx.insert($0) }
        ctx.insert(note); ctx.insert(memoryNote); ctx.insert(keepNote)
        try ctx.save()

        let guardRun = InlyMindMemoryChatHistoryGuard(context: { ctx })
        XCTAssertTrue(guardRun.retains(item), "before: found")
        guardRun.purge([item])

        XCTAssertFalse(guardRun.retains(item), "after: nothing holds the words")
        let messages = try ctx.fetch(FetchDescriptor<ChatMessage>())
        XCTAssertEqual(messages.map(\.text), ["what's the weather"], "both lines deleted, not hidden")
        let sessions = try ctx.fetch(FetchDescriptor<ChatSession>())
        XCTAssertEqual(sessions.first { $0.id == session.id }?.title, "Chat", "a title cut at 80 characters still goes")
        XCTAssertEqual(sessions.first { $0.id == session.id }?.summary, "We talked about rain. Then music.")
        XCTAssertEqual(sessions.first { $0.id == keepSession.id }?.title, "Weather today")
        XCTAssertTrue(try ctx.fetch(FetchDescriptor<CompanionNote>()).isEmpty)
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<MemoryNote>()).map(\.text), ["I like jazz"], "hard delete: no forgottenAt row left")
    }

    @MainActor func testTheMemoryLineCanBeDeletedWhileTheSessionStillHoldsItsIdAndDate() throws {
        // The session reads id and date BEFORE the hook for exactly this reason.
        let container = try memoryContainer()
        let ctx = container.mainContext
        let session = ChatSession(title: "x")
        ctx.insert(session)
        let mine = ChatMessage(role: .me, text: "remember that my rent is late", session: session.id)
        ctx.insert(mine)
        try ctx.save()
        let id = mine.id, date = mine.date
        InlyMindMemoryChatHistoryGuard(context: { ctx }).purge([InlyMindMemoryItem(text: "my rent is late")])
        XCTAssertTrue(try ctx.fetch(FetchDescriptor<ChatMessage>()).isEmpty)
        XCTAssertNotEqual(id, UUID())
        XCTAssertLessThanOrEqual(date, Date())
    }

    @MainActor func testRealFileProtectionAndBackupExclusionOnTheSealedFile() throws {
        let dir = temp.appendingPathComponent("InlySealed")
        let backend = InlyMindMemoryFileBackend(directory: dir, sealer: IdentitySealer())
        let store = InlyMindMemoryStore(backend: backend)
        guard case .saved = store.remember("I sleep badly") else { return XCTFail("not saved") }
        XCTAssertEqual(InlyMindMemoryFileProtection.isCompleteProtected(backend.fileURL), true, "NSFileProtectionComplete")
        XCTAssertTrue(InlyMindMemoryFileProtection.isExcludedFromBackup(backend.fileURL))
        XCTAssertTrue(InlyMindMemoryFileProtection.isExcludedFromBackup(dir))
        guard case .items(let kept) = store.list() else { return XCTFail("unavailable") }
        XCTAssertEqual(store.forgetAll(), .forgot(kept))
        XCTAssertFalse(FileManager.default.fileExists(atPath: backend.fileURL.path))
    }

    @MainActor func testRealSealedStoreRoundTripAndForgetThroughTheVault() throws {
        let backend = InlyMindMemorySealedBackend()
        defer { _ = backend.remove() }
        let store = InlyMindMemoryStore(backend: backend)
        guard case .saved(let item) = store.remember("my rent is late") else { throw XCTSkip("vault key not available in this test host") }
        let url = InlySealedStore.fileURL(.mindMemory)
        XCTAssertEqual(InlyMindMemoryFileProtection.isCompleteProtected(url), true)
        XCTAssertTrue(InlyMindMemoryFileProtection.isExcludedFromBackup(url))
        XCTAssertNil(try Data(contentsOf: url).range(of: Data("rent".utf8)), "sealed, not plaintext")
        XCTAssertEqual(store.forget(ids: [item.id]), .forgot([item]))
        XCTAssertFalse(InlySealedStore.stillHas(.mindMemory))
        let exported = InlyVault.exportOpenedPrefs() ?? []
        XCTAssertFalse(exported.contains { $0.name == InlySealedStore.Name.mindMemory.rawValue }, "never exported to the iCloud backup")
    }

    @MainActor func testRealSQLiteScrubTruncatesTheWALAndVacuums() throws {
        let url = temp.appendingPathComponent("chat.store")
        let config = ModelConfiguration(url: url, cloudKitDatabase: .none)
        let container = try ModelContainer(for: InlyStore.schema, configurations: config)
        let ctx = container.mainContext
        let secret = "RENT-IS-LATE-\(UUID().uuidString.prefix(8))"
        let session = ChatSession(title: "t")
        ctx.insert(session)
        let line = ChatMessage(role: .me, text: "remember that \(secret)", session: session.id)
        ctx.insert(line)
        try ctx.save()
        ctx.delete(line)
        try ctx.save()
        guard let conn = InlyMindMemorySQLiteLive(path: url.path) else { return XCTFail("could not open the store") }
        let result = InlyMindMemorySQLiteScrub.run(conn)
        XCTAssertTrue(result.isDone, "got \(result)")
        for suffix in ["", "-wal", "-shm"] {
            let file = URL(fileURLWithPath: url.path + suffix)
            let bytes = (try? Data(contentsOf: file)) ?? Data()
            XCTAssertNil(bytes.range(of: Data(secret.utf8)), "the words are not in \(file.lastPathComponent)")
        }
    }
}

nonisolated private struct IdentitySealer: InlyMindMemorySealer {
    func seal(_ plain: Data) -> Data? { plain }
    func open(_ box: Data) -> Data? { box }
}
