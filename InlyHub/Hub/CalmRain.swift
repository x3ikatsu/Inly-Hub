#if !INLY_ADMIN
import AVFoundation
import Foundation

/// 271059 #9 (Ry: "remove the static", "fix the rain then too"). The Calm screen's own rain, replacing the Bloodbook
/// weather synth there. That synth's rain is white noise band-passed up to 5.2 kHz plus single-sample impulses, which
/// reads as hiss and crackle (capture: bed centroid ~6.9 kHz). This one is soft by construction:
/// - the wash is pink-ish noise, low-passed twice (~1.1 kHz and ~2.4 kHz), with a slow swell, so nothing sits up high;
/// - drops are short smooth bursts (8-25 ms, raised-cosine attack, exponential tail), band-limited to 0.6-2.2 kHz,
///   never single samples, so there is no click;
/// - thunder is a far, low rumble (< 120 Hz) with a 0.4 s attack and a long tail;
/// - all levels glide (60 ms), the output passes a gentle soft clip, and the callback never allocates or locks.
nonisolated final class CalmRain: @unchecked Sendable {
    /// Written on the main thread, read by the audio thread. Word-sized floats; a torn read is impossible on arm64.
    var master: Float = 0
    var thunderAt: Double = -1000     // seconds since start
    private var t: Double = 0
    private var gain: Float = 0
    private var rng: UInt64 = 0x9E37_79B9_7F4A_7C15
    // pink-ish noise (Paul Kellet economy filter) and the two low-passes
    private var b0: Float = 0, b1: Float = 0, b2: Float = 0
    private var hpL: Float = 0, hpR: Float = 0
    private var lp1L: Float = 0, lp2L: Float = 0, lp1R: Float = 0, lp2R: Float = 0
    // drops
    private var dropEnv: Float = 0, dropDecay: Float = 0, dropAttack: Float = 0, dropPhase: Float = 0
    private var dropAmp: Float = 0, dropPan: Float = 0.5, dropBP1: Float = 0, dropBP2: Float = 0
    // thunder
    private var th1: Float = 0, th2: Float = 0, lastThunder: Float = 0

    @inline(__always) private func white() -> Float {
        rng ^= rng << 13; rng ^= rng >> 7; rng ^= rng << 17
        return Float(rng >> 40) / Float(1 << 24) * 2 - 1
    }

    @_optimize(speed)   // runs per sample on the audio thread; keep it fast even in Debug builds
    func render(left l: UnsafeMutablePointer<Float>, right r: UnsafeMutablePointer<Float>?, frames: Int, sampleRate sr: Double) {
        let dt = 1.0 / sr
        let c1 = Float(1 - exp(-2 * Double.pi * 1100 * dt))
        let c2 = Float(1 - exp(-2 * Double.pi * 2400 * dt))
        let gC = Float(1 - exp(-dt / 0.06))
        let hpC = Float(1 - exp(-2 * Double.pi * 55 * dt))   // takes the sub-audio rumble out of the wash
        let thC1 = Float(1 - exp(-2 * Double.pi * 120 * dt))
        let thC2 = Float(1 - exp(-2 * Double.pi * 45 * dt))
        let dC1 = Float(1 - exp(-2 * Double.pi * 2200 * dt))
        let dC2 = Float(1 - exp(-2 * Double.pi * 600 * dt))
        let target = master
        let dropRate = Float(14 * dt)   // ~14 soft drops a second
        // slow things are computed once per buffer (<= 43 ms), not per sample
        let tb = t + Double(frames) * dt * 0.5
        let swell = Float(0.82 + 0.18 * sin(tb * 0.21) * sin(tb * 0.077 + 0.6))
        let ttb = tb - thunderAt
        let thunderOn = ttb > 0 && ttb < 10
        let thEnv: Float = thunderOn ? Float((1 - exp(-ttb / 0.4)) * exp(-ttb / 2.6) * (0.75 + 0.25 * sin(ttb * 2.9) * sin(ttb * 0.9)) * 2.2) : 0
        var thG = lastThunder
        let thStep = (thEnv - thG) / Float(max(frames, 1))
        for i in 0..<frames {
            gain += (target - gain) * gC
            t += dt
            let w = white()
            // pink-ish wash
            b0 = 0.99765 * b0 + w * 0.0990460
            b1 = 0.96300 * b1 + w * 0.2965164
            b2 = 0.57000 * b2 + w * 1.0526913
            let pink = (b0 + b1 + b2 + w * 0.1848) * 0.11
            lp1L += (pink - lp1L) * c1; lp2L += (lp1L - lp2L) * c2
            let w2 = white()
            let pinkR = pink * 0.7 + w2 * 0.03
            lp1R += (pinkR - lp1R) * c1; lp2R += (lp1R - lp2R) * c2
            hpL += (lp2L - hpL) * hpC; hpR += (lp2R - hpR) * hpC
            var outL = (lp2L - hpL) * swell * 0.9
            var outR = (lp2R - hpR) * swell * 0.9
            // drops: start a new one at random when the last has faded
            if dropEnv < 0.0005, (Float(rng & 0xFFFF) / 65535) < dropRate {
                dropAttack = 0; dropEnv = 0.0006
                dropDecay = Float(exp(-dt / Double(0.008 + Double(rng >> 60) * 0.0011)))
                dropAmp = 0.05 + Float((rng >> 52) & 0xFF) / 255 * 0.07
                dropPan = Float((rng >> 44) & 0xFF) / 255
            }
            if dropEnv > 0.0001 {
                if dropAttack < 1 { dropAttack = min(1, dropAttack + Float(dt / 0.003)); dropEnv = 0.5 - 0.5 * cos(Float.pi * dropAttack) }
                else { dropEnv *= dropDecay }
                dropBP1 += (w2 - dropBP1) * dC1; dropBP2 += (dropBP1 - dropBP2) * dC2
                let d = (dropBP1 - dropBP2) * dropEnv * dropAmp * 3
                outL += d * (1 - dropPan); outR += d * dropPan
            } else { dropEnv = 0 }
            // far thunder
            thG += thStep
            if thunderOn || thG > 0.0001 {
                th1 += (w - th1) * thC1; th2 += (th1 - th2) * thC2
                let rumble = th2 * thG
                outL += rumble; outR += rumble
            }
            l[i] = tanhf(outL * 1.1) * gain
            r?[i] = tanhf(outR * 1.1) * gain
        }
        lastThunder = thEnv
    }

    static func makeSource(_ rain: CalmRain, format: AVAudioFormat) -> AVAudioSourceNode {
        let sr = format.sampleRate
        return AVAudioSourceNode(format: format) { _, _, frameCount, abl -> OSStatus in
            let list = UnsafeMutableAudioBufferListPointer(abl)
            guard list.count >= 1, let l = list[0].mData?.assumingMemoryBound(to: Float.self) else { return noErr }
            let r = list.count > 1 ? list[1].mData?.assumingMemoryBound(to: Float.self) : nil
            rain.render(left: l, right: r, frames: Int(frameCount), sampleRate: sr)
            return noErr
        }
    }
}
#endif
