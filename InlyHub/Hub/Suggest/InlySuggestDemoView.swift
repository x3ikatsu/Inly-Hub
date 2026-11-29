// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// DEBUG screenshot and film hook. `-InlyDemoSuggest` plays the reference sequence.
// Nothing here is a real upload, a real backup, or a network call.

#if DEBUG && !INLY_ADMIN
import CoreGraphics
import Foundation
import Observation
import SwiftUI

enum InlySuggestDemoLaunch {
    enum Mode: Equatable {
        case off
        /// Film: message, banner, card, OK. The finished banner leaves after 2.5 s.
        case play
        /// Same film. The banner leaves 2.5 s after Done, before OK starts the next one.
        case dismiss
        /// Settled frame for a still: message, completed banner, card. No auto OK, and no auto-dismiss.
        case hold
    }

    static var mode: Mode {
        let args = ProcessInfo.processInfo.arguments
        if let index = args.firstIndex(of: "-InlyDemoSuggest") {
            let next = index + 1 < args.count ? args[index + 1] : ""
            return mode(named: next) ?? .play
        }
        if let stored = UserDefaults.standard.string(forKey: "InlyDemoSuggest") {
            return mode(named: stored) ?? .play
        }
        return UserDefaults.standard.bool(forKey: "InlyDemoSuggest") ? .play : .off
    }

    private static func mode(named raw: String) -> Mode? {
        switch raw.lowercased() {
        case "dismiss", "2.5", "2.5s": return .dismiss
        case "hold", "still", "shot": return .hold
        case "play", "yes", "1", "": return .play
        default: return raw.hasPrefix("-") ? .play : nil
        }
    }
}

enum InlySuggestDemoTiming {
    static let messageDelay: Duration = .milliseconds(400)
    static let bannerDelay: Duration = .milliseconds(550)
    static let progressSteps: Int = 28
    static let progressStep: Duration = .milliseconds(60)
    static let cardDelay: Duration = .milliseconds(480)
    static let beforeOK: Duration = .milliseconds(1700)
    /// Long enough that the 2.5s dismiss is on screen before OK starts the next banner.
    static let beforeOKAfterDismissDemo: Duration = .milliseconds(3200)
    static let workBeat: Duration = .milliseconds(420)
    /// Room left under the message so the card has to scroll the transcript up.
    static let transcriptReserve: CGFloat = 168
    static let messageCorner: CGFloat = 20
}

enum InlySuggestDemoCopy {
    static let message = "Here are the photos from today."
    static let uploadTitle = "Uploading"
    static let uploadSubtitle = ""
    static let uploadDone = ""
}

@MainActor
@Observable
final class InlySuggestDemoModel {
    let center: ActivityCenter
    let coordinator: NextStepCoordinator
    var showMessage = false
    var finished = false
    var draft = ""

    init(mode: InlySuggestDemoLaunch.Mode) {
        let center = ActivityCenter()
        if mode == .hold {
            center.autoDismissAfter = nil
        }
        self.center = center
        coordinator = NextStepCoordinator(engine: LocalSuggestionEngine(clock: Self.paced), center: center)
        if mode == .hold {
            settle()
        }
    }

    /// The action behind OK. Local progress only.
    static func paced(_ progress: any NextStepProgress) async {
        try? await Task.sleep(for: InlySuggestDemoTiming.workBeat)
        progress.report(0.4, subtitle: "Saving the conversation…")
        try? await Task.sleep(for: InlySuggestDemoTiming.workBeat)
        progress.report(0.78, subtitle: "Almost done…")
        try? await Task.sleep(for: InlySuggestDemoTiming.workBeat)
    }

    func settle() {
        showMessage = true
        let id = center.present(title: InlySuggestDemoCopy.uploadTitle, subtitle: InlySuggestDemoCopy.uploadDone)
        center.complete(id, subtitle: InlySuggestDemoCopy.uploadDone)
        coordinator.consider(.chatEnded(id: "demo"))
        finished = true
    }

