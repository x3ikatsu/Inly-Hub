// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
//
// Inly SI's whisper during Calm: a few quiet lines in the tiny-voca F2 voice over
// rain, wind and soft distant thunder. Presence, not narration.
// The voice is tiny-voca F2 exactly as the model speaks it (no pitch or voice change),
// made breathy and close with DSP (Tools/CalmVoice/gen.py: lower level, LPC breath
// texture blended over the same voice, close-mic low shelf, soft high shelf) and
// softened again here with an on-device EQ. Weather is the BBSI procedural
// soundscape synth. Everything plays on this iPhone; nothing is sent anywhere.

import AVFoundation
import Foundation
import SwiftUI

extension CalmWhisperScript {
    /// Kinds that get the whisper. Bloodbook keeps its own soundscape.
    static func speaks(in kind: CalmSessionKind) -> Bool { kind == .breathing || kind == .windDown }

    static func lineID(phase: CalmBreathPhase, cycle: Int, isLast: Bool) -> String? {
        let step: CalmWhisperScript.Step = phase == .inhale ? .inhale : (phase == .hold ? .hold : .exhale)
        return lineID(step: step, cycle: cycle, isLast: isLast)
    }
}

/// Voice and weather levels, kept on this iPhone.
enum CalmAudioPrefs {
    static let voiceOnKey = "inlyCalmVoiceOn"
    static let voiceVolumeKey = "inlyCalmVoiceVolume"
    static let weatherOnKey = "inlyCalmWeatherOn"
    static let weatherVolumeKey = "inlyCalmWeatherVolume"
    static let silenceKey = "inlyCalmSilence"

    private static func bool(_ k: String, _ d: Bool) -> Bool { UserDefaults.standard.object(forKey: k) as? Bool ?? d }
    private static func double(_ k: String, _ d: Double) -> Double { UserDefaults.standard.object(forKey: k) as? Double ?? d }

    static var voiceOn: Bool { get { bool(voiceOnKey, true) } set { UserDefaults.standard.set(newValue, forKey: voiceOnKey) } }
    static var voiceVolume: Double { get { double(voiceVolumeKey, 0.5) } set { UserDefaults.standard.set(newValue, forKey: voiceVolumeKey) } }
    static var weatherOn: Bool { get { bool(weatherOnKey, true) } set { UserDefaults.standard.set(newValue, forKey: weatherOnKey) } }
    static var weatherVolume: Double { get { double(weatherVolumeKey, 0.5) } set { UserDefaults.standard.set(newValue, forKey: weatherVolumeKey) } }
    /// Silence wins over everything: no voice, no weather.
    static var silence: Bool { get { bool(silenceKey, false) } set { UserDefaults.standard.set(newValue, forKey: silenceKey) } }

    static var voiceAudible: Bool { !silence && voiceOn && voiceVolume > 0.001 }
    static var weatherAudible: Bool { !silence && weatherOn && weatherVolume > 0.001 }

    /// What the Live Activity says under the line.
    static var ambienceLabel: String? {
        if silence || (!weatherAudible && !voiceAudible) { return "Silent" }
        if weatherAudible { return "Rain · soft thunder" }
        return "Whisper only"
    }

    static func clear() {
        for k in [voiceOnKey, voiceVolumeKey, weatherOnKey, weatherVolumeKey, silenceKey] { UserDefaults.standard.removeObject(forKey: k) }
    }
}

/// Plays the whisper and the weather. One engine, started only while a Calm session runs.
@MainActor
final class CalmWhisperAudio {
    static let shared = CalmWhisperAudio()

    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let eq = AVAudioUnitEQ(numberOfBands: 2)
    private let room = AVAudioUnitReverb()
    private let voiceMix = AVAudioMixerNode()
    private let weatherMix = AVAudioMixerNode()
    private var weather: BBSIVoice?
    private var weatherSource: AVAudioSourceNode?
    private var buffers: [String: AVAudioPCMBuffer] = [:]
    private var built = false
    private var running = false
    /// Bumped by stop(); a session callback for an older start does nothing.
    private var startToken = 0
    private var starting = false
    private var driver: Task<Void, Never>?
    private var simTime: Double = 0
    private var nextThunder: Double = 9

