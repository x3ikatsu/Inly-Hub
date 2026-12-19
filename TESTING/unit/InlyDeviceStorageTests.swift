import Foundation
import Testing
@testable import InlyStorageCore

struct Fixture {
    let container: URL
    let roots: InlyStorageContainerRoots
    let nowDate = Date(timeIntervalSince1970: 1_800_000_000)

    init() throws {
        container = FileManager.default.temporaryDirectory
            .appendingPathComponent("inly-storage-tests-\(UUID().uuidString)", isDirectory: true)
        roots = .standard(container: container)
        for d in [roots.documents, roots.caches, roots.applicationSupport, roots.temporary] {
            try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        }
    }

    func tearDown() { try? FileManager.default.removeItem(at: container) }

    @discardableResult
    func write(_ rel: String, bytes: Int, ageDays: Double) throws -> URL {
        let url = container.appendingPathComponent(rel)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: 0x5A, count: bytes).write(to: url)
        try FileManager.default.setAttributes([.modificationDate: nowDate.addingTimeInterval(-ageDays * 86_400)], ofItemAtPath: url.path)
        return url
    }

    func exists(_ rel: String) -> Bool { FileManager.default.fileExists(atPath: container.appendingPathComponent(rel).path) }
    func size(_ rel: String) -> Int64 {
        let u = container.appendingPathComponent(rel)
        let v = try? u.resourceValues(forKeys: [.totalFileAllocatedSizeKey, .fileSizeKey])
        return Int64(v?.totalFileAllocatedSize ?? v?.fileSize ?? 0)
    }

    func manager(free: Int64? = 5_000_000_000) -> InlyDeviceStorageManager {
        let t = nowDate
        return InlyDeviceStorageManager(roots: roots, freeSpaceReader: { _ in free }, now: { t })
    }

    func populate() throws {
        try write("Library/Caches/Feed/clip-a.mov", bytes: 40_000, ageDays: 30)
        try write("Library/Caches/Feed/thumb-b.jpg", bytes: 8_000, ageDays: 10)
        try write("Library/Caches/Feed/fresh-c.mp4", bytes: 12_000, ageDays: 1)
        try write("Library/Caches/FileSliceCache/f_abc.json", bytes: 3_000, ageDays: 20)
        try write("tmp/inly-raw-123.mov", bytes: 25_000, ageDays: 9)
        try write("tmp/InlyScratch/stage.bin", bytes: 5_000, ageDays: 8)
        try write("tmp/recent.tmp", bytes: 2_000, ageDays: 0.5)
        try write("Library/Caches/perf-home.log", bytes: 4_000, ageDays: 15)
        try write("Documents/bloodbook-debug.txt", bytes: 1_500, ageDays: 40)
        try write("Library/Logs/DiagnosticReports/crash-1.ips", bytes: 6_000, ageDays: 12)
        try write("Documents/launch-time.txt", bytes: 900, ageDays: 20)
        try write("Documents/Inly-history.pdf", bytes: 7_000, ageDays: 11)
        try write("Library/Caches/Exports/bundle.zip", bytes: 9_000, ageDays: 14)
        try write("Library/Application Support/InlyCaptures/cap-1.sealed", bytes: 50_000, ageDays: 60)
        try write("Library/Application Support/InlyCaptures/old-thumb.jpg", bytes: 3_000, ageDays: 60)
        try write("Library/Application Support/mindMemory.sealed", bytes: 20_000, ageDays: 60)
        try write("Library/Application Support/InlyMindMemory/notes.json", bytes: 2_000, ageDays: 60)
        try write("Library/Application Support/BBSI/bbsi-stay.plist", bytes: 1_000, ageDays: 60)
        try write("Library/Application Support/InlySealed/prefs.sealed", bytes: 1_000, ageDays: 60)
        try write("Documents/my-notes.txt", bytes: 1_200, ageDays: 60)
        try write("Library/Caches/Feed/my-vault-backup.mov", bytes: 4_000, ageDays: 60)
    }
}

func scanCat(_ s: InlyStorageScan, _ c: InlyStorageCategory) -> InlyStorageCategoryScan {
    s.categories.first { $0.category == c }!
}

