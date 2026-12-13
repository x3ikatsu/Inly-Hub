// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// h3r-tab-redo (Ry, 29 Nov 2026): the H3r world. Not a feed: one title at a time, no likes, no comments, and no
// swiping to another video. Slide up and the preview sits at the top with its details below (Read more). Previews
// run 5-15 min and play landscape full screen when the phone turns. They stream from Inly's own server later; no
// outside host is ever used. Books, if a title has one, are read by swiping sideways.
// Until a real title exists, H3r shows a calm empty state. Title, price and how long a title stays up are still
// placeholders in Marketing's stills, so none of that is shipped as copy.
// Public InlyHub only (Admin compiles this folder, so the whole file is behind !INLY_ADMIN).

#if !INLY_ADMIN
import AVKit
import CoreText
import SwiftUI
import UIKit

// MARK: - Content

/// One title on H3r. Every field is real data from Inly's own server, or nil. Nothing here is a placeholder.
struct H3rTitle: Identifiable, Equatable, Sendable {
    var id: String
    /// The title as Ry names it.
    var name: String
    /// This title's own typeface (each title gets its own face, bundled with its licence). nil draws the title in
    /// SF and skips the title card. The app's interface is always SF.
    var titleFont: H3rTitleFont? = nil
    var genre: String? = nil
    /// The preview's real length. Previews run 5-15 min.
    var previewSeconds: Int? = nil
    /// A line from the preview, shown as the pull quote.
    var quote: String? = nil
    var synopsis: String? = nil
    /// HLS (.m3u8) or a progressive file, on an Inly-owned host only (`H3rCatalog.ownHosts`).
    var preview: URL? = nil
    /// A still for before the preview has a frame.
    var poster: URL? = nil
    /// A book, read by swiping sideways. nil for most titles.
    var book: H3rBook? = nil
    /// Public link for Share (behind `H3rActions.share`).
    var shareURL: URL? = nil
    /// The time limit: the title leaves H3r at this moment (titles don't stay up forever). nil = no end set.
    var availableUntil: Date? = nil
    /// Price stays out of the data until Ry sets it; Buy is compiled out until StoreKit works (INLY_H3R_BUY).

    /// Still inside its run window at `now`.
    func isUp(at now: Date) -> Bool { availableUntil.map { now < $0 } ?? true }
}

struct H3rBook: Equatable, Sendable {
    var pages: [String]
}

/// A title's own typeface, bundled in the Hub target only (InlyHub/Fonts, with its licence beside it) and registered
/// for this process the first time the title is drawn. Admin excludes the files (InlyAdmin.xcodeproj exceptions) and
/// compiles none of this file; the widget extension never sees InlyHub/.
struct H3rTitleFont: Equatable, Sendable {
    /// PostScript name, as used with Font.custom.
    var postScriptName: String
    /// Bundle resource name without extension: `<file>.ttf`, or `<file>.ttf.base64` (the same bytes, base64) when
    /// the font had to be committed as text.
    var file: String

    /// Aboreto Regular, SIL Open Font License 1.1 (InlyHub/Fonts/OFL-Aboreto.txt). Wanhope's face only.
    static let aboreto = H3rTitleFont(postScriptName: "Aboreto-Regular", file: "Aboreto-Regular")
}

@MainActor
enum H3rTitleFonts {
    private static var registered: Set<String> = []

    /// Registers the face with Core Text once (process scope, never installed system-wide). If the file is missing
    /// Font.custom falls back to SF, so nothing breaks.
    static func register(_ font: H3rTitleFont) {
        guard !registered.contains(font.postScriptName) else { return }
        registered.insert(font.postScriptName)
        if let url = Bundle.main.url(forResource: font.file, withExtension: "ttf") {
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
            return
        }
        guard let url = Bundle.main.url(forResource: font.file + ".ttf", withExtension: "base64"),
              let text = try? Data(contentsOf: url),
              let bytes = Data(base64Encoded: text, options: .ignoreUnknownCharacters),
              let descriptors = CTFontManagerCreateFontDescriptorsFromData(bytes as CFData) as? [CTFontDescriptor],
              !descriptors.isEmpty else { return }
        CTFontManagerRegisterFontDescriptors(descriptors as CFArray, .process, true, nil)
    }
}

