import SwiftUI

@MainActor
@Observable
final class HubModel {
    var tab: HubTab = .home
    var mini = false
    var logoHidden = false
    var refreshN: CGFloat = 0
    var refreshLive = false
    var refreshPulse = false
    private var refreshTask: Task<Void, Never>?
    /// Current H3r wing (Bloodbook or RR). Remembered when leaving the tab; not a dismissable overlay.
    var herSplit: HerPick = .bb
    var luvSplit: LuvPick?
    var menu = false
    /// pub-profile-popover: the floating profile card above the tab bar.
    var profileMenu = false
    /// Global frame of the profile entry in the tab bar accessory (the card's anchor).
    var profileEntryFrame: CGRect = .zero
    var sheet: HubSheet?
    var badge = false
    var figure: FigureID?
    var menuHighlight: HomeMenuItem?
    var menuFrames: [HomeMenuItem: CGRect] = [:]
    /// DEBUG: absolute x in the dock stack, used to play a scrub for recordings.
    var debugScrubX: CGFloat? = nil
    @ObservationIgnored private var miniSettleTask: Task<Void, Never>?

    var username: String = IntroMemory.savedName
    /// Profile subtitle (bio), photo: the same store the Profile sheet reads, kept live.
    var userBio: String = IntroMemory.bio
    var profilePhoto: UIImage? = IntroMemory.loadPhoto()
    @ObservationIgnored private var profileObserver: NSObjectProtocol?

