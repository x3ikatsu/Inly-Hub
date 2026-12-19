import Foundation
import Observation
import QuartzCore
import simd

/// Session controller for the Bloodbook SI feed. Owns the timeline, the
/// forward clock, Stay / Deeper / Enough, Stay persistence and the Enough unravel.
@Observable
public final class BBSIFeedEngine {
    public enum Mode: Equatable, Sendable {
        /// Generating forward, a new film each fresh session.
        case forward
        /// Enough: reverse playback back to frame 0, enhanced.
        case unraveling
        /// Holding the session's very first frame before the gentle close.
        case resting
        /// Faded out, ready to dismiss.
        case closed
    }

    public private(set) var mode: Mode = .forward
    /// True once Stay is chosen (or the session was resumed from a Stay).
    public private(set) var stayed: Bool
    public private(set) var resumed: Bool
    /// Seconds left in the unravel (wall time).
    public private(set) var remaining: Double = 0
    public private(set) var unravelDuration: Double = 0
    public private(set) var closeFade: Double = 0
    public private(set) var stats = BBSIStats()

    @ObservationIgnored public private(set) var timeline: BBSITimeline
    @ObservationIgnored private var prev: BBSIState
    @ObservationIgnored private var acc: Double
    @ObservationIgnored private var lastNow: CFTimeInterval?
    @ObservationIgnored private var unravelFrom: Double = 0
    @ObservationIgnored private var unravelElapsed: Double = 0
    @ObservationIgnored private var restElapsed: Double = 0
    @ObservationIgnored private var cache: BBSIRewindCache?
    @ObservationIgnored private var currentStep: Int = 0
    @ObservationIgnored private let store: BBSIStore
    /// Replaced when Bloodbook plays on after an Enough (a new sky has its own soundscape).
    @ObservationIgnored public private(set) var sound: BBSISoundscape?
    @ObservationIgnored private let bias: BBSIBias?
    @ObservationIgnored private let audioOn: Bool
    @ObservationIgnored public var reduceMotion = false
    /// User "reduce flashing" toggle or the system's Dim Flashing Lights.
    @ObservationIgnored public var reduceFlashing = false
    /// Current weather, for VoiceOver and the caption.
    public private(set) var weather: BBSIPhase = .clear
    /// Debug/preview only: speeds up Enough so captures stay short.
    @ObservationIgnored public var demoSpeed: Double = 1
    @ObservationIgnored public var onClosed: (() -> Void)?
    /// Fired once per new bolt (forward only), with its power 0...1 after the flash caps and its sky position.
    /// Hook for per-strike lightning sound (crack + low roar); nothing is attached yet.
    @ObservationIgnored public var onBolt: ((_ power: Float, _ position: SIMD2<Float>) -> Void)?
    /// Fired for Stay, Deeper and Enough, with the session depth *before* Deeper increments it.
    /// The host (Bloodbook) records these into BBRsi, the on-device book.
    @ObservationIgnored public var onChoice: ((_ depth: Int, _ act: BBSIAct) -> Void)?
    /// Bloodbook depth. Admin: 0...2, Deeper raises it by one, capped at 2. Public (GB-33): no cap.
    /// Recovers from a kept Stay.
    public private(set) var depth: Int = 0
    /// Public pin hunt (Admin still uses HerExplore). Built from this session's seed and rebuilt
    /// when Enough rises into a new session. Spots, count and reliability follow the seed.
    public private(set) var pinWorld = BBSIPinWorld(seed: 0, pins: [], framing: SIMD2<Float>.zero, skySeed: 1)
    public private(set) var foundPins: Set<String> = []
    public private(set) var pinBeliefs: [String: Int] = [:]
    #if !INLY_ADMIN
    /// Bloodbook's invisible pins (BBSIHunt.swift): proximity, the book, the body, Stay's hidden save, Zoey's
    /// distance. Nothing about it is drawn as a HUD; the host reads it every frame.
    @ObservationIgnored public private(set) var hunt = BBSIHunt(store: .standard, sessionSeed: 1)
    /// What the last Stay did to the hunt (saved or resumed). The host plays a haptic, never text.
    @ObservationIgnored public private(set) var lastStay: BBSIStayResult?
    /// True while a pin is super close (observed, flips rarely): drives the look control when
    /// BBSIHuntRules.lookControlOnlyWhenSuperClose is on.
    public private(set) var huntSuperClose = false
    /// Observed copy of `hunt.stayVisible` (flips once, at the first pin): the Stay button exists only after it.
    public private(set) var stayUnlocked = false
    #endif
    /// Living artwork camera + ink. Eased toward Stay / Deeper / Enough.
    @ObservationIgnored public var living = LivingArtLook.State()
    /// True when the sky is offscreen or Low Power Mode is on: the ink clock holds.
    @ObservationIgnored public var livingPaused = false
    /// pub-her-look-around: Inly Admin's look-around / pin hunt / glitch camera. Nil or disabled
    /// (always in the public app) leaves the artwork exactly as before.
    @ObservationIgnored public var camera: LivingArtCamera?
    @ObservationIgnored private var lastBoltStep = Int.min
    #if !INLY_ADMIN
    // House of H3r: Zoey's affection (0...1, from Your Sessions on this phone; set once per visit by the host)
    // and what it drives each frame: the lightning she shapes, her mind, and the world's unease.
    @ObservationIgnored public private(set) var affection: Float = 0.5
    @ObservationIgnored public private(set) var affectionSet = false
    @ObservationIgnored private var h3rSky = BBSIH3rSky()
    @ObservationIgnored private var zoeyMind = BBSIZoeyMind()
    @ObservationIgnored private var unease = BBSIUnease()
    @ObservationIgnored private var lagForward: SIMD3<Float>?
    /// Bloodbook world flora & Zoey rare-appearance gate (BBSIFlora).
    @ObservationIgnored public private(set) var zoeyRarity = BBSIZoeyRarity(seed: 1)
    @ObservationIgnored private var bookFlora = BBSIBookFlora()
    #if DEBUG
    @ObservationIgnored public var debugFloraMode: BBSIFloraDebugMode = BBSIFloraDebugMode.fromLaunchArguments()
    #endif
    #endif
    @ObservationIgnored private var lastBassStep = -1_000_000
    @ObservationIgnored private var lastMoodStep = -1_000_000

