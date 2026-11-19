// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
#if !INLY_ADMIN
#error("InlyAdmin/ code is admin-only: it must be built by the InlyAdmin target with INLY_ADMIN defined.")
#endif

// On-device listening for Focus on me time.
// Prefers SpeechAnalyzer + DictationTranscriber (always on-device).
// Falls back to SFSpeechRecognizer with requiresOnDeviceRecognition = true.
// Never falls back to a network speech service. If on-device recognition
// is not available for the locale, start fails with `.unavailable`.

import AVFoundation
import Foundation
import Speech

enum FocusOnMeListenError: Equatable, Sendable {
    case unavailable
    case micDenied
    case speechDenied
}

@MainActor
final class FocusOnMeRecorder {
    private(set) var transcript: String = ""
    private(set) var audioURL: URL?

    private var engine: AVAudioEngine?
    private var file: AVAudioFile?
    private var speechRequest: SFSpeechAudioBufferRecognitionRequest?
    private var speechTask: SFSpeechRecognitionTask?
    private var speechRestart: Task<Void, Never>?
    private var resultTask: Task<Void, Never>?
    private var analyzerFinish: (() async -> Void)?
    private var inputContinuation: AsyncStream<AnalyzerInput>.Continuation?
    private var converter: AVAudioConverter?
    private var analyzerFormat: AVAudioFormat?
    private var running = false
    private var finalizedChunks: [String] = []
    private let sink = FocusOnMeAudioSink()

    var isRunning: Bool { running }

    /// True when this locale can be recognized on this iPhone, without a network speech service.
    static func onDeviceAvailable() async -> Bool {
        if await analyzerLocale() != nil { return true }
        if let rec = SFSpeechRecognizer(locale: .autoupdatingCurrent),
           rec.isAvailable, rec.supportsOnDeviceRecognition {
            return true
        }
        return false
    }

    func start() async -> FocusOnMeListenError? {
        stopEngine(deleteAudio: true)
        transcript = ""
        finalizedChunks = []
        audioURL = nil

        let speech = await Self.requestSpeech()
        guard speech == .authorized else { return .speechDenied }

        let mic = await Self.requestMic()
        guard mic else { return .micDenied }

        guard await Self.onDeviceAvailable() else { return .unavailable }

        let activated = await InlyAudioSession.activate { session in
            try session.setCategory(.playAndRecord, mode: .spokenAudio, options: [.defaultToSpeaker, .allowBluetoothHFP])
            try session.setActive(true)
        }
        guard activated else { return .unavailable }

        let engine = AVAudioEngine()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.channelCount > 0, format.sampleRate > 0 else { return .unavailable }

        let url = Self.makeIncomingURL()
        do {
            let file = try AVAudioFile(forWriting: url, settings: format.settings)
            self.file = file
            self.audioURL = url
            self.syncSink()
            InlyFileProtection.apply(to: url, untilFirstAuth: true)
            InlyFileProtection.excludeFromBackup(url)
        } catch {
            return .unavailable
        }

        let useAnalyzer = await Self.analyzerLocale() != nil
        if useAnalyzer {
            let prepared = await prepareAnalyzer(inputFormat: format)
            if !prepared {
                // Still try SFSpeech, on-device only.
                guard prepareSpeechFallback() else {
                    stopEngine(deleteAudio: true)
                    return .unavailable
                }
            }
        } else {
            guard prepareSpeechFallback() else {
                stopEngine(deleteAudio: true)
                return .unavailable
            }
        }

        syncSink()
        let sink = self.sink
        Self.installTap(on: input, format: format) { buffer in
            sink.handle(buffer)
        }
        engine.prepare()
        do {
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            stopEngine(deleteAudio: true)
            return .unavailable
        }
        self.engine = engine
        running = true
        return nil
    }

    func stop() async -> (transcript: String, audioURL: URL?) {
        running = false
        speechRestart?.cancel()
        speechRestart = nil
        speechTask?.cancel()
        speechTask = nil
        speechRequest?.endAudio()
        speechRequest = nil
        inputContinuation?.finish()
        inputContinuation = nil
        if let finish = analyzerFinish {
            await finish()
            analyzerFinish = nil
        }
        resultTask?.cancel()
        resultTask = nil
        if let engine, engine.isRunning { engine.stop() }
        engine?.inputNode.removeTap(onBus: 0)
        engine = nil
        file = nil
        converter = nil
        analyzerFormat = nil
        InlyAudioSession.deactivate()
        let text = displayTranscript()
        return (text, audioURL)
    }

    /// Discard a recording file unless the person chose to keep it.
    func discardAudio() {
        if let url = audioURL {
            try? FileManager.default.removeItem(at: url)
        }
        audioURL = nil
    }

