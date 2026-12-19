// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).

import SwiftUI

/// Resource card shown when the harness detects a crisis. Not model output.
struct CrisisResourceCard: View {
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(CrisisResource.title)
                .font(.inly(16, weight: .medium))
                .foregroundStyle(HubTheme.fg)
                .fixedSize(horizontal: false, vertical: true)
            Text("This companion is not a crisis service and cannot replace a person.")
                .font(.inly(14, weight: .regular))
                .foregroundStyle(HubTheme.muted)
                .fixedSize(horizontal: false, vertical: true)
            Text("988 Suicide & Crisis Lifeline")
                .font(.inly(14, weight: .medium))
                .foregroundStyle(HubTheme.fg)
            VStack(alignment: .leading, spacing: 8) {
                action(String(localized: "Call 911"), url: "tel:911", hint: String(localized: "Call emergency services"))
                action(String(localized: "Call 988"), url: "tel:988", hint: String(localized: "Call the 988 Suicide and Crisis Lifeline"))
                action(String(localized: "Text 988"), url: "sms:988", hint: String(localized: "Text the 988 Suicide and Crisis Lifeline"))
                action(String(localized: "Veterans line"), url: "tel:988", hint: String(localized: "Call the Military and Veterans Crisis Line at 988, then press 1"))
            }
            Text("Military/Veterans Crisis Line: dial 988 then press 1")
                .font(.inly(14, weight: .regular))
                .foregroundStyle(HubTheme.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .hubGlass(.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func action(_ title: String, url: String, hint: String) -> some View {
        Button {
            // WebPipe everywhere: Firewall-gated link check (crisis lines 911/988 only on tel:/sms:).
            if let link = URL(string: url) { openURL.callFirewallChecked(link) }
        } label: {
            Text(title)
                .font(.inly(15, weight: .medium))
                .foregroundStyle(HubTheme.fg)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 4)
                .contentShape(Rectangle())
        }
        .buttonStyle(HubPressStyle())
        .accessibilityLabel(hint)
    }
}

struct BloodbookOfferCard: View {
    var onOpen: () -> Void
    var onDismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Bloodbook is here if you want a slower room.")
                .font(.inly(15, weight: .regular))
                .foregroundStyle(HubTheme.fg)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 12) {
                Button("Open Bloodbook", action: onOpen)
                    .buttonStyle(HubPressStyle())
                    .font(.inly(14, weight: .medium))
                    .foregroundStyle(HubTheme.fg)
                Button("Not now", action: onDismiss)
                    .buttonStyle(HubPressStyle())
                    .font(.inly(14, weight: .regular))
                    .foregroundStyle(HubTheme.muted)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .hubGlass(.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

struct HealthPermissionCard: View {
    var onConnect: () -> Void
    var onDismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Connect Apple Health in Settings if you want a summary on this iPhone. Nothing is sent off the device.")
                .font(.inly(15, weight: .regular))
                .foregroundStyle(HubTheme.fg)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 12) {
                Button("Open Settings", action: onConnect)
                    .buttonStyle(HubPressStyle())
                    .font(.inly(14, weight: .medium))
                    .foregroundStyle(HubTheme.fg)
                Button("Not now", action: onDismiss)
                    .buttonStyle(HubPressStyle())
                    .font(.inly(14, weight: .regular))
                    .foregroundStyle(HubTheme.muted)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .hubGlass(.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

struct StateOfMindConfirmCard: View {
    var onConfirm: (Double) -> Void
    var onDismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Save a State of Mind entry to Apple Health? Choose how this felt. Inly will not guess.")
                .font(.inly(15, weight: .regular))
                .foregroundStyle(HubTheme.fg)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Button("Unpleasant") { onConfirm(-0.5) }
                Button("Neutral") { onConfirm(0) }
                Button("Pleasant") { onConfirm(0.5) }
            }
            .font(.inly(14, weight: .medium))
            .foregroundStyle(HubTheme.fg)
            .buttonStyle(HubPressStyle())
            Button("Don't save", action: onDismiss)
                .font(.inly(14, weight: .regular))
                .foregroundStyle(HubTheme.muted)
                .buttonStyle(HubPressStyle())
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .hubGlass(.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

struct WalkNudgeCard: View {
    var weekMinutes: Int? = nil
    var onDismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("A short walk")
                .font(.inly(15, weight: .semibold))
                .foregroundStyle(HubTheme.fg)
            Text(WalkNudge.body)
                .font(.inly(15, weight: .regular))
                .foregroundStyle(HubTheme.fg)
                .fixedSize(horizontal: false, vertical: true)
            if let extra = WalkNudge.healthLine(weekMinutes: weekMinutes) {
                Text(extra)
                    .font(.inly(13, weight: .regular))
                    .foregroundStyle(HubTheme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button("Not now", action: onDismiss)
                .buttonStyle(HubPressStyle())
                .font(.inly(14, weight: .regular))
                .foregroundStyle(HubTheme.muted)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .hubGlass(.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("A short walk. \(WalkNudge.body)")
    }
}

struct RememberConfirmCard: View {
    var text: String
    var onConfirm: () -> Void
    var onDismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Remember this?")
                .font(.inly(15, weight: .semibold))
                .foregroundStyle(HubTheme.fg)
            Text(text)
                .font(.inly(15, weight: .regular))
                .foregroundStyle(HubTheme.fg)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 12) {
                Button("Remember", action: onConfirm)
                    .buttonStyle(HubPressStyle())
                    .font(.inly(14, weight: .medium))
                    .foregroundStyle(HubTheme.fg)
                Button("Not now", action: onDismiss)
                    .buttonStyle(HubPressStyle())
                    .font(.inly(14, weight: .regular))
                    .foregroundStyle(HubTheme.muted)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .hubGlass(.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

struct MorningFollowUpCard: View {
    var becoming: String
    var step: String
    var onYes: () -> Void
    var onNotYet: () -> Void
    var onSkip: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Your step for today")
                .font(.inly(15, weight: .semibold))
                .foregroundStyle(HubTheme.fg)
            if !becoming.isEmpty {
                Text(becoming)
                    .font(.inly(13, weight: .regular))
                    .foregroundStyle(HubTheme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(step)
                .font(.inly(15, weight: .regular))
                .foregroundStyle(HubTheme.fg)
                .fixedSize(horizontal: false, vertical: true)
            Text("Did you take that step?")
                .font(.inly(14, weight: .regular))
                .foregroundStyle(HubTheme.muted)
            HStack(spacing: 12) {
                Button("Yes", action: onYes)
                Button("Not yet", action: onNotYet)
                Button("Skip", action: onSkip)
            }
            .buttonStyle(HubPressStyle())
            .font(.inly(14, weight: .medium))
            .foregroundStyle(HubTheme.fg)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .hubGlass(.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

struct StaleMemoryCard: View {
    var text: String
    var onStillTrue: () -> Void
    var onDismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Does this still hold?")
                .font(.inly(15, weight: .semibold))
                .foregroundStyle(HubTheme.fg)
            Text(text)
                .font(.inly(15, weight: .regular))
                .foregroundStyle(HubTheme.fg)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 12) {
                Button(action: onStillTrue) {
                    Text("Still true").frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                }
                    .buttonStyle(HubPressStyle())
                    .font(.inly(14, weight: .medium))
                    .foregroundStyle(HubTheme.fg)
                Button(action: onDismiss) {
                    Text("I'll review it").frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                }
                    .buttonStyle(HubPressStyle())
                    .font(.inly(14, weight: .regular))
                    .foregroundStyle(HubTheme.muted)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .hubGlass(.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}