    func play(_ mode: InlySuggestDemoLaunch.Mode) async {
        if mode == .hold { return }
        try? await Task.sleep(for: InlySuggestDemoTiming.messageDelay)
        if Task.isCancelled { return }
        showMessage = true
        try? await Task.sleep(for: InlySuggestDemoTiming.bannerDelay)
        if Task.isCancelled { return }
        // Debug demo only. The public Hub has no upload, so this is not wired to a live trigger.
        let id = center.present(title: InlySuggestDemoCopy.uploadTitle, subtitle: InlySuggestDemoCopy.uploadSubtitle)
        let steps = InlySuggestDemoTiming.progressSteps
        for step in 1...steps {
            try? await Task.sleep(for: InlySuggestDemoTiming.progressStep)
            if Task.isCancelled { return }
            center.report(id, progress: Double(step) / Double(steps))
        }
        center.complete(id, subtitle: InlySuggestDemoCopy.uploadDone)
        try? await Task.sleep(for: InlySuggestDemoTiming.cardDelay)
        if Task.isCancelled { return }
        coordinator.consider(.chatEnded(id: "demo"))
        let pause = center.autoDismissAfter == nil ? InlySuggestDemoTiming.beforeOK : InlySuggestDemoTiming.beforeOKAfterDismissDemo
        try? await Task.sleep(for: pause)
        if Task.isCancelled { return }
        await coordinator.accept()
        finished = true
    }
}

struct InlySuggestDemoView: View {
    @State private var mode: InlySuggestDemoLaunch.Mode
    @State private var model: InlySuggestDemoModel
    @State private var runID = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(mode: InlySuggestDemoLaunch.Mode = .play) {
        _mode = State(initialValue: mode)
        _model = State(initialValue: InlySuggestDemoModel(mode: mode))
    }

    var body: some View {
        ZStack {
            HubTheme.bg.ignoresSafeArea()
            transcript
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            composer
        }
        .inlyActivityBanners()
        .environment(\.activityCenter, model.center)
        .preferredColorScheme(.dark)
        .task(id: runID) {
            await model.play(mode)
        }
    }

    private var transcript: some View {
        GeometryReader { geo in
            transcriptList(minLead: max(120, geo.size.height - InlySuggestDemoTiming.transcriptReserve))
        }
    }

    private func transcriptList(minLead: CGFloat) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Color.clear.frame(height: minLead)
                    if model.showMessage {
                        message
                            .id("message")
                            .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                    }
                    if let offer = model.coordinator.offer {
                        InlySuggestionCard(
                            title: offer.title,
                            reason: offer.reason,
                            onAccept: { Task { await model.coordinator.accept() } },
                            onDismiss: { model.coordinator.dismiss() }
                        )
                        .id("suggestion")
                        .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                    }
                    if model.finished, mode != .hold {
                        replayRow
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .animation(InlySuggestionCardMetrics.motion(reduceMotion), value: model.showMessage)
                .animation(InlySuggestionCardMetrics.motion(reduceMotion), value: model.coordinator.offer?.id)
            }
            .defaultScrollAnchor(.bottom)
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: model.showMessage) { _, shown in
                guard shown else { return }
                scroll(proxy, to: "message")
            }
            .onChange(of: model.coordinator.offer?.id) { _, id in
                guard id != nil else { return }
                scroll(proxy, to: "suggestion")
            }
            .onAppear {
                if mode == .hold {
                    proxy.scrollTo("suggestion", anchor: .bottom)
                }
            }
        }
    }

    /// Reduce Motion jumps. Otherwise the transcript springs up so the new row clears the composer.
    private func scroll(_ proxy: ScrollViewProxy, to id: String) {
        if reduceMotion {
            proxy.scrollTo(id, anchor: .bottom)
        } else {
            withAnimation(InlySuggestionCardMetrics.motion(false, scrolling: true)) {
                proxy.scrollTo(id, anchor: .bottom)
            }
        }
    }

    /// Same bubble the chat uses for the person's own message.
    private var message: some View {
        Text(InlySuggestDemoCopy.message)
            .font(.inly(17))
            .foregroundStyle(.white)
            .multilineTextAlignment(.trailing)
            .padding(.vertical, 12)
            .padding(.horizontal, 16)
            .background(
                HubTheme.caret,
                in: RoundedRectangle(cornerRadius: InlySuggestDemoTiming.messageCorner, style: .continuous)
            )
            .frame(maxWidth: CompanionChatStyle.bubbleMaxWidth, alignment: .trailing)
            .frame(maxWidth: .infinity, alignment: .trailing)
            .accessibilityLabel("You said, \(InlySuggestDemoCopy.message)")
    }

    private var composer: some View {
        VStack(spacing: 0) {
            TextField("Message Inly SI", text: Bindable(model).draft)
                .font(.inly(17))
                .foregroundStyle(HubTheme.fg)
                .tint(HubTheme.control)
                .padding(.horizontal, 16)
                .frame(minHeight: 48)
                .background {
                    Capsule(style: .continuous)
                        .fill(Color.white.opacity(0.08))
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 10)
        }
        .background(HubTheme.bg)
    }

    private var replayRow: some View {
        HStack(spacing: 16) {
            Button("Play again") { replay(.play) }
            Button("2.5s dismiss") { replay(.dismiss) }
        }
        .font(.inly(13, weight: .semibold))
        .foregroundStyle(HubTheme.dim)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 8)
        .accessibilityIdentifier("suggestDemo.replay")
    }

    private func replay(_ next: InlySuggestDemoLaunch.Mode) {
        mode = next
        model = InlySuggestDemoModel(mode: next)
        runID += 1
    }
}