    /// Bloodbook Stay: after an Enough lands and fades out, a fresh sky starts in place so play carries on
    /// (touches, Stay, Deeper, Enough). Before this, `.closed` was terminal: the black fade stayed over the
    /// sky, every control was gone and touches were ignored until the H3r tab was rebuilt.
    #if INLY_ADMIN
    @ObservationIgnored public var playsOnAfterEnough = false
    #else
    @ObservationIgnored public var playsOnAfterEnough = true
    #endif

    #if INLY_ADMIN
    public static let restHold: Double = 4
    public static let fadeOut: Double = 3
    #else
    // Public (Ry, Nov 29): the whole Enough runs 10x faster, rest and fade with it, so the transport stays one breath.
    public static let restHold: Double = 0.4
    public static let fadeOut: Double = 0.3
    #endif
    /// How long the new world takes to rise out of the black after an Enough (public transport).
    public static let arriveFade: Double = 0.6

    public var params: BBSIParams { timeline.params }
    public var seconds: Double { timeline.seconds }

    #if !INLY_ADMIN
    /// Tests and previews: the same engine with its own hunt store.
    public convenience init(store: BBSIStore = .standard, huntStore: BBSIHuntStore, bias: BBSIBias? = nil, seed: UInt64? = nil, audio: Bool = true) {
        self.init(store: store, bias: bias, seed: seed, audio: audio)
        hunt = BBSIHunt(store: huntStore, sessionSeed: timeline.params.seed)
        stayUnlocked = hunt.stayVisible
        bodyPresence = hunt.bodyVisible ? 1 : 0   // a body given in an earlier session is simply there
    }
    #endif

