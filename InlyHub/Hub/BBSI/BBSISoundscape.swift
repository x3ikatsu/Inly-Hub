import AVFoundation
import Foundation
import os
import simd

/// Synth state that Stay persists, so sound resumes where it left off.
public nonisolated struct BBSIAudioState: Codable, Equatable, Sendable {
    var beatPhase: Double = 0
    var osc: [Double] = [0, 0, 0, 0, 0, 0]
    var noise: UInt64 = 0x1234_5678_9ABC_DEF1
    var simTime: Double = 0
    var filters: [Float] = [0, 0, 0, 0, 0, 0]

    public init() {}
}

/// What the sky tells the sound each frame.
nonisolated struct BBSISynthTargets: Sendable {
    var simTime: Double = 0
    /// Signed sim seconds per wall second. 1 forward, negative in Enough.
    var rate: Double = 1
    var unravel: Float = 0
    var reveal: Float = 0
    var master: Float = 0
    var root: Float = 50
    var bpm: Float = 58
    var breathPeriod: Float = 10
    var rain: Float = 0
    var wind: Float = 0
    var dark: Float = 0
    /// Sim time the current thunder roll starts (bolt time + distance delay).
    var thunderAt: Double = -1000
    var thunderPower: Float = 0
}

/// Procedural weather soundscape: rain hiss and patter, wind with gusts,
/// distant thunder rolls that follow each lightning flash after a distance
/// delay, a low drone bed and a very quiet breath/heartbeat pulse. Every
/// part is a function of sim time and weather, so in Enough it runs
/// backward with the picture (thunder swells in, then the drops lift).
nonisolated final class BBSIVoice: @unchecked Sendable {
    private struct Shared {
        var targets = BBSISynthTargets()
        var exported = BBSIAudioState()
    }

    private let shared: OSAllocatedUnfairLock<Shared>
    private var st: BBSIAudioState
    private var gain: Float = 0
    private var rainS: Float = 0
    private var windS: Float = 0
    private var thunderPhase: Double = 0
    private var masterLP: Float = 0
    #if !INLY_ADMIN
    /// 271059 #9: the last targets read, used when the main thread holds the lock (the render thread never waits).
    private var lastTargets = BBSISynthTargets()
    #endif

    init(params: BBSIParams, restore: BBSIAudioState?) {
        var s = restore ?? BBSIAudioState()
        if restore == nil {
            var r = BBSIRNG(seed: params.seed ^ 0x50_55_4C_53_45)
            s.noise = r.next() | 1
            for i in 0..<s.osc.count { s.osc[i] = Double(r.range(0, 6.283)) }
        }
        st = s
        var t = BBSISynthTargets()
        t.root = params.droneRoot
        t.bpm = params.bpm
        t.breathPeriod = params.breathPeriod
        t.simTime = s.simTime
        shared = OSAllocatedUnfairLock(initialState: Shared(targets: t, exported: s))
        #if !INLY_ADMIN
        lastTargets = t
        // Separate array storage for the render state and the shared copy, so neither write ever copies on write.
        st.osc = st.osc.map { $0 }
        st.filters = st.filters.map { $0 }
        #endif
    }

    func set(_ update: @Sendable (inout BBSISynthTargets) -> Void) {
        shared.withLock { update(&$0.targets) }
    }

    var snapshot: BBSIAudioState { shared.withLock { $0.exported } }

    /// Thunder roll envelope: soft attack, long rumbling tail (seconds).
    static func thunderEnv(_ dt: Double) -> Float {
        guard dt > 0, dt < 9 else { return 0 }
        let x = Float(dt)
        return (1 - exp(-x / 0.45)) * exp(-x / 2.4)
    }

    func render(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>?, frames: Int, sampleRate: Double) {
        #if INLY_ADMIN
        let tg = shared.withLock { $0.targets }
        #else
        // 271059 #9 (Ry: static in Inly SI's voice): the render thread is real time. It no longer waits on the lock
        // or allocates; a missed deadline is a gap of digital silence, heard as a crackle (measured: 4 gaps of
        // 21-128 ms in 38 s on the 271058 Calm mix).
        let tg = shared.withLockIfAvailable { $0.targets } ?? lastTargets
        lastTargets = tg
        #endif
        if abs(st.simTime - tg.simTime) > 0.25 { st.simTime = tg.simTime }

        let dt = 1.0 / sampleRate
        let p = tg.unravel
        let pitch = Double(powf(2, -3 * p / 12))
        let gainTarget = tg.master * (p > 0 ? powf(max(1 - p, 0), 1.6) : 1)
        let cutoff = 220 + 9000 * Double((1 - p) * (1 - p))
        let mCoef = Float(1 - exp(-2 * Double.pi * cutoff * dt))
        let gCoef = Float(1 - exp(-dt / 0.06))
        let sCoef = Float(1 - exp(-dt / 0.5))
        let root = Double(tg.root) * pitch
        #if INLY_ADMIN
        let freqs = [root, root * 1.5 * 1.003, root * 2 * 0.997, root * 0.5, root * 3.01]
        let amps: [Float] = [0.040, 0.022, 0.014, 0.060, 0.008]
        #else
        // Stack values, not arrays: no heap allocation inside the audio callback.
        let freqs = SIMD8<Double>(root, root * 1.5 * 1.003, root * 2 * 0.997, root * 0.5, root * 3.01, 0, 0, 0)
        let amps = SIMD8<Float>(0.040, 0.022, 0.014, 0.060, 0.008, 0, 0, 0)
        #endif
        let twoPi = 2 * Double.pi
        let beatRate = tg.rate * Double(tg.bpm) / 60
        // One-pole coefficients for the noise colours.
        let rainHi = Float(1 - exp(-2 * Double.pi * 5200 * dt))
        let rainLo = Float(1 - exp(-2 * Double.pi * 900 * dt))
        let windC = Float(1 - exp(-2 * Double.pi * (260 + 520 * Double(tg.wind)) * dt))
        let thunC = Float(1 - exp(-2 * Double.pi * 95 * pitch * dt))
        let thunC2 = Float(1 - exp(-2 * Double.pi * 40 * dt))

        for i in 0..<frames {
            gain += (gainTarget - gain) * gCoef
            rainS += (tg.rain - rainS) * sCoef
            windS += (tg.wind - windS) * sCoef
            st.simTime += tg.rate * dt
            let breath = Float(0.5 - 0.5 * cos(twoPi * st.simTime / Double(tg.breathPeriod)))

            st.beatPhase += beatRate * dt
            if abs(st.beatPhase) > 1e6 { st.beatPhase = st.beatPhase.truncatingRemainder(dividingBy: 1) }
            let x = Float(st.beatPhase - floor(st.beatPhase))
            func bump(_ c: Float, _ w: Float) -> Float {
                let d = abs(x - c)
                return d < w ? 0.5 + 0.5 * cos(Float.pi * d / w) : 0
            }
            let env = bump(0.08, 0.07) + 0.6 * bump(0.30, 0.06)
            st.osc[5] += twoPi * 42 * pitch * Double(1 + 0.35 * env) * dt
            if st.osc[5] > twoPi { st.osc[5] -= twoPi }
            let thump = Float(sin(st.osc[5])) * env * env * 0.12 * (1 - 0.6 * rainS)

            var drone: Float = 0
            for k in 0..<5 {
                st.osc[k] += twoPi * freqs[k] * dt
                if st.osc[k] > twoPi { st.osc[k] -= twoPi }
                drone += Float(sin(st.osc[k])) * amps[k] * (k == 4 ? tg.reveal * 2 : 1)
            }
            drone *= (0.7 + 0.2 * breath) * (0.6 + 0.6 * tg.dark)

            st.noise ^= st.noise << 13
            st.noise ^= st.noise >> 7
            st.noise ^= st.noise << 17
            let white = Float(st.noise >> 40) / Float(1 << 24) * 2 - 1
            // Rain: band-passed hiss plus sparse patter.
            st.filters[0] += (white - st.filters[0]) * rainHi
            st.filters[1] += (white - st.filters[1]) * rainLo
            let hiss = (st.filters[0] - st.filters[1]) * 0.55
            let patter: Float = (st.noise & 0x3FF) < UInt64(2 + 60 * rainS) ? white * 0.5 : 0
            st.filters[2] += (patter - st.filters[2]) * rainHi
            let rain = (hiss + st.filters[2]) * rainS * 0.5
            // Wind: low-passed noise with slow gusting.
            st.filters[3] += (white - st.filters[3]) * windC
            let gustLFO = 0.6 + 0.4 * Float(sin(st.simTime * 0.37) * sin(st.simTime * 0.11 + 1.3))
            let wind = st.filters[3] * (0.08 + 0.55 * windS) * gustLFO * (0.8 + 0.2 * breath)
            // Thunder: deep filtered noise roll after the flash.
            let te = Self.thunderEnv(st.simTime - tg.thunderAt) * tg.thunderPower
            st.filters[4] += (white - st.filters[4]) * thunC
            st.filters[5] += (st.filters[4] - st.filters[5]) * thunC2
            thunderPhase += twoPi * 0.9 * dt
            let rumble = 0.75 + 0.25 * Float(sin(thunderPhase * 3.1) * sin(thunderPhase))
            let thunder = st.filters[5] * te * 2.6 * rumble

            let mix = drone + thump + rain + wind + thunder
            // Enough closes a master low-pass as it nears the first sky.
            masterLP += (mix - masterLP) * mCoef
            let out = tanhf(masterLP * 1.2) * gain
            left[i] = out
            right?[i] = out
        }
        #if INLY_ADMIN
        let exported = st
        shared.withLock { $0.exported = exported }
        #else
        // Copy the numbers into the shared arrays in place (no copy-on-write allocation next callback); skip if busy.
        shared.withLockIfAvailable { s in
            s.exported.beatPhase = st.beatPhase
            s.exported.noise = st.noise
            s.exported.simTime = st.simTime
            if s.exported.osc.count == st.osc.count { for k in 0..<st.osc.count { s.exported.osc[k] = st.osc[k] } }
            if s.exported.filters.count == st.filters.count { for k in 0..<st.filters.count { s.exported.filters[k] = st.filters[k] } }
        }
        #endif
    }
}

