import AVFoundation
import Speech
import SwiftUI
import UniformTypeIdentifiers
import VisionKit

// MARK: - On-device dictation

/// Speech-to-text that refuses to leave the phone. If on-device recognition
/// is not available, the mic does nothing rather than falling back to a network service.
@MainActor
@Observable
final class OnDeviceDictation {
    enum State: Equatable {
        case idle
        case listening
        case unavailable
    }

    var state: State = .idle
    var transcript: String = ""

    private let recognizer = SFSpeechRecognizer(locale: .autoupdatingCurrent)
    private var engine: AVAudioEngine?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    /// Bumped by stop(); an audio-session callback for an older start does nothing.
    @ObservationIgnored private var startToken = 0

    var isListening: Bool { state == .listening }

    func toggle() async {
        if isListening {
            stop()
            return
        }
        guard let recognizer, recognizer.isAvailable, recognizer.supportsOnDeviceRecognition else {
            state = .unavailable
            return
        }
        let speech = await withCheckedContinuation { (cont: CheckedContinuation<SFSpeechRecognizerAuthorizationStatus, Never>) in
            SFSpeechRecognizer.requestAuthorization { @Sendable status in cont.resume(returning: status) }
        }
        guard speech == .authorized else {
            state = .unavailable
            return
        }
        let mic = await withCheckedContinuation { (cont: CheckedContinuation<Bool, Never>) in
            AVAudioApplication.requestRecordPermission { @Sendable granted in cont.resume(returning: granted) }
        }
        guard mic else {
            state = .unavailable
            return
        }
        start(with: recognizer)
    }

    func stop() {
        task?.cancel()
        task = nil
        request?.endAudio()
        request = nil
        if let engine, engine.isRunning { engine.stop() }
        engine?.inputNode.removeTap(onBus: 0)
        engine = nil
        startToken &+= 1
        InlyAudioSession.deactivate()
        if state == .listening { state = .idle }
    }

    private func start(with recognizer: SFSpeechRecognizer) {
        stop()
        transcript = ""
        let token = startToken
        InlyAudioSession.activate({ session in
            try session.setCategory(.record, mode: .measurement, options: .duckOthers)
            try session.setActive(true, options: .notifyOthersOnDeactivation)
        }) { [weak self] ok in
            guard let self, self.startToken == token else { return }
            guard ok else { self.state = .unavailable; return }
            self.beginListening(with: recognizer)
        }
    }

    private func beginListening(with recognizer: SFSpeechRecognizer) {
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.requiresOnDeviceRecognition = true
        let engine = AVAudioEngine()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        Self.installTap(on: input, format: format, feeding: request)
        engine.prepare()
        do {
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            state = .unavailable
            return
        }
        self.request = request
        self.engine = engine
        state = .listening
        task = Self.startTask(recognizer, request: request) { [weak self] text, isFinal, failed in
            guard let self else { return }
            if let text {
                self.transcript = text
                if isFinal { self.stop() }
            }
            if failed, self.state == .listening {
                self.stop()
            }
        }
    }

    // The audio tap and recognizer callbacks run on background threads. These
    // helpers are nonisolated so the closures don't inherit MainActor isolation,
    // which made Swift trap when the callbacks fired off the main thread.
    nonisolated private static func installTap(on input: AVAudioInputNode, format: AVAudioFormat, feeding request: SFSpeechAudioBufferRecognitionRequest) {
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            request.append(buffer)
        }
    }

    nonisolated private static func startTask(
        _ recognizer: SFSpeechRecognizer,
        request: SFSpeechAudioBufferRecognitionRequest,
        update: @escaping @MainActor (String?, Bool, Bool) -> Void
    ) -> SFSpeechRecognitionTask {
        recognizer.recognitionTask(with: request) { result, error in
            let text = result?.bestTranscription.formattedString
            let isFinal = result?.isFinal ?? false
            let failed = error != nil
            Task { @MainActor in update(text, isFinal, failed) }
        }
    }
}

// MARK: - Camera

struct CameraPicker: UIViewControllerRepresentable {
    var onImage: (UIImage) -> Void
    var onCancel: () -> Void

    static var isAvailable: Bool { UIImagePickerController.isSourceTypeAvailable(.camera) }

    func makeCoordinator() -> Coordinator { Coordinator(onImage: onImage, onCancel: onCancel) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.cameraCaptureMode = .photo
        picker.delegate = context.coordinator
        picker.modalPresentationStyle = .fullScreen
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        var onImage: (UIImage) -> Void
        var onCancel: () -> Void
        init(onImage: @escaping (UIImage) -> Void, onCancel: @escaping () -> Void) {
            self.onImage = onImage
            self.onCancel = onCancel
        }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { onCancel() }
        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let image = (info[.originalImage] ?? info[.editedImage]) as? UIImage {
                // Default privacy rule: strip GPS/camera EXIF/IPTC and seal per-file encrypted copy before handoff.
                let sanitized: UIImage
                if let stripped = InlyCaptureMetadataStripper.stripPhotoMetadata(from: image),
                   let cleanImage = UIImage(data: stripped) {
                    _ = try? InlyCaptureVault.sealCapturedPhoto(stripped, kind: .photo)
                    sanitized = cleanImage
                } else {
                    sanitized = image
                }
                onImage(sanitized)
            } else {
                onCancel()
            }
        }
    }
}

// MARK: - Document scanner

struct DocumentScanner: UIViewControllerRepresentable {
    var onPages: ([UIImage]) -> Void
    var onCancel: () -> Void

    static var isAvailable: Bool { VNDocumentCameraViewController.isSupported }

    func makeCoordinator() -> Coordinator { Coordinator(onPages: onPages, onCancel: onCancel) }

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let scanner = VNDocumentCameraViewController()
        scanner.delegate = context.coordinator
        return scanner
    }

    func updateUIViewController(_ uiViewController: VNDocumentCameraViewController, context: Context) {}

    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        var onPages: ([UIImage]) -> Void
        var onCancel: () -> Void
        init(onPages: @escaping ([UIImage]) -> Void, onCancel: @escaping () -> Void) {
            self.onPages = onPages
            self.onCancel = onCancel
        }
        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) { onCancel() }
        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: Error) { onCancel() }
        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            var pages: [UIImage] = []
            pages.reserveCapacity(scan.pageCount)
            for i in 0..<scan.pageCount {
                let raw = scan.imageOfPage(at: i)
                if let stripped = InlyCaptureMetadataStripper.stripPhotoMetadata(from: raw),
                   let clean = UIImage(data: stripped) {
                    _ = try? InlyCaptureVault.sealCapturedPhoto(stripped, kind: .scanSnapshot)
                    pages.append(clean)
                } else {
                    pages.append(raw)
                }
            }
            onPages(pages)
        }
    }
}