    public init(store: BBSIStore = .standard, bias: BBSIBias? = nil, seed: UInt64? = nil, audio: Bool = true) {
        self.store = store
        self.bias = bias
        self.audioOn = audio
        if seed == nil, let saved = store.load() {
            timeline = saved.timeline
            acc = saved.accumulator
            stayed = true
            resumed = true
            sound = audio ? BBSISoundscape(params: saved.timeline.params, restore: saved.audio) : nil
        } else {
            let s = seed ?? UInt64.random(in: 1...UInt64.max)
            timeline = BBSITimeline(params: .make(seed: s, bias: bias))
            acc = 0
            stayed = false
            resumed = false
            sound = audio ? BBSISoundscape(params: timeline.params, restore: nil) : nil
        }
        #if !INLY_ADMIN
        hunt = BBSIHunt(store: .standard, sessionSeed: timeline.params.seed)
        zoeyRarity.reset(seed: timeline.params.seed)
        bookFlora.reset()
        // Returning players see Stay from the first frame (no fade); new players never see it before the first pin.
        stayUnlocked = hunt.stayVisible
        bodyPresence = hunt.bodyVisible ? 1 : 0   // a body given in an earlier session is simply there
        #endif
        prev = timeline.state(atStep: max(timeline.head.step - 1, 0))
        currentStep = timeline.head.step
        // A resumed Stay doesn't replay its last bolt's sound.
        lastBoltStep = timeline.head.boltStep
        #if !INLY_ADMIN
        h3rSky.resume(simBoltStep: timeline.head.boltStep, simPos: timeline.head.boltPos, simPower: timeline.head.boltPower)
        #endif
        depth = Self.depth(in: timeline)
        if resumed, depth > 0 {
            living.snap(depth: depth, act: .stay)
            #if !INLY_ADMIN
            living.snapDeep(depth: depth, seed: timeline.params.seed)
            #endif
        }
        reloadPins()
    }

    #if DEBUG && !INLY_ADMIN
    /// Simulator checks only (`-inlyBBScript "dim:2"`): fly straight into dimension `d` (no presses), a few levels in.
    func debugEnterDimension(_ d: Int) {
        var n = 0
        while n < 4000, LivingArtLook.place(depth: n, seed: timeline.params.seed).dimension != d { n += 1 }
        n += 3
        depth = n
        living.snapDeep(depth: n, seed: timeline.params.seed)
    }
    #endif

    /// Highest Deeper depth logged in this session (0 if none).
    public static func depth(in timeline: BBSITimeline) -> Int {
        timeline.events.filter { $0.kind == .deeper }.map { Int($0.x.rounded(.towardZero)) }.max() ?? 0
    }

    // MARK: Frame loop

    /// Called once per display frame. Returns what to draw.
    public func frame(now: CFTimeInterval) -> BBSIFrame {
        #if INLY_ADMIN
        return frameBase(now: now)
        #else
        var fr = frameBase(now: now)
        attachFigures(&fr, now: now)
        return fr
        #endif
    }

    #if !INLY_ADMIN
    /// Realism step 4: your body (given at the first pin, then always there; eases in once, instant with Reduce
    /// Motion; sway and breath off with Reduce Motion) and Zoey's 3D slot, drawn in the scene by the renderer.
    @ObservationIgnored private var bodyPresence: Float = 0
    @ObservationIgnored private var figureNow: CFTimeInterval?
    private func attachFigures(_ fr: inout BBSIFrame, now: CFTimeInterval) {
        let dt = Float(min(max(now - (figureNow ?? now), 0), 0.1))
        figureNow = now
        bodyPresence = BBSIFigures.bodyPresence(current: bodyPresence, unlocked: hunt.bodyVisible, dt: dt, reduceMotion: reduceMotion)
        fr.body = BBSIFigures.bodyUniform(presence: bodyPresence, time: now, lookSpeed: look360?.speed ?? 0, reduceMotion: reduceMotion)
        let forward = mode == .forward
        let lookFwd = look360?.basis.forward ?? SIMD3<Float>(0, 0, 1)
        #if DEBUG
        let dbgFlora = debugFloraMode
        #else
        let dbgFlora = BBSIFloraDebugMode.auto
        #endif
        let gatedZoeyTier = forward
            ? zoeyRarity.tick(dt: Double(dt), huntTier: hunt.zoey, bookOpen: hunt.bookOpen,
                              reduceMotion: reduceMotion, debugMode: dbgFlora)
            : .none
        let zoeyDir: SIMD3<Float>
        #if DEBUG
        if dbgFlora == .zoey || dbgFlora == .both {
            zoeyDir = simd_normalize(SIMD3<Float>(lookFwd.x, max(lookFwd.y - 0.10, -0.14), lookFwd.z))
        } else {
            zoeyDir = hunt.zoeyDirection
        }
        #else
        zoeyDir = hunt.zoeyDirection
        #endif
        fr.zoey = BBSIFigures.zoeyUniform(tier: gatedZoeyTier, direction: zoeyDir, forward: forward)
        if fr.zoey.w > 0 {
            // Her distance follows how much she likes you, and sometimes she is closer than the last frame allowed.
            fr.zoey.w *= zoeyMind.distance
            // At the far tier a cold Zoey stands off to the side, at the edge of where you look.
            if gatedZoeyTier == .far {
                let side: Float = (timeline.params.seed & 1) == 0 ? 1 : -1
                let ang = side * 0.32 * (1 - affection)
                let c = cos(ang), s = sin(ang)
                fr.zoey = SIMD4(c * fr.zoey.x + s * fr.zoey.z, fr.zoey.y, -s * fr.zoey.x + c * fr.zoey.z, fr.zoey.w)
            }
        }
        fr.book = forward
            ? bookFlora.tick(dt: Double(dt), bookOpen: hunt.bookOpen, bookDirection: hunt.bookDirection,
                             forward: lookFwd, reduceMotion: reduceMotion, debugMode: dbgFlora)
            : .zero
        fr.flora = SIMD4(forward ? zoeyRarity.lilyBloom : 0, 1, 1, 1)
    }

