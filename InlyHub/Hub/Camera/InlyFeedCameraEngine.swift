// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Unified Feed Camera engine: Photo, Video, Bloodbook Drone POV, and Vision/CardSeal Scan modes with dynamic
// device-adaptive quality scaling (ProcessInfo.thermalState + Low Power Mode) and simulator-safe fallback.
// Pure-Swift policy, governor, and state machine stay Foundation-only for Linux unit testing.

import Foundation
#if !INLY_ADMIN && canImport(AVFoundation) && canImport(UIKit)
import AVFoundation
import CoreImage
import UIKit
import Vision
#endif

// MARK: - Camera Modes & Brand Constants

nonisolated enum InlyFeedCameraMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case photo
    case video
    case drone
    case scan

    var id: String { rawValue }

    var title: String {
        switch self {
        case .photo: return "Photo"
        case .video: return "Video"
        case .drone: return "Drone"
        case .scan:  return "Scan"
        }
    }

    var symbol: String {
        switch self {
        case .photo: return "camera.fill"
        case .video: return "video.fill"
        case .drone: return "paperplane.fill"
        case .scan:  return "viewfinder"
        }
    }

    /// Official Inly Red (#690008) — the only red in the camera UI.
    static let inlyRedHex: UInt32 = 0x690008
}

// MARK: - Dynamic Device-Adaptive Quality Governor (Ry, Dec 18 2026)

nonisolated enum InlyCameraThermalLevel: Int, Comparable, Codable, Sendable {
    case nominal = 0
    case fair = 1
    case serious = 2
    case critical = 3

    static func < (lhs: InlyCameraThermalLevel, rhs: InlyCameraThermalLevel) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    #if canImport(Foundation) && (os(iOS) || os(macOS) || os(tvOS) || os(watchOS))
    init(processThermalState: ProcessInfo.ThermalState) {
        switch processThermalState {
        case .nominal:  self = .nominal
        case .fair:     self = .fair
        case .serious:  self = .serious
        case .critical: self = .critical
        @unknown default: self = .fair
        }
    }
    #endif
}

nonisolated struct InlyCameraQualityProfile: Equatable, Sendable {
    enum VideoResolution: String, Equatable, Sendable {
        case uhd4K
        case hd1080
        case hd720
        case sd540
    }

    var videoResolution: VideoResolution
    var maxFPS: Int
    /// Vision barcode/seal scan evaluations per second in .scan mode.
    var scanCadenceHz: Double
    /// Render resolution multiplier for Bloodbook Drone POV.
    var droneRenderScale: Double
    var allowHDR: Bool
}

/// Scales camera capture, Vision scanning, and Drone POV load dynamically based on thermal state and Low Power Mode.
nonisolated enum InlyCameraQualityGovernor {
    static func profile(
        for thermal: InlyCameraThermalLevel,
        lowPowerMode: Bool,
        mode: InlyFeedCameraMode
    ) -> InlyCameraQualityProfile {
        // Effective load tier: Low Power Mode shifts the device at least one tier down (capped at .critical).
        let effective: InlyCameraThermalLevel
        if lowPowerMode {
            effective = InlyCameraThermalLevel(rawValue: min(thermal.rawValue + 1, InlyCameraThermalLevel.critical.rawValue)) ?? .critical
        } else {
            effective = thermal
        }

        switch effective {
        case .nominal:
            return InlyCameraQualityProfile(
                videoResolution: mode == .video ? .uhd4K : .hd1080,
                maxFPS: mode == .video ? 60 : 30,
                scanCadenceHz: 10.0,
                droneRenderScale: 1.0,
                allowHDR: true
            )
        case .fair:
            return InlyCameraQualityProfile(
                videoResolution: .hd1080,
                maxFPS: 30,
                scanCadenceHz: 6.0,
                droneRenderScale: 0.85,
                allowHDR: !lowPowerMode
            )
        case .serious:
            return InlyCameraQualityProfile(
                videoResolution: .hd720,
                maxFPS: 24,
                scanCadenceHz: 3.0,
                droneRenderScale: 0.65,
                allowHDR: false
            )
        case .critical:
            return InlyCameraQualityProfile(
                videoResolution: .sd540,
                maxFPS: 15,
                scanCadenceHz: 1.0,
                droneRenderScale: 0.5,
                allowHDR: false
            )
        }
    }
}

// MARK: - Bloodbook Drone POV State & Scan Detection