#Preview("Uploading") {
    InlySuggestDemoPoster(kind: .uploading)
        .preferredColorScheme(.dark)
}

#Preview("Done") {
    InlySuggestDemoPoster(kind: .done)
        .preferredColorScheme(.dark)
}

#Preview("Card under the message") {
    InlySuggestDemoPoster(kind: .card)
        .preferredColorScheme(.dark)
}

#Preview("Demo") {
    InlySuggestDemoView(mode: .hold)
}

private struct InlySuggestDemoPoster: View {
    enum Kind { case uploading, done, card }

    var kind: Kind
    @State private var center = ActivityCenter()
    private let uploadingID = UUID(uuidString: "00000000-0000-0000-0000-0000000000A1")!
    private let doneID = UUID(uuidString: "00000000-0000-0000-0000-0000000000A2")!

    var body: some View {
        ZStack(alignment: .top) {
            HubTheme.bg.ignoresSafeArea()
            VStack(alignment: .leading, spacing: 12) {
                Spacer(minLength: 0)
                Text(InlySuggestDemoCopy.message)
                    .font(.inly(17))
                    .foregroundStyle(.white)
                    .padding(.vertical, 12)
                    .padding(.horizontal, 16)
                    .background(
                        HubTheme.caret,
                        in: RoundedRectangle(cornerRadius: InlySuggestDemoTiming.messageCorner, style: .continuous)
                    )
                    .frame(maxWidth: .infinity, alignment: .trailing)
                if kind == .card {
                    InlySuggestionCard(
                        title: "Save this chat to a house?",
                        reason: "The conversation just ended on this iPhone.",
                        onAccept: {},
                        onDismiss: {}
                    )
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 28)
            InlyActivityBanner(item: sample) {}
                .padding(.horizontal, InlyActivityBannerMetrics.sidePadding)
                .padding(.top, 12)
        }
        .environment(\.activityCenter, center)
    }

    private var sample: ActivityBannerState {
        switch kind {
        case .uploading:
            ActivityBannerState(
                id: uploadingID,
                title: InlySuggestDemoCopy.uploadTitle,
                subtitle: InlySuggestDemoCopy.uploadSubtitle,
                phase: .progress,
                progress: 0.42,
                updatedAt: .now
            )
        case .done, .card:
            ActivityBannerState(
                id: doneID,
                title: InlySuggestDemoCopy.uploadTitle,
                subtitle: InlySuggestDemoCopy.uploadDone,
                phase: .done,
                progress: 1,
                updatedAt: .now
            )
        }
    }
}
#endif