    /// After stop, if keeping, raise file protection to Complete (locked-device unreadable).
    func sealKeptAudio() {
        guard let url = audioURL else { return }
        InlyFileProtection.apply(to: url, untilFirstAuth: false)
        InlyFileProtection.excludeFromBackup(url)
    }

    func abandon() {
        running = false
        speechRestart?.cancel()
        resultTask?.cancel()
        inputContinuation?.finish()
        if let engine, engine.isRunning { engine.stop() }
        engine?.inputNode.removeTap(onBus: 0)
        engine = nil
        file = nil
        speechTask?.cancel()
        speechRequest?.endAudio()
        speechTask = nil
        speechRequest = nil
        discardAudio()
        InlyAudioSession.deactivate()
    }

    // MARK: - analyzer (iOS 26+, always on-device)

    private static func analyzerLocale() async -> Locale? {
        guard let match = await DictationTranscriber.supportedLocale(equivalentTo: .autoupdatingCurrent) else {
            return nil
        }
        let installed = await DictationTranscriber.installedLocales
        if localeMatches(match, in: installed) { return match }
        let status = await AssetInventory.status(forModules: [DictationTranscriber(locale: match, preset: .progressiveLongDictation)])
        // Only use an already-installed on-device model. Never download, never use a server.
        if status == .installed { return match }
        return nil
    }

    private static func localeMatches(_ locale: Locale, in installed: [Locale]) -> Bool {
        let id = locale.identifier
        if installed.contains(where: { $0.identifier == id }) { return true }
        if let lang = locale.language.languageCode?.identifier {
            return installed.contains { $0.language.languageCode?.identifier == lang }
        }
        return false
    }

