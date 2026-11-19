// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// pub-her-look-around (t567u, t568u, t569u). Bloodbook and RR: look around the living artwork by dragging
// or by moving the iPhone (one switch, remembered). Only the image moves; title, text, controls and the
// BB/RR switch stay where they are. In Bloodbook's Deeper, hidden living-worlds report pins sit in the
// scene; find them for an in-story report with its source, reliability and Believe or Doubt.
// Every visit generates a fresh world on this iPhone (framing, pins, reports, reliability mix), seeded
// from the time, weather, moon, the living world's own state, time away and past Believe / Doubt, so it
// evolves instead of being purely random. The same world holds for the whole session. Rarely, lightning
// floods the scene, the image tears, and you're cut to a new location; unfound pins are lost, and Inly SI
// says "Suck it up buttercup, someone else is gonna get it." Everything is fiction, on-device, no network.
// Merges with pub-her-living-art (camera, ink) and pub-her-living-worlds (reports, SourceTag, beliefs).
// Device motion (CMMotionManager attitude) needs no permission prompt and no Info.plist key.

#if !INLY_ADMIN
#error("InlyAdmin/ code is admin-only: it must be built by the InlyAdmin target with INLY_ADMIN defined.")
#endif

import AVFoundation
import CoreMotion
import Foundation
import InlySICore
import MediaAccessibility
import Observation
import SwiftUI
import UIKit

// MARK: - InlySICore

/// Look-around, pins, world seeds and the glitch go into the shared core as living-worlds story records
/// (fiction=true), using the kinds the core already declares for living worlds.
enum HerCore {
    static func log(_ kind: String, _ event: String, summary: String? = nil, _ fields: [String: String]) {
        var v: [String: CoreValue] = ["fiction": .string("true"), "event": .string(event), "item": .string("pub-her-look-around")]
        for (k, x) in fields.prefix(20) { v[k] = .string(x) }
        _ = try? InlySICoreRuntime.shared.record(.livingWorlds, kind, summary: summary, values: v, at: Date())
        lastLogged = (event, fields)
    }
    /// For tests and the debug overlay.
    static var lastLogged: (String, [String: String])?
}

// MARK: - Look mode

enum LookMode: String, CaseIterable, Sendable {
    case drag, motion
}

/// Drag or Motion moves the camera focus of one world's artwork. Motion is relative to the attitude
/// when it was turned on (or resumed), low-passed, and clamped so the view never leaves the artwork.
@MainActor
@Observable
final class LookAroundController {
    static let modeKey = "inly.lookAround.mode"
    /// Minimum zoom so there is artwork beyond the edges to look at (depth 1 and 2 zoom further).
    static let zoomFloor: Float = 1.14

    let world: LWWorld
    let camera: LivingArtCamera
    private(set) var mode: LookMode
    /// True while the world is on screen.
    private(set) var isActive = false
    private(set) var motionRunning = false