    /// House of H3r, one forward frame: the storm she makes (darker, hazier, wetter when cold), the lightning she
    /// shapes (more and harsher when cold, a little less when warm, >= 4 s apart), her mind, the lights' flicker in
    /// the dark holds, the mist's own drift and the rain's gusts. Reduce Motion or Reduce Flashing: no flicker, no
    /// drift or lag; stillness and a slow dip of light only.
    #if DEBUG
    static let dbgH3rOff = UserDefaults.standard.bool(forKey: "inlyBBH3rOff")
    /// Diagnosis: `-inlyBBH3rMask N` turns off parts (1 storm, 2 lightning, 4 view unease, 8 uniforms, 16 drift).
    static let dbgMask = UserDefaults.standard.integer(forKey: "inlyBBH3rMask")
    #else
    static let dbgMask = 0
    #endif
    private func applyH3r(_ fr: inout BBSIFrame, dt: Double) {
        #if DEBUG
        if Self.dbgH3rOff { return }
        #endif
        let w = BBSIAffection.world(affection)
        let seed = timeline.params.seed
        unease.tick(dt: livingPaused ? 0 : dt, affection: affection, reduceMotion: reduceMotion, seed: seed, reduceFlashing: reduceFlashing)
        zoeyMind.tick(dt: livingPaused ? 0 : dt, affection: affection, reduceMotion: reduceMotion, seed: seed ^ 0x2E0E)
        if Self.dbgMask & 1 == 0 { fr.applyAffectionWorld(w, gust: unease.gust) }
        let head = timeline.head
        if Self.dbgMask & 2 == 0 {
        _ = h3rSky.update(simBoltStep: head.boltStep, simPos: head.boltPos, simPower: head.boltPower, headStep: head.step,
                          stepRate: BBSISim.stepRate, affection: affection, seed: seed ^ 0xB017)
        fr.state.boltStep = h3rSky.visibleStep
        fr.state.boltPos = h3rSky.visiblePos
        fr.state.boltPower = h3rSky.visiblePower
        }
        if Self.dbgMask & 8 == 0 {
        fr.h3r = SIMD4(affection, zoeyMind.tilt, zoeyMind.turn, w.zoeyWrong)
        fr.h3r2 = SIMD4(unease.exposure, unease.fog.x, unease.fog.y, unease.gust)
        fr.lamps = SIMD4(unease.lampHold, unease.lampPulse, Float(unease.lampIndex % 4096), 0)
        }
        if Self.dbgMask & 16 == 0 {
        fr.driftScale = reduceMotion ? 0 : 0.8 + 0.9 * (1 - affection)
        }
    }

