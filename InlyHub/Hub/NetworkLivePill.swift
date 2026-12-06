// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Live connection pill: a small, Apple-like banner that appears when something leaves this iPhone.
// Thin Inly-red loading bar (follows adaptive red, no neon glow). Tap opens What left your phone.

import SwiftUI
#if INLY_ADMIN
import InlySICore
#endif

struct NetworkLivePillHost: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    #if INLY_ADMIN
    @State private var inflight: [NetworkLedgerEntry] = []
    @State private var ending: NetworkLedgerEntry?
    @State private var endFraction: Double = 0
    @State private var visible = false
    @State private var hideTask: Task<Void, Never>?
    #endif

    func body(content: Content) -> some View {
        content
            #if INLY_ADMIN
            .overlay(alignment: .top) { pill }
            .onAppear {
                InlyNetworkDemo.installIfNeeded()
                refresh()
            }
            .onReceive(NotificationCenter.default.publisher(for: NetworkLedger.didChange)) { _ in refresh() }
            .onReceive(NotificationCenter.default.publisher(for: .inlyNetworkAlertsChanged)) { _ in refresh() }
            #endif
    }

    #if INLY_ADMIN
    @ViewBuilder
    private var pill: some View {
        if InlyNetworkAlertPrefs.isEnabled, visible, let entry = displayEntry {
            NetworkLivePillView(
                entry: entry,
                count: inflight.count + (ending != nil && inflight.isEmpty ? 1 : 0),
                reduceMotion: reduceMotion,
                ending: ending?.id == entry.id,
                endFraction: endFraction
            )
            // Sit just under the header row so the banner never covers the logo on Home or at the top of a chat.
            .padding(.top, InlyHeaderLayout.rowTop + InlyHeaderLayout.markHeight + 6)
            .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
            .accessibilityIdentifier("network-live-pill")
            .onTapGesture {
                NotificationCenter.default.post(name: .inlyOpenNetworkLedger, object: nil)
            }
        }
    }

    private var displayEntry: NetworkLedgerEntry? { inflight.first ?? ending }

    private func refresh() {
        let live = InlySICoreRuntime.shared.network.inFlight()
        let previous = inflight
        inflight = live
        if !InlyNetworkAlertPrefs.isEnabled {
            hideTask?.cancel()
            visible = false
            ending = nil
            return
        }
        if live.isEmpty, let last = previous.first {
            ending = last
            endFraction = last.progress ?? (reduceMotion ? 1 : 0)
            visible = true
            hideTask?.cancel()
            if reduceMotion {
                endFraction = 1
                visible = false
                ending = nil
            } else {
                withAnimation(.easeOut(duration: 0.35)) { endFraction = 1 }
                hideTask = Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 380_000_000)
                    withAnimation(.easeOut(duration: 0.4)) { visible = false }
                    try? await Task.sleep(nanoseconds: 420_000_000)
                    ending = nil
                }
            }
        } else if !live.isEmpty {
            hideTask?.cancel()
            ending = nil
            endFraction = 0
            if reduceMotion {
                visible = true
            } else {
                withAnimation(.easeInOut(duration: 0.28)) { visible = true }
            }
        }
    }
    #endif
}

#if INLY_ADMIN
struct NetworkLivePillView: View {
    let entry: NetworkLedgerEntry
    var count: Int = 1
    var reduceMotion: Bool
    var ending: Bool
    var endFraction: Double

    @State private var phase: Double = 0

    private var barStyle: NetworkLiveBarStyle {
        NetworkLiveBar.style(progress: entry.progress, reduceMotion: reduceMotion, ending: ending, endFraction: endFraction)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "arrow.up.right")
                    .font(.inlyText(11, weight: .semibold, admin: .system(size: 11, weight: .semibold)))
                    .foregroundStyle(HubTheme.mark)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(entry.purpose)
                        .font(.inly(13, weight: .semibold))
                        .foregroundStyle(HubTheme.fg)
                        .lineLimit(1)
                    if count > 1 {
                        Text("\(count) connections")
                            .font(.inly(11))
                            .foregroundStyle(HubTheme.muted)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
            }
            .padding(.horizontal, 14)
            .padding(.top, 9)
            .padding(.bottom, 8)