nonisolated struct InlyDroneCameraControlState: Equatable, Sendable {
    var pitchDegrees: Double = -12.0   // -85 ... +35
    var yawDegrees: Double = 0.0       // -180 ... +180
    var altitudeMeters: Double = 8.0   // 1.0 ... 60.0
    var fovDegrees: Double = 68.0      // 45 ... 95

    mutating func adjust(pitch: Double? = nil, yaw: Double? = nil, altitude: Double? = nil, fov: Double? = nil) {
        if let pitch { pitchDegrees = min(35.0, max(-85.0, pitch)) }
        if let yaw {
            var wrapped = yaw.truncatingRemainder(dividingBy: 360.0)
            if wrapped > 180.0 { wrapped -= 360.0 }
            if wrapped < -180.0 { wrapped += 360.0 }
            yawDegrees = wrapped
        }
        if let altitude { altitudeMeters = min(60.0, max(1.0, altitude)) }
        if let fov { fovDegrees = min(95.0, max(45.0, fov)) }
    }
}

nonisolated enum InlyScanDetection: Equatable, Sendable {
    case barcode(payload: String, symbology: String)
    case cardSeal(recordID: String, verdict: String, verified: Bool)
}

// MARK: - Pure-Swift Session State Machine (Linux-Testable)

nonisolated struct InlyCameraSessionState: Equatable, Sendable {
    var mode: InlyFeedCameraMode = .photo
    var thermalLevel: InlyCameraThermalLevel = .nominal
    var lowPowerMode: Bool = false
    var qualityProfile: InlyCameraQualityProfile
    var isRecording: Bool = false
    var recordingDuration: TimeInterval = 0
    var flashEnabled: Bool = false
    var usingFrontCamera: Bool = false
    var isSimulatorFallback: Bool = false
    var droneState: InlyDroneCameraControlState = InlyDroneCameraControlState()
    var lastScan: InlyScanDetection? = nil
    var lastEncryptedRef: InlyEncryptedCaptureRef? = nil
    /// Provenance receipt of the last sealed capture (not displayed).
    var lastProvenanceReceipt: InlyCaptureProvenanceReceipt? = nil

    init(
        mode: InlyFeedCameraMode = .photo,
        thermalLevel: InlyCameraThermalLevel = .nominal,
        lowPowerMode: Bool = false
    ) {
        self.mode = mode
        self.thermalLevel = thermalLevel
        self.lowPowerMode = lowPowerMode
        self.qualityProfile = InlyCameraQualityGovernor.profile(
            for: thermalLevel,
            lowPowerMode: lowPowerMode,
            mode: mode
        )
    }

    mutating func switchMode(to next: InlyFeedCameraMode) {
        guard next != mode else { return }
        if isRecording {
            isRecording = false
            recordingDuration = 0
        }
        if next != .scan {
            lastScan = nil
        }
        mode = next
        refreshQuality()
    }

    mutating func updateDeviceConditions(thermal: InlyCameraThermalLevel, lowPowerMode: Bool) {
        self.thermalLevel = thermal
        self.lowPowerMode = lowPowerMode
        refreshQuality()
    }

    mutating func refreshQuality() {
        qualityProfile = InlyCameraQualityGovernor.profile(
            for: thermalLevel,
            lowPowerMode: lowPowerMode,
            mode: mode
        )
    }

    mutating func toggleFlash() {
        guard !usingFrontCamera else {
            flashEnabled = false
            return
        }
        flashEnabled.toggle()
    }

    mutating func flipCamera() {
        usingFrontCamera.toggle()
        if usingFrontCamera {
            flashEnabled = false
        }
    }
}

// MARK: - iOS Live Capture Controller (AVCaptureSession + Vision + Drone Delegate Hook)

#if !INLY_ADMIN && canImport(AVFoundation) && canImport(UIKit)

/// Hook for Bloodbook's in-game drone renderer to attach without modifying BBSI/ files directly.
@MainActor
protocol InlyDroneCameraDelegate: AnyObject {
    func droneCameraDidUpdate(_ state: InlyDroneCameraControlState, renderScale: Double)
    func droneCameraCaptureScreenshot() async -> Data?
}

/// Completed capture payload handed back to Feed (Make a Mark / Stories / docked view).
struct InlyFeedCameraOutput: Sendable {
    var encryptedRef: InlyEncryptedCaptureRef
    /// Capture-time provenance receipt (ephemeral Ed25519 over the stripped media hash). Never shown in UI.
    var provenance: InlyCaptureProvenanceReceipt? = nil
    /// Ephemeral decrypted image bytes for immediate UI preview/docking (already EXIF/GPS stripped).
    var previewImageData: Data?
    var scanDetection: InlyScanDetection?
}

