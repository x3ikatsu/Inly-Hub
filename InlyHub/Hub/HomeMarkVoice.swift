// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Home logo motion while Zoey talks, and while you pull to refresh at the same time (29 Nov 2026).
//
// The finger always wins. As soon as a pull starts, the voice reaction eases to zero over 0.2 s and the
// strokes follow the pull morph exactly as they do today (including the 1.6 s refresh breath). Zoey's
// audio never pauses. After the settle spring and the single HubHaptics.pullSettle tap (played by
// HomePull, never from here), the voice reaction eases back in over 0.4 s if she is still talking.
// No second haptic. Under Reduce Motion the strokes do not move; only a gentle opacity breath remains.
//
// The movement is stroke length, thickness, and soft #690008 light inside the existing traced morph.
// There is no particle field. At rest the official InlyLogo image is what shows.

import SwiftUI

#if INLY_ZOEY_CHAT && !INLY_ADMIN
enum HomeMarkPhase: Equatable {
    case idle, voice, pulling, refreshing, settling
}

@MainActor
@Observable
final class HomeMarkMotion {
    static let shared = HomeMarkMotion()

    private(set) var phase: HomeMarkPhase = .idle
    /// 0...1 how much of the voice reaction may show. Eased; views just read it.
    private(set) var voiceGain: CGFloat = 0
    /// Reduce Motion: a slow opacity breath from the same shared level, no stroke motion.
    var breath: CGFloat { 0.84 + 0.16 * ZoeyVoiceLevel.shared.level * voiceGain }

    static let easeOut: Double = 0.2
    static let easeIn: Double = 0.4
    /// Matches the house-switch timing Marketing asked for (and the ~0.25-0.3 s crossfade).
    static let tabCrossfade: Double = 0.3

    private var lastDoneTick = 0
    private var lastPull: HomePull.Phase = .idle

    private init() {}

    func sync(from pull: HomePull) {
        apply(pullPhase: pull.phase, doneTick: pull.doneTick, talking: ZoeyVoiceLevel.shared.isPlaying)
    }

    func didSettle(from pull: HomePull) {
        apply(pullPhase: pull.phase, doneTick: pull.doneTick, talking: ZoeyVoiceLevel.shared.isPlaying)
    }

    func voiceDidUpdate(talking: Bool) {
        // No pull object here; keep the current pull phase and only change gain when we are free to.
        apply(pullPhase: lastPull, doneTick: lastDoneTick, talking: talking)
    }

    private func apply(pullPhase: HomePull.Phase, doneTick: Int, talking: Bool) {
        lastPull = pullPhase
        switch pullPhase {
        case .pulling, .armed:
            setPhase(.pulling)
            setGain(0, duration: Self.easeOut)
        case .refreshing:
            setPhase(.refreshing)
            setGain(0, duration: Self.easeOut)
        case .ending:
            setPhase(.settling)
            setGain(0, duration: Self.easeOut)
        case .idle:
            let settled = doneTick != lastDoneTick
            lastDoneTick = doneTick
            if settled {
                if talking {
                    setPhase(.voice)
                    setGain(1, duration: Self.easeIn)
                } else {
                    setPhase(.idle)
                    setGain(0, duration: Self.easeOut)
                }
            } else if talking {
                if phase != .pulling && phase != .refreshing && phase != .settling {
                    setPhase(.voice)
                    setGain(1, duration: Self.easeIn)
                }
            } else {
                if phase == .voice || voiceGain > 0.001 {
                    setPhase(voiceGain > 0.001 ? .voice : .idle)
                    setGain(0, duration: Self.easeOut)
                    if voiceGain < 0.002 { setPhase(.idle) }
                } else {
                    setPhase(.idle)
                }
            }
        }
    }

    private func setPhase(_ next: HomeMarkPhase) {
        if phase != next { phase = next }
    }

    private func setGain(_ target: CGFloat, duration: Double) {
        let t = min(max(target, 0), 1)
        if abs(voiceGain - t) < 0.0005 { voiceGain = t; return }
        var anim = Transaction()
        anim.animation = .easeInOut(duration: duration)
        withTransaction(anim) { voiceGain = t }
    }

    static func showsTabMark(tab: HubTab, chatOpen: Bool) -> Bool {
        tab != .home && !chatOpen
    }
}

/// Official Inly mark at tab size. Soft, faint voice reaction on the two strokes; no particle field.
struct HomeTabZoeyMark: View {
    var size: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let motion = HomeMarkMotion.shared
        let voice = ZoeyVoiceLevel.shared
        let mix = motion.voiceGain
        Group {
            if reduceMotion {
                InlyAppLogo()
                    .frame(width: size, height: size)
                    .opacity(motion.breath)
            } else if mix < 0.001 {
                InlyAppLogo()
                    .frame(width: size, height: size)
            } else {
                InlyLogoMorphStage(
                    e: 0,
                    lift: 0,
                    breath: 1,
                    pulsing: false,
                    voiceMix: mix,
                    voiceBands: voice.bands,
                    tabFaint: true,
                    displaySize: size
                )
            }
        }
        .frame(width: size, height: size)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
#endif
