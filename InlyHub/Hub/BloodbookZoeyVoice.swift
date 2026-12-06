// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Zoey in Bloodbook at four distances: far, close, super close, and in your ear. Spatial audio on the phone
// (AVAudioEnvironmentNode, HRTF), placed where her figure stands; in your ear she is a few centimetres from one
// side with no room on her. Bloodbook is a world in the H3r house, so she uses the H3r house voice (Zoey's
// approved v6 takes, InlyHub/CalmVoice/h3r-*-v6.m4a, soft trance, AAC LC 24 kHz mono): played exactly as
// bundled, never time-stretched, never pitch-shifted, never re-leveled or re-encoded. The HRTF spatializer
// places her at each distance. Nothing leaves the phone.

#if !INLY_ADMIN
import AVFoundation
import Foundation

@MainActor
final class BloodbookZoeyVoice {
    /// Bundled clip (resource name, .m4a) per distance. H3r house voice v6, approved by Ry.
    ///  far "Keep going, I'll wait." / close "Listen, can you hear it?" / super close "It's right here." /
    ///  in your ear "I'm right here with you."
    static let lines: [BBSIZoeyTier: String] = [
        .far: "h3r-1-v6", .close: "h3r-2-v6", .superClose: "h3r-3-v6", .inYourEar: "h3r-4-v6",
    ]
    /// A tier speaks at most this often (s), and any line waits this long after the last (s).
    static let tierCooldown: Double = 45
    static let gap: Double = 14

    private let engine = AVAudioEngine()
    private let env = AVAudioEnvironmentNode()
    private let player = AVAudioPlayerNode()
    private var buffers: [String: AVAudioPCMBuffer] = [:]
    private var built = false
    private var lastTier: BBSIZoeyTier = .none
    private var lastSpoke: [BBSIZoeyTier: Date] = [:]
    private var lastAny = Date.distantPast
    private var earSide: Float = 1

    private func build() -> Bool {
        if built { return !buffers.isEmpty }
        built = true
        for id in Set(Self.lines.values) {
            guard let url = Bundle.main.url(forResource: id, withExtension: "m4a"),
                  let f = try? AVAudioFile(forReading: url),
                  let b = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: AVAudioFrameCount(f.length)) else { continue }
            try? f.read(into: b)
            buffers[id] = b
        }
        guard let fmt = buffers.values.first?.format, fmt.channelCount == 1 else { return false }
        engine.attach(env)
        engine.attach(player)
        engine.connect(player, to: env, format: fmt)
        engine.connect(env, to: engine.mainMixerNode, format: nil)
        ZoeyVoiceMeter.attach(to: player)   // Home logo voice reaction: Zoey's own playback only, never the mic
        player.renderingAlgorithm = .HRTFHQ
        player.sourceMode = .pointSource
        env.distanceAttenuationParameters.distanceAttenuationModel = .inverse
        env.distanceAttenuationParameters.referenceDistance = 0.5
        env.distanceAttenuationParameters.maximumDistance = 60
        env.reverbParameters.enable = true
        env.reverbParameters.loadFactoryReverbPreset(.largeChamber)
        if InlyTestAudio.muted { engine.mainMixerNode.outputVolume = 0 }
        return true
    }

    /// Called a few times a second with Zoey's tier, where she stands and where you look (sky world frame).
    func update(tier: BBSIZoeyTier, at dir: SIMD3<Float>, forward: SIMD3<Float>, up: SIMD3<Float>, active: Bool) {
        defer { lastTier = tier }
        guard active, CalmAudioPrefs.voiceAudible else { return }
        // The sky's +z is ahead; the environment's listener looks down -z by default, so flip z.
        env.listenerPosition = AVAudio3DPoint(x: 0, y: 0, z: 0)
        env.listenerVectorOrientation = AVAudio3DVectorOrientation(
            forward: AVAudio3DVector(x: forward.x, y: forward.y, z: -forward.z),
            up: AVAudio3DVector(x: up.x, y: up.y, z: -up.z))
        guard tier > lastTier, tier != .none, let id = Self.lines[tier] else { return }
        let now = Date()
        if now.timeIntervalSince(lastAny) < Self.gap { return }
        if let t = lastSpoke[tier], now.timeIntervalSince(t) < Self.tierCooldown { return }
        guard build(), let b = buffers[id] else { return }
        let dist: Float
        switch tier {
        case .far: dist = 30
        case .close: dist = 8
        case .superClose: dist = 2
        default: dist = 0
        }
        if tier == .inYourEar {
            // Near field: a few centimetres from one ear, dry.
            earSide = -earSide
            let right = SIMD3<Float>(forward.z, 0, -forward.x)
            player.position = AVAudio3DPoint(x: right.x * 0.08 * earSide, y: 0, z: -right.z * 0.08 * earSide)
            player.reverbBlend = 0
        } else {
            player.position = AVAudio3DPoint(x: dir.x * dist, y: dir.y * dist, z: -dir.z * dist)
            player.reverbBlend = tier == .far ? 0.55 : (tier == .close ? 0.3 : 0.1)
        }
        if !engine.isRunning { try? engine.start() }
        player.scheduleBuffer(b, at: nil, options: .interrupts)
        if !player.isPlaying { player.play() }
        lastSpoke[tier] = now
        lastAny = now
    }

    func stop() {
        player.stop()
        if engine.isRunning { engine.pause() }
    }
}
#endif