@MainActor
@Observable
final class InlyFeedCameraController: NSObject {
    private(set) var state: InlyCameraSessionState
    private(set) var isRunning = false
    private(set) var isBusy = false
    private(set) var errorMessage: String?

    weak var droneDelegate: InlyDroneCameraDelegate?
    var onCapture: ((InlyFeedCameraOutput) -> Void)?

    /// Configured only on sessionQueue (nonisolated helpers below), so it is safe outside the main actor.
    nonisolated(unsafe) let session = AVCaptureSession()
    @ObservationIgnored private let sessionQueue = DispatchQueue(label: "com.inly.hub.camera.session", qos: .userInitiated)
    @ObservationIgnored private let videoDataQueue = DispatchQueue(label: "com.inly.hub.camera.scan", qos: .utility)
    @ObservationIgnored private let photoOutput = AVCapturePhotoOutput()
    @ObservationIgnored private let movieOutput = AVCaptureMovieFileOutput()
    @ObservationIgnored private let videoDataOutput = AVCaptureVideoDataOutput()

    @ObservationIgnored private var configured = false
    @ObservationIgnored private var photoContinuation: CheckedContinuation<Data?, Never>?
    @ObservationIgnored private var activeRecordingTempURL: URL?
    @ObservationIgnored private var recordingTimer: Timer?
    @ObservationIgnored private let scanGate = InlyScanGate()
    /// Only mutated on the main actor; read in the nonisolated deinit to remove observers.
    @ObservationIgnored private nonisolated(unsafe) var observers: [NSObjectProtocol] = []

    init(initialMode: InlyFeedCameraMode = .photo) {
        let thermal = InlyCameraThermalLevel(processThermalState: ProcessInfo.processInfo.thermalState)
        let lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        self.state = InlyCameraSessionState(mode: initialMode, thermalLevel: thermal, lowPowerMode: lowPower)
        super.init()
        #if targetEnvironment(simulator)
        self.state.isSimulatorFallback = true
        #endif
        scanGate.configure(enabled: initialMode == .scan, cadenceHz: state.qualityProfile.scanCadenceHz)
        installDeviceObservers()
    }

    deinit {
        for token in observers {
            NotificationCenter.default.removeObserver(token)
        }
    }

