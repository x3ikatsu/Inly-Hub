// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// whole-hub (Ry: no confirmation steps; Inly Security, 29 Nov 2026: "for anything that deletes, like Zoey's memory,
// use a short undo toast instead of a confirm"): a destructive action runs at once from the user's point of view and
// shows a 5 s undo toast (Inter Tight on #000000, 0.5 pt hairline, no system blue). The data is only deleted when the
// toast expires. Undo cancels it. A newer destructive action commits the older one first, and so does the app going
// to the background, so a delete the user asked for is never silently lost.
// Turning on opt-in sharing is the one place that keeps its single consent screen (Security's other exception).

import SwiftUI

#if !INLY_ADMIN
@MainActor
@Observable
final class InlyUndo {
    static let shared = InlyUndo()

    struct Pending: Identifiable {
        let id = UUID()
        let label: String
        let commit: @MainActor () -> Void
    }

    /// How long the toast stays up before the delete really happens.
    nonisolated static let window: Double = 5

    private(set) var pending: Pending?
    @ObservationIgnored private var timer: Task<Void, Never>?

    /// Show the toast now; run `commit` (the real delete) only after `window` seconds unless Undo is tapped.
    func run(_ label: String, commit: @escaping @MainActor () -> Void) {
        flush()
        let item = Pending(label: label, commit: commit)
        HubHaptics.warning()
        withAnimation(HubTheme.navSnappy) { pending = item }
        timer = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(Self.window))
            guard !Task.isCancelled, let self, self.pending?.id == item.id else { return }
            withAnimation(HubTheme.navSnappy) { self.pending = nil }
            item.commit()
        }
    }

    func undo() {
        timer?.cancel()
        HubHaptics.select()
        withAnimation(HubTheme.navSnappy) { pending = nil }
    }

    /// Commit whatever is pending right now (a newer delete, or the app leaving the foreground).
    func flush() {
        timer?.cancel()
        guard let item = pending else { return }
        pending = nil
        item.commit()
    }
}

/// The toast. Attached to Hub's root and to every sheet (hubSheetChrome), so it shows above whatever is open.
struct InlyUndoToastHost: ViewModifier {
    @State private var undo = InlyUndo.shared
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .bottom) {
                if let item = undo.pending {
                    HStack(spacing: 16) {
                        Text(item.label)
                            .font(.inly(15))
                            .foregroundStyle(HubTheme.fg)
                            .lineLimit(2)
                        Spacer(minLength: 8)
                        Button("Undo") { undo.undo() }
                            .font(.inly(15, weight: .semibold))
                            .foregroundStyle(Color.white)
                            .frame(minWidth: 44, minHeight: 44)
                            .accessibilityIdentifier("undo.toast.undo")
                    }
                    .padding(.leading, 18)
                    .padding(.trailing, 8)
                    .frame(minHeight: 52)
                    .inlyBlackSurface(in: Capsule())
                    .padding(.horizontal, 16)
                    .padding(.bottom, NavGlass.height + NavGlass.bottomInset + 12)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("undo.toast")
                }
            }
            .onChange(of: scenePhase) { _, phase in
                if phase != .active { undo.flush() }
            }
    }
}
#endif