enum H3rCatalog {
    /// The first H3r title (Ry, Inly All Hands, Nov 29 2026): "Wanhope". It stays up until the new year, so it
    /// leaves at the start of Jan 1 2027 on the phone's own clock (its last day is Dec 31 2026). It overlaps no
    /// other title. The price is TBD, so there is no price here and Buy stays compiled out. Its preview isn't on
    /// Inly's own server yet (`preview` nil, `ownHosts` empty), so `current` stays nil and H3r keeps its empty state
    /// until the stream is live.
    /// Its title card (Ry approved, Nov 29 2026) is set in Aboreto Regular.
    static let wanhope = H3rTitle(id: "wanhope", name: String(localized: "Wanhope"), titleFont: .aboreto, availableUntil: endOf2026)

    /// One title at a time, in order. No two titles overlap.
    static let schedule: [H3rTitle] = [wanhope]

    /// The one title on H3r now: the first scheduled title that's still inside its run window and has a preview it
    /// can actually play from an Inly-owned host. nil = the calm empty state (nothing half-there is ever shown).
    static var current: H3rTitle? { current(at: .now) }

    static func current(at now: Date) -> H3rTitle? {
        schedule.first { $0.isUp(at: now) && allowed($0.preview) != nil }
    }

    /// 00:00 on Jan 1 2027, local time: the end of "until the new year".
    static let endOf2026: Date = Calendar.current.date(from: DateComponents(year: 2027, month: 1, day: 1)) ?? .distantPast

    /// Hosts Inly owns and runs. Previews and posters load only from these (or from the app bundle). Empty until
    /// Inly's own media server is live, so nothing can stream from an outside host in the meantime.
    static let ownHosts: Set<String> = []

    static func allowed(_ url: URL?) -> URL? {
        guard let url else { return nil }
        if url.isFileURL { return url }
        guard url.scheme == "https", let host = url.host, ownHosts.contains(host) else { return nil }
        return url
    }
}

/// Share, Download, Notify and Buy (StoreKit in-app purchase) stay out of the shipped UI until each one actually
/// works. Each is a compile-time flag, off everywhere. Turn one on (SWIFT_ACTIVE_COMPILATION_CONDITIONS) only in
/// the same change that makes it work.
enum H3rActions {
    #if INLY_H3R_SHARE
    static let share = true
    #else
    static let share = false
    #endif
    #if INLY_H3R_DOWNLOAD
    static let download = true
    #else
    static let download = false
    #endif
    #if INLY_H3R_NOTIFY
    static let notify = true
    #else
    static let notify = false
    #endif
    #if INLY_H3R_BUY
    static let buy = true
    #else
    static let buy = false
    #endif
    static var any: Bool { share || download || notify || buy }
}

// MARK: - The H3r world page

/// What the H3r world shows: the current title, or the calm empty state.
struct H3rWorldPage: View {
    var title: H3rTitle? = H3rCatalog.current

    var body: some View {
        if let title {
            H3rTitleScreen(title: title)
        } else {
            H3rEmptyState()
        }
    }
}

/// No title yet: the H3r mark resting in #690008 on black, no words on screen. VoiceOver reads the sentence.
/// No haptic on appear (it would land on top of the pick's tap after a world switch).
struct H3rEmptyState: View {
    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            #if INLY_ADMIN
            CalmHouseMark(kind: .her, size: 56, glow: 0.55)
            #else
            CalmHouseMark(kind: .her, size: 72, glow: 0.55)   // whole-hub home: over the point field
            #endif
            Spacer(minLength: 0)
            Color.clear.frame(height: HubTheme.dockClearance)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        #if INLY_ADMIN
        .background(HubTheme.bg)
        #else
        .background(InlyHerFieldBackdrop())
        #endif
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(H3rCopy.emptyA11y)
        .accessibilityIdentifier("h3r.empty")
    }
}

/// Every user-visible H3r string (docs/STRING-CHANGES.md). None of these is a world name (logos only).
enum H3rCopy {
    static let emptyA11y = String(localized: "Nothing on H3r yet.")
    static let kicker = String(localized: "Preview")
    static let adult = "18+"
    static let readMore = String(localized: "Read more")
    static let readLess = String(localized: "Show less")
    static let read = String(localized: "Read")
    static let close = String(localized: "Close")
    // Compiled in only with their flag, so the shipped binary doesn't carry them (Release string scan).
    #if INLY_H3R_SHARE
    static let share = String(localized: "Share")
    #endif
    #if INLY_H3R_DOWNLOAD
    static let download = String(localized: "Download")
    #endif
    #if INLY_H3R_NOTIFY
    static let notify = String(localized: "Notify me")
    #endif
    #if INLY_H3R_BUY
    static let buy = String(localized: "Buy")
    #endif
    static let slideUpHint = String(localized: "Slide up for details")
}