@Test func scanCategorizesRealFilesWithExactBytesAndExcludesProtected() throws {
    let f = try Fixture(); defer { f.tearDown() }
    try f.populate()
    let scan = f.manager().scan(preferences: .default)

    let feed = scanCat(scan, .feedMediaCache)
    #expect(Set(feed.allItems.map(\.relativePath)) == [
        "Library/Caches/Feed/clip-a.mov", "Library/Caches/Feed/thumb-b.jpg",
        "Library/Caches/Feed/fresh-c.mp4", "Library/Caches/FileSliceCache/f_abc.json"])
    let feedExpected = f.size("Library/Caches/Feed/clip-a.mov") + f.size("Library/Caches/Feed/thumb-b.jpg")
        + f.size("Library/Caches/Feed/fresh-c.mp4") + f.size("Library/Caches/FileSliceCache/f_abc.json")
    #expect(feed.allBytes == feedExpected)
    #expect(feed.allBytes >= 63_000)

    let tmp = scanCat(scan, .temporaryFiles)
    #expect(Set(tmp.allItems.map(\.relativePath)) == ["tmp/inly-raw-123.mov", "tmp/InlyScratch/stage.bin", "tmp/recent.tmp"])
    #expect(tmp.allBytes == f.size("tmp/inly-raw-123.mov") + f.size("tmp/InlyScratch/stage.bin") + f.size("tmp/recent.tmp"))

    let logs = scanCat(scan, .oldLogsAndDiagnostics)
    #expect(Set(logs.allItems.map(\.relativePath)) == ["Library/Caches/perf-home.log", "Library/Logs/DiagnosticReports/crash-1.ips"])
    #expect(logs.allBytes == f.size("Library/Caches/perf-home.log") + f.size("Library/Logs/DiagnosticReports/crash-1.ips"))

    let exports = scanCat(scan, .offlineExports)
    #expect(Set(exports.allItems.map(\.relativePath)) == ["Documents/Inly-history.pdf", "Library/Caches/Exports/bundle.zip"])
    #expect(exports.allBytes == f.size("Documents/Inly-history.pdf") + f.size("Library/Caches/Exports/bundle.zip"))

    let allListed = Set(scan.categories.flatMap { $0.allItems.map(\.relativePath) })
    for p in ["Library/Application Support/InlyCaptures/cap-1.sealed", "Library/Application Support/InlyCaptures/old-thumb.jpg",
              "Library/Application Support/mindMemory.sealed", "Library/Application Support/InlyMindMemory/notes.json",
              "Library/Application Support/BBSI/bbsi-stay.plist", "Library/Application Support/InlySealed/prefs.sealed",
              "Documents/my-notes.txt", "Documents/bloodbook-debug.txt", "Documents/launch-time.txt",
              "Library/Caches/Feed/my-vault-backup.mov"] {
        #expect(!allListed.contains(p), "protected file listed: \(p)")
    }
    #expect(scan.freeSpaceBytes == 5_000_000_000)
    #expect(scan.protectedBytes >= 50_000 + 20_000 + 3_000)
    #expect(scan.protectedAreas.contains { $0.relativePath == "Library/Application Support/InlyCaptures" })

    #expect(!feed.eligibleItems.map(\.relativePath).contains("Library/Caches/Feed/fresh-c.mp4"))
    #expect(!tmp.eligibleItems.map(\.relativePath).contains("tmp/recent.tmp"))
}

