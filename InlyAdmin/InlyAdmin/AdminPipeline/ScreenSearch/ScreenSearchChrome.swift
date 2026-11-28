// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Inly Admin find-on-this-screen chrome: thin glowing red on black find bar,
// a toolbar-style magnifier when the keyboard is down, and highlight rings.
// Admin-only; not compiled into the public app.

#if !INLY_ADMIN
#error("InlyAdmin/ code is admin-only: it must be built by the InlyAdmin target with INLY_ADMIN defined.")
#endif

import SwiftUI
import UIKit

/// Hooked from HubRootView under `#if INLY_ADMIN`. Public app compiles this out.
struct ScreenSearchHost: ViewModifier {
    func body(content: Content) -> some View {
        content.background(ScreenSearchInstaller().frame(width: 0, height: 0).allowsHitTesting(false).accessibilityHidden(true))
    }
}

final class ScreenSearchPassthroughWindow: UIWindow {
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        // SwiftUI draws the magnifier and the find bar inside the hosting view, so UIKit
        // reports the hosting view itself for a tap on them. Rejecting the hosting view
        // made the magnifier untappable. Only the drawn controls take touches; every
        // other point falls through to the app underneath.
        let session = ScreenSearchSession.shared
        let target = session.isOpen ? session.barRect : session.magnifierRect
        guard !target.isEmpty, target.insetBy(dx: -6, dy: -6).contains(point) else { return nil }
        let hit = super.hitTest(point, with: event)
        return hit == self ? nil : hit
    }
}

private struct ScreenSearchInstaller: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> ScreenSearchInstallController {
        ScreenSearchInstallController()
    }
    func updateUIViewController(_ uiViewController: ScreenSearchInstallController, context: Context) {}
}

final class ScreenSearchInstallController: UIViewController {
    private var searchWindow: ScreenSearchPassthroughWindow?

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        view.isUserInteractionEnabled = false
        installWindow()
        ScreenSearchSession.shared.hookIfNeeded()
        ScreenSearchSession.shared.refreshMagnifierPlacement()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        ScreenSearchSession.shared.refreshMagnifierPlacement()
    }

    private func installWindow() {
        guard searchWindow == nil else { return }
        // 271077: reuse the session's window if the installer was rebuilt; never make a second one.
        if let existing = ScreenSearchSession.shared.chromeWindowStrong {
            existing.isHidden = false
            searchWindow = existing as? ScreenSearchPassthroughWindow
            ScreenSearchSession.shared.chromeWindow = existing
            ScreenSearchSession.shared.trace("installer reused window")
            return
        }
        let scene = view.window?.windowScene
            ?? UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first
        guard let scene else { return }
        let window = ScreenSearchPassthroughWindow(windowScene: scene)
        window.windowLevel = UIWindow.Level.normal + 8
        window.backgroundColor = .clear
        let host = UIHostingController(rootView: ScreenSearchChrome())
        host.view.backgroundColor = .clear
        window.rootViewController = host
        window.isHidden = false
        searchWindow = window
        ScreenSearchSession.shared.chromeWindow = window
        ScreenSearchSession.shared.chromeWindowStrong = window
        ScreenSearchSession.shared.trace("installer made window")
        ScreenSearchSession.shared.ignoreView = host.view
    }
}

private struct ScreenSearchChrome: View {
    @Bindable private var session = ScreenSearchSession.shared
    @FocusState private var findFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .top) {
            if session.isOpen {
                highlights
                bar
                    .padding(.horizontal, 12)
                    .padding(.top, 4)
                    .padding(.bottom, 8)
                    .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
            } else {
                magnifier
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .ignoresSafeArea()
        .animation(reduceMotion ? .easeOut(duration: 0.15) : AdminTheme.ease, value: session.isOpen)
        .onChange(of: session.focusTick) { _, _ in
            if session.isOpen { findFocused = true }
        }
        .onChange(of: session.isOpen) { _, open in
            if open {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { findFocused = true }
            } else {
                findFocused = false
            }
        }
    }

    private var magnifier: some View {
        HStack {
            Spacer()
            Button {
                session.open(haptic: false)
            } label: {
                // 18 Nov evening: matches the header's other buttons (Back, More): the same 44 pt glass
                // circle and white 15 pt symbol. The old dark fill with a glowing red ring was not an
                // active state (the magnifier is hidden while the find bar is open), so the ring is gone.
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .contentShape(Circle())
                    .hubGlass(.regular, in: Circle(), interactive: true)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Find on this screen")
            .accessibilityIdentifier("inly.screenSearch.magnifier")
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { session.magnifierRect = $0 }
            .padding(.trailing, session.magnifierTrailing)
            .padding(.top, session.magnifierTop)
        }
        .frame(maxWidth: .infinity, alignment: .top)
    }

    private var bar: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(AdminTheme.lineHot)
                    .accessibilityHidden(true)
                TextField("", text: Binding(
                    get: { session.query },
                    set: { session.setQuery($0) }
                ), prompt: Text("Find on this screen").foregroundStyle(AdminTheme.muted))
                    .font(AdminTheme.text(16))
                    .foregroundStyle(AdminTheme.fg)
                    .tint(AdminTheme.lineHot)
                    .focused($findFocused)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                    .accessibilityLabel("Find on this screen")
                    .accessibilityIdentifier("inly.screenSearch.field")
                Text(session.matchLabel)
                    .font(AdminTheme.mono(11, weight: .medium))
                    .foregroundStyle(AdminTheme.muted)
                    .frame(minWidth: 64, alignment: .trailing)
                    .accessibilityLabel(session.matchLabel)
                Button {
                    session.previousMatch()
                } label: {
                    Image(systemName: "chevron.up")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(session.hits.isEmpty ? AdminTheme.dim : AdminTheme.fg)
                        .frame(width: 32, height: 32)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(session.hits.isEmpty)
                .accessibilityLabel("Previous match")
                Button {
                    session.nextMatch()
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(session.hits.isEmpty ? AdminTheme.dim : AdminTheme.fg)
                        .frame(width: 32, height: 32)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(session.hits.isEmpty)
                .accessibilityLabel("Next match")
                Button {
                    session.close()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(AdminTheme.fg)
                        .frame(width: 32, height: 32)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close find")
            }
            .padding(.leading, 12)
            .padding(.trailing, 6)
            .padding(.vertical, 4)
            .background(AdminTheme.bg.opacity(0.94), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(AdminTheme.lineHot.opacity(0.9), lineWidth: 0.7)
                    .shadow(color: AdminTheme.lineHot.opacity(0.65), radius: 5)
            )
        }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { session.barRect = $0 }
        .padding(.top, session.chromeSafeTop + 8)
    }

    private var highlights: some View {
        GeometryReader { _ in
            ForEach(Array(session.hits.enumerated()), id: \.element.id) { index, hit in
                let current = index == session.currentIndex
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .stroke(current ? AdminTheme.lineCore : AdminTheme.lineHot, lineWidth: current ? 1.6 : 1)
                    .shadow(color: (current ? AdminTheme.lineCore : AdminTheme.lineHot).opacity(current ? 0.9 : 0.55), radius: current ? 6 : 3)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(AdminTheme.lineHot.opacity(current ? 0.22 : 0.10))
                    )
                    .frame(width: max(hit.rect.width + 6, 8), height: max(hit.rect.height + 4, 8))
                    .position(x: hit.rect.midX, y: hit.rect.midY)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}