    private func prepareAnalyzer(inputFormat: AVAudioFormat) async -> Bool {
        guard let locale = await Self.analyzerLocale() else { return false }
        let transcriber = DictationTranscriber(locale: locale, preset: .progressiveLongDictation)
        let status = await AssetInventory.status(forModules: [transcriber])
        guard status == .installed else { return false }
        guard let best = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber], considering: inputFormat) else {
            return false
        }
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        do {
            try await analyzer.prepareToAnalyze(in: best)
        } catch {
            return false
        }
        if best != inputFormat {
            converter = AVAudioConverter(from: inputFormat, to: best)
            analyzerFormat = best
        } else {
            converter = nil
            analyzerFormat = nil
        }
        let (stream, continuation) = AsyncStream<AnalyzerInput>.makeStream()
        inputContinuation = continuation
        syncSink()
        let transcriberRef = transcriber
        resultTask = Task { [weak self] in
            do {
                for try await result in transcriberRef.results {
                    let text = String(result.text.characters).trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !text.isEmpty else { continue }
                    await MainActor.run {
                        guard let self, self.running else { return }
                        if result.isFinal {
                            self.finalizedChunks.append(text)
                            self.transcript = self.finalizedChunks.joined(separator: " ")
                        } else {
                            let prefix = self.finalizedChunks.joined(separator: " ")
                            self.transcript = prefix.isEmpty ? text : prefix + " " + text
                        }
                    }
                }
            } catch {
                // Leave whatever text we have; stop() will return it.
            }
        }
        Task {
            do {
                try await analyzer.start(inputSequence: stream)
            } catch {
                // Recognition may have already produced text.
            }
        }
        analyzerFinish = {
            try? await analyzer.finalizeAndFinishThroughEndOfInput()
        }
        return true
    }

    // MARK: - SFSpeech on-device fallback

    private func prepareSpeechFallback() -> Bool {
        guard let recognizer = SFSpeechRecognizer(locale: .autoupdatingCurrent),
              recognizer.isAvailable,
              recognizer.supportsOnDeviceRecognition else {
            return false
        }
        startSpeechTask(recognizer)
        return true
    }

    private func startSpeechTask(_ recognizer: SFSpeechRecognizer) {
        speechTask?.cancel()
        speechRequest?.endAudio()
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.requiresOnDeviceRecognition = true
        speechRequest = request
        syncSink()
        speechTask = recognizer.recognitionTask(with: request) { [weak self] result, error in
            let text = result?.bestTranscription.formattedString
            let isFinal = result?.isFinal ?? false
            let failed = error != nil
            Task { @MainActor in
                guard let self, self.running else { return }
                if let text, !text.isEmpty {
                    if isFinal {
                        self.finalizedChunks.append(text)
                        self.transcript = self.finalizedChunks.joined(separator: " ")
                    } else {
                        let prefix = self.finalizedChunks.joined(separator: " ")
                        self.transcript = prefix.isEmpty ? text : prefix + " " + text
                    }
                }
                if (isFinal || failed), self.running {
                    self.restartSpeechSoon(recognizer)
                }
            }
        }
    }

    private func restartSpeechSoon(_ recognizer: SFSpeechRecognizer) {
        speechRestart?.cancel()
        speechRestart = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(250))
            guard let self, self.running, !Task.isCancelled else { return }
            self.startSpeechTask(recognizer)
        }
    }

    // MARK: - audio

    private func syncSink() {
        sink.file = file
        sink.request = speechRequest
        sink.continuation = inputContinuation
        sink.converter = converter
        sink.analyzerFormat = analyzerFormat
    }


    private func displayTranscript() -> String {
        FocusOnMeNotes.collapse(transcript)
    }

    private func stopEngine(deleteAudio: Bool) {
        running = false
        if let engine, engine.isRunning { engine.stop() }
        engine?.inputNode.removeTap(onBus: 0)
        engine = nil
        file = nil
        if deleteAudio { discardAudio() }
        speechTask?.cancel()
        speechRequest?.endAudio()
        speechTask = nil
        speechRequest = nil
        inputContinuation?.finish()
        inputContinuation = nil
    }

    private static func makeIncomingURL() -> URL {
        let fm = FileManager.default
        let root = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("FocusOnMe", isDirectory: true)
            .appendingPathComponent("Incoming", isDirectory: true)
        try? fm.createDirectory(at: root, withIntermediateDirectories: true)
        InlyFileProtection.apply(to: root, untilFirstAuth: true)
        InlyFileProtection.excludeFromBackup(root)
        let name = "focus-" + UUID().uuidString + ".caf"
        return root.appendingPathComponent(name)
    }

    /// Incoming recordings are written with completeUntilFirstUserAuthentication so the
    /// file can keep receiving buffers after the person locks the phone. After stop, kept
    /// files are raised to Complete. Deleted files are removed immediately.
    nonisolated private static func installTap(on input: AVAudioInputNode, format: AVAudioFormat, handler: @escaping @Sendable (AVAudioPCMBuffer) -> Void) {
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            handler(buffer)
        }
    }

    nonisolated static func convertForSink(_ buffer: AVAudioPCMBuffer, with converter: AVAudioConverter, to format: AVAudioFormat) -> AVAudioPCMBuffer? {
        let ratio = format.sampleRate / buffer.format.sampleRate
        let frames = AVAudioFrameCount((Double(buffer.frameLength) * ratio).rounded(.up))
        guard let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: max(frames, 1)) else { return nil }
        var consumed = false
        var error: NSError?
        converter.convert(to: out, error: &error) { _, status in
            if consumed {
                status.pointee = .noDataNow
                return nil
            }
            consumed = true
            status.pointee = .haveData
            return buffer
        }
        if error != nil { return nil }
        return out
    }

    private static func requestSpeech() async -> SFSpeechRecognizerAuthorizationStatus {
        let current = SFSpeechRecognizer.authorizationStatus()
        if current != .notDetermined { return current }
        return await withCheckedContinuation { (cont: CheckedContinuation<SFSpeechRecognizerAuthorizationStatus, Never>) in
            SFSpeechRecognizer.requestAuthorization { @Sendable status in cont.resume(returning: status) }
        }
    }

    private static func requestMic() async -> Bool {
        let current = AVAudioApplication.shared.recordPermission
        switch current {
        case .granted: return true
        case .denied: return false
        default:
            return await withCheckedContinuation { (cont: CheckedContinuation<Bool, Never>) in
                AVAudioApplication.requestRecordPermission { @Sendable granted in cont.resume(returning: granted) }
            }
        }
    }
}

/// Audio tap runs off the main actor. This sink is the only object the tap talks to.
nonisolated final class FocusOnMeAudioSink: @unchecked Sendable {
    var file: AVAudioFile?
    var request: SFSpeechAudioBufferRecognitionRequest?
    var continuation: AsyncStream<AnalyzerInput>.Continuation?
    var converter: AVAudioConverter?
    var analyzerFormat: AVAudioFormat?

    func handle(_ buffer: AVAudioPCMBuffer) {
        if let file {
            try? file.write(from: buffer)
        }
        request?.append(buffer)
        if let continuation {
            if let converter, let outFormat = analyzerFormat {
                if let converted = FocusOnMeRecorder.convertForSink(buffer, with: converter, to: outFormat) {
                    continuation.yield(AnalyzerInput(buffer: converted))
                }
            } else {
                continuation.yield(AnalyzerInput(buffer: buffer))
            }
        }
    }
}
