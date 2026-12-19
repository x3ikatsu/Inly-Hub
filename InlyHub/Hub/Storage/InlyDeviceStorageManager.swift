// Inly Hub — customizable on-device Storage Manager (core).
// Ry, Dec 18 2026 8:13 AM ET: free up space the way the Mac scan did — categorized groups with exact live
// sizes, protected items untouched by default, customizable, and the exact list + sizes shown for approval
// before anything is deleted. Real numbers only.
import Foundation

// MARK: - Categories

public nonisolated enum InlyStorageCategory: String, Codable, CaseIterable, Sendable, Hashable {
    case feedMediaCache
    case temporaryFiles
    case oldLogsAndDiagnostics
    case offlineExports

    public var title: String {
        switch self {
        case .feedMediaCache: return "Feed media cache"
        case .temporaryFiles: return "Temporary files"
        case .oldLogsAndDiagnostics: return "Old logs & diagnostics"
        case .offlineExports: return "Old exports"
        }
    }

    public var detail: String {
        switch self {
        case .feedMediaCache: return "Downloaded Feed videos, images, thumbnails and file-tool caches"
        case .temporaryFiles: return "Scratch and staging files the app recreates when needed"
        case .oldLogsAndDiagnostics: return "Old performance logs, traces and crash reports"
        case .offlineExports: return "Exported copies you already shared (PDF, image)"
        }
    }
}

// MARK: - Container roots (paths relative to the app container)

public nonisolated struct InlyStorageContainerRoots: Sendable, Equatable {
    public var container: URL
    public var documents: URL
    public var library: URL
    public var caches: URL
    public var applicationSupport: URL
    public var temporary: URL

    public init(container: URL, documents: URL, library: URL, caches: URL, applicationSupport: URL, temporary: URL) {
        self.container = container.standardizedFileURL
        self.documents = documents.standardizedFileURL
        self.library = library.standardizedFileURL
        self.caches = caches.standardizedFileURL
        self.applicationSupport = applicationSupport.standardizedFileURL
        self.temporary = temporary.standardizedFileURL
    }

    /// Standard sandbox layout: <container>/{Documents,Library/{Caches,Application Support},tmp}.
    public static func standard(container: URL) -> InlyStorageContainerRoots {
        let c = container.standardizedFileURL
        let lib = c.appendingPathComponent("Library", isDirectory: true)
        return InlyStorageContainerRoots(
            container: c,
            documents: c.appendingPathComponent("Documents", isDirectory: true),
            library: lib,
            caches: lib.appendingPathComponent("Caches", isDirectory: true),
            applicationSupport: lib.appendingPathComponent("Application Support", isDirectory: true),
            temporary: c.appendingPathComponent("tmp", isDirectory: true)
        )
    }

    /// Live roots of the running app's sandbox (the app bundle lives elsewhere and is never scanned).
    public static func live() -> InlyStorageContainerRoots {
        let fm = FileManager.default
        let docs = fm.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Documents", isDirectory: true)
        let lib = fm.urls(for: .libraryDirectory, in: .userDomainMask).first ?? docs.deletingLastPathComponent().appendingPathComponent("Library")
        let caches = fm.urls(for: .cachesDirectory, in: .userDomainMask).first ?? lib.appendingPathComponent("Caches")
        let support = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? lib.appendingPathComponent("Application Support")
        return InlyStorageContainerRoots(
            container: docs.deletingLastPathComponent(),
            documents: docs,
            library: lib,
            caches: caches,
            applicationSupport: support,
            temporary: URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        )
    }
}

// MARK: - Preferences

public nonisolated enum InlyStorageAutoCleanMode: String, Codable, CaseIterable, Sendable {
    /// Always show the exact list + sizes and require explicit approval (default).
    case manualConfirmOnly
    /// Opt-in: auto-clear only temporary files and Feed media cache when free space drops below the floor.
    case autoSafeCachesOnly
}

