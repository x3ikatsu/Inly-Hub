// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Mic mode. Listens to music playing out loud and turns it into a few numbers: bass level and hits.
// With song recognition on, ShazamKit hears the same stream and names the song.
// Audio is never recorded, kept, or sent anywhere by Inly. Each buffer is read once and dropped.
// This file is checked by the music evals for any storage call; keep it that way.

import AVFoundation
import Foundation
import ShazamKit

nonisolated final class MusicMicProcessor: NSObject, SHSessionDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var detector: BassBeatDetector
    private var shazam: SHSession?
    private var leaveId: UUID?
    private var gap: TimeInterval
    private let onHit: @Sendable (Double, Double) -> Void
    private let onSong: @Sendable (SongInfo?) -> Void

    init(sampleRate: Double, catalog: SHCustomCatalog?, worldwide: Bool, reduceFlashing: Bool,
         onHit: @escaping @Sendable (Double, Double) -> Void,
         onSong: @escaping @Sendable (SongInfo?) -> Void) {
        detector = BassBeatDetector(sampleRate: sampleRate)
        gap = BBPulseSafety.gap(reduceFlashing: reduceFlashing)
        self.onHit = onHit
        self.onSong = onSong
        super.init()
        // Worldwide (Shazam catalog): only with its own opt-in. ShazamKit builds a fingerprint
        // (signature) on this iPhone and sends only that to Apple to name the song. No audio leaves.
        // Otherwise only an explicitly bundled custom catalog, matched entirely on this iPhone.
        if worldwide {
            let session = SHSession()
            session.delegate = self
            shazam = session
            leaveId = InlyNetwork.begin(host: "shazam.apple.com", feature: .music, capability: "shazam",
                                        purpose: "Identifying this song", optedIn: true)
        } else if let catalog {
            let session = SHSession(catalog: catalog)
            session.delegate = self
            shazam = session
        }
    }

    deinit {
        if let id = leaveId { InlyNetwork.end(id, status: .cancelled) }
    }

    func setReduceFlashing(_ on: Bool) {
        lock.lock(); gap = BBPulseSafety.gap(reduceFlashing: on); lock.unlock()
    }

    func makeTap() -> AVAudioNodeTapBlock {
        { [weak self] buffer, when in self?.process(buffer, when) }
    }

    private func process(_ buffer: AVAudioPCMBuffer, _ when: AVAudioTime) {
        guard let channel = buffer.floatChannelData?[0] else { return }
        let frames = UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength))
        let t = AVAudioTime.seconds(forHostTime: when.hostTime)
        lock.lock()
        let hit = detector.feed(frames, at: t, gap: gap)
        let level = detector.level
        let session = shazam
        lock.unlock()
        if let hit { onHit(hit, level) }
        // ShazamKit builds its fingerprint in memory from the live stream.
        session?.matchStreamingBuffer(buffer, at: when)
    }

    func session(_ session: SHSession, didFind match: SHMatch) {
        guard let item = match.mediaItems.first else { return }
        onSong(SongInfo(
            title: item.title ?? "Unknown song",
            artist: item.artist ?? "",
            genres: item.genres,
            duration: 0,
            position: item.predictedCurrentMatchOffset,
            source: .shazam
        ))
    }

    func session(_ session: SHSession, didNotFindMatchFor signature: SHSignature, error: (any Error)?) {
        onSong(nil)
    }
}

/// Starts and stops the mic for music. Lives on the main actor; the processor does the audio work.
@MainActor
@Observable
final class MusicMic {
    enum State: Equatable { case off, listening, headphones, unavailable(String) }

    private(set) var state: State = .off
    private var engine: AVAudioEngine?
    private var processor: MusicMicProcessor?
    /// Bumped by stop(); an audio-session callback for an older start does nothing.
    @ObservationIgnored private var startToken = 0
    @ObservationIgnored private var pendingStart = false

    var isListening: Bool { state == .listening }

