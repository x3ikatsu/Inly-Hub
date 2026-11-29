import SwiftUI

@MainActor
@Observable
final class HubModel {
    var tab: HubTab = .home
    var mini = false
    /// nav-photos: InlyMiniTabBar's shrink on scroll, like iOS 26 .onScrollDown: scrolling down shrinks it to a circle
    /// that stays until you scroll back up, reach the top, tap it, or switch tabs.
    var barMini = false
    #if !INLY_ADMIN
    /// 271059 (Ry's recording: the middle button turned into a Home circle and the pill landed half off its tab).
    /// Switching tabs swaps the page inside one shared ScrollView, so its offset jumps; that jump read as a scroll
    /// down and minimized the bar mid-switch. Scroll changes right after a tab pick no longer minimize the bar.
    @ObservationIgnored var selectedAt = Date.distantPast
    #endif
    var logoHidden = false
    var refreshN: CGFloat = 0
    var refreshLive = false
    var refreshPulse = false
    private var refreshTask: Task<Void, Never>?
    /// Current H3r wing (Bloodbook or RR), or nil for the blank H3r root. pub-h3r-blank (Ry t925u, 20 Nov 2026): H3r
    /// opens blank like LUV and only goes into Bloodbook or RR when the user picks one (hold H3r, or a Bloodbook link).
    var herSplit: HerPick? = nil
    var luvSplit: LuvPick?
    var menu = false
    /// pub-profile-popover: the floating profile card above the tab bar.
    var profileMenu = false
    /// Global frame of the profile entry in the tab bar accessory (the card's anchor).
    var profileEntryFrame: CGRect = .zero
    /// nav-hold-menus: LUV's or H3r's hold menu (Home's hold menu is the profile card), and the tab it grows from.
    var holdMenu: HubTab? = nil
    var holdMenuAnchor: CGRect = .zero

    /// Hold a tab: Home opens the profile card; LUV and H3r open their own menu. Switches to that tab first, as Home did.
    func openHoldMenu(_ t: HubTab, anchor: CGRect) {
        // pub-nav-glass (Ry t928u): the hold's heavier haptic fires in the tab bar the instant the hold is recognised,
        // so nothing here plays a second one.
        if t == .home {
            profileEntryFrame = anchor
            if tab != .home { select(.home) }
            if !profileMenu { apply(.none); profileMenu = true }
            return
        }
        if tab != t { select(t) }
        apply(.none)
        holdMenuAnchor = anchor
        holdMenu = t
    }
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
        InlyMiniTabBar.navLog("select \(tab) -> \(next)")
        #if DEBUG && !INLY_ADMIN
        if next == .home, tab != .home { HomePerf.tap() }
        #endif
        apply(.none)
        mini = false
        barMini = false
        logoHidden = false
        // pub-h3r-blank: choosing H3r from the bar always lands on the blank H3r root. Bloodbook and RR keep their
        // state in the tree (HubRootView.herPage) and come back when picked.
        if next == .her { herSplit = nil }
        #if !INLY_ADMIN
        selectedAt = Date()
        #endif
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
            holdMenu = nil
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
    /// When the feed last moved (finger or momentum). Not observed, so writing it never redraws anything.
    @ObservationIgnored private(set) var lastScrollAt = Date.distantPast

    func handleScroll(offset: CGFloat, delta: CGFloat) {
        lastScrollAt = .now
        if menu || luvSplit != nil { return }
        if offset < 12 {
            setLogoHidden(false)
            expandDock()
            if barMini { barMini = false }
            return
        }
        #if !INLY_ADMIN
        if Date().timeIntervalSince(selectedAt) < 0.8 { return }   // the page swap, not the finger
        #endif
        if delta > 6 {
            if tab == .home && sheet == nil { setLogoHidden(true) }
            collapseDock()
            if !barMini { barMini = true; InlyMiniTabBar.navLog("barMini on offset=\(Int(offset)) delta=\(Int(delta)) tab=\(tab)") }
        } else if delta < -6 {
            if tab == .home && sheet == nil { setLogoHidden(false) }
            expandDock()
            if barMini { barMini = false }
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