public nonisolated struct InlyStorageCleanupPreferences: Codable, Equatable, Sendable {
    public static let floorRangeGB: ClosedRange<Double> = 0.5...10.0
    public static let cacheCapRangeMB: ClosedRange<Int> = 64...4096
    public static let retentionRangeDays: ClosedRange<Int> = 0...90

    public var enabledCategories: Set<InlyStorageCategory>
    public var freeSpaceFloorGB: Double
    public var maxCacheCapMB: Int
    public var retentionDays: Int
    /// Container-relative paths (e.g. "Library/Caches/Keep") the user chose to always keep.
    public var customProtectedPaths: [String]
    public var autoCleanMode: InlyStorageAutoCleanMode

    public init(
        enabledCategories: Set<InlyStorageCategory> = Set(InlyStorageCategory.allCases),
        freeSpaceFloorGB: Double = 2.0,
        maxCacheCapMB: Int = 512,
        retentionDays: Int = 7,
        customProtectedPaths: [String] = [],
        autoCleanMode: InlyStorageAutoCleanMode = .manualConfirmOnly
    ) {
        self.enabledCategories = enabledCategories
        self.freeSpaceFloorGB = freeSpaceFloorGB
        self.maxCacheCapMB = maxCacheCapMB
        self.retentionDays = retentionDays
        self.customProtectedPaths = customProtectedPaths
        self.autoCleanMode = autoCleanMode
    }

    public static let `default` = InlyStorageCleanupPreferences()

    /// Clamps numeric rules into their allowed ranges and normalizes custom paths.
    public func normalized() -> InlyStorageCleanupPreferences {
        var p = self
        p.freeSpaceFloorGB = min(max(freeSpaceFloorGB, Self.floorRangeGB.lowerBound), Self.floorRangeGB.upperBound)
        p.maxCacheCapMB = min(max(maxCacheCapMB, Self.cacheCapRangeMB.lowerBound), Self.cacheCapRangeMB.upperBound)
        p.retentionDays = min(max(retentionDays, Self.retentionRangeDays.lowerBound), Self.retentionRangeDays.upperBound)
        var seen = Set<String>()
        p.customProtectedPaths = customProtectedPaths.compactMap { raw in
            let n = InlyStorageProtectionPolicy.normalizeRelative(raw)
            guard let n, !seen.contains(n) else { return nil }
            seen.insert(n)
            return n
        }
        return p
    }

    private enum CodingKeys: String, CodingKey {
        case enabledCategories, freeSpaceFloorGB, maxCacheCapMB, retentionDays, customProtectedPaths, autoCleanMode
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = InlyStorageCleanupPreferences.default
        enabledCategories = try c.decodeIfPresent(Set<InlyStorageCategory>.self, forKey: .enabledCategories) ?? d.enabledCategories
        freeSpaceFloorGB = try c.decodeIfPresent(Double.self, forKey: .freeSpaceFloorGB) ?? d.freeSpaceFloorGB
        maxCacheCapMB = try c.decodeIfPresent(Int.self, forKey: .maxCacheCapMB) ?? d.maxCacheCapMB
        retentionDays = try c.decodeIfPresent(Int.self, forKey: .retentionDays) ?? d.retentionDays
        customProtectedPaths = try c.decodeIfPresent([String].self, forKey: .customProtectedPaths) ?? d.customProtectedPaths
        autoCleanMode = try c.decodeIfPresent(InlyStorageAutoCleanMode.self, forKey: .autoCleanMode) ?? d.autoCleanMode
    }
}

/// Persists preferences as Codable JSON under Application Support/InlyStorage/cleanup-preferences.json.
public nonisolated struct InlyStoragePreferencesStore: Sendable {
    public let fileURL: URL

    public init(fileURL: URL) { self.fileURL = fileURL }

    public init(roots: InlyStorageContainerRoots) {
        fileURL = roots.applicationSupport
            .appendingPathComponent("InlyStorage", isDirectory: true)
            .appendingPathComponent("cleanup-preferences.json")
    }

    public func load() -> InlyStorageCleanupPreferences {
        guard let data = try? Data(contentsOf: fileURL),
              let prefs = try? JSONDecoder().decode(InlyStorageCleanupPreferences.self, from: data) else {
            return .default
        }
        return prefs.normalized()
    }

    public func save(_ prefs: InlyStorageCleanupPreferences) throws {
        let dir = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try enc.encode(prefs.normalized())
        #if os(iOS) || os(tvOS) || os(watchOS)
        try data.write(to: fileURL, options: [.atomic, .completeFileProtection])
        #else
        try data.write(to: fileURL, options: [.atomic])
        #endif
    }
}