    init() {
        profileObserver = NotificationCenter.default.addObserver(forName: .inlyProfileChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshProfile() }
        }
    }

    /// Re-read name, bio and photo after the Profile sheet saves (or on return to the app).
    func refreshProfile() {
        let name = IntroMemory.savedName
        if name != username { username = name }
        let bio = IntroMemory.bio
        if bio != userBio { userBio = bio }
        profilePhoto = IntroMemory.loadPhoto()
    }
    /// True while the companion covers the hub (used for the unread dot).
    var chatOpen = false

    var canSwipeToChat: Bool {
        tab == .home && sheet == nil && !menu && !profileMenu && luvSplit == nil && figure == nil
    }

    func inlyReplied() {
        if !chatOpen { badge = true }
    }


    var showLogo: Bool { tab == .home && sheet == nil && !menu && !logoHidden }

    func select(_ next: HubTab) {
        ResponseClock.tap("dock")
        apply(.none)
        mini = false
        logoHidden = false
        tab = next
        DispatchQueue.main.async { ResponseClock.shown("dock") }
    }

    func closeOverlays() {
        if menu || luvSplit != nil { apply(.none) }
    }

    func dismissPane() {
        apply(.none)
    }

    func showAbout() { apply(.about) }
    func showSettings() {
        ResponseClock.tap("settings")
        apply(.settings)
        DispatchQueue.main.async { ResponseClock.shown("settings") }
    }
    func showProfile() { apply(.profile) }

    /// Tap on the profile entry: the card grows out of it (light haptic). Tapping again closes it.
    func toggleProfileMenu() {
        if profileMenu { closeProfileMenu(); return }
        apply(.none)
        HubHaptics.open()
        profileMenu = true
    }

    func closeProfileMenu() { profileMenu = false }

    func pickHer(_ pick: HerPick) {
        apply(.her(pick))
        mini = false
    }

    func pickLuv(_ pick: LuvPick) {
        apply(.luv(pick))
        mini = false
    }

    func holdHome() {
        tab = .home
        apply(.menu)
        badge = false
        mini = false
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    func holdLuv() {
        tab = .luv
        apply(.luv(.a))
        mini = false
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    func holdHer() {
        tab = .her
        apply(.her(.bb))
        mini = false
        logoHidden = true
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    /// Navigate to Bloodbook only. Does not change Bloodbook itself.
    func openBloodbook() {
        tab = .her
        apply(.her(.bb))
        mini = false
        logoHidden = true
        WeeklyCheckInStore.shared.noteFreeStart()
    }

    private func apply(_ overlay: HubOverlay) {
        switch overlay {
        case .none:
            menu = false
            profileMenu = false
            menuHighlight = nil
            sheet = nil
            luvSplit = nil
        case .menu:
            menu = true
            menuHighlight = nil
            sheet = nil
            luvSplit = nil
        case .about:
            menu = false
            sheet = .about
            luvSplit = nil
        case .settings:
            menu = false
            sheet = .settings
            luvSplit = nil
        case .profile:
            menu = false
            sheet = .profile
            luvSplit = nil
        case .her(let pick):
            menu = false
            sheet = nil
            herSplit = pick
            luvSplit = nil
        case .luv(let pick):
            menu = false
            sheet = nil
            luvSplit = pick
        }
    }

    /// Called on every scroll frame. Writes only on a real change: an @Observable write notifies even when the value
    /// is the same, and these used to re-render HubRootView (and the chat behind it) on every frame of a scroll or
    /// a pull-to-refresh (Ry t839u: "no hitches"; measured with TESTING/assets/pull_trace_check.py).
    func handleScroll(offset: CGFloat, delta: CGFloat) {
        if menu || luvSplit != nil { return }
        if offset < 12 {
            setLogoHidden(false)
            expandDock()
            return
        }
        if delta > 6 {
            if tab == .home && sheet == nil { setLogoHidden(true) }
            collapseDock()
        } else if delta < -6 {
            if tab == .home && sheet == nil { setLogoHidden(false) }
            expandDock()
        }
    }

    func setLogoHidden(_ v: Bool) { if logoHidden != v { logoHidden = v } }

    @ObservationIgnored private var lastCollapse: ContinuousClock.Instant = .now

    /// Scroll-down shrinks the dock to a circular pill. Scrolling up, tapping
    /// the pill, or a brief pause springs it back — like iOS 26 .onScrollDown.
    /// One settle task per collapse (not one per scroll frame): it springs back 480 ms after the last scroll-down.
    func collapseDock() {
        if !mini { mini = true }
        lastCollapse = .now
        guard miniSettleTask == nil else { return }
        miniSettleTask = Task { @MainActor in
            while !Task.isCancelled {
                let wait = lastCollapse + .milliseconds(480) - .now
                if wait <= .zero { break }
                try? await Task.sleep(for: wait)
            }
            guard !Task.isCancelled else { return }
            miniSettleTask = nil
            mini = false
        }
    }

    func expandDock() {
        miniSettleTask?.cancel()
        miniSettleTask = nil
        if mini { mini = false }
    }

#if DEBUG
    func debugSetMini(_ on: Bool) {
        miniSettleTask?.cancel()
        miniSettleTask = nil
        mini = on
    }
#endif

    /// Pull-to-refresh from src/components/hub/refresh.ts (arm 8% / min 56, hold 900, unfold 1100, pulse 2400).
    func pullRefresh(dy: CGFloat, fieldH: CGFloat) {
        guard tab == .home, sheet == nil, !menu, !refreshPulse else { return }
        let arm = max(56, fieldH * 0.08)
        refreshN = min(1, max(0, dy) / arm)
        refreshLive = refreshN > 0
        if refreshLive { logoHidden = false }
    }

    func endRefresh() {
        guard tab == .home, sheet == nil else {
            cancelRefresh()
            return
        }
        refreshLive = false
        if refreshN >= 1 {
            fireRefreshPulse()
        } else {
            refreshN = 0
        }
    }

    func cancelRefresh() {
        refreshTask?.cancel()
        refreshTask = nil
        refreshN = 0
        refreshLive = false
        refreshPulse = false
    }

    private func fireRefreshPulse() {
        refreshTask?.cancel()
        refreshPulse = true
        refreshN = 1
        HubHaptics.success()   // pub-profile-popover haptics: a refresh landed
        refreshTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(900))
            guard !Task.isCancelled else { return }
            withAnimation(.timingCurve(0.4, 0, 0.18, 1, duration: 1.1)) {
                refreshN = 0
            }
            try? await Task.sleep(for: .milliseconds(1500))
            guard !Task.isCancelled else { return }
            refreshPulse = false
        }
    }
}
