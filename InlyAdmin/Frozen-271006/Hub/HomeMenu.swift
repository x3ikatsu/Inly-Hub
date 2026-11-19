import SwiftUI

struct HomeMenu: View {
    var username: String
    var handle: String
    var discover: Int
    var onProfile: () -> Void
    var onAbout: () -> Void
    var onSettings: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                HStack {
                    ZStack {
                        Text("\(discover)")
                            .font(.system(size: 14, weight: .semibold))
                            .frame(maxWidth: .infinity)
                    }
                    .frame(width: 36, height: 36)
                    .background(.white.opacity(0.1), in: Circle())
                    .overlay(Circle().stroke(.white.opacity(0.18), lineWidth: 0.5))
                    .accessibilityLabel("\(discover) to discover")
                    Spacer()
                }
                Button(action: onProfile) {
                    VStack(spacing: 6) {
                        ZStack {
                            Circle()
                                .fill(.black.opacity(0.35))
                                .overlay(Circle().stroke(.white.opacity(0.28), lineWidth: 0.5))
                            TwoStrokeLogo()
                                .frame(width: 18, height: 18)
                        }
                        .frame(width: 36, height: 36)
                        VStack(spacing: 1) {
                            Text(username)
                                .font(.system(size: 12, weight: .semibold))
                                .tracking(0.5)
                                .foregroundStyle(HubTheme.fg)
                            Text(handle)
                                .font(.system(size: 10, weight: .medium))
                                .tracking(0.3)
                                .foregroundStyle(HubTheme.muted)
                        }
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(username), \(handle). Profile")
            }
            .frame(height: 92)
            .padding(.horizontal, 18)

            insetRule

            Button(action: onProfile) {
                Text("Profile")
                    .font(.system(size: 13, weight: .medium))
                    .tracking(1.2)
                    .foregroundStyle(.white.opacity(0.78))
                    .frame(maxWidth: .infinity)
                    .frame(height: 46)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Profile")

            insetRule

            Button(action: onAbout) {
                TwoStrokeLogo()
                    .frame(width: 22, height: 22)
                    .frame(maxWidth: .infinity)
                    .frame(height: 46)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("About")

            insetRule

            Button(action: onSettings) {
                SettingsMark()
                    .foregroundStyle(.white.opacity(0.78))
                    .frame(maxWidth: .infinity)
                    .frame(height: 46)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Settings")
        }
        .padding(.vertical, 14)
    }

    private var insetRule: some View {
        Rectangle()
            .fill(.white.opacity(0.22))
            .frame(width: 80, height: 1)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 4)
    }
}
