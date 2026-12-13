import SwiftUI

/// Legacy Bloodbook (Metal port of bb-dream.ts, Stay / Deeper / Enough). Kept as the fallback
/// renderer behind `BloodbookSky.useLegacy`; the default sky is BBSI (BloodbookSky.swift).
struct BloodbookLegacyView: View {
    var onClose: () -> Void
    @State private var season = BBSeasons.open()
    @State private var clock = DreamClock(season: BBSeasons.open(), film: BBFilm.read())
    @State private var phase: Phase = .play
    @State private var lean: BBAct = .stay
    @State private var book = BBRsi.load()
    @State private var turns: [BBTurn] = []
    @State private var cut = false
    @State private var sessionStart = Date()
    @State private var appeared = false
    @State private var music = InlyMusic.shared
    /// The film as Bloodbook chose it, before any music nudge.
    @State private var baseFilm = FilmPatch.fresh

    private enum Phase { case play, stance, black }

    var body: some View {
        ZStack {
            BloodbookMetalView(clock: clock)
                .opacity(phase == .black ? 0 : 1)
                .animation(.easeInOut(duration: 0.72), value: phase == .black)
                .scaleEffect(cut ? 1.045 : 1)
                .blur(radius: cut ? 7 : 0)
                .saturation(cut ? 0.4 : 1)
                .animation(cut ? HubTheme.bbPunch : .easeInOut(duration: 0.01), value: cut)

            // Music (opt-in): a bass glow over the film and a small song tag. The renderer is unchanged.
            MusicPulseOverlay()
                .opacity(phase == .black ? 0 : 1)
            MusicSkyTag()
                .animation(HubTheme.ease, value: music.song?.title)

            if cut {
                LinearGradient(
                    colors: [
                        .clear,
                        Color(red: 1, green: 236 / 255, blue: 228 / 255).opacity(0.72),
                        BloodbookGlow.ember.opacity(0.35),
                        .clear
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                .blendMode(.screen)
                .offset(x: switchOffset)
                .opacity(cut ? 1 : 0)
                .allowsHitTesting(false)
            }

            HStack(spacing: 22) {
                stanceButton(String(localized: "Stay"), .stay, action: stay)
                stanceButton(String(localized: "Deeper"), .deeper, action: deeper)
                stanceButton(String(localized: "Enough"), .enough, action: enough)
            }
            .opacity(phase == .stance ? 1 : 0)
            .offset(y: phase == .stance ? 0 : 12)
            .animation(HubTheme.stateIn520, value: phase)
            .allowsHitTesting(phase == .stance)
            .padding(.bottom, 96)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        }
        .background(Color.black)
        .ignoresSafeArea()
        .opacity(appeared ? 1 : 0)
        .contentShape(Rectangle())
        .onTapGesture { onClose() }
        .onAppear {
            let film = BBFilm.read()
            let opened = BBSeasons.open()
            season = opened
            let next = DreamClock(season: opened, film: film)
            next.onEnded = { ended() }
            clock = next
            baseFilm = film
            applyMusicMood()
            if music.consent.bloodbookReacts { music.startListening() }
            sessionStart = Date()
            book = BBRsi.load()
            CalmSession.shared.start(kind: .bloodbook)
            withAnimation(HubTheme.stateIn) { appeared = true }
        }
        .onChange(of: music.mood) { _, _ in applyMusicMood() }
        .onChange(of: music.consent.bloodbookReacts) { _, _ in applyMusicMood() }
        .onDisappear {
            music.stopListening()
            CalmSession.shared.end()
            let start = sessionStart
            let end = Date()
            Task { await HealthBridge.saveMindfulSession(start: start, end: end) }
        }
    }

    private var switchOffset: CGFloat {
        // bb-switch: 0% -130%, 22% visible, 100% +130%. Approximated by the 520ms animation driving `cut`.
        cut ? 390 * 1.3 : -390 * 1.3
    }

    private func stanceButton(_ label: String, _ act: BBAct, action: @escaping () -> Void) -> some View {
        Button(action: { HubHaptics.press(); action() }) {
            Text(label)
                .font(.inlyText(12.8, weight: .medium, admin: .system(size: 12.8, weight: .medium)))
                .tracking(0.08 * 12.8)
                .foregroundStyle(Color.white.opacity(phase == .stance && lean == act ? 1 : 0.62))
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// Song mood nudges the film's existing uniforms in memory. The saved film (BBFilm) is never changed,
    /// so turning music off returns Bloodbook to its own sky on the next pass.
    private func applyMusicMood() {
        let base = baseFilm
        let nudge = music.bloodbookNudge
        guard nudge != .none else {
            // Music off: exactly Bloodbook's own film.
            if clock.film != base { clock.film = base }
            return
        }
        let n = BBMoodNudge.apply(tear: base.tear, filament: base.filament, hold: base.hold, red: base.red, core: base.core, nudge: nudge)
        clock.film = FilmPatch(tear: n.tear, filament: n.filament, hold: n.hold, red: n.red, core: n.core)
    }

    private func ended() {
        guard phase == .play else { return }
        lean = BBRsi.sample(book, depth: clock.depth)
        withAnimation(HubTheme.stateIn520) { phase = .stance }
    }

    private func stay() {
        turns.append(BBTurn(depth: clock.depth, action: .stay))
        clock.pass += 1
        baseFilm = BBFilm.revise(.stay, depth: clock.depth, pass: Int(clock.pass))
        clock.film = baseFilm
        applyMusicMood()
        clock.play = true
        clock.on = true
        withAnimation(HubTheme.stateIn520) { phase = .play }
    }

    private func deeper() {
        let depth = clock.depth
        let next = min(2, depth + 1)
        turns.append(BBTurn(depth: depth, action: .deeper))
        clock.depth = next
        clock.pass += 1
        baseFilm = BBFilm.revise(.deeper, depth: next, pass: Int(clock.pass))
        clock.film = baseFilm
        applyMusicMood()
        clock.play = true
        clock.on = true
        if next > depth {
            cut = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.56) {
                withAnimation(HubTheme.bbSwitch) { cut = false }
            }
        }
        withAnimation(HubTheme.stateIn520) { phase = .play }
    }

    private func enough() {
        turns.append(BBTurn(depth: clock.depth, action: .enough))
        book = BBRsi.finish(book, turns: turns, verified: true)
        BBRsi.save(book)
        clock.on = false
        clock.play = false
        CalmSession.shared.end()
        withAnimation(.easeInOut(duration: 0.72)) { phase = .black }
    }
}


/// Ember in Bloodbook's and BBSI's glow gradients. Public: Inly crimson #690008 (t810u); Admin unchanged.
enum BloodbookGlow {
    #if INLY_ADMIN
    static let ember = Color(red: 120 / 255, green: 8 / 255, blue: 8 / 255)
    #else
    static let ember = InlyCrimson.brand
    #endif
}