// MARK: - Protection policy

/// Hard exclusions. Protected personal data is never listed as cleanable and any deletion attempt
/// that targets it (even when a path is passed in directly) is refused.
public nonisolated struct InlyStorageProtectionPolicy: Sendable {
    public struct ProtectedArea: Sendable, Equatable, Hashable, Identifiable {
        public var title: String
        /// Container-relative path.
        public var relativePath: String
        public var id: String { relativePath }
        public init(title: String, relativePath: String) {
            self.title = title
            self.relativePath = relativePath
        }
    }

    public let roots: InlyStorageContainerRoots
    public let customProtectedPaths: [String]

    public init(roots: InlyStorageContainerRoots, customProtectedPaths: [String] = []) {
        self.roots = roots
        self.customProtectedPaths = customProtectedPaths.compactMap { Self.normalizeRelative($0) }
    }

    /// Built-in protected areas (relative to the container), named to the user as "Always Protected".
    public static let builtInAreas: [ProtectedArea] = [
        ProtectedArea(title: "Encrypted capture vault", relativePath: "Library/Application Support/InlyCaptures"),
        ProtectedArea(title: "Mind memory", relativePath: "Library/Application Support/InlyMindMemory"),
        ProtectedArea(title: "Mind memory store", relativePath: "Library/Application Support/mindMemory.sealed"),
        ProtectedArea(title: "Mind history", relativePath: "Library/Application Support/inly-mind-history.json"),
        ProtectedArea(title: "Bloodbook saves", relativePath: "Library/Application Support/BBSI"),
        ProtectedArea(title: "Sealed settings & keys", relativePath: "Library/Application Support/InlySealed"),
        ProtectedArea(title: "Security (COMSEC)", relativePath: "Library/Application Support/InlyComsec"),
        ProtectedArea(title: "Your Feed posts", relativePath: "Library/Application Support/InlyFeedVideoPosts"),
        ProtectedArea(title: "Your stories", relativePath: "Library/Application Support/InlyFeedStories"),
        ProtectedArea(title: "Your documents, notes & journal", relativePath: "Documents"),
        ProtectedArea(title: "Web cookies", relativePath: "Library/Cookies"),
        ProtectedArea(title: "App preferences", relativePath: "Library/Preferences"),
        ProtectedArea(title: "Storage Manager rules", relativePath: "Library/Application Support/InlyStorage"),
    ]

    /// Path fragments that always mark a file as protected wherever it sits.
    static let protectedNameFragments: [String] = [
        "vault", "keychain", "mindmemory", "memorynote", "note", "journal", "bloodbook", "bbsi",
        "inlysealed", "inlycomsec", "inlycaptures", "key", ".store", ".sqlite", ".db",
    ]

    /// Normalizes a user-entered relative path; rejects absolute paths and ".." escapes.
    public static func normalizeRelative(_ raw: String) -> String? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("/") { return nil }
        while s.hasSuffix("/") { s.removeLast() }
        guard !s.isEmpty else { return nil }
        let parts = s.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
        guard !parts.contains(".."), !parts.contains(".") else { return nil }
        return parts.joined(separator: "/")
    }

    public var protectedAreas: [ProtectedArea] {
        Self.builtInAreas + customProtectedPaths.map {
            ProtectedArea(title: "Kept by you: " + $0, relativePath: $0)
        }
    }

    static func rel(_ roots: InlyStorageContainerRoots, _ url: URL) -> String? {
        let rootPath = roots.container.path
        let p = url.standardizedFileURL.path
        if p == rootPath { return "" }
        guard p.hasPrefix(rootPath + "/") else { return nil }
        return String(p.dropFirst(rootPath.count + 1))
    }

    static func isUnder(_ rel: String, _ base: String) -> Bool {
        let r = rel.lowercased(), b = base.lowercased()
        return r == b || r.hasPrefix(b + "/")
    }

    /// True when `url` is outside the container, is a symlink, sits in a protected area, or has a protected name.
    public func isProtected(_ url: URL) -> Bool {
        let std = url.standardizedFileURL
        guard let rel = Self.rel(roots, std) else { return true }
        if rel.isEmpty { return true }
        if (try? std.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == true { return true }
        let resolvedRoot = roots.container.resolvingSymlinksInPath().path
        let resolved = std.resolvingSymlinksInPath().path
        guard resolved.hasPrefix(resolvedRoot + "/") else { return true }
        let resolvedRel = String(resolved.dropFirst(resolvedRoot.count + 1))

        for candidate in [rel, resolvedRel] {
            for area in Self.builtInAreas where Self.isUnder(candidate, area.relativePath) { return true }
            for custom in customProtectedPaths where Self.isUnder(candidate, custom) { return true }
            let name = (candidate as NSString).lastPathComponent.lowercased()
            for frag in Self.protectedNameFragments where name.contains(frag) { return true }
        }
        return false
    }
}