    @ObservationIgnored var base = SIMD2<Float>(0.5, LivingArtLook.focusY)
    @ObservationIgnored var currentZoom: () -> Float = { LookAroundController.zoomFloor }
    @ObservationIgnored private var dragStart: SIMD2<Float>?
    @ObservationIgnored private let motion = CMMotionManager()
    @ObservationIgnored private var reference: CMAttitude?
    @ObservationIgnored private var smoothed: SIMD2<Float>?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    init(world: LWWorld, camera: LivingArtCamera) {
        self.world = world
        self.camera = camera
        var m = LookMode(rawValue: UserDefaults.standard.string(forKey: Self.modeKey) ?? "") ?? .drag
        #if DEBUG
        if let d = UserDefaults.standard.string(forKey: "inlyLookMode"), let dm = LookMode(rawValue: d) { m = dm; UserDefaults.standard.set(d, forKey: Self.modeKey) }
        #endif
        mode = m
        camera.enabled = true
        camera.zoomFloor = Self.zoomFloor
        let nc = NotificationCenter.default
        observers.append(nc.addObserver(forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshMotion() }
        })
        observers.append(nc.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.stopMotion() }
        })
        observers.append(nc.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshMotion() }
        })
        observers.append(nc.addObserver(forName: UIAccessibility.reduceMotionStatusDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshMotion() }
        })
    }

    static var reduceMotion: Bool { UIAccessibility.isReduceMotionEnabled }
    static var lowPower: Bool { ProcessInfo.processInfo.isLowPowerModeEnabled }

    /// Drag always works in Drag mode, and also in Motion mode while Reduce Motion is on.
    var dragEnabled: Bool { mode == .drag || Self.reduceMotion || Self.lowPower }

    func setMode(_ m: LookMode) {
        guard m != mode else { return }
        mode = m
        UserDefaults.standard.set(m.rawValue, forKey: Self.modeKey)
        base = camera.focus
        refreshMotion()
        HerCore.log("world.choice", "look.mode", summary: "Looked around \(world.name) by \(m == .drag ? "dragging" : "moving the iPhone")",
                    ["world": world.rawValue, "mode": m.rawValue, "reduceMotion": String(Self.reduceMotion), "lowPower": String(Self.lowPower)])
    }

    func activate() {
        // Bloodbook and RR share one remembered choice.
        if let m = LookMode(rawValue: UserDefaults.standard.string(forKey: Self.modeKey) ?? ""), m != mode { mode = m }
        isActive = true
        refreshMotion()
    }
    func deactivate() { isActive = false; stopMotion() }

    /// New world framing: jump the camera there (the glitch cut, or a fresh visit).
    func frame(_ f: SIMD2<Float>) {
        base = Self.clamp(f)
        camera.focus = base
        reference = nil
        smoothed = nil
    }

    static func clamp(_ f: SIMD2<Float>) -> SIMD2<Float> {
        SIMD2(min(max(f.x, 0.02), 0.98), min(max(f.y, 0.02), 0.98))
    }

    /// A point of the artwork lands on screen at focus + (p − focus) × z, so moving the focus by d moves the
    /// picture by d × (1 − z). Dividing the finger's travel by (z − 1) keeps the ink locked under the finger.
    static func dragFocus(start: SIMD2<Float>, translation: SIMD2<Float>, zoom: Float) -> SIMD2<Float> {
        let z = max(zoom, 1.01)
        let gain = min(1 / (z - 1), 9)
        return clamp(start - translation * gain)
    }

    func dragChanged(translation: CGSize, in size: CGSize) {
        guard dragEnabled, size.width > 1, size.height > 1 else { return }
        if dragStart == nil { dragStart = camera.focus }
        let t = SIMD2<Float>(Float(translation.width / size.width), Float(translation.height / size.height))
        camera.focus = Self.dragFocus(start: dragStart ?? camera.focus, translation: t, zoom: currentZoom())
    }

    func dragEnded() {
        dragStart = nil
        base = camera.focus
        reference = nil
    }

    // Motion

    private func refreshMotion() {
        if isActive, mode == .motion, !Self.lowPower, UIApplication.shared.applicationState != .background {
            startMotion()
        } else {
            stopMotion()
        }
    }

    private func startMotion() {
        guard !motionRunning, motion.isDeviceMotionAvailable else { return }
        reference = nil
        smoothed = nil
        base = camera.focus
        motion.deviceMotionUpdateInterval = 1.0 / 30.0
        motionRunning = true
        motion.startDeviceMotionUpdates(using: .xArbitraryZVertical, to: .main) { [weak self] data, _ in
            guard let data else { return }
            MainActor.assumeIsolated { self?.apply(data.attitude) }
        }
    }

    private func stopMotion() {
        guard motionRunning else { return }
        motion.stopDeviceMotionUpdates()
        motionRunning = false
        reference = nil
        base = camera.focus
    }

    private func apply(_ attitude: CMAttitude) {
        guard let rel = attitude.copy() as? CMAttitude else { return }
        if reference == nil { reference = rel.copy() as? CMAttitude; return }
        guard let ref = reference else { return }
        rel.multiply(byInverseOf: ref)
        camera.focus = Self.motionFocus(base: base, yaw: Float(rel.yaw), pitch: Float(rel.pitch), reduceMotion: Self.reduceMotion, previous: &smoothed)
    }

    /// Turning the iPhone right looks right; tilting its top away looks up. About 26° reaches the edge.
    /// Reduce Motion keeps only a subtle shift.
    static func motionFocus(base: SIMD2<Float>, yaw: Float, pitch: Float, reduceMotion: Bool, previous: inout SIMD2<Float>?) -> SIMD2<Float> {
        let reach: Float = 0.45
        let amp: Float = reduceMotion ? 0.10 : 0.5
        let wrapYaw = atan2(sin(yaw), cos(yaw))
        let target = clamp(base + SIMD2(-wrapYaw / reach * amp, pitch / reach * amp))
        let k: Float = reduceMotion ? 0.08 : 0.25
        let next = previous.map { $0 + (target - $0) * k } ?? target
        previous = next
        return clamp(next)
    }
}

/// Small two-way switch: Drag or Motion. Sits top right, away from the title and controls.
struct LookModeToggle: View {
    var look: LookAroundController

    var body: some View {
        HStack(spacing: 0) {
            segment(.drag, "hand.draw", "Look by dragging")
            segment(.motion, "gyroscope", "Look by moving your iPhone")
        }
        .padding(2)
        .background(Color.black.opacity(0.72), in: Capsule())
        .overlay(Capsule().stroke(HubTheme.mark.opacity(0.55), lineWidth: 0.6))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Look around")
        .accessibilityIdentifier("lookaround.toggle.\(look.world.rawValue)")
    }