    static func localCatalog() -> SHCustomCatalog? {
        // No catalog is shipped yet. The worldwide catalog is never a silent substitute for this.
        guard let url = Bundle.main.url(forResource: "InlyLocalSongs", withExtension: "shazamcatalog") else { return nil }
        let catalog = SHCustomCatalog()
        do { try catalog.add(from: url); return catalog } catch { return nil }
    }

    static func permission() -> MusicConsent.System {
        switch AVAudioApplication.shared.recordPermission {
        case .granted: return .granted
        case .denied: return .denied
        default: return .notAsked
        }
    }

    /// nonisolated: iOS calls the permission handler on a background queue.
    nonisolated static func ask() async -> MusicConsent.System {
        let granted = await withCheckedContinuation { (cont: CheckedContinuation<Bool, Never>) in
            AVAudioApplication.requestRecordPermission { @Sendable ok in cont.resume(returning: ok) }
        }
        return granted ? .granted : .denied
    }

    /// Headphones mean the mic can't hear the music. Mic mode explains that instead of guessing.
    static func headphonesConnected() -> Bool {
        let ports: Set<AVAudioSession.Port> = [.headphones, .bluetoothA2DP, .bluetoothLE, .bluetoothHFP, .airPlay, .usbAudio]
        return AVAudioSession.sharedInstance().currentRoute.outputs.contains { ports.contains($0.portType) }
    }

    func start(recognize: Bool, worldwide: Bool, reduceFlashing: Bool,
               onHit: @escaping @MainActor (Double, Double) -> Void,
               onSong: @escaping @MainActor (SongInfo?) -> Void) {
        stop()
        guard Self.permission() == .granted else {
            state = .unavailable("Microphone isn't allowed.")
            return
        }
        if Self.headphonesConnected() {
            state = .headphones
            return
        }
        let token = startToken
        pendingStart = true
        InlyAudioSession.activate({ session in
            // Mix with the music that's playing; don't duck it or take over the speaker.
            try session.setCategory(.playAndRecord, mode: .measurement, options: [.mixWithOthers, .defaultToSpeaker, .allowBluetoothA2DP])
            try session.setActive(true)
        }) { [weak self] ok in
            guard let self, self.startToken == token else { return }
            self.pendingStart = false
            guard ok else { self.state = .unavailable("The microphone is busy."); return }
            self.beginListening(recognize: recognize, worldwide: worldwide, reduceFlashing: reduceFlashing, onHit: onHit, onSong: onSong)
        }
    }

    private func beginListening(recognize: Bool, worldwide: Bool, reduceFlashing: Bool,
                                onHit: @escaping @MainActor (Double, Double) -> Void,
                                onSong: @escaping @MainActor (SongInfo?) -> Void) {
        let engine = AVAudioEngine()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            state = .unavailable("No microphone input.")
            return
        }
        let processor = MusicMicProcessor(
            sampleRate: format.sampleRate,
            catalog: recognize ? Self.localCatalog() : nil,
            worldwide: worldwide,
            reduceFlashing: reduceFlashing,
            onHit: { strength, level in Task { @MainActor in onHit(strength, level) } },
            onSong: { song in Task { @MainActor in onSong(song) } }
        )
        input.installTap(onBus: 0, bufferSize: 2048, format: format, block: processor.makeTap())
        do {
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            state = .unavailable("The microphone couldn't start.")
            return
        }
        self.engine = engine
        self.processor = processor
        state = .listening
    }

    func setReduceFlashing(_ on: Bool) { processor?.setReduceFlashing(on) }

    func stop() {
        if let engine {
            engine.inputNode.removeTap(onBus: 0)
            if engine.isRunning { engine.stop() }
        }
        engine = nil
        processor = nil
        startToken &+= 1
        if state != .off || pendingStart {
            pendingStart = false
            InlyAudioSession.deactivate()
        }
        state = .off
    }
}