// MARK: - Scan results

public nonisolated struct InlyStorageItem: Sendable, Equatable, Hashable, Identifiable {
    public var url: URL
    public var relativePath: String
    public var bytes: Int64
    public var modified: Date
    public var category: InlyStorageCategory
    public var id: String { relativePath }
}

public nonisolated struct InlyStorageCategoryScan: Sendable, Equatable, Identifiable {
    public var category: InlyStorageCategory
    /// Every real file found in this category (regardless of rules).
    public var allItems: [InlyStorageItem]
    public var allBytes: Int64 { allItems.reduce(0) { $0 + $1.bytes } }
    /// Files the current rules would put on the approval list.
    public var eligibleItems: [InlyStorageItem]
    public var eligibleBytes: Int64 { eligibleItems.reduce(0) { $0 + $1.bytes } }
    public var enabled: Bool
    public var id: String { category.rawValue }
}

public nonisolated struct InlyStorageScan: Sendable, Equatable {
    public var scannedAt: Date
    public var categories: [InlyStorageCategoryScan]
    public var freeSpaceBytes: Int64?
    public var protectedAreas: [InlyStorageProtectionPolicy.ProtectedArea]
    /// Exact bytes of protected areas currently on disk.
    public var protectedBytes: Int64
}

public nonisolated struct InlyStorageCleanupPlanCategory: Sendable, Equatable, Identifiable {
    public var category: InlyStorageCategory
    public var items: [InlyStorageItem]
    public var fileCount: Int { items.count }
    public var bytes: Int64 { items.reduce(0) { $0 + $1.bytes } }
    public var id: String { category.rawValue }
}

public nonisolated struct InlyStorageCleanupPlan: Sendable, Equatable {
    public var id: UUID
    public var createdAt: Date
    public var categories: [InlyStorageCleanupPlanCategory]
    public var totalReclaimableBytes: Int64 { categories.reduce(0) { $0 + $1.bytes } }
    public var totalFileCount: Int { categories.reduce(0) { $0 + $1.fileCount } }
    public var freeSpaceBeforeBytes: Int64?
    public var freeSpaceFloorBytes: Int64
    public var protectedAreas: [InlyStorageProtectionPolicy.ProtectedArea]
    /// True when this plan came from the opt-in auto mode (safe caches only).
    public var isAutoSafeCaches: Bool
}

public nonisolated struct InlyStorageCleanupResult: Sendable, Equatable {
    public var bytesFreed: Int64
    public var deletedCount: Int
    public var skippedCount: Int
    /// Paths refused because they are protected (or outside the container / symlinks / not cleanable).
    public var blockedProtectedCount: Int
    public var freeSpaceAfterBytes: Int64?
}