    private func segment(_ m: LookMode, _ icon: String, _ label: String) -> some View {
        let on = look.mode == m
        return Button {
            HubHaptics.select()
            look.setMode(m)
        } label: {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(on ? Color.white : Color.white.opacity(0.5))
                .frame(width: 40, height: 30)
                .background { if on { Capsule().fill(HubTheme.mark.opacity(0.85)) } }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityHint(m == .motion && LookAroundController.reduceMotion ? "Reduce Motion is on, so moving the iPhone only shifts the picture slightly. Dragging still works." : "Only the picture moves.")
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("lookaround.\(m.rawValue)")
    }
}

/// Drag to look (simultaneous, so buttons and the sky's own tap still work) and tap a pin to find it.
/// RR sits in a vertical ScrollView. Once a touch on the artwork travels 8 pt in Drag mode it becomes a
/// look-around drag: the enclosing scroll view is locked for that drag (and put back where the touch began),
/// then unlocked when the finger lifts. Touches outside the artwork, and every touch in Motion mode, scroll
/// the page normally. Bloodbook has no scroll view, so the lock is a no-op there.
struct HerLookGestures: ViewModifier {
    var explore: HerExplore
    var enabled: Bool = true
    @State private var size: CGSize = .zero
    @State private var scroll = HerScrollLock()

    /// Finger travel before a touch on the artwork counts as a look-around drag (matches the old minimumDistance).
    static let lockDistance: CGFloat = 8

    /// Pure decision, unit-checked by Tools/LookAroundEval: lock the page scroll for this touch?
    static func shouldLock(enabled: Bool, dragEnabled: Bool, translation: CGSize) -> Bool {
        enabled && dragEnabled && hypot(translation.width, translation.height) >= lockDistance
    }

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
            .background(HerScrollLockAnchor(lock: scroll).allowsHitTesting(false).accessibilityHidden(true))
            .simultaneousGesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .local)
                    .onChanged { v in
                        guard enabled else { return }
                        scroll.touchBegan()
                        guard scroll.isLocked || Self.shouldLock(enabled: enabled, dragEnabled: explore.look.dragEnabled, translation: v.translation) else { return }
                        scroll.lock()
                        explore.look.dragChanged(translation: v.translation, in: size)
                    }
                    .onEnded { _ in
                        let wasDragging = scroll.isLocked
                        scroll.touchEnded()
                        if enabled, wasDragging { explore.look.dragEnded() }
                    },
                including: enabled ? .all : .subviews
            )
            .simultaneousGesture(
                SpatialTapGesture(coordinateSpace: .local).onEnded { v in
                    guard enabled, size.width > 0, size.height > 0 else { return }
                    explore.tap(at: SIMD2(Float(v.location.x / size.width), Float(v.location.y / size.height)), aspect: Float(size.width / size.height))
                },
                including: enabled ? .all : .subviews
            )
            .onDisappear { scroll.touchEnded() }
    }
}

/// Holds the scroll view that encloses the artwork (if any) and locks it during a look-around drag.
@MainActor
final class HerScrollLock {
    weak var anchor: UIView?
    private weak var locked: UIScrollView?
    private var wasEnabled = true
    private var startOffset: CGPoint?
    private var inTouch = false
    var isLocked: Bool { locked != nil }

    private var scrollView: UIScrollView? {
        var v = anchor?.superview
        while let cur = v {
            if let sv = cur as? UIScrollView { return sv }
            v = cur.superview
        }
        return nil
    }

    func touchBegan() {
        guard !inTouch else { return }
        inTouch = true
        startOffset = scrollView?.contentOffset
    }

    func lock() {
        guard locked == nil, let sv = scrollView else { return }
        locked = sv
        wasEnabled = sv.isScrollEnabled
        // Turning scrolling off cancels the scroll view's own pan; snap back any few points it moved first.
        sv.isScrollEnabled = false
        if let o = startOffset { sv.setContentOffset(o, animated: false) }
    }

    func touchEnded() {
        inTouch = false
        startOffset = nil
        if let sv = locked { sv.isScrollEnabled = wasEnabled }
        locked = nil
    }
}

/// Zero-size UIKit view behind the artwork, used only to find the enclosing UIScrollView.
private struct HerScrollLockAnchor: UIViewRepresentable {
    let lock: HerScrollLock
    func makeUIView(context: Context) -> UIView {
        let v = UIView(frame: .zero)
        v.isUserInteractionEnabled = false
        v.backgroundColor = .clear
        lock.anchor = v
        return v
    }
    func updateUIView(_ uiView: UIView, context: Context) { lock.anchor = uiView }
}