/// Cue sounds, synthesized once. Stay: a soft rising fifth. Enough: a
/// reversed-bell swell that falls, so the two never get confused.
/// Deeper: a short whoosh (web Bloodbook cut()), not a new bed.
nonisolated enum BBSICue: Sendable {
    case stay, enough, deeper

    func samples(sampleRate sr: Double, root: Float) -> [Float] {
        let seconds: Double
        switch self {
        case .stay: seconds = 2.6
        case .enough: seconds = 3.2
        case .deeper: seconds = 0.54
        }
        let len = Int(sr * seconds)
        var out = [Float](repeating: 0, count: len)
        let base = Double(root) * 8
        switch self {
        case .stay:
            let notes: [(Double, Double)] = [(0, base), (0.18, base * 1.5)]
            for (start, f) in notes {
                let s0 = Int(start * sr)
                for i in s0..<len {
                    let t = Double(i - s0) / sr
                    let env = min(t / 0.015, 1) * exp(-t * 2.1)
                    out[i] += Float(env * (sin(2 * .pi * f * t) + 0.25 * sin(2 * .pi * f * 2.01 * t))) * 0.16
                }
            }
        case .enough:
            let notes: [(Double, Double)] = [(0, base * 1.5), (0.9, base)]
            for (start, f) in notes {
                let s0 = Int(start * sr)
                let swell = 1.4
                for i in s0..<len {
                    let t = Double(i - s0) / sr
                    let env = t < swell ? pow(t / swell, 2.2) : exp(-(t - swell) * 3.5)
                    out[i] += Float(env * (sin(2 * .pi * f * t) + 0.2 * sin(2 * .pi * f * 2.0 * t))) * 0.13
                }
            }
        case .deeper:
            // bloodbook.tsx Bed.cut(): bandpassed noise 1400→90 Hz (~0.4 s) +
            // a falling saw 72→24 Hz (~0.54 s). Deterministic from root.
            var phase = 0.0
            var lp = 0.0
            for i in 0..<len {
                let t = Double(i) / sr
                let n = sin(Double(i) * 127.1 + Double(root) * 13.7) * 43758.5453
                let noise = (n - floor(n)) * 2 - 1
                let hz = t >= 0.36 ? 90.0 : 1400.0 * pow(90.0 / 1400.0, t / 0.36)
                let a = exp(-hz * 2 * .pi / sr)
                lp = (1 - a) * noise + a * lp
                let burst = t < 0.04 ? t / 0.04 : (t < 0.4 ? exp(-(t - 0.04) * 8) : 0)
                out[i] += Float(lp * burst) * 0.22
                let sawHz = t >= 0.5 ? 24.0 : 72.0 * pow(24.0 / 72.0, t / 0.5)
                phase += 2 * .pi * sawHz / sr
                let saw = (phase / .pi).truncatingRemainder(dividingBy: 2) - 1
                let sawEnv = t < 0.05 ? t / 0.05 : exp(-(t - 0.05) * 6)
                out[i] += Float(saw * sawEnv) * 0.08
            }
        }
        return out
    }

    func buffer(format: AVAudioFormat, root: Float) -> AVAudioPCMBuffer? {
        let s = samples(sampleRate: format.sampleRate, root: root)
        guard let b = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(s.count)) else { return nil }
        b.frameLength = AVAudioFrameCount(s.count)
        for c in 0..<Int(format.channelCount) {
            if let ch = b.floatChannelData?[c] { s.withUnsafeBufferPointer { ch.update(from: $0.baseAddress!, count: s.count) } }
        }
        return b
    }
}

