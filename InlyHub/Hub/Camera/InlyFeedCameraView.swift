// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Unified Feed Camera UI: Apple-native iOS 26 liquid glass full-screen sheet supporting Photo, Video, Bloodbook
// Drone POV, and Vision/CardSeal Scan modes. #690008 Inly Red is the only red; privacy/encryption stays invisible.

#if !INLY_ADMIN && canImport(UIKit) && canImport(AVFoundation)
import AVFoundation
import SwiftUI
import UIKit

// MARK: - Live AVCaptureVideoPreviewLayer

private struct InlyCameraPreviewLayerView: UIViewRepresentable {
    let session: AVCaptureSession

    func makeUIView(context: Context) -> PreviewHostView {
        let view = PreviewHostView()
        view.previewLayer.session = session
        view.previewLayer.videoGravity = .resizeAspectFill
        return view
    }

    func updateUIView(_ uiView: PreviewHostView, context: Context) {
        if uiView.previewLayer.session !== session {
            uiView.previewLayer.session = session
        }
    }

    final class PreviewHostView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }
}

// MARK: - Unified Feed Camera View

struct InlyFeedCameraView: View {
    @State private var controller: InlyFeedCameraController
    var onComplete: (InlyFeedCameraOutput) -> Void
    var onDismiss: () -> Void

    private let inlyRed = Color(hubHex: InlyFeedCameraMode.inlyRedHex)