public nonisolated enum InlyStorageError: Error, Equatable {
    case protectedPath(String)
    case outsideContainer(String)
}

// MARK: - Manager

public nonisolated struct InlyDeviceStorageManager: Sendable {
    public let roots: InlyStorageContainerRoots
    /// Injectable free-space reader (tests); default reads the live volume.
    public let freeSpaceReader: @Sendable (URL) -> Int64?
    public let now: @Sendable () -> Date

    public init(
        roots: InlyStorageContainerRoots = .live(),
        freeSpaceReader: (@Sendable (URL) -> Int64?)? = nil,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.roots = roots
        self.freeSpaceReader = freeSpaceReader ?? { Self.liveFreeSpace(at: $0) }
        self.now = now
    }

    public static let bytesPerGB: Int64 = 1_000_000_000
    public static let bytesPerMB: Int64 = 1_000_000

    public static func liveFreeSpace(at url: URL) -> Int64? {
        #if os(iOS) || os(tvOS) || os(watchOS)
        if let v = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]),
           let important = v.volumeAvailableCapacityForImportantUsage {
            return important
        }
        #endif
        if let attrs = try? FileManager.default.attributesOfFileSystem(forPath: url.path),
           let free = attrs[.systemFreeSize] as? NSNumber {
            return free.int64Value
        }
        return nil
    }

    public func currentFreeSpace() -> Int64? { freeSpaceReader(roots.container) }

    // MARK: Classification

    static let mediaExtensions: Set<String> = ["mov", "mp4", "m4v", "jpg", "jpeg", "png", "heic", "webp", "gif", "imgcache", "thumb"]
    static let logExtensions: Set<String> = ["log", "ips", "crash", "trace", "csv"]
    static let logNameFragments: [String] = ["launch-time", "response-time", "frame-time", "hangs", "tabbar-dump", "crash", "diagnostic"]
    static let exportNames: [String] = ["inly-history.pdf", "inly-history.png"]

    static func isUnderRel(_ rel: String, _ base: String) -> Bool {
        rel == base || rel.hasPrefix(base + "/")
    }

    func category(for url: URL, relativePath rel: String) -> InlyStorageCategory? {
        let name = url.lastPathComponent.lowercased()
        let ext = url.pathExtension.lowercased()
        let lowerRel = rel.lowercased()

        // Exports: exported copies in Documents (Inly-history.pdf/png) or an Exports folder in caches.
        if Self.isUnderRel(lowerRel, "documents"), Self.exportNames.contains(name) {
            return .offlineExports
        }
        if lowerRel.hasPrefix("library/caches/exports/") {
            return .offlineExports
        }

        // Logs & diagnostics
        if Self.logExtensions.contains(ext) || Self.logNameFragments.contains(where: { name.contains($0) })
            || lowerRel.hasPrefix("library/logs/") {
            return .oldLogsAndDiagnostics
        }

        // Temporary
        let tmpRel = (InlyStorageProtectionPolicy.rel(roots, roots.temporary) ?? "tmp").lowercased()
        if Self.isUnderRel(lowerRel, tmpRel) || lowerRel.contains("/inlyscratch/") {
            return .temporaryFiles
        }

        // Feed media cache
        let cachesRel = (InlyStorageProtectionPolicy.rel(roots, roots.caches) ?? "library/caches").lowercased()
        if Self.isUnderRel(lowerRel, cachesRel) {
            if lowerRel.hasPrefix(cachesRel + "/fileslicecache/") { return .feedMediaCache }
            if Self.mediaExtensions.contains(ext) || lowerRel.contains("feed") || lowerRel.contains("thumb") {
                return .feedMediaCache
            }
            return nil // other cache files are left alone
        }
        return nil
    }

    static func allocatedBytes(_ url: URL) -> Int64 {
        let v = try? url.resourceValues(forKeys: [.totalFileAllocatedSizeKey, .fileAllocatedSizeKey, .fileSizeKey])
        if let a = v?.totalFileAllocatedSize { return Int64(a) }
        if let a = v?.fileAllocatedSize { return Int64(a) }
        if let s = v?.fileSize { return Int64(s) }
        return 0
    }

    /// Walks a directory without following symlinks; returns regular files only.
    static func regularFiles(under dir: URL) -> [URL] {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: dir.path, isDirectory: &isDir), isDir.boolValue else { return [] }
        if (try? dir.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == true { return [] }
        guard let en = fm.enumerator(at: dir, includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey], options: [], errorHandler: { _, _ in true }) else { return [] }
        var out: [URL] = []
        for case let u as URL in en {
            let v = try? u.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            if v?.isSymbolicLink == true { en.skipDescendants(); continue }
            if v?.isRegularFile == true { out.append(u.standardizedFileURL) }
        }
        return out
    }

    static func treeBytes(_ dir: URL) -> Int64 {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: dir.path, isDirectory: &isDir) else { return 0 }
        if !isDir.boolValue { return allocatedBytes(dir) }
        return regularFiles(under: dir).reduce(0) { $0 + allocatedBytes($1) }
    }

    static func isPersonalName(_ name: String) -> Bool {
        let n = name.lowercased()
        return InlyStorageProtectionPolicy.protectedNameFragments.contains { n.contains($0) }
    }

    /// Allowed exception inside protected Documents: exported copies, unless the user kept that path.
    func isAllowedExport(_ url: URL, rel: String, category cat: InlyStorageCategory, prefs: InlyStorageCleanupPreferences) -> Bool {
        guard cat == .offlineExports, Self.isUnderRel(rel.lowercased(), "documents") else { return false }
        guard !prefs.customProtectedPaths.contains(where: { InlyStorageProtectionPolicy.isUnder(rel, $0) }) else { return false }
        guard !Self.isPersonalName(url.lastPathComponent) else { return false }
        if (try? url.standardizedFileURL.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == true { return false }
        return true
    }

    // MARK: Scan

    public func scan(rootURL: URL? = nil, preferences: InlyStorageCleanupPreferences) -> InlyStorageScan {
        let prefs = preferences.normalized()
        let policy = InlyStorageProtectionPolicy(roots: roots, customProtectedPaths: prefs.customProtectedPaths)
        let scanRoot = (rootURL ?? roots.container).standardizedFileURL
        let current = now()

        var found: [InlyStorageCategory: [InlyStorageItem]] = [:]
        var seen = Set<String>()
        let walkRoots = [roots.caches, roots.temporary, roots.library.appendingPathComponent("Logs"), roots.documents, roots.applicationSupport]
        for dir in walkRoots {
            let d = dir.standardizedFileURL.path
            guard d == scanRoot.path || d.hasPrefix(scanRoot.path + "/") || scanRoot.path.hasPrefix(d + "/") else { continue }
            for file in Self.regularFiles(under: dir) {
                guard file.path.hasPrefix(scanRoot.path + "/") else { continue }
                guard !seen.contains(file.path) else { continue }
                seen.insert(file.path)
                guard let rel = InlyStorageProtectionPolicy.rel(roots, file) else { continue }
                guard let cat = category(for: file, relativePath: rel) else { continue }
                if policy.isProtected(file), !isAllowedExport(file, rel: rel, category: cat, prefs: prefs) { continue }
                let v = try? file.resourceValues(forKeys: [.contentModificationDateKey])
                let mod = v?.contentModificationDate ?? Date.distantPast
                found[cat, default: []].append(InlyStorageItem(url: file, relativePath: rel, bytes: Self.allocatedBytes(file), modified: mod, category: cat))
            }
        }

        var cats: [InlyStorageCategoryScan] = []
        for cat in InlyStorageCategory.allCases {
            let all = (found[cat] ?? []).sorted { $0.relativePath < $1.relativePath }
            let enabled = prefs.enabledCategories.contains(cat)
            let eligible = enabled ? eligibleItems(all, category: cat, prefs: prefs, now: current) : []
            cats.append(InlyStorageCategoryScan(category: cat, allItems: all, eligibleItems: eligible, enabled: enabled))
        }

        var protectedBytes: Int64 = 0
        var counted: [String] = []
        for area in policy.protectedAreas {
            let u = roots.container.appendingPathComponent(area.relativePath).standardizedFileURL
            let key = u.path.lowercased()
            if counted.contains(where: { key == $0 || key.hasPrefix($0 + "/") }) { continue }
            counted.append(key)
            if area.relativePath.lowercased() == "documents" {
                let exports = Set((found[.offlineExports] ?? []).map { $0.url.path })
                protectedBytes += Self.regularFiles(under: u).filter { !exports.contains($0.path) }.reduce(0) { $0 + Self.allocatedBytes($1) }
            } else {
                protectedBytes += Self.treeBytes(u)
            }
        }

        return InlyStorageScan(scannedAt: current, categories: cats, freeSpaceBytes: currentFreeSpace(),
                               protectedAreas: policy.protectedAreas, protectedBytes: protectedBytes)
    }

    /// Applies retention age; for the Feed media cache, files above the cache cap (oldest first) are
    /// also eligible so the cache can be brought back under the user's cap.
    func eligibleItems(_ all: [InlyStorageItem], category: InlyStorageCategory, prefs: InlyStorageCleanupPreferences, now: Date) -> [InlyStorageItem] {
        let cutoff = now.addingTimeInterval(-Double(prefs.retentionDays) * 86_400)
        var eligible = Set(all.filter { $0.modified <= cutoff }.map(\.relativePath))
        if category == .feedMediaCache {
            let cap = Int64(prefs.maxCacheCapMB) * Self.bytesPerMB
            let eligibleBytes = all.filter { eligible.contains($0.relativePath) }.reduce(Int64(0)) { $0 + $1.bytes }
            var kept = all.reduce(Int64(0)) { $0 + $1.bytes } - eligibleBytes
            if kept > cap {
                let remaining = all.filter { !eligible.contains($0.relativePath) }.sorted { $0.modified < $1.modified }
                for item in remaining where kept > cap {
                    eligible.insert(item.relativePath)
                    kept -= item.bytes
                }
            }
        }
        return all.filter { eligible.contains($0.relativePath) }
    }

    // MARK: Plan

    /// Builds the exact approval list. `categories` narrows to what the user picked in the UI
    /// (still intersected with the enabled categories in preferences).
    public func buildCleanupPlan(
        rootURL: URL? = nil,
        preferences: InlyStorageCleanupPreferences,
        categories: Set<InlyStorageCategory>? = nil,
        autoSafeCaches: Bool = false
    ) -> InlyStorageCleanupPlan {
        let prefs = preferences.normalized()
        let scan = scan(rootURL: rootURL, preferences: prefs)
        var wanted = categories ?? prefs.enabledCategories
        wanted.formIntersection(prefs.enabledCategories)
        if autoSafeCaches { wanted.formIntersection([.feedMediaCache, .temporaryFiles]) }
        let planCats = scan.categories
            .filter { wanted.contains($0.category) && !$0.eligibleItems.isEmpty }
            .map { InlyStorageCleanupPlanCategory(category: $0.category, items: $0.eligibleItems) }
        return InlyStorageCleanupPlan(
            id: UUID(), createdAt: now(), categories: planCats,
            freeSpaceBeforeBytes: scan.freeSpaceBytes,
            freeSpaceFloorBytes: Int64(prefs.freeSpaceFloorGB * Double(Self.bytesPerGB)),
            protectedAreas: scan.protectedAreas, isAutoSafeCaches: autoSafeCaches
        )
    }

    /// Opt-in auto mode: returns a safe-caches plan only when the user enabled `autoSafeCachesOnly`
    /// and live free space is below their floor. Otherwise nil (nothing happens without approval).
    public func autoSafeCachesPlanIfNeeded(preferences: InlyStorageCleanupPreferences) -> InlyStorageCleanupPlan? {
        let prefs = preferences.normalized()
        guard prefs.autoCleanMode == .autoSafeCachesOnly, let free = currentFreeSpace() else { return nil }
        guard free < Int64(prefs.freeSpaceFloorGB * Double(Self.bytesPerGB)) else { return nil }
        let plan = buildCleanupPlan(preferences: prefs, autoSafeCaches: true)
        return plan.totalFileCount > 0 ? plan : nil
    }

    // MARK: Execute

    /// Deletes ONLY the exact files listed in `plan` whose category is in `approvedCategories`.
    /// Every path is re-checked against the protection policy right before removal.
    @discardableResult
    public func executeApprovedPlan(
        _ plan: InlyStorageCleanupPlan,
        approvedCategories: Set<InlyStorageCategory>,
        preferences: InlyStorageCleanupPreferences
    ) -> InlyStorageCleanupResult {
        let prefs = preferences.normalized()
        let policy = InlyStorageProtectionPolicy(roots: roots, customProtectedPaths: prefs.customProtectedPaths)
        var allowed = approvedCategories.intersection(prefs.enabledCategories)
        if plan.isAutoSafeCaches {
            guard prefs.autoCleanMode == .autoSafeCachesOnly else {
                return InlyStorageCleanupResult(bytesFreed: 0, deletedCount: 0, skippedCount: plan.totalFileCount,
                                                blockedProtectedCount: 0, freeSpaceAfterBytes: currentFreeSpace())
            }
            allowed.formIntersection([.feedMediaCache, .temporaryFiles])
        }
        var freed: Int64 = 0, deleted = 0, skipped = 0, blocked = 0
        let fm = FileManager.default
        for group in plan.categories {
            for item in group.items {
                guard allowed.contains(group.category), item.category == group.category else { skipped += 1; continue }
                if !isDeletable(item.url, expected: item.category, policy: policy, prefs: prefs) { blocked += 1; continue }
                let v = try? item.url.resourceValues(forKeys: [.isRegularFileKey, .contentModificationDateKey])
                guard v?.isRegularFile == true else { skipped += 1; continue }
                // Changed since the list was shown: don't delete something the user didn't review.
                if let m = v?.contentModificationDate, abs(m.timeIntervalSince(item.modified)) > 1 { skipped += 1; continue }
                let bytes = Self.allocatedBytes(item.url)
                do {
                    try fm.removeItem(at: item.url)
                    freed += bytes
                    deleted += 1
                } catch {
                    skipped += 1
                }
            }
        }
        return InlyStorageCleanupResult(bytesFreed: freed, deletedCount: deleted, skippedCount: skipped,
                                        blockedProtectedCount: blocked, freeSpaceAfterBytes: currentFreeSpace())
    }

    func isDeletable(_ url: URL, expected: InlyStorageCategory?, policy: InlyStorageProtectionPolicy, prefs: InlyStorageCleanupPreferences) -> Bool {
        guard let rel = InlyStorageProtectionPolicy.rel(roots, url.standardizedFileURL) else { return false }
        guard let cat = category(for: url.standardizedFileURL, relativePath: rel) else { return false }
        if let expected, cat != expected { return false }
        if policy.isProtected(url) {
            return isAllowedExport(url, rel: rel, category: cat, prefs: prefs)
        }
        return true
    }

    /// Direct single-path deletion. Hard-rejects protected paths, paths outside the container, and
    /// anything that isn't in a cleanable category.
    public func deleteFile(at url: URL, preferences: InlyStorageCleanupPreferences) throws {
        let prefs = preferences.normalized()
        let policy = InlyStorageProtectionPolicy(roots: roots, customProtectedPaths: prefs.customProtectedPaths)
        guard let rel = InlyStorageProtectionPolicy.rel(roots, url.standardizedFileURL) else { throw InlyStorageError.outsideContainer(url.path) }
        guard isDeletable(url, expected: nil, policy: policy, prefs: prefs) else { throw InlyStorageError.protectedPath(rel) }
        try FileManager.default.removeItem(at: url)
    }
}

public nonisolated enum InlyStorageFormat {
    public static func bytes(_ n: Int64) -> String {
        let f = ByteCountFormatter()
        f.countStyle = .file
        return f.string(fromByteCount: n)
    }
}