@Test func preferencesFilterPlanAndPersistAcrossReloads() throws {
    let f = try Fixture(); defer { f.tearDown() }
    try f.populate()
    let m = f.manager()

    var prefs = InlyStorageCleanupPreferences.default
    prefs.enabledCategories.remove(.temporaryFiles)
    var plan = m.buildCleanupPlan(preferences: prefs)
    #expect(!plan.categories.contains { $0.category == .temporaryFiles })
    #expect(plan.categories.contains { $0.category == .feedMediaCache })

    prefs = .default; prefs.retentionDays = 0
    plan = m.buildCleanupPlan(preferences: prefs)
    let tmp0 = plan.categories.first { $0.category == .temporaryFiles }!
    #expect(tmp0.items.contains { $0.relativePath == "tmp/recent.tmp" })
    prefs.retentionDays = 25
    plan = m.buildCleanupPlan(preferences: prefs)
    let feed25 = plan.categories.first { $0.category == .feedMediaCache }!
    #expect(Set(feed25.items.map(\.relativePath)) == ["Library/Caches/Feed/clip-a.mov"])

    prefs = .default
    prefs.customProtectedPaths = ["Library/Caches/Feed"]
    plan = m.buildCleanupPlan(preferences: prefs)
    let feedCustom = plan.categories.first { $0.category == .feedMediaCache }
    #expect(feedCustom?.items.map(\.relativePath) == ["Library/Caches/FileSliceCache/f_abc.json"])
    #expect(plan.protectedAreas.contains { $0.relativePath == "Library/Caches/Feed" })
    prefs.customProtectedPaths = ["../../etc", "/abs/path", "tmp/InlyScratch"]
    #expect(prefs.normalized().customProtectedPaths == ["tmp/InlyScratch"])

    try f.write("Library/Caches/Feed/big-old.mov", bytes: 40_000_000, ageDays: 2)
    try f.write("Library/Caches/Feed/big-new.mov", bytes: 40_000_000, ageDays: 0.1)
    // Cap just under (big-old + big-new + fresh), so only the oldest fresh file (big-old) must go.
    let freshKept = f.size("Library/Caches/Feed/big-old.mov") + f.size("Library/Caches/Feed/big-new.mov") + f.size("Library/Caches/Feed/fresh-c.mp4")
    prefs = .default; prefs.maxCacheCapMB = Int((freshKept - 1) / 1_000_000)
    plan = m.buildCleanupPlan(preferences: prefs)
    let feedCap = plan.categories.first { $0.category == .feedMediaCache }!
    let capPaths = Set(feedCap.items.map(\.relativePath))
    #expect(capPaths.contains("Library/Caches/Feed/big-old.mov"))
    #expect(!capPaths.contains("Library/Caches/Feed/big-new.mov"))
    #expect(!capPaths.contains("Library/Caches/Feed/fresh-c.mp4"))
    // Cap below big-new alone: both fresh big files go, oldest first.
    prefs.maxCacheCapMB = Int((f.size("Library/Caches/Feed/big-new.mov") - 1) / 1_000_000)
    plan = m.buildCleanupPlan(preferences: prefs)
    let capPaths2 = Set(plan.categories.first { $0.category == .feedMediaCache }!.items.map(\.relativePath))
    #expect(capPaths2.contains("Library/Caches/Feed/big-old.mov") && capPaths2.contains("Library/Caches/Feed/big-new.mov"))

    let store = InlyStoragePreferencesStore(roots: f.roots)
    #expect(store.load() == .default)
    var saved = InlyStorageCleanupPreferences(
        enabledCategories: [.feedMediaCache, .offlineExports],
        freeSpaceFloorGB: 4.5, maxCacheCapMB: 256, retentionDays: 14,
        customProtectedPaths: ["Library/Caches/Keep/"], autoCleanMode: .autoSafeCachesOnly)
    try store.save(saved)
    saved.customProtectedPaths = ["Library/Caches/Keep"]
    #expect(InlyStoragePreferencesStore(roots: f.roots).load() == saved)
    #expect(store.fileURL.path.hasSuffix("Library/Application Support/InlyStorage/cleanup-preferences.json"))
    var wild = InlyStorageCleanupPreferences.default
    wild.freeSpaceFloorGB = 50; wild.retentionDays = 400; wild.maxCacheCapMB = 1
    let n = wild.normalized()
    #expect(n.freeSpaceFloorGB == 10.0 && n.retentionDays == 90 && n.maxCacheCapMB == 64)

    let planFloor = m.buildCleanupPlan(preferences: saved)
    #expect(planFloor.freeSpaceFloorBytes == 4_500_000_000)

    let low = f.manager(free: 1_000_000_000)
    #expect(low.autoSafeCachesPlanIfNeeded(preferences: .default) == nil)
    var auto = InlyStorageCleanupPreferences.default; auto.autoCleanMode = .autoSafeCachesOnly; auto.retentionDays = 0
    let autoPlan = try #require(low.autoSafeCachesPlanIfNeeded(preferences: auto))
    #expect(Set(autoPlan.categories.map(\.category)).isSubset(of: [.feedMediaCache, .temporaryFiles]))
    #expect(f.manager(free: 9_000_000_000).autoSafeCachesPlanIfNeeded(preferences: auto) == nil)
}