    init(
        initialMode: InlyFeedCameraMode = .photo,
        droneDelegate: InlyDroneCameraDelegate? = nil,
        onComplete: @escaping (InlyFeedCameraOutput) -> Void,
        onDismiss: @escaping () -> Void
    ) {
        let ctrl = InlyFeedCameraController(initialMode: initialMode)
        ctrl.droneDelegate = droneDelegate
        _controller = State(initialValue: ctrl)
        self.onComplete = onComplete
        self.onDismiss = onDismiss
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            // Live viewfinder or simulator / Drone POV canvas
            previewStage
                .ignoresSafeArea()

            // Mode-specific overlays (Drone HUD or Scan brackets)
            if controller.state.mode == .drone {
                droneOverlay
            } else if controller.state.mode == .scan {
                scanOverlay
            }

            // Floating liquid glass chrome
            VStack(spacing: 0) {
                topBar
                    .padding(.horizontal, 18)
                    .padding(.top, 12)

                Spacer(minLength: 0)

                if let error = controller.errorMessage {
                    Text(error)
                        .font(.inly(13, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.9))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .glassEffect(.regular, in: Capsule())
                        .padding(.bottom, 12)
                }

                if controller.state.mode == .drone {
                    droneControls
                        .padding(.horizontal, 20)
                        .padding(.bottom, 14)
                }

                bottomControls
                    .padding(.horizontal, 20)
                    .padding(.bottom, 22)
            }
        }
        .preferredColorScheme(.dark)
        .onAppear {
            controller.onCapture = { output in
                HubHaptics.play(.pickCommit)
                onComplete(output)
            }
            controller.start()
        }
        .onDisappear {
            controller.stop()
        }
    }

    // MARK: Preview Stage

    @ViewBuilder
    private var previewStage: some View {
        if controller.state.mode == .drone || controller.state.isSimulatorFallback {
            LinearGradient(
                colors: [
                    Color(white: 0.09),
                    Color(white: 0.04),
                    Color.black,
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .overlay {
                if controller.state.mode == .drone {
                    VStack(spacing: 8) {
                        Image(systemName: "paperplane.fill")
                            .font(.system(size: 28, weight: .medium))
                            .foregroundStyle(Color.white.opacity(0.45))
                        Text("BLOODBOOK DRONE POV")
                            .font(.inly(12, weight: .semibold))
                            .tracking(1.6)
                            .foregroundStyle(Color.white.opacity(0.55))
                    }
                }
            }
        } else {
            InlyCameraPreviewLayerView(session: controller.session)
        }
    }

    // MARK: Top Liquid Glass Bar

    private var topBar: some View {
        HStack(spacing: 12) {
            Button {
                HubHaptics.select()
                onDismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.inly(15, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .frame(width: 40, height: 40)
            }
            .glassEffect(.regular.interactive(), in: Circle())
            .accessibilityLabel("Close camera")

            Spacer(minLength: 0)

            if controller.state.isRecording {
                HStack(spacing: 6) {
                    Circle()
                        .fill(inlyRed)
                        .frame(width: 8, height: 8)
                    Text(formattedDuration(controller.state.recordingDuration))
                        .font(.inly(13, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(Color.white)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .glassEffect(.regular, in: Capsule())
            }

            Spacer(minLength: 0)

            if controller.state.mode != .drone {
                Button {
                    HubHaptics.select()
                    controller.toggleFlash()
                } label: {
                    Image(systemName: controller.state.flashEnabled ? "bolt.fill" : "bolt.slash")
                        .font(.inly(15, weight: .medium))
                        .foregroundStyle(controller.state.flashEnabled ? inlyRed : Color.white)
                        .frame(width: 40, height: 40)
                }
                .glassEffect(.regular.interactive(), in: Circle())
                .disabled(controller.state.usingFrontCamera)
                .opacity(controller.state.usingFrontCamera ? 0.45 : 1)
                .accessibilityLabel("Toggle flash")

                Button {
                    HubHaptics.select()
                    controller.flipCamera()
                } label: {
                    Image(systemName: "arrow.triangle.2.circlepath.camera")
                        .font(.inly(15, weight: .medium))
                        .foregroundStyle(Color.white)
                        .frame(width: 40, height: 40)
                }
                .glassEffect(.regular.interactive(), in: Circle())
                .accessibilityLabel("Flip camera")
            }
        }
    }

    // MARK: Drone POV HUD & Controls

    private var droneOverlay: some View {
        VStack {
            Spacer()
            HStack {
                Rectangle().fill(Color.white.opacity(0.35)).frame(width: 24, height: 1)
                Circle().stroke(inlyRed.opacity(0.9), lineWidth: 1.5).frame(width: 14, height: 14)
                Rectangle().fill(Color.white.opacity(0.35)).frame(width: 24, height: 1)
            }
            Spacer()
        }
        .allowsHitTesting(false)
    }

    private var droneControls: some View {
        VStack(spacing: 10) {
            HStack(spacing: 14) {
                droneMetric("ALT", String(format: "%.0fm", controller.state.droneState.altitudeMeters))
                droneMetric("PITCH", String(format: "%.0f°", controller.state.droneState.pitchDegrees))
                droneMetric("FOV", String(format: "%.0f°", controller.state.droneState.fovDegrees))
            }
            HStack(spacing: 12) {
                Text("Alt")
                    .font(.inly(11, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.75))
                    .frame(width: 30, alignment: .leading)
                Slider(
                    value: Binding(
                        get: { controller.state.droneState.altitudeMeters },
                        set: { controller.updateDrone(altitude: $0) }
                    ),
                    in: 1...60
                )
                .tint(inlyRed)
            }
            HStack(spacing: 12) {
                Text("Tilt")
                    .font(.inly(11, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.75))
                    .frame(width: 30, alignment: .leading)
                Slider(
                    value: Binding(
                        get: { controller.state.droneState.pitchDegrees },
                        set: { controller.updateDrone(pitch: $0) }
                    ),
                    in: -85...35
                )
                .tint(inlyRed)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func droneMetric(_ title: String, _ value: String) -> some View {
        VStack(spacing: 2) {
            Text(title)
                .font(.inly(10, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.55))
            Text(value)
                .font(.inly(13, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(Color.white)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: Scan Viewfinder Overlay

    private var scanOverlay: some View {
        VStack(spacing: 16) {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(inlyRed.opacity(0.92), lineWidth: 2)
                .frame(width: 240, height: 240)

            if let scan = controller.state.lastScan {
                scanResultPill(scan)
            } else {
                Text("Point at an Inly Seal or barcode")
                    .font(.inly(13, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.85))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .glassEffect(.regular, in: Capsule())
            }
        }
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private func scanResultPill(_ scan: InlyScanDetection) -> some View {
        switch scan {
        case .cardSeal(let recordID, let verdict, let verified):
            HStack(spacing: 8) {
                Image(systemName: verified ? "checkmark.seal.fill" : "xmark.seal.fill")
                    .foregroundStyle(verified ? Color.white : inlyRed)
                Text("\(verdict) · \(recordID)")
                    .font(.inly(13, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .lineLimit(1)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .glassEffect(.regular, in: Capsule())
        case .barcode(let payload, _):
            HStack(spacing: 8) {
                Image(systemName: "viewfinder")
                    .foregroundStyle(inlyRed)
                Text(payload)
                    .font(.inly(13, weight: .medium))
                    .foregroundStyle(Color.white)
                    .lineLimit(1)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .glassEffect(.regular, in: Capsule())
        }
    }

    // MARK: Bottom Mode Pill & Shutter

    private var bottomControls: some View {
        VStack(spacing: 18) {
            modePill
            shutterButton
        }
    }

    private var modePill: some View {
        HStack(spacing: 4) {
            ForEach(InlyFeedCameraMode.allCases) { mode in
                let active = controller.state.mode == mode
                Button {
                    HubHaptics.select()
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                        controller.setMode(mode)
                    }
                } label: {
                    Text(mode.title)
                        .font(.inly(13, weight: active ? .semibold : .medium))
                        .foregroundStyle(Color.white.opacity(active ? 1 : 0.72))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background {
                            if active {
                                Capsule().fill(inlyRed)
                            }
                        }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(mode.title)
            }
        }
        .padding(4)
        .glassEffect(.regular.interactive(), in: Capsule())
    }

    private var shutterButton: some View {
        Button {
            HubHaptics.select()
            controller.triggerPrimaryAction()
        } label: {
            ZStack {
                Circle()
                    .strokeBorder(Color.white.opacity(0.92), lineWidth: 4)
                    .frame(width: 74, height: 74)

                if controller.state.mode == .video {
                    RoundedRectangle(
                        cornerRadius: controller.state.isRecording ? 8 : 30,
                        style: .continuous
                    )
                    .fill(inlyRed)
                    .frame(
                        width: controller.state.isRecording ? 28 : 58,
                        height: controller.state.isRecording ? 28 : 58
                    )
                    .animation(.spring(response: 0.25, dampingFraction: 0.8), value: controller.state.isRecording)
                } else {
                    Circle()
                        .fill(controller.isBusy ? Color.white.opacity(0.5) : Color.white)
                        .frame(width: 58, height: 58)
                }
            }
        }
        .buttonStyle(.plain)
        .disabled(controller.isBusy)
        .accessibilityLabel(controller.state.mode == .video ? (controller.state.isRecording ? "Stop recording" : "Start recording") : "Capture")
    }

    private func formattedDuration(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds))
        let mins = total / 60
        let secs = total % 60
        return String(format: "%02d:%02d", mins, secs)
    }
}

// MARK: - Feed Sheet Presenter Modifier

extension View {
    func inlyFeedCameraSheet(feed: HubV6FeedState) -> some View {
        modifier(InlyFeedCameraSheetModifier(feed: feed))
    }
}

private struct InlyFeedCameraSheetModifier: ViewModifier {
    @Bindable var feed: HubV6FeedState

    func body(content: Content) -> some View {
        content.fullScreenCover(isPresented: $feed.showingCamera) {
            InlyFeedCameraView(
                initialMode: feed.cameraInitialMode,
                onComplete: { output in
                    feed.lastCapturedRef = output.encryptedRef
                    if let previewData = output.previewImageData {
                        let caption = feed.draft.trimmingCharacters(in: .whitespacesAndNewlines)
                        let subtitle = caption.isEmpty
                            ? (output.encryptedRef.kind == .droneScreenshot ? "Bloodbook Drone" : "Captured in Hub")
                            : caption
                        feed.docked = HubV6Docked(
                            media: .photo(previewData),
                            title: "@inly",
                            subtitle: subtitle,
                            authorInitials: "IN",
                            postKey: "cam-\(output.encryptedRef.fileID.uuidString)"
                        )
                        if !caption.isEmpty {
                            InlyFeedStoryStore.shared.addPhotoStory(previewData, caption: caption,
                                                                    captureFileID: output.encryptedRef.fileID.uuidString)
                            feed.draft = ""
                        }
                    }
                    feed.showingCamera = false
                },
                onDismiss: {
                    feed.showingCamera = false
                }
            )
        }
    }
}
#endif
