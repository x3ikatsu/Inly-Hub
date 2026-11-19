// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Inly Admin (pub-sync-icloud crash fix, 18 Nov 2026 23:04 ET). CloudKit traps (EXC_BREAKPOINT) inside
// CKContainer(identifier:) when the running app isn't signed with the iCloud container entitlement, which a free
// Personal Team build and every CODE_SIGNING_ALLOWED=NO simulator build can't have. So nothing constructs a
// CKContainer until this gate says the signed entitlements name our container AND an iCloud account is signed in.
// Otherwise sync stays ON as a setting (Ry's default) but does nothing and says "iCloud not available on this build".

import Foundation
import Darwin

nonisolated enum InlySyncCloudGate {
    enum Verdict: Equatable, Sendable {
        case ready
        /// The build isn't signed for the container. Permanent for this install; never retried.
        case notOnThisBuild
        /// Signed correctly, but no iCloud account is signed in on this device. Retried later.
        case noAccount
    }

    static let containerKey = "com.apple.developer.icloud-container-identifiers"
    static let servicesKey = "com.apple.developer.icloud-services"
    static let unavailableText = "iCloud not available on this build"
    static let noAccountText = "Sign in to iCloud on this iPhone to start the iCloud copy."

    /// Pure decision, unit-tested. `containers`/`services` are the signed entitlement values (nil when absent).
    static func decide(containerId: String, containers: Any?, services: Any?, identityTokenPresent: Bool) -> Verdict {
        guard let ids = containers as? [String], ids.contains(containerId) else { return .notOnThisBuild }
        guard let svc = services as? [String], svc.contains("CloudKit") || svc.contains("CloudKit-Anonymous") else { return .notOnThisBuild }
        return identityTokenPresent ? .ready : .noAccount
    }

    /// The live check for this process. Never touches CloudKit.
    static func current(containerId: String) -> Verdict {
        decide(containerId: containerId,
               containers: entitlement(containerKey),
               services: entitlement(servicesKey),
               identityTokenPresent: FileManager.default.ubiquityIdentityToken != nil)
    }

    // SecTaskCreateFromSelf / SecTaskCopyValueForEntitlement exist in Security on iOS but aren't in the iOS SDK
    // headers, so they're looked up at runtime. If either is missing the answer is "no entitlement" (safe side).
    private typealias CreateFn = @convention(c) (CFAllocator?) -> Unmanaged<AnyObject>?
    private typealias CopyFn = @convention(c) (AnyObject, CFString, UnsafeMutablePointer<Unmanaged<CFError>?>?) -> Unmanaged<AnyObject>?

    static func entitlement(_ key: String) -> Any? {
        guard let h = dlopen("/System/Library/Frameworks/Security.framework/Security", RTLD_NOW) else { return nil }
        guard let c = dlsym(h, "SecTaskCreateFromSelf"), let v = dlsym(h, "SecTaskCopyValueForEntitlement") else { return nil }
        let create = unsafeBitCast(c, to: CreateFn.self)
        let copy = unsafeBitCast(v, to: CopyFn.self)
        guard let task = create(nil)?.takeRetainedValue() else { return nil }
        return copy(task, key as CFString, nil)?.takeRetainedValue()
    }
}