    func start() {
        refreshDeviceConditions()
        #if targetEnvironment(simulator)
        state.isSimulatorFallback = true
        isRunning = true
        return
        #else
        guard AVCaptureDevice.default(for: .video) != nil else {
            state.isSimulatorFallback = true
            isRunning = true
            return
        }
        let status = AVCaptureDevice.authorizationStatus(for: .video)
        if status == .notDetermined {
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                Task { @MainActor in
                    guard let self else { return }
                    if granted {
                        self.configureAndStartSession()
                    } else {
                        self.errorMessage = "Camera access is turned off in Settings."
                    }
                }
            }
        } else if status == .authorized {
            configureAndStartSession()
        } else {
            errorMessage = "Camera access is turned off in Settings."
        }
        #endif
    }

    func stop() {
        stopRecordingTimer()
        if state.isRecording {
            stopVideoRecording()
        }
        isRunning = false
        guard !state.isSimulatorFallback else { return }
        sessionQueue.async { [session] in
            if session.isRunning { session.stopRunning() }
        }
    }

    func setMode(_ mode: InlyFeedCameraMode) {
        if state.isRecording {
            stopVideoRecording()
        }
        state.switchMode(to: mode)
        scanGate.configure(enabled: mode == .scan, cadenceHz: state.qualityProfile.scanCadenceHz)
        if mode == .drone {
            droneDelegate?.droneCameraDidUpdate(state.droneState, renderScale: state.qualityProfile.droneRenderScale)
        }
        applyQualityProfileToSession()
    }

    func toggleFlash() {
        state.toggleFlash()
    }

    func flipCamera() {
        state.flipCamera()
        guard !state.isSimulatorFallback, configured else { return }
        let front = state.usingFrontCamera
        sessionQueue.async { [weak self] in
            self?.reconfigureCameraInput(useFront: front)
        }
    }

    func updateDrone(pitch: Double? = nil, yaw: Double? = nil, altitude: Double? = nil, fov: Double? = nil) {
        state.droneState.adjust(pitch: pitch, yaw: yaw, altitude: altitude, fov: fov)
        droneDelegate?.droneCameraDidUpdate(state.droneState, renderScale: state.qualityProfile.droneRenderScale)
    }

    /// Primary shutter / record action for the active mode.
    func triggerPrimaryAction() {
        switch state.mode {
        case .photo:
            Task { await capturePhoto(kind: .photo) }
        case .video:
            if state.isRecording {
                stopVideoRecording()
            } else {
                startVideoRecording()
            }
        case .drone:
            Task { await captureDroneScreenshot() }
        case .scan:
            Task { await capturePhoto(kind: .scanSnapshot) }
        }
    }

    // MARK: Photo & Drone Capture (Strips EXIF/GPS + Per-File Encrypts)

    private func capturePhoto(kind: InlyCaptureMediaKind) async {
        guard !isBusy else { return }
        isBusy = true
        defer { isBusy = false }

        let rawData: Data?
        if state.isSimulatorFallback {
            rawData = renderSimulatorFallbackJPEG(label: kind == .droneScreenshot ? "DRONE POV" : "INLY HUB")
        } else {
            rawData = await captureHardwarePhotoData()
        }
        guard let rawData else { return }

        do {
            let mode: InlyCaptureProvenanceMode = kind == .scanSnapshot ? .scan : .photo
            let record = try InlyCaptureVault.sealCapturedPhotoRecord(rawData, kind: kind, captureMode: mode)
            let ref = record.encryptedRef
            let strippedPreview = try? InlyCaptureVault.openCapturedPhoto(ref)
            state.lastEncryptedRef = ref
            state.lastProvenanceReceipt = record.provenance
            onCapture?(InlyFeedCameraOutput(encryptedRef: ref, provenance: record.provenance, previewImageData: strippedPreview, scanDetection: state.lastScan))
        } catch {
            errorMessage = "Could not secure capture."
        }
    }

    private func captureDroneScreenshot() async {
        guard !isBusy else { return }
        isBusy = true
        defer { isBusy = false }

        let rawData: Data?
        if let delegated = await droneDelegate?.droneCameraCaptureScreenshot() {
            rawData = delegated
        } else {
            rawData = renderSimulatorFallbackJPEG(
                label: String(format: "BLOODBOOK DRONE · %.0fm · %.0f°", state.droneState.altitudeMeters, state.droneState.pitchDegrees)
            )
        }
        guard let rawData else { return }

        do {
            let record = try InlyCaptureVault.sealCapturedPhotoRecord(rawData, kind: .droneScreenshot, captureMode: .drone)
            let ref = record.encryptedRef
            let strippedPreview = try? InlyCaptureVault.openCapturedPhoto(ref)
            state.lastEncryptedRef = ref
            state.lastProvenanceReceipt = record.provenance
            onCapture?(InlyFeedCameraOutput(encryptedRef: ref, provenance: record.provenance, previewImageData: strippedPreview, scanDetection: nil))
        } catch {
            errorMessage = "Could not secure drone screenshot."
        }
    }

    private func captureHardwarePhotoData() async -> Data? {
        await withCheckedContinuation { cont in
            self.photoContinuation = cont
            let settings = AVCapturePhotoSettings()
            if photoOutput.supportedFlashModes.contains(.on), state.flashEnabled, !state.usingFrontCamera {
                settings.flashMode = .on
            } else {
                settings.flashMode = .off
            }
            sessionQueue.async { [photoOutput] in
                photoOutput.capturePhoto(with: settings, delegate: self)
            }
        }
    }

    // MARK: Video Recording (Temp File -> Strip Metadata -> Chunked AES-GCM -> Guaranteed Temp Wipe)

    private func startVideoRecording() {
        guard !state.isRecording else { return }
        if state.isSimulatorFallback {
            state.isRecording = true
            state.recordingDuration = 0
            startRecordingTimer()
            return
        }
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("inly-raw-\(UUID().uuidString).mov")
        activeRecordingTempURL = tempURL
        state.isRecording = true
        state.recordingDuration = 0
        startRecordingTimer()
        sessionQueue.async { [movieOutput] in
            movieOutput.startRecording(to: tempURL, recordingDelegate: self)
        }
    }

    private func stopVideoRecording() {
        stopRecordingTimer()
        guard state.isRecording else { return }
        state.isRecording = false
        if state.isSimulatorFallback {
            state.recordingDuration = 0
            return
        }
        sessionQueue.async { [movieOutput] in
            if movieOutput.isRecording {
                movieOutput.stopRecording()
            }
        }
    }

    private func startRecordingTimer() {
        stopRecordingTimer()
        recordingTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.state.isRecording else { return }
                self.state.recordingDuration += 0.25
            }
        }
    }

    private func stopRecordingTimer() {
        recordingTimer?.invalidate()
        recordingTimer = nil
    }

    // MARK: Session Configuration & Thermal/Low-Power Scaling

    private func configureAndStartSession() {
        let profile = state.qualityProfile
        let useFront = state.usingFrontCamera
        sessionQueue.async { [weak self] in
            guard let self else { return }
            if !self.configured {
                self.session.beginConfiguration()
                self.applyPreset(profile, to: self.session)
                self.attachVideoInput(useFront: useFront)
                self.attachAudioInput()
                if self.session.canAddOutput(self.photoOutput) { self.session.addOutput(self.photoOutput) }
                if self.session.canAddOutput(self.movieOutput) { self.session.addOutput(self.movieOutput) }
                self.videoDataOutput.alwaysDiscardsLateVideoFrames = true
                self.videoDataOutput.setSampleBufferDelegate(self, queue: self.videoDataQueue)
                if self.session.canAddOutput(self.videoDataOutput) { self.session.addOutput(self.videoDataOutput) }
                self.session.commitConfiguration()
                self.configured = true
            }
            if !self.session.isRunning {
                self.session.startRunning()
            }
            Task { @MainActor in self.isRunning = true }
        }
    }

    private nonisolated func applyPreset(_ profile: InlyCameraQualityProfile, to session: AVCaptureSession) {
        let desired: AVCaptureSession.Preset
        switch profile.videoResolution {
        case .uhd4K:  desired = .hd4K3840x2160
        case .hd1080: desired = .hd1920x1080
        case .hd720:  desired = .hd1280x720
        case .sd540:  desired = .iFrame960x540
        }
        if session.canSetSessionPreset(desired) {
            session.sessionPreset = desired
        } else if session.canSetSessionPreset(.high) {
            session.sessionPreset = .high
        }
    }

    private nonisolated func attachVideoInput(useFront: Bool) {
        let position: AVCaptureDevice.Position = useFront ? .front : .back
        let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position)
            ?? AVCaptureDevice.default(for: .video)
        guard let device, let input = try? AVCaptureDeviceInput(device: device) else { return }
        if session.canAddInput(input) { session.addInput(input) }
    }

    private nonisolated func attachAudioInput() {
        guard let mic = AVCaptureDevice.default(for: .audio),
              let input = try? AVCaptureDeviceInput(device: mic),
              session.canAddInput(input) else { return }
        session.addInput(input)
    }

    private nonisolated func reconfigureCameraInput(useFront: Bool) {
        session.beginConfiguration()
        for input in session.inputs {
            if let devInput = input as? AVCaptureDeviceInput, devInput.device.hasMediaType(.video) {
                session.removeInput(devInput)
            }
        }
        attachVideoInput(useFront: useFront)
        session.commitConfiguration()
    }

    private func applyQualityProfileToSession() {
        guard !state.isSimulatorFallback, configured else { return }
        let profile = state.qualityProfile
        sessionQueue.async { [weak self] in
            guard let self else { return }
            self.session.beginConfiguration()
            self.applyPreset(profile, to: self.session)
            self.session.commitConfiguration()
        }
    }

    private func installDeviceObservers() {
        let nc = NotificationCenter.default
        let thermalObs = nc.addObserver(
            forName: ProcessInfo.thermalStateDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.refreshDeviceConditions() }
        }
        let powerObs = nc.addObserver(
            forName: Notification.Name.NSProcessInfoPowerStateDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.refreshDeviceConditions() }
        }
        observers = [thermalObs, powerObs]
    }

    private func refreshDeviceConditions() {
        let thermal = InlyCameraThermalLevel(processThermalState: ProcessInfo.processInfo.thermalState)
        let lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        state.updateDeviceConditions(thermal: thermal, lowPowerMode: lowPower)
        scanGate.configure(enabled: state.mode == .scan, cadenceHz: state.qualityProfile.scanCadenceHz)
        applyQualityProfileToSession()
        if state.mode == .drone {
            droneDelegate?.droneCameraDidUpdate(state.droneState, renderScale: state.qualityProfile.droneRenderScale)
        }
    }

    /// Simulator-safe synthetic frame for iPhone 14 Simulator testing without hardware camera.
    private func renderSimulatorFallbackJPEG(label: String) -> Data? {
        let size = CGSize(width: 1170, height: 1560)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true
        let image = UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            UIColor(white: 0.08, alpha: 1).setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            let accent = UIColor(red: 0x69 / 255.0, green: 0, blue: 0x08 / 255.0, alpha: 0.9)
            accent.setStroke()
            ctx.cgContext.setLineWidth(4)
            ctx.cgContext.stroke(CGRect(x: 64, y: 64, width: size.width - 128, height: size.height - 128))
            let attrs: [NSAttributedString.Key: Any] = [
                .foregroundColor: UIColor.white.withAlphaComponent(0.75),
                .font: UIFont.monospacedSystemFont(ofSize: 28, weight: .medium),
            ]
            (label as NSString).draw(at: CGPoint(x: 96, y: size.height - 140), withAttributes: attrs)
        }
        return InlyCaptureMetadataStripper.stripPhotoMetadata(from: image)
    }
}

