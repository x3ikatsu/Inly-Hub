// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Apple-like Work Focus surfaces: after-hours stand-in for Bloodbook, and a Privacy setting.

import SwiftUI

/// Shown on the H3r tab while Work Focus is on. No Bloodbook or RR art, no glow.
struct WorkFocusAfterHoursView: View {
    var onTalk: () -> Void

    var body: some View {
        #if INLY_ADMIN
        legacy
        #else
        // 271074 calm After hours (houses mockup 01). VoiceOver keeps all three sentences.
        CalmAfterHours(onTalk: onTalk)
        #endif
    }

    private var legacy: some View {
        VStack(spacing: 20) {
            Spacer()
            Image(systemName: "moon.haze")
                .font(.inlyText(36, weight: .light, admin: .system(size: 36, weight: .light)))
                .foregroundStyle(HubTheme.mark)
                .accessibilityHidden(true)
            Text(WorkFocusCopy.afterHoursTitle)
                .font(.inly(28, weight: .semibold))
                .foregroundStyle(Color.white)
            Text(WorkFocusCopy.afterHoursBody)
                .font(.inly(17))
                .foregroundStyle(Color.white.opacity(0.86))
                .multilineTextAlignment(.center)
            Text(WorkFocusCopy.afterHoursDetail)
                .font(.inly(15))
                .foregroundStyle(HubTheme.muted)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 8)
            Button(WorkFocusCopy.talk, action: onTalk)
                .font(.inly(17, weight: .semibold))
                .foregroundStyle(Color.white)
                .padding(.horizontal, 22)
                .padding(.vertical, 12)
                .background(HubTheme.mark, in: Capsule())
                .accessibilityIdentifier("work-focus-talk")
            Spacer()
        }
        .padding(.horizontal, 32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(HubTheme.bg.ignoresSafeArea())
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("work-focus-after-hours")
        .accessibilityLabel("\(WorkFocusCopy.afterHoursTitle). \(WorkFocusCopy.afterHoursBody) \(WorkFocusCopy.afterHoursDetail)")
    }
}

struct WorkFocusSettingsSection: View {
    @State private var store = WorkFocusStore.shared

    var body: some View {
        Section {
            LabeledContent(WorkFocusCopy.settingsTitle, value: store.isActive ? WorkFocusCopy.statusOn : WorkFocusCopy.statusOff)
                .accessibilityIdentifier("work-focus-status")
        } header: {
            Text(WorkFocusCopy.settingsTitle)
        } footer: {
            Text(WorkFocusCopy.settingsFooter)
        }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("inly.workFocus.didChange"))) { _ in
            store.reload()
        }
    }
}
