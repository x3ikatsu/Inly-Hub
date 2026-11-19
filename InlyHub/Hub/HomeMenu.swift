import SwiftUI

enum HomeMenuItem: Equatable {
    case profile, about, settings
}

/// Liquid Glass context-menu panel that grows out of the Home tab.
/// Icon on the left, label on the right, one row per action — like the
/// native iOS 26 menu and the Grok + menu.
struct HomeMenu: View {
    var username: String
    var onProfile: () -> Void
    var onAbout: () -> Void
    var onSettings: () -> Void
    var highlighted: HomeMenuItem? = nil
    var onRowFrames: (([HomeMenuItem: CGRect]) -> Void)? = nil

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        VStack(spacing: 0) {
            row(.profile, title: "Profile", detail: profileDetail, system: "person", action: onProfile) {
                Image(systemName: "person")
                    .font(.system(size: 17, weight: .regular))
            }
            insetRule
            row(.about, title: "About", system: nil, action: onAbout) {
                TwoStrokeLogo()
                    .frame(width: 20, height: 20)
            }
            insetRule
            row(.settings, title: "Settings", system: "slider.horizontal.3", action: onSettings) {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 17, weight: .regular))
            }
        }
        .padding(.vertical, 6)
        .frame(width: 252)
        .background { chrome }
        .onPreferenceChange(HomeMenuFrameKey.self) { onRowFrames?($0) }
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .contain)
    }

    private var profileDetail: String? {
        let name = username.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? nil : name
    }

    private var insetRule: some View {
        Rectangle()
            .fill(Color.white.opacity(0.12))
            .frame(height: 1 / 3)
            .padding(.leading, 48)
            .padding(.trailing, 12)
    }

    @ViewBuilder
    private var chrome: some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        if reduceTransparency {
            shape.fill(Color(red: 28 / 255, green: 28 / 255, blue: 30 / 255))
                .overlay(shape.strokeBorder(Color.white.opacity(0.22), lineWidth: 0.5))
        } else {
            shape.fill(Color.clear)
                .hubGlass(.regular, in: shape)
        }
    }

    private func row<Icon: View>(
        _ item: HomeMenuItem,
        title: String,
        detail: String? = nil,
        system: String?,
        action: @escaping () -> Void,
        @ViewBuilder icon: () -> Icon
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                icon()
                    .foregroundStyle(HubTheme.fg)
                    .frame(width: 22, height: 22)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.inly(17))
                        .foregroundStyle(HubTheme.fg)
                    if let detail {
                        Text(detail)
                            .font(.inly(13, weight: .medium))
                            .foregroundStyle(HubTheme.muted)
                    }
                }
                Spacer(minLength: 8)
            }
            .padding(.horizontal, 14)
            .frame(height: detail == nil ? 44 : 52)
            .background {
                if highlighted == item {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.white.opacity(0.14))
                        .padding(.horizontal, 4)
                        .padding(.vertical, 2)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(detail.map { "\(title), \($0)" } ?? title)
        .background(rowAnchor(item))
    }

    private func rowAnchor(_ item: HomeMenuItem) -> some View {
        GeometryReader { geo in
            Color.clear.preference(
                key: HomeMenuFrameKey.self,
                value: [item: geo.frame(in: .named("dockStack"))]
            )
        }
    }
}

private struct HomeMenuFrameKey: PreferenceKey {
    static var defaultValue: [HomeMenuItem: CGRect] = [:]
    static func reduce(value: inout [HomeMenuItem: CGRect], nextValue: () -> [HomeMenuItem: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { $1 })
    }
}
