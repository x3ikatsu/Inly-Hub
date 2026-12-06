// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Inline transcript card. It is not a sheet. Tune InlySuggestionCardMetrics.

#if !INLY_ADMIN
import CoreGraphics
import SwiftUI

/// Radius, hairline, and the springs that bring the card in and scroll the transcript up.
enum InlySuggestionCardMetrics {
    static let cornerRadius: CGFloat = 22
    static let hairline: CGFloat = 0.5
    static let appearResponse: Double = 0.44
    static let appearDamping: Double = 0.86
    static let scrollResponse: Double = 0.5
    static let scrollDamping: Double = 0.9

    static let hairlineColor = Color.white.opacity(0.14)

    static var appear: Animation { .spring(response: appearResponse, dampingFraction: appearDamping) }
    static var scroll: Animation { .spring(response: scrollResponse, dampingFraction: scrollDamping) }
    static var fade: Animation { HubMotion.fade }

    static func motion(_ reduceMotion: Bool, scrolling: Bool = false) -> Animation {
        if reduceMotion { return fade }
        return scrolling ? scroll : appear
    }
}

/// One suggestion under the message that prompted it. OK is the only control that starts the action.
struct InlySuggestionCard: View {
    var title: String
    var reason: String
    var onAccept: () -> Void
    var onDismiss: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                Text(title)
                    .font(.inly(20, weight: .bold))
                    .foregroundStyle(HubTheme.fg)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .lineLimit(typeSize.isAccessibilitySize ? 6 : 3)
                    .fixedSize(horizontal: false, vertical: true)
                Text(reason)
                    .font(.inly(15, weight: .regular))
                    .foregroundStyle(HubTheme.muted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .lineLimit(typeSize.isAccessibilitySize ? 6 : 3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 16)
            .padding(.top, 16)
            .padding(.bottom, 14)

            Rectangle()
                .fill(InlySuggestionCardMetrics.hairlineColor)
                .frame(height: InlySuggestionCardMetrics.hairline)
                .accessibilityHidden(true)

            Button(action: onAccept) {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark")
                    Text("OK")
                }
                .font(.inly(17, weight: .semibold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .frame(minHeight: 48)
                .contentShape(Rectangle())
            }
            .buttonStyle(HubPressStyle())
            .accessibilityIdentifier("suggestionCard.ok")
        }
        .background { fill }
        .clipShape(shape)
        .shadow(color: .black.opacity(0.28), radius: 10, y: 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title). \(reason)")
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("OK starts this step.")
        .accessibilityAction { onAccept() }
        .accessibilityAction(named: "OK") { onAccept() }
        .accessibilityAction(.escape) { onDismiss() }
        .accessibilityIdentifier("suggestionCard")
        .onAppear { InlySuggestHaptics.cardAppeared() }
    }

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: InlySuggestionCardMetrics.cornerRadius, style: .continuous)
    }

    private var fill: some View {
        ZStack {
            shape.fill(Color.black)
            shape.fill(InlySurface.nearSolidDark)
        }
    }
}
#endif
