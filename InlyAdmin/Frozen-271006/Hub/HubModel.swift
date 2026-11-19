import SwiftUI

@MainActor
@Observable
final class HubModel {
    var tab: HubTab = .home
    var mini = false
    var logoHidden = false
    var herSplit: HerPick?
    var luvSplit: LuvPick?
    var menu = false
    var sheet: HubSheet?
    var badge = true
    var figure: FigureID?

    /// True while the Inly chat covers the screen.
    var chatOpen = false

    var username: String = "Ry"
    var handle: String = "@ryluvh3r"
    var discover: Int = 3

    var showLogo: Bool { tab == .home && sheet == nil && !menu && !logoHidden }

    func select(_ next: HubTab) {
        apply(.none)
        mini = false
        logoHidden = false
        tab = next
    }

    func closeOverlays() {
        if menu || herSplit != nil || luvSplit != nil { apply(.none) }
    }

    func showAbout() { apply(.about) }
    func showSettings() { apply(.settings) }
    func showProfile() { apply(.profile) }

    /// Home tab, nothing layered on top: the feed can be swiped left into the chat.
    var canSwipeToChat: Bool {
        tab == .home && sheet == nil && !menu && herSplit == nil && luvSplit == nil && figure == nil
    }

    /// Inly answered. Light the dot on the Home tab unless the chat is in front.
    func inlyReplied() {
        if !chatOpen { badge = true }
    }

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

    private func apply(_ overlay: HubOverlay) {
        switch overlay {
        case .none:
            menu = false
            sheet = nil
            herSplit = nil
            luvSplit = nil
        case .menu:
            menu = true
            sheet = nil
            herSplit = nil
            luvSplit = nil
        case .about:
            menu = false
            sheet = .about
            herSplit = nil
            luvSplit = nil
        case .settings:
            menu = false
            sheet = .settings
            herSplit = nil
            luvSplit = nil
        case .profile:
            menu = false
            sheet = .profile
            herSplit = nil
            luvSplit = nil
        case .her(let pick):
            menu = false
            sheet = nil
            herSplit = pick
            luvSplit = nil
        case .luv(let pick):
            menu = false
            sheet = nil
            herSplit = nil
            luvSplit = pick
        }
    }

    func handleScroll(offset: CGFloat, delta: CGFloat) {
        if menu { return }
        if offset < 12 {
            logoHidden = false
            mini = false
            return
        }
        if delta > 6 {
            if tab == .home && sheet == nil { logoHidden = true }
            mini = true
        } else if delta < -6 {
            if tab == .home && sheet == nil { logoHidden = false }
            mini = false
        }
    }
}