    /// The view lags a little behind your look and wanders off it (never more than about a degree); Back, pause
    /// and exits never pass through here. Off with Reduce Motion. A big jump (recentre, a cut) is taken at once.
    private func uneasy(_ b: (right: SIMD3<Float>, up: SIMD3<Float>, forward: SIMD3<Float>), dt: Double)
        -> (right: SIMD3<Float>, up: SIMD3<Float>, forward: SIMD3<Float>) {
        guard !reduceMotion, mode == .forward else { lagForward = b.forward; return b }
        #if DEBUG
        if Self.dbgH3rOff { return b }
        #endif
        if Self.dbgMask & 4 != 0 { return b }
        let tau = BBSIUnease.lag(affection: affection, reduceMotion: reduceMotion)
        var f = lagForward ?? b.forward
        if simd_dot(f, b.forward) < 0.85 || tau <= 0 { f = b.forward }
        else { f = simd_normalize(f + (b.forward - f) * Float(1 - exp(-dt / tau))) }
        lagForward = f
        // Wander: a slow yaw/pitch offset you cannot cancel.
        f = simd_normalize(f + b.right * unease.wanderYaw + b.up * unease.wanderPitch)
        // Carry the basis with the smallest rotation from the true forward to the uneasy one.
        let axis = simd_cross(b.forward, f)
        let sn = simd_length(axis)
        guard sn > 1e-6 else { return b }
        let k = axis / sn
        let cs = simd_dot(b.forward, f)
        func rot(_ v: SIMD3<Float>) -> SIMD3<Float> { v * cs + simd_cross(k, v) * sn + k * simd_dot(k, v) * (1 - cs) }
        return (simd_normalize(rot(b.right)), simd_normalize(rot(b.up)), f)
    }
    #endif

    private func frameBase(now: CFTimeInterval) -> BBSIFrame {
        let dt = min(max(now - (lastNow ?? now), 0), 0.1)
        lastNow = now
        if let c = camera, c.enabled {
            living.focusTarget = c.focus
            living.zoomFloor = c.zoomFloor
            living.glitch = c.glitch
            living.glitchSeed = c.glitchSeed
            living.flash = c.flash
        }
        #if !INLY_ADMIN
        if let look = look360 {
            look.tick(dt: Float(dt))
            let b = uneasy(look.basis, dt: dt)
            living.view360 = true
            living.camRight = b.right
            living.camUp = b.up
            living.camForward = b.forward
            living.lookSpeed = look.speed
        }
        #endif
        living.tick(dt: Float(dt), reduceMotion: reduceMotion, paused: livingPaused)
        let stepDt = 1.0 / Double(BBSISim.stepRate)
        switch mode {
        case .forward:
            // Arriving in a new world after an Enough: the black lifts off it.
            if closeFade > 0 { closeFade = max(0, closeFade - dt / Self.arriveFade) }
            acc += dt * (reduceMotion ? 0.6 : 1)
            var n = 0
            while acc >= stepDt, n < 6 {
                prev = timeline.head
                timeline.stepForward()
                acc -= stepDt
                n += 1
            }
            if acc >= stepDt { acc = acc.truncatingRemainder(dividingBy: stepDt) }
            currentStep = timeline.head.step
            let f = Float(acc / stepDt)
            let t = Double(prev.step) / Double(BBSISim.stepRate) + Double(f) * stepDt
            let st = timeline.head.step == 0 ? timeline.head : BBSISim.lerp(prev, timeline.head, f)
            var fr = BBSIFrame(state: st, time: timeline.head.step == 0 ? 0 : t, params: params, reduceMotion: reduceMotion, reduceFlashing: reduceFlashing)
            fr.living = living.uniforms(paused: livingPaused)
            sound?.update(frame: fr, rate: reduceMotion ? 0.6 : 1, unravel: 0, active: true, dt: dt)
            #if !INLY_ADMIN
            applyH3r(&fr, dt: dt)
            hunt.affection = affection
            hunt.tick(dt: dt, forward: huntForward, depth: depth)
            let near = hunt.zoey >= .superClose
            if near != huntSuperClose { huntSuperClose = near }
            if hunt.stayVisible != stayUnlocked { stayUnlocked = hunt.stayVisible }
            // Realism pass: the hunt's world flash is drawn inside the one-red grade (never past #690008), at the
            // same photosensitivity-safe amplitude and rate as before (BBSIHuntRules.flashAmp / flashHz, < 3 Hz).
            let calmFlash = reduceMotion || reduceFlashing
            let hAmp = BBSIHuntRules.flashAmp(proximity: hunt.proximity, reduce: calmFlash)
            let hHz = BBSIHuntRules.flashHz(proximity: hunt.proximity, reduce: calmFlash)
            // Pins' look: a cold Zoey makes their pulse a little harsher, a warm one softer (never past the cap).
            fr.huntFlash = Float(hAmp * (0.5 - 0.5 * cos(2 * Double.pi * hHz * hunt.time))) * (1 - 0.25 * affection)
            sound?.setTension(Float(hunt.tension), pulseHz: BBSIHuntRules.flashHz(proximity: hunt.proximity, reduce: reduceMotion || reduceFlashing),
                              time: hunt.time)
            #endif
            noteWeather(fr.state)
            #if INLY_ADMIN
            noteBolt(timeline.head)
            #else
            noteBolt(fr.state)   // the strike she let through (thunder follows only what is seen)
            #endif
            return fr

        case .unraveling:
            unravelElapsed += dt * demoSpeed
            let p = min(unravelElapsed / unravelDuration, 1)
            remaining = max(unravelDuration - unravelElapsed, 0) / demoSpeed
            let fr = unravelFrame(progress: p)
            sound?.update(frame: fr, rate: -BBSIStretch.rate(progress: p, from: unravelFrom, duration: unravelDuration),
                          unravel: Float(p), active: true, dt: dt)
            noteWeather(fr.state)
            if p >= 1 {
                mode = .resting
                restElapsed = 0
                store.clear()
                stayed = false
            }
            return fr

        case .resting, .closed:
            restElapsed += dt
            if mode == .resting, restElapsed > Self.restHold {
                closeFade = min((restElapsed - Self.restHold) / Self.fadeOut, 1)
                if closeFade >= 1 {
                    mode = .closed
                    sound?.stop()
                    onClosed?()
                    if playsOnAfterEnough { beginFreshSession() }
                }
            }
            var fr = BBSIFrame(state: timeline.first, time: 0, params: params, enhanced: true, unravel: 1, reduceMotion: reduceMotion, reduceFlashing: reduceFlashing)
            fr.living = living.uniforms(paused: livingPaused)
            sound?.update(frame: fr, rate: 0, unravel: 1, active: false, dt: dt)
            return fr
        }
    }