/// AVAudioEngine host: procedural voice + cue player + optional stem layers.
public final class BBSISoundscape {
    private let engine = AVAudioEngine()
    let voice: BBSIVoice
    private var source: AVAudioSourceNode?
    private let cuePlayer = AVAudioPlayerNode()
    private var stems: [BBSIStemLayer] = []
    private let params: BBSIParams
    private var running = false
    public var level: Float = 0.8

    public init(params: BBSIParams, restore: BBSIAudioState?, stemBundle: Bundle? = nil) {
        self.params = params
        voice = BBSIVoice(params: params, restore: restore)
        let out = engine.outputNode.outputFormat(forBus: 0)
        let sr = out.sampleRate > 0 ? out.sampleRate : 48_000
        guard let fmt = AVAudioFormat(standardFormatWithSampleRate: sr, channels: 2) else { return }
        let src = Self.makeSource(voice, format: fmt)
        source = src
        engine.attach(src)
        #if !INLY_ADMIN
        // Bloodbook pins: the sky's own synth (never Zoey's voice, which plays elsewhere) runs through a tension
        // stage: a slight rise in pitch, a closing filter with a low-mid push, and a slow throb at the flash rate.
        engine.attach(tensionRate)
        engine.attach(tensionEQ)
        let lp = tensionEQ.bands[0]
        lp.filterType = .lowPass; lp.frequency = 18_000; lp.bypass = false
        let body = tensionEQ.bands[1]
        body.filterType = .parametric; body.frequency = 220; body.bandwidth = 1.2; body.gain = 0; body.bypass = false
        engine.connect(src, to: tensionRate, format: fmt)
        engine.connect(tensionRate, to: tensionEQ, format: fmt)
        engine.connect(tensionEQ, to: engine.mainMixerNode, format: fmt)
        #else
        engine.connect(src, to: engine.mainMixerNode, format: fmt)
        #endif
        engine.attach(cuePlayer)
        engine.connect(cuePlayer, to: engine.mainMixerNode, format: fmt)
        let manifest = BBSIStemManifest.load(from: stemBundle ?? .main)
        for stem in manifest.pick(seed: params.seed) {
            if let layer = BBSIStemLayer(stem: stem, bundle: stemBundle ?? .main, engine: engine) { stems.append(layer) }
        }
    }