// MARK: - AVCapture Delegates (Photo, Video, Vision Scan)

extension InlyFeedCameraController: AVCapturePhotoCaptureDelegate {
    nonisolated func photoOutput(
        _ output: AVCapturePhotoOutput,
        didFinishProcessingPhoto photo: AVCapturePhoto,
        error: Error?
    ) {
        let data = photo.fileDataRepresentation()
        Task { @MainActor [weak self] in
            self?.photoContinuation?.resume(returning: data)
            self?.photoContinuation = nil
        }
    }
}

extension InlyFeedCameraController: AVCaptureFileOutputRecordingDelegate {
    nonisolated func fileOutput(
        _ output: AVCaptureFileOutput,
        didFinishRecordingTo outputFileURL: URL,
        from connections: [AVCaptureConnection],
        error: Error?
    ) {
        Task { @MainActor [weak self] in
            guard let self else {
                InlyCaptureVault.secureRemoveTemporaryFile(at: outputFileURL)
                return
            }
            self.activeRecordingTempURL = nil
            if error != nil {
                InlyCaptureVault.secureRemoveTemporaryFile(at: outputFileURL)
                return
            }
            self.isBusy = true
            defer { self.isBusy = false }
            do {
                let record = try await InlyCaptureVault.sealCapturedVideoRecord(at: outputFileURL, captureMode: .video)
                let ref = record.encryptedRef
                self.state.lastEncryptedRef = ref
                self.state.lastProvenanceReceipt = record.provenance
                self.onCapture?(InlyFeedCameraOutput(encryptedRef: ref, provenance: record.provenance, previewImageData: nil, scanDetection: nil))
            } catch {
                self.errorMessage = "Could not secure video capture."
            }
        }
    }
}