    /// Deterministic reverse frame at progress p (0...1). p = 1 is exactly
    /// the session's first frame.
    public func unravelFrame(progress p: Double) -> BBSIFrame {
        let cache = self.cache ?? BBSIRewindCache(timeline)
        self.cache = cache
        let t = BBSIStretch.simTime(progress: p, from: unravelFrom)
        let x = t * Double(BBSISim.stepRate)
        let n = Int(floor(x))
        let f = Float(x - Double(n))
        let a = cache.state(atStep: n)
        let st = f > 0 ? BBSISim.lerp(a, cache.state(atStep: n + 1), f) : a
        currentStep = n
        cache.prefetch(below: n)
        var fr = BBSIFrame(state: st, time: p >= 1 ? 0 : t, params: params, enhanced: true, unravel: Float(p), reduceMotion: reduceMotion, reduceFlashing: reduceFlashing)
        fr.living = living.uniforms(paused: livingPaused)
        return fr
    }

    // MARK: Actions

    /// Stay: pin this session. Saved now and again whenever the feed is left,
    /// so the next open resumes on this exact frame.
    public func stay() {
        guard mode == .forward else { return }
        stayed = true
        sound?.cue(.stay)
        living.choose(depth: depth, act: .stay, reduceMotion: reduceMotion)
        onChoice?(depth, .stay)
        #if !INLY_ADMIN
        // Hidden save: first press keeps how close you are to a pin, the next resumes from it.
        lastStay = hunt.stayPress()
        #endif
        persistIfStayed()
    }

    /// Deeper: go one layer in (Admin: up to depth 2; public: no limit, GB-33). Logs a `.deeper` event so Stay and
    /// Enough replay the harder sky. Returns true when depth actually rose, so
    /// the view can play the cut (whoosh + swipe) — not when already at 2.
    @discardableResult
    public func deeper() -> Bool {
        guard mode == .forward else { return false }
        let from = depth
        #if INLY_ADMIN
        let next = min(2, from + 1)
        timeline.inject(.deeper, x: Float(next))
        depth = next
        sound?.cue(.deeper)
        living.choose(depth: next, act: .deeper, reduceMotion: reduceMotion)
        onChoice?(from, .deeper)
        return next > from
        #else
        // GB-33: no cap. Every press goes one level further in (camera flight, lens punch, ink, cut, sound,
        // a harder sky); every 30...50 presses it zooms through into a new dimension. The sim reads the
        // logged depth with its own min(x, 2), so the weather kick per press stays the same size.
        let next = from + 1
        timeline.inject(.deeper, x: Float(next))
        depth = next
        sound?.cue(.deeper)
        lastDeeperJumped = living.deeper(depth: next, seed: params.seed, reduceMotion: reduceMotion)
        hunt.noteDeeper(depth: next)
        onChoice?(from, .deeper)
        return true
        #endif
    }