    /// Base gains. The whisper sits low on purpose; the slider goes up from there.
    static let voiceBase: Float = 0.6
    static let weatherBase: Float = 0.9

    private init() {}

    static func url(for id: String) -> URL? { Bundle.main.url(forResource: "calmvoice_" + id, withExtension: "m4a") }

    static func duration(of id: String) -> TimeInterval {
        guard let url = url(for: id), let f = try? AVAudioFile(forReading: url) else { return 2 }
        return Double(f.length) / f.processingFormat.sampleRate
    }

    private func build() {
        guard !built else { return }
        built = true
        let out = engine.outputNode.outputFormat(forBus: 0)
        let sr = out.sampleRate > 0 ? out.sampleRate : 48_000
        guard let stereo = AVAudioFormat(standardFormatWithSampleRate: sr, channels: 2) else { return }
        // Weather: the BBSI rain / wind / thunder synth, driven gently below.
        let w = BBSIVoice(params: BBSIParams.make(seed: 0xCA1A_5EED), restore: nil)
        weather = w
        let src = BBSISoundscape.makeSource(w, format: stereo)
        weatherSource = src
        engine.attach(src)
        engine.attach(weatherMix)
        engine.connect(src, to: weatherMix, format: stereo)
        engine.connect(weatherMix, to: engine.mainMixerNode, format: stereo)
        // Voice: close and soft. Low shelf for proximity, soft high shelf, a small room.
        let low = eq.bands[0]
        low.filterType = .lowShelf; low.frequency = 180; low.gain = 2; low.bypass = false
        let high = eq.bands[1]
        high.filterType = .highShelf; high.frequency = 6500; high.gain = -3; high.bypass = false
        room.loadFactoryPreset(.smallRoom)
        room.wetDryMix = 8
        for n in [player, eq, room, voiceMix] as [AVAudioNode] { engine.attach(n) }
        let mono = AVAudioFormat(standardFormatWithSampleRate: 24_000, channels: 1)
        engine.connect(player, to: eq, format: mono)
        engine.connect(eq, to: room, format: mono)
        engine.connect(room, to: voiceMix, format: mono)
        engine.connect(voiceMix, to: engine.mainMixerNode, format: nil)
        for id in CalmWhisperScript.lines.keys {
            guard let url = Self.url(for: id), let f = try? AVAudioFile(forReading: url),
                  let b = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: AVAudioFrameCount(f.length)) else { continue }
            try? f.read(into: b)
            buffers[id] = b
        }
    }

    /// Starts the weather (and readies the voice) unless the person chose silence.
    func start() {
        guard !CalmAudioPrefs.silence, CalmAudioPrefs.voiceAudible || CalmAudioPrefs.weatherAudible else { return }
        build()
        guard !running else { applyLevels(); return }
        guard !starting else { return }
        starting = true
        let token = startToken
        // Playback so it is heard with the ringer switch off; mixes with the person's own audio.
        InlyAudioSession.activate({ session in
            try? session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try session.setActive(true)
        }) { [weak self] _ in
            guard let self, self.startToken == token else { return }
            self.starting = false
            self.beginPlaying()
        }
    }

    private func beginPlaying() {
        simTime = 0
        nextThunder = 9
        applyLevels()
        do {
            try engine.start()
            running = true
        } catch {
            return
        }
        driver?.cancel()
        driver = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                self?.drive(dt: 0.1)
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
    }

    func stop() {
        driver?.cancel()
        driver = nil
        startToken &+= 1
        if starting { starting = false; InlyAudioSession.deactivate(); return }
        guard running else { return }
        player.stop()
        weather?.set { $0.master = 0 }
        engine.pause()
        running = false
        InlyAudioSession.deactivate()
    }

    func applyLevels() {
        voiceMix.outputVolume = CalmAudioPrefs.voiceAudible ? Self.voiceBase * Float(CalmAudioPrefs.voiceVolume) : 0
        weatherMix.outputVolume = CalmAudioPrefs.weatherAudible ? Self.weatherBase * Float(CalmAudioPrefs.weatherVolume) : 0
        if CalmAudioPrefs.silence { player.stop() }
    }

    /// Whispers one line. Returns how long it lasts, or nil if the voice is off.
    @discardableResult
    func say(_ id: String) -> TimeInterval? {
        guard running, CalmAudioPrefs.voiceAudible, let b = buffers[id] else { return nil }
        player.scheduleBuffer(b, at: nil, options: .interrupts)
        if !player.isPlaying { player.play() }
        return Double(b.frameLength) / b.format.sampleRate
    }

    /// Steady rain, a slow wind and a soft, far thunder roll every half minute or so.
    private func drive(dt: Double) {
        guard let weather else { return }
        simTime += dt
        let t = simTime
        if t > nextThunder + 6 { nextThunder = t + Double.random(in: 24...44) }
        let thunderAt = nextThunder
        weather.set {
            $0.simTime = t
            $0.rate = 1
            $0.master = 0.8
            $0.rain = 0.72
            $0.wind = Float(0.32 + 0.08 * sin(t / 9))
            $0.dark = 0.45
            $0.bpm = 52
            $0.breathPeriod = 12
            $0.thunderAt = thunderAt
            $0.thunderPower = 0.3
        }
    }
}