// MARK: - One title

struct H3rTitleScreen: View {
    let title: H3rTitle
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var detailsUp = false
    @State private var readMore = false
    @State private var landscape = false
    @State private var reading = false
    @State private var preview = H3rPreviewPlayer()
    /// The title card has cut (or the title has no face of its own, so there is no card).
    @State private var cardDone: Bool

    init(title: H3rTitle) {
        self.title = title
        _cardDone = State(initialValue: title.titleFont == nil)
        if let font = title.titleFont { H3rTitleFonts.register(font) }
    }

    private var slide: Animation { reduceMotion ? .easeInOut(duration: 0.2) : HubTheme.spring }

    var body: some View {
        GeometryReader { geo in
            let full = geo.size.height + geo.safeAreaInsets.top + geo.safeAreaInsets.bottom
            let top = geo.size.width * 9 / 16 + geo.safeAreaInsets.top
            VStack(spacing: 0) {
                H3rPreviewSurface(player: preview.player)
                    .frame(width: geo.size.width, height: detailsUp ? top : full)
                    .clipped()
                    .overlay(alignment: .bottomLeading) {
                        if !detailsUp {
                            heading
                                .padding(.horizontal, 24)
                                .padding(.bottom, geo.safeAreaInsets.bottom + HubTheme.dockClearance + 44)
                                .transition(.opacity)
                        }
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { if detailsUp, preview.player != nil { landscape = true } }
                    .accessibilityElement(children: .contain)
                if detailsUp {
                    details
                        .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                }
            }
            .frame(width: geo.size.width, alignment: .top)
            .ignoresSafeArea()
        }
        .background(HubTheme.bg.ignoresSafeArea())
        // Slide up for details, down for the preview. Vertical only: there is no next or previous video.
        .simultaneousGesture(
            DragGesture(minimumDistance: 16)
                .onEnded { v in
                    guard abs(v.translation.height) > abs(v.translation.width) else { return }
                    if v.translation.height < -40, !detailsUp { withAnimation(slide) { detailsUp = true } }
                    if v.translation.height > 60, detailsUp { withAnimation(slide) { detailsUp = false } }
                }
        )
        .accessibilityAction(named: H3rCopy.slideUpHint) { withAnimation(slide) { detailsUp.toggle() } }
        // The title card plays first, on true black; the preview starts on its cut.
        .overlay {
            if !cardDone, let font = title.titleFont {
                H3rTitleCard(name: title.name, font: font) {
                    var cut = Transaction(animation: nil)
                    cut.disablesAnimations = true
                    withTransaction(cut) { cardDone = true }
                    preview.playInline()
                }
                .transition(.identity)
            }
        }
        .onAppear { preview.load(H3rCatalog.allowed(title.preview)); if cardDone { preview.playInline() } }
        .onDisappear { preview.pause() }
        // Turning the phone plays the preview landscape, full screen.
        .onReceive(NotificationCenter.default.publisher(for: UIDevice.orientationDidChangeNotification)) { _ in
            if UIDevice.current.orientation.isLandscape, preview.player != nil, !landscape { landscape = true }
        }
        .onAppear { UIDevice.current.beginGeneratingDeviceOrientationNotifications() }
        .onDisappear { UIDevice.current.endGeneratingDeviceOrientationNotifications() }
        // Security (PR 19 review): the full-screen covers sit above the app's device lock, so they must never outlive
        // it. Leaving the app (the only way a relock can happen: DeviceLock.relockAfter counts from the background)
        // pauses the preview and closes the landscape player and the book, so the lock screen is what comes back.
        .onChange(of: scenePhase) { _, phase in
            guard phase == .background else { return }
            preview.pause()
            landscape = false
            reading = false
        }
        .fullScreenCover(isPresented: $landscape) {
            H3rLandscapePlayer(player: preview.player, onClose: { landscape = false })
                .modifier(H3rPrivacyVeil())
        }
        .fullScreenCover(isPresented: $reading) {
            if let book = title.book {
                H3rBookReader(book: book, onClose: { reading = false })
                    .modifier(H3rPrivacyVeil())
            }
        }
    }

    // MARK: Heading (preview kicker, title in its own face, facts)

    private var heading: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(H3rCopy.kicker)
                .font(.inly(10.5, weight: .semibold))
                .tracking(2.2)
                .textCase(.uppercase)
                .foregroundStyle(Color(white: 0.56))
            titleText
            if !facts.isEmpty {
                Text(facts.joined(separator: " · "))
                    .font(.inly(13))
                    .foregroundStyle(HubTheme.fg.opacity(0.62))
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    /// Each title gets its own face; SF Semibold (-0.6 tracking) when the title has none.
    @ViewBuilder
    private var titleText: some View {
        if let face = title.titleFont {
            Text(title.name)
                .font(.custom(face.postScriptName, size: 34, relativeTo: .largeTitle))
                .foregroundStyle(InlyCrimson.brand)
        } else {
            Text(title.name)
                .font(.inlyText(34, weight: .semibold, admin: .system(size: 34, weight: .semibold)))
                .tracking(-0.6)
                .foregroundStyle(InlyCrimson.brand)
        }
    }

    /// Only real facts. Hub is 18+.
    private var facts: [String] {
        var out: [String] = []
        if let g = title.genre { out.append(g) }
        out.append(H3rCopy.adult)
        if let s = title.previewSeconds {
            out.append(Duration.seconds(s).formatted(.time(pattern: s >= 3600 ? .hourMinuteSecond : .minuteSecond)))
        }
        return out
    }

    // MARK: Details (below the preview after sliding up)

    private var details: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Capsule()
                    .fill(Color.white.opacity(0.25))
                    .frame(width: 36, height: 4)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 10)
                    .accessibilityHidden(true)
                heading
                // Security (PR 19 review): the action views are compiled out, not just hidden, until each one works.
                #if INLY_H3R_BUY
                // StoreKit in-app purchase. Off until Buy works end to end (price comes from the App Store).
                Button(H3rCopy.buy) {}
                    .font(.inly(16, weight: .semibold))
                    .foregroundStyle(HubTheme.fg)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background(InlyCrimson.brand, in: Capsule())
                    .buttonStyle(HubPressStyle())
                #endif
                #if INLY_H3R_SHARE || INLY_H3R_DOWNLOAD || INLY_H3R_NOTIFY
                actions
                #endif
                if let quote = title.quote {
                    Text("\u{201C}\(quote)\u{201D}")
                        .font(title.titleFont.map { Font.custom($0.postScriptName, size: 19, relativeTo: .title3) } ?? .inly(19, weight: .medium))
                        .italic(title.titleFont != nil)
                        .foregroundStyle(HubTheme.fg)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let synopsis = title.synopsis {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(synopsis)
                            .font(.inly(15))
                            .foregroundStyle(HubTheme.fg.opacity(0.78))
                            .lineLimit(readMore ? nil : 4)
                            .fixedSize(horizontal: false, vertical: true)
                        Button(readMore ? H3rCopy.readLess : H3rCopy.readMore) {
                            withAnimation(slide) { readMore.toggle() }
                        }
                        .font(.inly(14, weight: .semibold))
                        .foregroundStyle(HubTheme.fg)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .buttonStyle(HubPressStyle())
                    }
                }
                if let book = title.book, !book.pages.isEmpty {
                    Button { reading = true } label: {
                        Label(H3rCopy.read, systemImage: "book.closed")
                            .font(.inly(15, weight: .medium))
                            .foregroundStyle(HubTheme.fg)
                    }
                    .buttonStyle(HubPressStyle())
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
        .safeAreaInset(edge: .bottom, spacing: 0) { Color.clear.frame(height: HubTheme.dockClearance + 34) }
    }

    #if INLY_H3R_SHARE || INLY_H3R_DOWNLOAD || INLY_H3R_NOTIFY
    private var actions: some View {
        HStack(spacing: 0) {
            #if INLY_H3R_SHARE
            if let url = title.shareURL {
                InlyShareButton(item: InlyShareItem(kind: .h3rTitle, publicID: title.id, title: "H3r · \(title.name)",
                                                    caption: "\(title.name), on H3r.", existingURL: url),
                                card: { format in AnyView(H3rShareCard(title: title, format: format)) }) {
                    actionLabel(H3rCopy.share, "square.and.arrow.up")
                }
            }
            #endif
            #if INLY_H3R_DOWNLOAD
            Button {} label: { actionLabel(H3rCopy.download, "arrow.down.circle") }   // wire before the flag
            #endif
            #if INLY_H3R_NOTIFY
            Button {} label: { actionLabel(H3rCopy.notify, "bell") }                   // wire before the flag
            #endif
        }
        .buttonStyle(HubPressStyle())
    }

    private func actionLabel(_ text: String, _ symbol: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: symbol)
                .font(.inlyText(17, weight: .regular, admin: .system(size: 17, weight: .regular)))
                .frame(width: 44, height: 44)
                .inlyBlackSurface(in: Circle()) { $0.glassEffect(.regular, in: Circle()) }
            Text(text).font(.inly(11))
        }
        .foregroundStyle(HubTheme.fg)
        .frame(maxWidth: .infinity)
    }
    #endif
}

