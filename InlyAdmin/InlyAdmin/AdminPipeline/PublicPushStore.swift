// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Push to the public app (Ry, 22 Nov 2026): "i confirm the update; Inly Admin pushes it to the public app."
// After Face ID, Inly Admin signs a confirm for exactly that item with the Mac pairing key and keeps it here until
// the Mac answers. The Mac relay checks it and installs that reviewed build on this iPhone, then reports back.
// Local network only. Inly Admin only; not compiled into the public app. Nothing is uploaded.

import Foundation
import LocalAuthentication
import SwiftUI

@MainActor
@Observable
final class PublicPushStore {
    static let shared = PublicPushStore()

    private(set) var statuses: [String: PublishStatus] = [:]
    private(set) var outbox: [PublishConfirm] = []
    private let statusKey = "inly.admin.publicPush.statuses.v1"
    private let outboxKey = "inly.admin.publicPush.outbox.v1"

    init() {
        load()
        seedDemoIfAsked()
    }

    /// Called right after a successful Face ID confirm. Returns the signed confirm to send, or nil if this item was
    /// already pushed (confirming again never reinstalls) or there is no paired Mac.
    func confirmSigned(itemId: String, publicBuild: String) -> PublishConfirm? {
        if let s = statuses[itemId], s.state != "failed" { return nil }
        if outbox.contains(where: { $0.itemId == itemId }) { return nil }
        guard let p = AdminKeychain.load() else {
            set(PublishStatus(itemId: itemId, publicBuild: publicBuild, state: "failed",
                              detail: "Not paired with your Mac, so it can't install this. Pair, then confirm again."))
            return nil
        }
        let c = PublishConfirm.make(key: p.key, itemId: itemId, publicBuild: publicBuild, deviceId: p.deviceId)
        outbox.append(c)
        set(PublishStatus(itemId: itemId, publicBuild: publicBuild, state: "sending",
                          detail: "Sending to your Mac"))
        return c
    }

    /// Statuses from the Mac. Any answer for an item clears its confirm from the outbox.
    func ingest(_ list: [PublishStatus]) {
        for s in list {
            outbox.removeAll { $0.itemId == s.itemId }
            set(s, persistOutbox: false)
        }
        persist()
    }

    func status(for id: String) -> PublishStatus? { statuses[id] }

    private func set(_ s: PublishStatus, persistOutbox: Bool = true) {
        statuses[s.itemId] = s
        if persistOutbox { persist() }
    }

    private func load() {
        let d = UserDefaults.standard
        if let x = d.data(forKey: statusKey), let v = try? AdminCoding.decode([String: PublishStatus].self, x) { statuses = v }
        if let x = d.data(forKey: outboxKey), let v = try? AdminCoding.decode([PublishConfirm].self, x) { outbox = v }
    }

    private func persist() {
        let d = UserDefaults.standard
        if let x = try? AdminCoding.encode(statuses) { d.set(x, forKey: statusKey) }
        if let x = try? AdminCoding.encode(outbox) { d.set(x, forKey: outboxKey) }
    }

    /// DEBUG simulator hook: `-inlyAdminPushDemo YES` shows every push state for screenshots. Never on a device.
    private func seedDemoIfAsked() {
        #if DEBUG && targetEnvironment(simulator)
        guard UserDefaults.standard.bool(forKey: "inlyAdminPushDemo") else { return }
        let now = Date()
        statuses = [
            "pub-v2r2-271058": PublishStatus(itemId: "pub-v2r2-271058", publicBuild: "271058", state: "installing",
                                             detail: "Installing 271058 on your iPhone", updatedAt: now),
            "pub-bigpush-271057": PublishStatus(itemId: "pub-bigpush-271057", publicBuild: "271057", state: "installed",
                                                detail: "Installed on your iPhone · build 271057", installedBuild: "271057", updatedAt: now),
            "pub-nav-settings-refresh": PublishStatus(itemId: "pub-nav-settings-refresh", publicBuild: "271056", state: "queued",
                                                      detail: "Waiting for your iPhone. It installs when the phone is connected to your Mac.", updatedAt: now),
            "pub-271052-practical": PublishStatus(itemId: "pub-271052-practical", publicBuild: "271052", state: "failed",
                                                  detail: "The iPhone build failed: signing certificate expired", updatedAt: now),
        ]
        #endif
    }
}

/// How a push state reads on an item row: a short chip plus one plain line.
enum PublicPushLook {
    static func chip(_ s: PublishStatus) -> (kind: AdminChipKind, text: String) {
        switch s.state {
        case "installed": return (.passed, "On iPhone")
        case "installing": return (.running, "Installing")
        case "building": return (.running, "Building")
        case "sending": return (.running, "Sending")
        case "queued": return (.overnight, "Queued")
        case "failed": return (.failed, "Not installed")
        default: return (.info, s.state)
        }
    }

    static func isWorking(_ s: PublishStatus) -> Bool { ["installing", "building", "sending"].contains(s.state) }
}

/// One line under an item: spinner while working, then the Mac's own words.
struct PublicPushLine: View {
    var status: PublishStatus
    var body: some View {
        let look = PublicPushLook.chip(status)
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            if PublicPushLook.isWorking(status) {
                ProgressView()
                    .controlSize(.mini)
                    .tint(AdminTheme.muted)
                    .accessibilityHidden(true)
            }
            AdminChip(kind: look.kind, text: look.text)
            Text(status.detail)
                .font(AdminTheme.text(11))
                .foregroundStyle(status.state == "failed" ? AdminTheme.fg.opacity(0.82) : AdminTheme.muted)
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .animation(AdminTheme.ease, value: status.state)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Push to iPhone: \(look.text). \(status.detail)")
    }
}

/// Under an item's review: where its push to the iPhone stands. After a failure, Face ID sends one new confirm.
struct PublicPushPanel: View {
    var item: PublicUpdateItem
    var send: (PublishConfirm) -> Void
    private var store: PublicPushStore { PublicPushStore.shared }

    var body: some View {
        if item.state == "confirmed-for-public" {
            VStack(alignment: .leading, spacing: 10) {
                Text("ON YOUR IPHONE")
                    .font(AdminTheme.text(11, weight: .semibold))
                    .tracking(1.2)
                    .foregroundStyle(AdminTheme.lineHot)
                if let s = store.status(for: item.id) {
                    PublicPushLine(status: s)
                    if s.state == "failed" {
                        Button(action: retry) {
                            Label("Try again", systemImage: "faceid")
                                .font(AdminTheme.text(14, weight: .semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                        }
                        .buttonStyle(.bordered)
                        .tint(.white)
                    }
                } else {
                    Text("Confirmed before pushes came from Inly Admin. Your Mac installs it when it has the reviewed build.")
                        .font(AdminTheme.text(12))
                        .foregroundStyle(AdminTheme.muted)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(AdminTheme.line.opacity(0.28), lineWidth: 0.5))
        }
    }

    private func retry() {
        let ctx = LAContext()
        ctx.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Install this confirmed build on this iPhone.") { ok, _ in
            guard ok else { return }
            Task { @MainActor in
                if let c = store.confirmSigned(itemId: item.id, publicBuild: item.publicBuild) { send(c) }
            }
        }
    }
}