@Test func executeDeletesOnlyApprovedCategoriesAndReportsExactBytes() throws {
    let f = try Fixture(); defer { f.tearDown() }
    try f.populate()
    let m = f.manager()
    var prefs = InlyStorageCleanupPreferences.default
    prefs.retentionDays = 0
    let plan = m.buildCleanupPlan(preferences: prefs)
    let tmpGroup = plan.categories.first { $0.category == .temporaryFiles }!
    let tmpBytes = tmpGroup.bytes
    #expect(tmpGroup.fileCount == 3)

    let result = m.executeApprovedPlan(plan, approvedCategories: [.temporaryFiles], preferences: prefs)
    #expect(result.deletedCount == 3)
    #expect(result.bytesFreed == tmpBytes)
    #expect(result.skippedCount == plan.totalFileCount - 3)
    #expect(result.blockedProtectedCount == 0)
    for p in ["tmp/inly-raw-123.mov", "tmp/InlyScratch/stage.bin", "tmp/recent.tmp"] { #expect(!f.exists(p)) }
    for p in ["Library/Caches/Feed/clip-a.mov", "Library/Caches/perf-home.log", "Documents/Inly-history.pdf",
              "Library/Application Support/InlyCaptures/cap-1.sealed", "Documents/my-notes.txt"] {
        #expect(f.exists(p), "unapproved file deleted: \(p)")
    }

    let plan2 = m.buildCleanupPlan(preferences: prefs)
    let expected = plan2.totalReclaimableBytes
    let r2 = m.executeApprovedPlan(plan2, approvedCategories: Set(InlyStorageCategory.allCases), preferences: prefs)
    #expect(r2.bytesFreed == expected)
    #expect(r2.deletedCount == plan2.totalFileCount)
    for p in ["Library/Application Support/InlyCaptures/cap-1.sealed", "Library/Application Support/mindMemory.sealed",
              "Library/Application Support/BBSI/bbsi-stay.plist", "Documents/my-notes.txt",
              "Library/Caches/Feed/my-vault-backup.mov", "Documents/bloodbook-debug.txt"] {
        #expect(f.exists(p), "protected file deleted: \(p)")
    }
}

@Test func executeHardBlocksProtectedPathsEvenIfPassedDirectly() throws {
    let f = try Fixture(); defer { f.tearDown() }
    try f.populate()
    let outside = FileManager.default.temporaryDirectory.appendingPathComponent("inly-outside-\(UUID().uuidString).mov")
    try Data(repeating: 1, count: 100).write(to: outside)
    defer { try? FileManager.default.removeItem(at: outside) }
    try FileManager.default.createSymbolicLink(at: f.container.appendingPathComponent("tmp/link.mov"), withDestinationURL: outside)
    let m = f.manager()

    let protectedRels = [
        "Library/Application Support/InlyCaptures/cap-1.sealed",
        "Library/Application Support/mindMemory.sealed",
        "Library/Application Support/BBSI/bbsi-stay.plist",
        "Documents/my-notes.txt",
        "Library/Caches/Feed/my-vault-backup.mov",
        "tmp/link.mov",
    ]
    var items = protectedRels.map { rel -> InlyStorageItem in
        let u = f.container.appendingPathComponent(rel)
        let mod = (try? u.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
        return InlyStorageItem(url: u, relativePath: rel, bytes: 1, modified: mod, category: .temporaryFiles)
    }
    items.append(InlyStorageItem(url: outside, relativePath: "outside", bytes: 100, modified: Date(), category: .temporaryFiles))
    let tampered = InlyStorageCleanupPlan(id: UUID(), createdAt: Date(),
        categories: [InlyStorageCleanupPlanCategory(category: .temporaryFiles, items: items)],
        freeSpaceBeforeBytes: nil, freeSpaceFloorBytes: 0, protectedAreas: [], isAutoSafeCaches: false)
    let r = m.executeApprovedPlan(tampered, approvedCategories: [.temporaryFiles], preferences: .default)
    #expect(r.deletedCount == 0)
    #expect(r.bytesFreed == 0)
    #expect(r.blockedProtectedCount == items.count)
    for p in protectedRels { #expect(f.exists(p)) }
    #expect(FileManager.default.fileExists(atPath: outside.path))

    for p in protectedRels.dropLast() {
        #expect(throws: InlyStorageError.self) {
            try m.deleteFile(at: f.container.appendingPathComponent(p), preferences: .default)
        }
        #expect(f.exists(p))
    }
    #expect(throws: InlyStorageError.outsideContainer(outside.path)) {
        try m.deleteFile(at: outside, preferences: .default)
    }

    var prefs = InlyStorageCleanupPreferences.default; prefs.retentionDays = 0
    let plan = m.buildCleanupPlan(preferences: prefs, categories: [.feedMediaCache])
    prefs.customProtectedPaths = ["Library/Caches/Feed/clip-a.mov"]
    let r2 = m.executeApprovedPlan(plan, approvedCategories: [.feedMediaCache], preferences: prefs)
    #expect(r2.blockedProtectedCount == 1)
    #expect(f.exists("Library/Caches/Feed/clip-a.mov"))
}

@Test func changedFilesSinceReviewAreSkipped() throws {
    let f = try Fixture(); defer { f.tearDown() }
    try f.populate()
    let m = f.manager()
    var prefs = InlyStorageCleanupPreferences.default; prefs.retentionDays = 0
    let plan = m.buildCleanupPlan(preferences: prefs, categories: [.temporaryFiles])
    try Data(repeating: 7, count: 99_999).write(to: f.container.appendingPathComponent("tmp/recent.tmp"))
    let r = m.executeApprovedPlan(plan, approvedCategories: [.temporaryFiles], preferences: prefs)
    #expect(r.skippedCount == 1)
    #expect(r.deletedCount == 2)
    #expect(f.exists("tmp/recent.tmp"))
}