// MARK: - Title card

/// The title's card (Marketing's approved Wanhope card, Nov 29 2026): the name in the title's own face, #690008 on
/// true black, tracking +110/1000 em, 45 pt on iPhone (scales with Dynamic Type up to 72 pt, never clipped). A slow
/// 2.5 s fade with an almost invisible push (scale 0.985 to 1.0), a 2 s hold, then a hard cut on the hit with one
/// HubHaptics tap. Reduce Motion: the same fade with no scale. VoiceOver reads the title's name.
struct H3rTitleCard: View {
    let name: String
    let font: H3rTitleFont
    var onCut: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .largeTitle) private var scaledSize: CGFloat = 45
    @State private var revealed = false

    static let fade: Double = 2.5
    static let hold: Double = 2.0

    var body: some View {
        let size = min(max(scaledSize, 45), 72)
        let kern = 0.110 * size
        ZStack {
            Color.black.ignoresSafeArea()
            Text(name)
                .font(.custom(font.postScriptName, fixedSize: size))
                .kerning(kern)
                .textCase(.uppercase)
                .lineLimit(1)
                .minimumScaleFactor(0.4)
                .foregroundStyle(InlyCrimson.brand)
                .shadow(color: InlyCrimson.brand.opacity(0.35), radius: size * 0.2)   // soft #690008 halation only
                .padding(.leading, kern)    // balances the kerning after the last letter, so the word sits centred
                .padding(.horizontal, 24)
                .opacity(revealed ? 1 : 0)
                .scaleEffect(revealed || reduceMotion ? 1 : 0.985)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityAddTraits([.isHeader, .isModal])
        .task {
            HubHaptics.prepare(.titleCut)
            withAnimation(.easeInOut(duration: Self.fade)) { revealed = true }
            try? await Task.sleep(for: .seconds(Self.fade + Self.hold))
            guard !Task.isCancelled else { return }
            HubHaptics.play(.titleCut)
            onCut()
        }
    }
}

