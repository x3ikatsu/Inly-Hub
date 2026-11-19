import Foundation

/// Live on-device size of the app and its container. Used by Settings.
enum HubStorage {
    struct Snapshot: Equatable, Sendable {
        var app: Int64
        var data: Int64
        var cache: Int64

        var total: Int64 { app + data + cache }
    }

    static func display(_ bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter.string(fromByteCount: bytes)
    }

    /// Recursively measures allocated disk use off the main thread.
    static func measure() async -> Snapshot {
        let bundle = Bundle.main.bundleURL
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
        let library = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
        let tmp = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        return await Task.detached(priority: .utility) {
            takeSnapshot(bundle: bundle, docs: docs, library: library, caches: caches, tmp: tmp)
        }.value
    }

    nonisolated private static func takeSnapshot(
        bundle: URL,
        docs: URL?,
        library: URL?,
        caches: URL?,
        tmp: URL
    ) -> Snapshot {
        let app = allocatedSize(of: bundle)

        var data: Int64 = 0
        if let docs { data += allocatedSize(of: docs) }
        if let library {
            data += allocatedSize(of: library, skipping: caches.map { [$0] } ?? [])
        }

        var cache: Int64 = 0
        if let caches { cache += allocatedSize(of: caches) }
        cache += allocatedSize(of: tmp)

        return Snapshot(app: app, data: data, cache: cache)
    }

    /// Allocated size of a file or a whole tree, using `totalFileAllocatedSize`.
    /// Symbolic links are counted as themselves and not followed.
    /// Hidden files (including SwiftData `-wal`/`-shm` siblings) are included.
    nonisolated private static func allocatedSize(of root: URL, skipping excluded: [URL] = []) -> Int64 {
        let fm = FileManager()
        let skip = Set(excluded.map { $0.standardizedFileURL.resolvingSymlinksInPath().path })
        let rootPath = root.standardizedFileURL.path
        if skip.contains(root.standardizedFileURL.resolvingSymlinksInPath().path) {
            return 0
        }

        let keys: [URLResourceKey] = [
            .isRegularFileKey,
            .isDirectoryKey,
            .isSymbolicLinkKey,
            .totalFileAllocatedSizeKey,
            .fileAllocatedSizeKey
        ]

        var total = allocatedSizeOfItem(root, keys: keys)

        guard let enumerator = fm.enumerator(
            at: root,
            includingPropertiesForKeys: keys,
            options: [],
            errorHandler: { _, _ in true }
        ) else {
            return total
        }

        for case let fileURL as URL in enumerator {
            let standardized = fileURL.standardizedFileURL
            let resolved = standardized.resolvingSymlinksInPath().path
            if skip.contains(resolved) || skip.contains(where: { resolved == $0 || resolved.hasPrefix($0 + "/") }) {
                enumerator.skipDescendants()
                continue
            }
            // Don't escape the root through a symlink.
            if !standardized.path.hasPrefix(rootPath) {
                enumerator.skipDescendants()
                continue
            }
            let values = (try? standardized.resourceValues(forKeys: Set(keys))) ?? URLResourceValues()
            if values.isSymbolicLink == true {
                total += allocatedSizeOfItem(standardized, keys: keys)
                enumerator.skipDescendants()
                continue
            }
            total += allocatedSizeOfItem(standardized, keys: keys)
        }
        return total
    }

    nonisolated private static func allocatedSizeOfItem(_ url: URL, keys: [URLResourceKey]) -> Int64 {
        let values = try? url.resourceValues(forKeys: Set(keys))
        if let allocated = values?.totalFileAllocatedSize {
            return Int64(allocated)
        }
        if let allocated = values?.fileAllocatedSize {
            return Int64(allocated)
        }
        return 0
    }
}