private nonisolated final class InlyScanGate: @unchecked Sendable {
    private let lock = NSLock()
    private var enabled = false
    private var minInterval: CFTimeInterval = 0.2
    private var lastTimestamp: CFTimeInterval = 0

    func configure(enabled: Bool, cadenceHz: Double) {
        lock.lock()
        self.enabled = enabled
        self.minInterval = 1.0 / max(cadenceHz, 0.5)
        lock.unlock()
    }

    func shouldScan(now: CFTimeInterval) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard enabled, now - lastTimestamp >= minInterval else { return false }
        lastTimestamp = now
        return true
    }
}

extension InlyFeedCameraController: AVCaptureVideoDataOutputSampleBufferDelegate {
    nonisolated func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        let now = CFAbsoluteTimeGetCurrent()
        guard scanGate.shouldScan(now: now) else { return }
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }

        let request = VNDetectBarcodesRequest()
        let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: .right, options: [:])
        guard (try? handler.perform([request])) != nil,
              let first = request.results?.first,
              let payload = first.payloadStringValue, !payload.isEmpty else {
            return
        }
        let symbology = first.symbology.rawValue

        let detection: InlyScanDetection
        if let rawData = payload.data(using: .utf8),
           let record = try? CardSealRecord(signedJSON: rawData) {
            let verdict = CardSealVerifier.bundled().verify(record: record)
            let verified = verdict.isGenuine
            let label = verified ? "Genuine Inly Seal" : "Not Genuine"
            detection = .cardSeal(recordID: record.cardID, verdict: label, verified: verified)
        } else {
            detection = .barcode(payload: payload, symbology: symbology)
        }

        Task { @MainActor [weak self] in
            guard let self, self.state.mode == .scan else { return }
            if self.state.lastScan != detection {
                self.state.lastScan = detection
            }
        }
    }
}
#endif