// MARK: - Preview playback (AVKit, HLS-ready)

/// Owns the one AVPlayer for the title on screen. Inline it plays muted; full screen it plays with sound.
@Observable
final class H3rPreviewPlayer {
    private(set) var player: AVPlayer?

    func load(_ url: URL?) {
        guard player == nil, let url else { return }
        let p = AVPlayer(playerItem: AVPlayerItem(url: url))   // .m3u8 (HLS) or a progressive file
        p.isMuted = true
        p.preventsDisplaySleepDuringVideoPlayback = true
        player = p
    }

    func playInline() { player?.isMuted = true; player?.play() }
    func pause() { player?.pause() }
}

/// The preview filling its frame (aspect fill), or black before a frame exists. No controls inline.
struct H3rPreviewSurface: UIViewRepresentable {
    var player: AVPlayer?

    final class LayerView: UIView {
        override static var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }

    func makeUIView(context: Context) -> LayerView {
        let v = LayerView()
        v.backgroundColor = .black
        v.playerLayer.videoGravity = .resizeAspectFill
        v.playerLayer.player = player
        v.isAccessibilityElement = false
        return v
    }

    func updateUIView(_ v: LayerView, context: Context) {
        if v.playerLayer.player !== player { v.playerLayer.player = player }
    }
}

/// Full-screen landscape player (look-spec still 08): system controls, sound on, close returns to portrait.
struct H3rLandscapePlayer: View {
    var player: AVPlayer?
    var onClose: () -> Void

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.black.ignoresSafeArea()
            H3rSystemPlayer(player: player)
                .ignoresSafeArea()
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.inlyText(15, weight: .semibold, admin: .system(size: 15, weight: .semibold)))
                    .foregroundStyle(HubTheme.fg)
                    .frame(width: 44, height: 44)
                    .inlyBlackSurface(in: Circle()) { $0.glassEffect(.regular, in: Circle()) }
            }
            .buttonStyle(HubPressStyle())
            .padding(16)
            .accessibilityLabel(H3rCopy.close)
        }
        .statusBarHidden()
        .onAppear {
            InlyOrientationDelegate.request(.landscape)
            player?.isMuted = false
            player?.play()
        }
        .onDisappear {
            player?.isMuted = true
            InlyOrientationDelegate.request(.portrait)
        }
    }
}