// MARK: - Views

/// A quiet waveform while Inly SI whispers. Still under Reduce Motion.
struct CalmWhisperWave: View {
    var speaking: Bool
    var reduceMotion: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 20, paused: !speaking || reduceMotion)) { tl in
            let t = tl.date.timeIntervalSinceReferenceDate
            HStack(spacing: 3) {
                ForEach(0..<9, id: \.self) { i in
                    let base = [0.35, 0.55, 0.8, 0.6, 1.0, 0.6, 0.8, 0.55, 0.35][i]
                    let live = speaking && !reduceMotion ? 0.55 + 0.45 * abs(sin(t * 5.3 + Double(i) * 0.9)) : (speaking ? 0.8 : 0.25)
                    Capsule()
                        .fill(HubTheme.mark.opacity(speaking ? 0.85 : 0.35))
                        .frame(width: 3, height: 4 + 14 * base * live)
                }
            }
            .frame(height: 20)
        }
        .accessibilityHidden(true)
    }
}

/// Voice and weather levels, plus silence.
struct CalmSoundSettings: View {
    @Environment(\.dismiss) private var dismiss
    @State private var voiceOn = CalmAudioPrefs.voiceOn
    @State private var voiceVolume = CalmAudioPrefs.voiceVolume
    @State private var weatherOn = CalmAudioPrefs.weatherOn
    @State private var weatherVolume = CalmAudioPrefs.weatherVolume
    @State private var silence = CalmAudioPrefs.silence

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Silence", isOn: $silence)
                        .accessibilityIdentifier("calm.silence")
                } footer: {
                    Text("No voice and no weather. Just the breathing light.")
                }
                Section {
                    Toggle("Inly SI whispers", isOn: $voiceOn)
                        .accessibilityIdentifier("calm.voiceOn")
                    LabeledContent("Voice") {
                        Slider(value: $voiceVolume, in: 0...1)
                            .accessibilityIdentifier("calm.voiceVolume")
                    }
                } footer: {
                    Text("A few quiet words now and then, spoken on this iPhone.")
                }
                .disabled(silence)
                Section {
                    Toggle("Rain, wind and soft thunder", isOn: $weatherOn)
                        .accessibilityIdentifier("calm.weatherOn")
                    LabeledContent("Weather") {
                        Slider(value: $weatherVolume, in: 0...1)
                            .accessibilityIdentifier("calm.weatherVolume")
                    }
                }
                .disabled(silence)
            }
            .tint(HubTheme.mark)
            .navigationTitle("Sound")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .onChange(of: silence) { _, v in CalmAudioPrefs.silence = v; CalmSession.shared.audioChanged() }
        .onChange(of: voiceOn) { _, v in CalmAudioPrefs.voiceOn = v; CalmSession.shared.audioChanged() }
        .onChange(of: voiceVolume) { _, v in CalmAudioPrefs.voiceVolume = v; CalmSession.shared.audioChanged() }
        .onChange(of: weatherOn) { _, v in CalmAudioPrefs.weatherOn = v; CalmSession.shared.audioChanged() }
        .onChange(of: weatherVolume) { _, v in CalmAudioPrefs.weatherVolume = v; CalmSession.shared.audioChanged() }
        .presentationDetents([.medium])
        .hubSheetChrome()
    }
}
