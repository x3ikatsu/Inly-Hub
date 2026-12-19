// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Unit tests for the remodeled unified LUV house flow (Feed v6 liquid glass parity).

import XCTest
@testable import InlyHub

nonisolated final class LuvHouseFlowTests: XCTestCase {

    // MARK: - Catalog Integrity

    @MainActor func testCatalogPreservesAllEightPlatesWithFullResolutionAndMetadata() {
        XCTAssertEqual(LuvLook.allCases.count, 8)
        XCTAssertEqual(LuvLookbook.pages.count, 8)
        XCTAssertEqual(Set(LuvLookbook.pages), Set(LuvLook.allCases))
        XCTAssertEqual(LuvLookbook.pages.prefix(2), [.campaignVoid, .campaignStairTrain])

        for look in LuvLook.allCases {
            XCTAssertFalse(look.asset.isEmpty, "Asset name must be non-empty for \(look)")
            XCTAssertEqual(max(look.pixelSize.width, look.pixelSize.height), 2048, "Long edge must be 2048 px for \(look)")
            XCTAssertGreaterThan(look.aspect, 0)
            XCTAssertFalse(look.editorialTitle.isEmpty)
            XCTAssertFalse(look.editorialNote.isEmpty)
            XCTAssertFalse(look.plateCode.isEmpty)
            XCTAssertTrue(look.shareSummary.contains(LuvLookbook.label))
        }
    }

    @MainActor func testCatalogCopyContainsZeroForbiddenCommerceWords() {
        for line in LuvLookbook.allCopy {
            let lower = line.lowercased()
            for word in LuvLookbook.forbiddenWords {
                XCTAssertFalse(lower.contains(word), "Forbidden word '\(word)' found in '\(line)'")
            }
        }
    }

    // MARK: - Chapter & Collection Filtering

    @MainActor func testChapterFilteringCoversAllCampaignGownsAndSaved() {
        let all = LuvHouseFlowPolicy.filteredLooks(chapter: .all, saved: [])
        XCTAssertEqual(all, LuvLookbook.pages)

        let campaign = LuvHouseFlowPolicy.filteredLooks(chapter: .campaign, saved: [])
        XCTAssertEqual(campaign.count, 4)
        XCTAssertTrue(campaign.allSatisfy { $0.chapter == .campaign })

        let gowns = LuvHouseFlowPolicy.filteredLooks(chapter: .gowns, saved: [])
        XCTAssertEqual(gowns.count, 4)
        XCTAssertTrue(gowns.allSatisfy { $0.chapter == .gowns })

        let emptySaved = LuvHouseFlowPolicy.filteredLooks(chapter: .saved, saved: [])
        XCTAssertTrue(emptySaved.isEmpty)

        let someSaved = LuvHouseFlowPolicy.filteredLooks(chapter: .saved, saved: [.gownSleeve, .campaignVoid])
        XCTAssertEqual(someSaved, [.campaignVoid, .gownSleeve], "Saved chapter preserves canonical Marketing order")
    }

    // MARK: - Real 0-Based Counts, Persistence & Pinning

    @MainActor func testRealZeroBasedCountsTogglePersistAndPinUnpin() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("luv-flow-tests-\(UUID().uuidString)", isDirectory: true)
        let storeURL = tempDir.appendingPathComponent("luv-house-state.json")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = LuvHouseStore(storageURL: storeURL)

        // All counts start at 0 (zero fake/mock counts).
        for look in LuvLook.allCases {
            XCTAssertEqual(store.likeCount(for: look), 0)
            XCTAssertEqual(store.saveCount(for: look), 0)
            XCTAssertEqual(store.noteCount(for: look), 0)
            XCTAssertFalse(store.isLiked(look))
            XCTAssertFalse(store.isSaved(look))
        }
        XCTAssertNil(store.pinnedLook)

        // Toggle like & save.
        store.toggleLike(.campaignStairTrain)
        XCTAssertEqual(store.likeCount(for: .campaignStairTrain), 1)
        XCTAssertTrue(store.isLiked(.campaignStairTrain))

        store.toggleSave(.campaignVoid)
        XCTAssertEqual(store.saveCount(for: .campaignVoid), 1)
        XCTAssertTrue(store.isSaved(.campaignVoid))

        // Add notes & ignore whitespace-only notes.
        XCTAssertNil(store.addNote("   \n  ", for: .campaignVoid))
        let note = try XCTUnwrap(store.addNote("Check crimson contrast on stone steps.", for: .campaignStairTrain))
        XCTAssertEqual(store.noteCount(for: .campaignStairTrain), 1)
        XCTAssertEqual(store.notes(for: .campaignStairTrain).first?.text, "Check crimson contrast on stone steps.")

        // Pin & switch pinned look.
        store.pin(.gownBackPanel)
        XCTAssertEqual(store.pinnedLook, .gownBackPanel)

        // Verify persistence across a fresh store instance.
        let reloaded = LuvHouseStore(storageURL: storeURL)
        XCTAssertTrue(reloaded.isLiked(.campaignStairTrain))
        XCTAssertEqual(reloaded.likeCount(for: .campaignStairTrain), 1)
        XCTAssertTrue(reloaded.isSaved(.campaignVoid))
        XCTAssertEqual(reloaded.noteCount(for: .campaignStairTrain), 1)
        XCTAssertEqual(reloaded.pinnedLook, .gownBackPanel)

        // Toggle off, delete note, unpin.
        reloaded.toggleLike(.campaignStairTrain)
        XCTAssertEqual(reloaded.likeCount(for: .campaignStairTrain), 0)
        reloaded.deleteNote(id: note.id, for: .campaignStairTrain)
        XCTAssertEqual(reloaded.noteCount(for: .campaignStairTrain), 0)
        reloaded.unpin()
        XCTAssertNil(reloaded.pinnedLook)
    }

    // MARK: - Responsive Action-Row Visibility & Inspector Detents

    @MainActor func testActionRowRevealFadesAndCollapsesBySheetAndDockScale() {
        // Sheet scale <= 0.25 collapses secondary actions completely; >= 0.55 shows full bar.
        XCTAssertEqual(LuvHouseFlowPolicy.actionReveal(sheetScale: 0.20), 0.0, accuracy: 0.001)
        XCTAssertEqual(LuvHouseFlowPolicy.actionReveal(sheetScale: 0.25), 0.0, accuracy: 0.001)
        let mid = LuvHouseFlowPolicy.actionReveal(sheetScale: 0.40)
        XCTAssertGreaterThan(mid, 0.0)
        XCTAssertLessThan(mid, 1.0)
        XCTAssertEqual(LuvHouseFlowPolicy.actionReveal(sheetScale: 0.56), 1.0, accuracy: 0.001)
        XCTAssertEqual(LuvHouseFlowPolicy.actionReveal(sheetScale: 0.92), 1.0, accuracy: 0.001)

        // Dock card height mirrors Feed v6 HubV6DockScale.actionReveal.
        XCTAssertEqual(LuvHouseFlowPolicy.dockActionReveal(cardHeight: 104), 0.0, accuracy: 0.001)
        XCTAssertEqual(LuvHouseFlowPolicy.dockActionReveal(cardHeight: 114), 0.5, accuracy: 0.001)
        XCTAssertEqual(LuvHouseFlowPolicy.dockActionReveal(cardHeight: 124), 1.0, accuracy: 0.001)

        // Inspector detents snap cleanly between half and full.
        XCTAssertEqual(LuvHouseFlowPolicy.nearestDetent(heightFraction: 0.50), .half)
        XCTAssertEqual(LuvHouseFlowPolicy.nearestDetent(heightFraction: 0.85), .full)
    }
}