struct H3rSystemPlayer: UIViewControllerRepresentable {
    var player: AVPlayer?

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let c = AVPlayerViewController()
        c.player = player
        c.showsPlaybackControls = true
        c.allowsPictureInPicturePlayback = false
        c.entersFullScreenWhenPlaybackBegins = false
        c.view.backgroundColor = .black
        return c
    }

    func updateUIViewController(_ c: AVPlayerViewController, context: Context) {
        if c.player !== player { c.player = player }
    }
}

/// Security (PR 19 review): while the scene is .inactive (the lock animation, the app switcher, a system sheet over
/// the app) the full-screen covers are hidden under true black, with no text. It lifts on .active. It never pauses:
/// pulling down Control Center keeps the preview playing. Leaving for the background still pauses and closes the
/// covers (H3rTitleScreen). It appears and disappears with no animation, so Reduce Motion has nothing to tone down.
struct H3rPrivacyVeil: ViewModifier {
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content.overlay {
            if scenePhase != .active {
                Color.black
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                    .transaction { $0.animation = nil }
            }
        }
    }
}

// MARK: - Books (sideways)

/// A title's book, one page per screen, read by swiping sideways. Only reachable when a title has a book.
struct H3rBookReader: View {
    var book: H3rBook
    var onClose: () -> Void

    var body: some View {
        ZStack(alignment: .topTrailing) {
            HubTheme.bg.ignoresSafeArea()
            TabView {
                ForEach(Array(book.pages.enumerated()), id: \.offset) { _, page in
                    ScrollView {
                        Text(page)
                            .font(.inly(17))
                            .foregroundStyle(HubTheme.fg)
                            .padding(.horizontal, 28)
                            .padding(.vertical, 72)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .scrollIndicators(.hidden)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.inlyText(15, weight: .semibold, admin: .system(size: 15, weight: .semibold)))
                    .foregroundStyle(HubTheme.fg)
                    .frame(width: 44, height: 44)
                    .inlyBlackSurface(in: Circle()) { $0.glassEffect(.regular, in: Circle()) }
            }
            .buttonStyle(HubPressStyle())
            .padding(16)
            .accessibilityLabel(H3rCopy.close)
        }
    }
}

#if DEBUG
/// Layout check only. Clearly fake data, never in the shipped catalog.
#Preview("H3r title (sample data)") {
    H3rTitleScreen(title: H3rTitle(id: "preview", name: "Sample", genre: "Horror", previewSeconds: 600,
                                   synopsis: String(repeating: "Sample synopsis text for layout. ", count: 12)))
        .preferredColorScheme(.dark)
}

#Preview("H3r empty") {
    H3rEmptyState().preferredColorScheme(.dark)
}
#endif
#endif

#if INLY_H3R_SHARE
/// The picture for sharing an H3r title: black, the red glow, the name, the one-line pull quote. 4:5 or 9:16.
struct H3rShareCard: View {
    var title: H3rTitle
    var format: InlyShareFormat

    var body: some View {
        ZStack {
            HubTheme.bg
            RadialGradient(colors: [InlyPalette.deep.opacity(0.55), .clear], center: UnitPoint(x: 0.18, y: 0.22),
                           startRadius: 4, endRadius: 260 * CGFloat(format.pointHeight / 450))
            VStack(alignment: .leading, spacing: 12) {
                InlyAppLogo().frame(width: 34, height: 34)
                Spacer()
                Text(title.name).font(.inly(40, weight: .regular)).foregroundStyle(HubTheme.fg)
                    .lineLimit(3).minimumScaleFactor(0.6)
                if let line = title.quote ?? title.synopsis {
                    Text(line).font(.inly(16)).foregroundStyle(HubTheme.muted).lineLimit(6).minimumScaleFactor(0.7)
                }
                Spacer()
                Text("H3R").font(.inly(11, weight: .semibold)).tracking(3).foregroundStyle(HubTheme.muted)
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 28 + CGFloat(format.safeVertical))
        }
        .frame(width: CGFloat(format.pointWidth), height: CGFloat(format.pointHeight))
        .environment(\.colorScheme, .dark)
    }
}
#endif