            NetworkLiveBarView(style: barStyle, phase: phase, color: HubTheme.mark)
                .frame(height: 2)
                .accessibilityIdentifier("network-live-bar")
                .accessibilityLabel(barVoiceOver)
        }
        .frame(maxWidth: 280)
        .background(
            Capsule(style: .continuous)
                .fill(HubTheme.bg.opacity(0.92))
        )
        .overlay(
            Capsule(style: .continuous)
                .strokeBorder(Color.white.opacity(0.12), lineWidth: 0.5)
        )
        .shadow(color: Color.black.opacity(0.35), radius: 12, y: 4)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel("\(entry.purpose). Opens what left your phone.")
        .accessibilityHint("Shows every connection this app has made.")
        .onAppear { runShimmer() }
        .onChange(of: barStyle) { _, _ in runShimmer() }
    }

    private var barVoiceOver: String {
        switch barStyle {
        case .determinate(let p): return "Progress \(Int((p * 100).rounded())) percent"
        case .easingOut: return "Finishing"
        case .staticIndeterminate: return "In progress"
        case .indeterminate: return "In progress"
        }
    }

    private func runShimmer() {
        guard case .indeterminate = barStyle, !reduceMotion else { return }
        phase = 0
        withAnimation(.linear(duration: 1.15).repeatForever(autoreverses: false)) {
            phase = 1
        }
    }
}

/// Thin red bar. Determinate when bytes are known; a soft shimmer otherwise; still under Reduce Motion.
/// Uses HubTheme.mark so it follows brighter reds in the dark. No bloom, no neon.
struct NetworkLiveBarView: View {
    let style: NetworkLiveBarStyle
    var phase: Double
    var color: Color

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let barW = max(4, w * NetworkLiveBar.width(style: style))
            let track = color.opacity(0.18)
            Capsule().fill(track)
            switch style {
            case .determinate, .easingOut, .staticIndeterminate:
                Capsule()
                    .fill(color)
                    .frame(width: barW)
                    .frame(maxWidth: .infinity, alignment: styleAlignment)
            case .indeterminate:
                Capsule()
                    .fill(color)
                    .frame(width: barW)
                    .offset(x: (w - barW) * NetworkLiveBar.shimmerOffset(style: style, phase: phase))
            }
        }
        .clipShape(Capsule())
        // No shadow, no glow. The color is the Inly crimson token only.
    }

    private var styleAlignment: Alignment {
        switch style {
        case .staticIndeterminate: return .center
        default: return .leading
        }
    }
}

/// Simulator / DEBUG hook: `-inlyNetworkDemo YES` starts a determinate and an indeterminate request so the
/// pill, the red bar, and the list can be screenshotted and tested without a real network call.
enum InlyNetworkDemo {
    /// Once per launch, in memory. (Before 18 Nov 2026 this wrote a new "seeded.<pid>" key to UserDefaults on
    /// every demo launch, and those keys piled up.)
    @MainActor private static var seeded = false

    @MainActor static func installIfNeeded() {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        #if targetEnvironment(simulator)
        // `-inlyNetworkLedgerReset YES`: start from an empty ledger (UI tests of the empty state). Simulator only.
        if UserDefaults.standard.bool(forKey: "inlyNetworkLedgerReset") { InlySICoreRuntime.shared.network.eraseAll() }
        #endif
        guard args.contains("-inlyNetworkDemo") else { return }
        if seeded { return }
        seeded = true
        let net = InlySICoreRuntime.shared.network
        let det = net.begin(NetworkLedgerBegin(
            host: "icloud.com", feature: .sync, capability: "icloud",
            purpose: "Syncing to iCloud", optedIn: true, expectedBytes: 80_000))
        net.progress(det.id, sent: 1_200, received: 24_000, expected: 80_000)
        let ind = net.begin(NetworkLedgerBegin(
            host: "weatherkit.apple.com", feature: .livePicture, capability: "weatherkit",
            purpose: "Checking the weather", optedIn: true))
        let finish = args.contains("-inlyNetworkDemoFinish")
        if finish {
            // 10 s, so the in-flight pill is on screen long enough to see and test before it eases out.
            // 1.2 s (run 20261117-231252) and 5 s (run 20261118-061422) both finished before a slow
            // simulator launch had handed the app to the test. Debug demo only.
            DispatchQueue.main.asyncAfter(deadline: .now() + 10.0) {
                _ = net.end(det.id, status: .succeeded, sent: 1_200, received: 78_800, expected: 80_000)
                _ = net.end(ind.id, status: .succeeded, received: 4_100)
            }
        }
        #endif
    }
}
#endif
