import SwiftUI

struct CapsuleBar: View {
    @Bindable var model: HubModel
    @State private var swallowed = false

    var body: some View {
        Group {
            if let split = model.herSplit {
                HStack(spacing: 0) {
                    splitButton(.bb, selected: split == .bb) { TwinMark(letter: "B", heavy: split == .bb) }
                    splitButton(.rr, selected: split == .rr) { TwinMark(letter: "R", heavy: split == .rr) }
                }
            } else if let split = model.luvSplit {
                HStack(spacing: 0) {
                    ForEach(LuvPick.allCases) { pick in
                        Button {
                            model.pickLuv(pick)
                        } label: {
                            LuvGlyph(kind: pick, heavy: split == pick)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(split == pick ? HubTheme.fg : HubTheme.quiet)
                        .accessibilityLabel(pick.rawValue)
                    }
                }
            } else {
                HStack(spacing: 0) {
                    // Inly Admin: no LUV tab. LUV's UI lives in the public Inly app.
                    tabButton(.home) {
                        ZStack(alignment: .topTrailing) {
                            HomeMark(heavy: model.tab == .home)
                            if model.badge {
                                Circle()
                                    .fill(HubTheme.mark)
                                    .frame(width: 6, height: 6)
                                    .offset(x: 6, y: -4)
                            }
                        }
                    }
                    tabButton(.her) { HerMark(heavy: model.tab == .her) }
                }
            }
        }
        .animation(HubTheme.ease, value: model.tab)
        .animation(HubTheme.ease, value: model.herSplit)
        .animation(HubTheme.ease, value: model.luvSplit)
        .animation(HubTheme.ease, value: model.menu)
    }

    private func tabButton<L: View>(_ id: HubTab, @ViewBuilder label: () -> L) -> some View {
        let selected = model.tab == id
        return Button {
            if swallowed {
                swallowed = false
                return
            }
            model.select(id)
        } label: {
            label()
                .frame(width: 72, height: 36)
        }
        .buttonStyle(.plain)
        .foregroundStyle(selected ? HubTheme.fg : HubTheme.quiet)
        .accessibilityLabel(id == .luv ? "LUV" : id == .home ? "Home" : "H3r")
        .accessibilityAddTraits(selected ? .isSelected : [])
        .simultaneousGesture(
            LongPressGesture(minimumDuration: HubTheme.holdDuration)
                .onEnded { _ in
                    swallowed = true
                    switch id {
                    case .home: model.holdHome()
                    case .luv: model.holdLuv()
                    case .her: model.holdHer()
                    }
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(350))
                        swallowed = false
                    }
                }
        )
    }

    private func splitButton<L: View>(_ pick: HerPick, selected: Bool, @ViewBuilder label: () -> L) -> some View {
        Button {
            model.pickHer(pick)
        } label: {
            label()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .buttonStyle(.plain)
        .foregroundStyle(selected ? HubTheme.fg : HubTheme.quiet)
        .accessibilityLabel(pick == .bb ? "BB" : "RR")
    }
}
