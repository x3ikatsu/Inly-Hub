// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Progressive per-surface opt-in permission store + ISS capability gate (Inly Security Guard Spec §3).
//
// Guarantees:
//   - Default-deny for every (surface, capability) pair.
//   - No "allow all" grant API exists; every grant is scoped to exactly one (surface, capability).
//   - Persisted locally with .completeFileProtection and isExcludedFromBackup = true.
//   - ISSCapabilityAuthorization has fileprivate init -> ONLY InlyISSPermissionGate can mint it.

import Foundation

/// Discrete Inly Hub surfaces that can independently request capabilities.
public nonisolated enum InlyHubSurface: String, Codable, CaseIterable, Hashable, Sendable {
    case feed
    case luv
    case h3r
    case bloodbook
    case zoeyChat = "zoey_chat"
    case search
}

/// Capabilities gated by progressive per-surface opt-in (default-deny).
public nonisolated enum InlyHubCapability: String, Codable, CaseIterable, Hashable, Sendable {
    case camera
    case microphone
    case photos
    case webSearch = "web_search"
    case memoryRead = "memory_read"
    case memoryWrite = "memory_write"
    case notifications
    case shareLink = "share_link"
    case worldContext = "world_context"
}

/// Scoped permission key: one capability on one surface.
public nonisolated struct InlySurfaceCapabilityKey: Codable, Hashable, Sendable {
    public let surface: InlyHubSurface
    public let capability: InlyHubCapability

    public init(surface: InlyHubSurface, capability: InlyHubCapability) {
        self.surface = surface
        self.capability = capability
    }
}

/// Audit record for an active single-capability grant on a single surface.
public nonisolated struct InlyPermissionGrantRecord: Codable, Equatable, Sendable {
    public let surface: InlyHubSurface
    public let capability: InlyHubCapability
    public let grantedAt: Date

    public init(surface: InlyHubSurface, capability: InlyHubCapability, grantedAt: Date = Date()) {
        self.surface = surface
        self.capability = capability
        self.grantedAt = grantedAt
    }
}

/// Compile-time capability token minted exclusively by InlyISSPermissionGate.
public nonisolated struct ISSCapabilityAuthorization: Sendable, Equatable {
    public let authorizationID: UUID
    public let surface: InlyHubSurface
    public let capability: InlyHubCapability
    public let authorizedAt: Date

    fileprivate init(
        authorizationID: UUID = UUID(),
        surface: InlyHubSurface,
        capability: InlyHubCapability,
        authorizedAt: Date = Date()
    ) {
        self.authorizationID = authorizationID
        self.surface = surface
        self.capability = capability
        self.authorizedAt = authorizedAt
    }
}

public nonisolated enum InlyPermissionGateError: Error, Equatable, Sendable {
    case denied(surface: InlyHubSurface, capability: InlyHubCapability)
}

private nonisolated struct InlyPermissionSnapshot: Codable, Equatable, Sendable {
    var version: Int = 1
    var grants: [InlyPermissionGrantRecord] = []
}

