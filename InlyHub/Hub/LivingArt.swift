// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Living artwork for Bloodbook and RR. Only the image is affected: layout, text
// and controls stay as they are. On-device Metal (SwiftUI colorEffect / the
// Bloodbook composite pass). No network. Driven by story state: Stay holds,
// Deeper intensifies and eases the camera in with parallax and finer ink,
// Enough eases back out and settles the ink.

import SwiftUI
import UIKit

// LivingArtLook (camera + ink state) and LivingArtCamera (look-around input) moved to
// InlyHub/Hub/BBSI/BBSILivingArt.swift so the BBSI package compiles them too (same module in the app).

// MARK: - RR artwork (background only; typography is unchanged)

/// Living ink field behind RR typography. Does not move the date, mark or copy.
struct RRLivingArtwork: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var appeared = false
    @State private var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    @State private var start = Date()
    @State private var frozenTime: Float = 0
    @State private var camera = LivingArtCamera.rr

    private var running: Bool {
        !reduceMotion && !lowPower && scenePhase == .active
    }

    var body: some View {
        TimelineView(.animation(paused: !running)) { context in
            let t: Float = running
                ? Float(context.date.timeIntervalSince(start))
                : frozenTime
            LivingArtField(time: t, uniforms: rrUniforms(time: t), reduceMotion: reduceMotion)
        }
        .opacity(appeared ? 1 : 0)
        .animation(.easeInOut(duration: reduceMotion ? 0.7 : 1.15), value: appeared)
        .onAppear {
            start = Date()
            lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
            withAnimation(.easeInOut(duration: reduceMotion ? 0.7 : 1.15)) { appeared = true }
        }
        .onDisappear { frozenTime = Float(Date().timeIntervalSince(start)) }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { frozenTime = Float(Date().timeIntervalSince(start)) }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)) { _ in
            let on = ProcessInfo.processInfo.isLowPowerModeEnabled
            if on { frozenTime = Float(Date().timeIntervalSince(start)) }
            lowPower = on
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .overlay {
            // Soft lift so the existing RR typography stays readable on the ink.
            LinearGradient(
                colors: [Color.black.opacity(0.55), Color.black.opacity(0.12), Color.black.opacity(0.45)],
                startPoint: .top,
                endPoint: .bottom
            )
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    private func rrUniforms(time: Float) -> LivingArtLook.Uniforms {
        LivingArtLook.Uniforms(
            zoom: 1,
            intensity: 0.42,
            act: LivingArtLook.Act.stay.rawValue,
            inkTime: time,
            zoomFrom: 1,
            fade: 1,
            paused: !running,
            focusY: camera.enabled ? camera.focus.y : LivingArtLook.focusY
        )
        .lookedAround(camera)
    }
}

extension LivingArtLook.Uniforms {
    /// RR: apply the look-around camera (focus x and the zoom floor) when Inly Admin turned it on.
    @MainActor
    func lookedAround(_ camera: LivingArtCamera) -> LivingArtLook.Uniforms {
        guard camera.enabled else { return self }
        var u = self
        u.zoom = max(u.zoom, camera.zoomFloor)
        u.zoomFrom = max(u.zoomFrom, camera.zoomFloor)
        u.focusX = camera.focus.x
        u.focusY = camera.focus.y
        return u
    }
}

/// Generated ink field via SwiftUI colorEffect. Falls back to a still wash if
/// the shader is missing.
struct LivingArtField: View {
    var time: Float
    var uniforms: LivingArtLook.Uniforms
    var reduceMotion: Bool

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            if InlyHardwareAcceleration.shared.isEnabled {
                Rectangle()
                    .fill(Color.black)
                    .colorEffect(Self.shader(uniforms: uniforms, reduceMotion: reduceMotion, size: size))
            } else {
                // Lightweight CPU/SwiftUI ink wash fallback when hardware acceleration is disabled.
                RadialGradient(
                    colors: [Color(red: 0.412, green: 0.0, blue: 0.031).opacity(0.18 * Double(uniforms.intensity)), Color.black],
                    center: UnitPoint(x: Double(uniforms.focusX), y: Double(uniforms.focusY)),
                    startRadius: 12,
                    endRadius: max(size.width, size.height) * 0.72
                )
            }
        }
        .background(Color.black)
        .clipped()
    }

    private static func shader(uniforms u: LivingArtLook.Uniforms, reduceMotion: Bool, size: CGSize) -> Shader {
        ShaderLibrary.livingArtField(
            .float(u.inkTime),
            .float(u.intensity),
            .float(u.zoom),
            .float(u.act),
            .float(reduceMotion || u.paused ? 1 : 0),
            .float(u.zoomFrom),
            .float(u.fade),
            .float(Float(size.width)),
            .float(Float(size.height)),
            .float(u.focusY),
            .float(u.focusX)
        )
    }
}