    nonisolated static func makeSource(_ voice: BBSIVoice, format: AVAudioFormat) -> AVAudioSourceNode {
        let sr = format.sampleRate
        return AVAudioSourceNode(format: format) { _, _, frameCount, abl -> OSStatus in
            let list = UnsafeMutableAudioBufferListPointer(abl)
            guard list.count >= 1, let l = list[0].mData?.assumingMemoryBound(to: Float.self) else { return noErr }
            let r = list.count > 1 ? list[1].mData?.assumingMemoryBound(to: Float.self) : nil
            voice.render(left: l, right: r, frames: Int(frameCount), sampleRate: sr)
            return noErr
        }
    }

    public func start() {
        guard !running else { return }
        let session = AVAudioSession.sharedInstance()
        // Ambient: respects the silent switch and mixes with the user's audio.
        try? session.setCategory(.ambient, mode: .default, options: [.mixWithOthers])
        try? session.setActive(true)
        if InlyTestAudio.muted { engine.mainMixerNode.outputVolume = 0 }
        do {
            try engine.start()
            running = true
            stems.forEach { $0.playForward() }
        } catch {
            print("BBSI audio start failed: \(error)")
        }
    }

    public func stop() {
        guard running else { return }
        engine.pause()
        running = false
    }

    func update(frame f: BBSIFrame, rate: Double, unravel: Float, active: Bool, dt: Double) {
        let lvl = active ? level : 0
        let s = f.state
        let reveal = BBSILook.markReveal(f.time, f.params)
        // Thunder arrives after the flash: farther bolts, longer delay.
        let boltT = Double(s.boltStep) / Double(BBSISim.stepRate)
        let delay = 1.2 + Double(simd_length(s.boltPos)) * 0.09
        let power = s.boltPower * (f.reduceFlashing ? 0.7 : 1)
        voice.set {
            $0.simTime = f.time
            $0.rate = rate
            $0.unravel = unravel
            $0.reveal = reveal
            $0.master = lvl
            $0.rain = s.rain
            $0.wind = min(s.wind, 1)
            $0.dark = s.dark
            $0.thunderAt = boltT + delay
            $0.thunderPower = power
        }
        let weather: [BBSIStem.Follow: Float] = [.rain: s.rain, .wind: min(s.wind, 1), .storm: s.dark, .clear: 1 - s.coverNear]
        for l in stems { l.update(rate: rate, unravel: unravel, weather: weather, dt: dt) }
    }

