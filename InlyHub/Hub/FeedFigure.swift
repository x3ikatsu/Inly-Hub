import SwiftUI

struct AsphaltPlate: View {
    var wet = false
    var body: some View {
        ZStack {
            LinearGradient(
                colors: wet
                    ? [Color(white: 0.08), Color(white: 0.05), Color(white: 0.03)]
                    : [Color(white: 0.10), Color(white: 0.06), Color(white: 0.04)],
                startPoint: .top,
                endPoint: .bottom
            )
            RadialGradient(
                colors: [HubTheme.mark.opacity(wet ? 0.28 : 0.42), .clear],
                center: UnitPoint(x: 0.48, y: 0.70),
                startRadius: 4,
                endRadius: 180
            )
            GeometryReader { g in
                Capsule()
                    .fill(HubTheme.mark)
                    .frame(width: 5)
                    .mask(
                        VStack(spacing: 18) {
                            ForEach(0..<8, id: \.self) { _ in
                                Rectangle().frame(height: 28)
                            }
                        }
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .clipped()
        .accessibilityHidden(true)
    }
}

#if !INLY_ADMIN
struct FeedFigure: View {
    var id: FigureID
    var onOpen: (FigureID) -> Void
    var body: some View {
        Button {
            onOpen(id)
        } label: {
            AsphaltPlate(wet: id == .wet)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .buttonStyle(.plain)
        .frame(width: 128, height: 102)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(.white.opacity(0.1), lineWidth: 0.5)
        )
        .frame(maxWidth: .infinity)
        .padding(.top, 18)
        .accessibilityLabel("Expand image")
    }
}
#endif

struct FigureLightbox: View {
    var id: FigureID
    var onClose: () -> Void
    var body: some View {
        Button(action: onClose) {
            ZStack {
                Color.black.opacity(0.72)
                AsphaltPlate(wet: id == .wet)
                    .aspectRatio(5 / 4, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .padding(.horizontal, 28)
                    .padding(.top, 72)
                    .padding(.bottom, 120)
            }
        }
        .buttonStyle(.plain)
        .ignoresSafeArea()
        .accessibilityLabel("Close image")
    }
}
