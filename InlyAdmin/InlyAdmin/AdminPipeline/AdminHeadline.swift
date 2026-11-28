// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Headline-first check-ins for Inly Admin. A short line says what changed and whether
// it needs Ry; details stay collapsed underneath. Admin-only. Local, on this iPhone.

#if !INLY_ADMIN
#error("InlyAdmin/ code is admin-only: it must be built by the InlyAdmin target with INLY_ADMIN defined.")
#endif

import SwiftUI

/// Thin glowing red frame on black, used for headline check-ins and the morning report.
struct AdminHeadlineCard<Details: View>: View {
    var headline: String
    var needsAttention: Bool
    var detailsTitle: String = "Details"
    var startsExpanded: Bool = false
    @ViewBuilder var details: () -> Details
    @State private var open: Bool

    init(headline: String, needsAttention: Bool, detailsTitle: String = "Details", startsExpanded: Bool = false, @ViewBuilder details: @escaping () -> Details) {
        self.headline = headline
        self.needsAttention = needsAttention
        self.detailsTitle = detailsTitle
        self.startsExpanded = startsExpanded
        self.details = details
        #if DEBUG && targetEnvironment(simulator)
        let expandFlag = UserDefaults.standard.bool(forKey: "inlyAdminExpandHeadline")
        _open = State(initialValue: startsExpanded || expandFlag)
        #else
        _open = State(initialValue: startsExpanded)
        #endif
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(headline)
                .font(AdminTheme.text(16, weight: .medium))
                .foregroundStyle(AdminTheme.fg)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("admin.headline")
            if needsAttention {
                Text("Needs you")
                    .font(AdminTheme.mono(10, weight: .semibold))
                    .tracking(0.8)
                    .foregroundStyle(AdminTheme.lineHot)
                    .textCase(.uppercase)
            }
            Button {
                withAnimation(AdminTheme.ease) { open.toggle() }
            } label: {
                HStack(spacing: 6) {
                    Text(open ? "Hide details" : "Show details")
                        .font(AdminTheme.text(13, weight: .semibold))
                    Spacer()
                    Image(systemName: open ? "chevron.up" : "chevron.down")
                        .font(.system(size: 11, weight: .semibold))
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
                .foregroundStyle(AdminTheme.lineHot)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("admin.headline.toggle")
            if open {
                VStack(alignment: .leading, spacing: 10) {
                    Text(detailsTitle.uppercased())
                        .font(AdminTheme.text(11, weight: .semibold))
                        .tracking(1.2)
                        .foregroundStyle(AdminTheme.lineHot)
                    details()
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(
            Rectangle()
                .stroke(AdminTheme.line.opacity(0.7), lineWidth: 0.6)
                .shadow(color: AdminTheme.lineHot.opacity(0.55), radius: 7)
        )
    }
}

enum AdminCheckInHeadline {
    static func forUpdate(_ item: PublicUpdateItem) -> String {
        switch item.state {
        case "awaiting-confirm":
            return "\(item.title) is ready to review. It needs your Face ID before it can go into the public app."
        case "confirmed-for-public":
            return "\(item.title) is confirmed for the public app. Nothing is uploaded from here."
        case "held":
            return "\(item.title) is held back from the public app."
        default:
            return item.title
        }
    }

    static func needsRy(_ item: PublicUpdateItem) -> Bool {
        item.state == "awaiting-confirm"
    }

    static func forPreview(_ p: Preview, state: String) -> String {
        if p.held || state == "held" || state == "needs-ry" || state == "blocked" {
            let why = (p.holdReason?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 }
            if let why { return "This change is held. \(why)" }
            return "This change is held. It will not be merged until you say otherwise."
        }
        if p.buildPassed == false || p.evalPassed == false || p.smokePassed == false {
            return "This change is ready to look at, but a test did not pass. It needs you."
        }
        let clip = clipped(p.summary)
        if state == "preview-ready" || state.isEmpty {
            if clip.isEmpty { return "This change is ready to review. It needs your Face ID to approve." }
            return "\(clip) It needs your Face ID to approve."
        }
        if state == "approved-local" { return "You already approved this change. Nothing is uploaded from here." }
        if state == "rejected" { return "You rejected this change. The working copy on the Mac is thrown away." }
        if clip.isEmpty { return "This change is in your queue." }
        return clip
    }

    static func needsRy(preview p: Preview, state: String) -> Bool {
        if p.held { return true }
        return state == "preview-ready" || state == "needs-ry" || state == "needs-confirm" || state == "blocked" || state == "held"
    }

    static func forGoal(_ g: Goal) -> String {
        GoalsMorningReport.headline(for: g)
    }

    static func needsRy(_ g: Goal) -> Bool {
        g.blockedReason?.isEmpty == false || g.items.contains { $0.state == "held" || $0.state == "blocked" }
    }

    static func family(forUpdate item: PublicUpdateItem) -> String {
        if let changed = item.architecture?.proposed.nodes.first(where: { $0.changed })?.title {
            return "public-update:\(changed)"
        }
        let id = item.id
        if id.hasPrefix("pub-") {
            let rest = id.dropFirst(4)
            let token = rest.split(separator: "-").first.map(String.init) ?? "update"
            return "public-update:\(token)"
        }
        return "public-update"
    }

    static func clipped(_ raw: String, limit: Int = 140) -> String {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return "" }
        if t.count <= limit { return t.hasSuffix(".") ? t : t + "." }
        let cut = String(t.prefix(limit)).trimmingCharacters(in: .whitespacesAndNewlines)
        return cut + "…"
    }
}

extension PublicUpdateItem {
    var headline: String { AdminCheckInHeadline.forUpdate(self) }
    var needsRy: Bool { AdminCheckInHeadline.needsRy(self) }
    var trackingFamily: String { AdminCheckInHeadline.family(forUpdate: self) }
}