    func cue(_ c: BBSICue) {
        guard running, let fmt = source?.outputFormat(forBus: 0), let b = c.buffer(format: fmt, root: params.droneRoot) else { return }
        cuePlayer.scheduleBuffer(b, at: nil, options: .interrupts)
        if !cuePlayer.isPlaying { cuePlayer.play() }
    }

    #if !INLY_ADMIN
    private let tensionRate = AVAudioUnitVarispeed()
    private let tensionEQ = AVAudioUnitEQ(numberOfBands: 2)

    /// 0 = relaxed, 1 = right on a pin. Pitch up to about +85 cents, the filter closes from 18 kHz to 3.5 kHz,
    /// a +4 dB low-mid push, and a throb of up to -6 dB at `pulseHz` (the same safe rate as the world flash).
    func setTension(_ t: Float, pulseHz: Double, time: Double) {
        let k = min(max(t, 0), 1)
        tensionRate.rate = 1 + 0.05 * k
        tensionEQ.bands[0].frequency = 18_000 - 14_500 * k
        tensionEQ.bands[1].gain = 4 * k
        let throb = 0.5 - 0.5 * cos(2 * Double.pi * pulseHz * time)
        tensionEQ.globalGain = -6 * k * Float(throb)
    }
    #endif

    func beginReverse() { stems.forEach { $0.crossfadeToReverse(duration: 4) } }

    var snapshot: BBSIAudioState { voice.snapshot }
}