    #if !INLY_ADMIN
    /// GB-33 360: the phone-as-a-window camera. Nil keeps the old fixed framing.
    @ObservationIgnored public var look360: BBSILook360?
    /// GB-33: true when the last Deeper crossed into a new dimension.
    @ObservationIgnored public private(set) var lastDeeperJumped = false
    /// The world you are in (0 = this session's own sky).
    public var dimension: Int { living.jump >= 0 ? living.pendingDimension : living.dimension }
    #endif

    /// Enough: unravel from now back to the first frame over 6-10 minutes.
    public func enough() {
        guard mode == .forward else { return }
        onChoice?(depth, .enough)
        #if !INLY_ADMIN
        hunt.closeBook()
        #endif
        living.choose(depth: 0, act: .enough, reduceMotion: reduceMotion)
        #if !INLY_ADMIN
        living.returnHome(reduceMotion: reduceMotion)
        #endif
        unravelFrom = timeline.seconds
        unravelDuration = BBSIStretch.duration(forSpent: unravelFrom)
        unravelElapsed = 0
        remaining = unravelDuration / demoSpeed
        cache = BBSIRewindCache(timeline)
        mode = .unraveling
        sound?.cue(.enough)
        sound?.beginReverse()
    }

    /// Stop partway (after confirmation). The time already unwound stays
    /// unwound: the log is cut back here and the film plays on from it.
    public func stopUnravel() {
        guard mode == .unraveling else { return }
        timeline.truncate(toStep: currentStep)
        prev = timeline.state(atStep: max(currentStep - 1, 0))
        acc = 0
        cache = nil
        mode = .forward
        if stayed { persistIfStayed() }
    }

    /// A touch sends a gust of wind across the sky (view-normalized point,
    /// 0...1, top-left origin). Logged, so replay and Enough stay exact.
    public func touch(u: Double, v: Double, aspect: Double) {
        guard mode == .forward else { return }
        timeline.inject(x: Float((u - 0.5) * aspect * 2), y: Float((v - 0.5) * 2))
    }

    /// Bass hit from Inly's Mic mode (0...1). At most two logged per second; strikes keep the 4 s gap.
    public func musicHit(strength: Double) {
        guard mode == .forward else { return }
        let step = timeline.head.step
        guard step - lastBassStep >= BBSISim.stepRate / 2 else { return }
        lastBassStep = step
        timeline.inject(.bass, x: Float(min(max(strength, 0), 1)))
    }

    /// Song mood from metadata (energy, valence 0...1). Logged at most once every 2 s.
    public func musicMood(energy: Double, valence: Double) {
        guard mode == .forward else { return }
        let step = timeline.head.step
        guard step - lastMoodStep >= BBSISim.stepRate * 2 else { return }
        lastMoodStep = step
        timeline.inject(.mood, x: Float(min(max(energy, 0), 1)), y: Float(min(max(valence, 0), 1)))
    }

    private func noteBolt(_ s: BBSIState) {
        guard s.boltStep != lastBoltStep, s.boltStep > -100_000 else { return }
        lastBoltStep = s.boltStep
        guard let onBolt else { return }
        let cap: Float = (reduceFlashing || reduceMotion) ? 0.2 : 1
        onBolt(s.boltPower * cap, s.boltPos)
    }

    private func noteWeather(_ s: BBSIState) {
        let w = s.weatherPhase
        if w != weather { weather = w }
    }

    public func persistIfStayed() {
        guard stayed, mode == .forward || mode == .unraveling else { return }
        var tl = timeline
        if mode == .unraveling { tl.truncate(toStep: currentStep) }
        let saved = BBSISaved(version: BBSISaved.currentVersion, timeline: tl, accumulator: mode == .forward ? acc : 0,
                              audio: sound?.snapshot ?? BBSIAudioState(), savedAt: Date())
        do { try store.save(saved) } catch { print("BBSI stay save failed: \(error)") }
    }