/// Thread-safe, default-deny, on-device permission store for Inly Hub.
/// Intentionally exposes NO bulk "allow all" method.
public nonisolated final class InlyHubPermissionStore: @unchecked Sendable {
    public static let shared = InlyHubPermissionStore()

    private let lock = NSLock()
    private let fileURL: URL?
    private var grants: [InlySurfaceCapabilityKey: InlyPermissionGrantRecord] = [:]

    public init(storageURL: URL? = InlyHubPermissionStore.defaultStorageURL()) {
        self.fileURL = storageURL
        loadLocked()
    }

    public static func defaultStorageURL() -> URL? {
        guard let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        return appSupport
            .appendingPathComponent("InlyHubSecurity", isDirectory: true)
            .appendingPathComponent("surface-permissions.json", isDirectory: false)
    }

    /// Returns true only when this exact (surface, capability) pair has an active opt-in grant.
    public func isGranted(_ capability: InlyHubCapability, on surface: InlyHubSurface) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return grants[InlySurfaceCapabilityKey(surface: surface, capability: capability)] != nil
    }

    /// Lists all active grants for one surface (for one-tap review & revocation in Settings/surface sheet).
    public func activeCapabilities(on surface: InlyHubSurface) -> [InlyHubCapability] {
        lock.lock()
        defer { lock.unlock() }
        return grants.values
            .filter { $0.surface == surface }
            .map { $0.capability }
            .sorted { $0.rawValue < $1.rawValue }
    }

    /// Grants exactly one capability on one surface after explicit just-in-time user opt-in.
    public func grant(_ capability: InlyHubCapability, on surface: InlyHubSurface, now: Date = Date()) {
        lock.lock()
        defer { lock.unlock() }
        let key = InlySurfaceCapabilityKey(surface: surface, capability: capability)
        grants[key] = InlyPermissionGrantRecord(surface: surface, capability: capability, grantedAt: now)
        persistLocked()
    }

    /// One-tap revocation of a single capability on a single surface.
    public func revoke(_ capability: InlyHubCapability, on surface: InlyHubSurface) {
        lock.lock()
        defer { lock.unlock() }
        grants.removeValue(forKey: InlySurfaceCapabilityKey(surface: surface, capability: capability))
        persistLocked()
    }

    /// One-tap revocation of every capability on one surface.
    public func revokeAll(on surface: InlyHubSurface) {
        lock.lock()
        defer { lock.unlock() }
        grants = grants.filter { $0.key.surface != surface }
        persistLocked()
    }

    /// Revokes every capability across all surfaces (used by emergency wipe / reset).
    public func revokeEverything() {
        lock.lock()
        defer { lock.unlock() }
        grants.removeAll()
        persistLocked()
    }

    private func loadLocked() {
        guard let fileURL, FileManager.default.fileExists(atPath: fileURL.path) else {
            grants = [:]
            return
        }
        do {
            let data = try Data(contentsOf: fileURL)
            let snapshot = try JSONDecoder().decode(InlyPermissionSnapshot.self, from: data)
            guard snapshot.version == 1 else {
                grants = [:]
                return
            }
            var loaded: [InlySurfaceCapabilityKey: InlyPermissionGrantRecord] = [:]
            for record in snapshot.grants {
                loaded[InlySurfaceCapabilityKey(surface: record.surface, capability: record.capability)] = record
            }
            grants = loaded
        } catch {
            // Fail closed: corrupt or unreadable state reverts to default-deny.
            grants = [:]
        }
    }

    private func persistLocked() {
        guard let fileURL else { return }
        let fm = FileManager.default
        let dir = fileURL.deletingLastPathComponent()
        do {
            try fm.createDirectory(
                at: dir,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
            var dirValues = URLResourceValues()
            dirValues.isExcludedFromBackup = true
            var mutableDir = dir
            try? mutableDir.setResourceValues(dirValues)

            let sorted = grants.values.sorted {
                if $0.surface.rawValue != $1.surface.rawValue {
                    return $0.surface.rawValue < $1.surface.rawValue
                }
                return $0.capability.rawValue < $1.capability.rawValue
            }
            let snapshot = InlyPermissionSnapshot(version: 1, grants: sorted)
            let data = try JSONEncoder().encode(snapshot)
            try data.write(to: fileURL, options: [.atomic, .completeFileProtection])

            var fileValues = URLResourceValues()
            fileValues.isExcludedFromBackup = true
            var mutableFile = fileURL
            try? mutableFile.setResourceValues(fileValues)
        } catch {
            // Never log sensitive paths/secrets; in-memory state remains authoritative for this session.
        }
    }
}

/// ISS enforcement gate for Hub capabilities. Fails closed unless (surface, capability) is granted.
public nonisolated enum InlyISSPermissionGate {
    public static func authorize(
        _ capability: InlyHubCapability,
        on surface: InlyHubSurface,
        using store: InlyHubPermissionStore = .shared
    ) throws -> ISSCapabilityAuthorization {
        guard store.isGranted(capability, on: surface) else {
            throw InlyPermissionGateError.denied(surface: surface, capability: capability)
        }
        return ISSCapabilityAuthorization(surface: surface, capability: capability)
    }
}