    /// A new sky in place after an Enough has closed (the Stay file was already cleared when it landed).
    func beginFreshSession(seed: UInt64? = nil) {
        guard mode == .closed else { return }
        sound?.stop()
        let s = seed ?? UInt64.random(in: 1...UInt64.max)
        timeline = BBSITimeline(params: .make(seed: s, bias: bias))
        acc = 0
        prev = timeline.head
        #if !INLY_ADMIN
        hunt.newSession(seed: s)
        zoeyRarity.reset(seed: s)
        bookFlora.reset()
        #endif
        currentStep = timeline.head.step
        lastBoltStep = timeline.head.boltStep
        lastBassStep = -1_000_000
        lastMoodStep = -1_000_000
        cache = nil
        unravelFrom = 0
        unravelElapsed = 0
        unravelDuration = 0
        remaining = 0
        restElapsed = 0
        depth = 0
        living = LivingArtLook.State()
        #if !INLY_ADMIN
        lastDeeperJumped = false
        // A new session frames like a fresh visit: looking ahead again.
        look360?.recenter()
        #endif
        stayed = false
        resumed = false
        weather = .clear
        lastNow = nil
        // Stays black for the first frame and lifts over `arriveFade`, so the cut into the new world is hidden.
        closeFade = 1
        mode = .forward
        if audioOn {
            sound = BBSISoundscape(params: timeline.params, restore: nil)
            sound?.start()
        }
        reloadPins()
    }

    /// Pins for the current depth (layer 1 after the first Deeper, layer 2 once depth is 2 or more).
    public var visiblePins: [BBSIPin] { pinWorld.visible(depth: depth) }
    public var foundVisibleCount: Int { visiblePins.filter { foundPins.contains($0.id) }.count }

    /// Rebuild the hunt from the current session seed. Found marks and beliefs start over.
    #if !INLY_ADMIN
    /// Zoey's affection for this visit (BBSIAffection.visit, computed by the host from Your Sessions on this phone).
    /// Set before the first frame; it never changes mid-session, so nothing in the world jumps.
    public func setAffection(_ a: Float) {
        affection = min(max(a.isFinite ? a : 0.5, 0), 1)
        affectionSet = true
        hunt.affection = affection
        reloadPins()
    }
    #endif

    func reloadPins(at date: Date = Date()) {
        #if !INLY_ADMIN
        // The pins' reports: colder, more of them lie (BBSIAffection.pins misleading share).
        pinWorld = BBSIPinWorld.build(seed: timeline.params.seed, night: BBSIPinWorld.night(hour: bias?.hour),
                                      credulity: BBSIAffection.pins(affection).misleading, at: date)
        #else
        pinWorld = BBSIPinWorld.build(seed: timeline.params.seed, night: BBSIPinWorld.night(hour: bias?.hour), at: date)
        #endif
        foundPins = []
        pinBeliefs = [:]
    }

    /// Record a found pin. The host plays the haptic and opens the report.
    @discardableResult
    public func findPin(_ pin: BBSIPin) -> Bool {
        guard mode == .forward, depth > 0, pin.layer <= depth, !foundPins.contains(pin.id) else { return false }
        guard pinWorld.pins.contains(where: { $0.id == pin.id }) else { return false }
        foundPins.insert(pin.id)
        return true
    }

    public func believePin(_ pin: BBSIPin, _ value: Int) {
        guard foundPins.contains(pin.id) else { return }
        pinBeliefs[pin.id] = value
    }

    public func belief(of pin: BBSIPin) -> Int { pinBeliefs[pin.id] ?? 0 }

    #if !INLY_ADMIN
    /// Where the camera looks, in the sky's world frame (the hunt measures pins against it).
    public var huntForward: SIMD3<Float> { living.view360 ? living.camForward : SIMD3<Float>(0, 0, 1) }
    #endif

    public func pauseClock() { lastNow = nil }

    func record(fps: Double, gpuMs: Double, quality: BBSIQuality) {
        stats = BBSIStats(fps: fps, gpuMs: gpuMs, targetFPS: quality.fps, sceneScale: quality.sceneScale, step: currentStep)
    }
}

public nonisolated struct BBSIStats: Equatable, Sendable {
    public var fps: Double = 0
    public var gpuMs: Double = 0
    public var targetFPS: Int = 0
    public var sceneScale: Float = 0
    public var step: Int = 0
}

/// The three Bloodbook choices, same names as BBAct in the app's BBRsi book.
public enum BBSIAct: String, Sendable, Equatable {
    case stay, deeper, enough
}
