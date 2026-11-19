// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// pub-inlysi-live-picture: the quiet board. Opened from Inly SI's More menu ("Live picture").
// Black field, thin glowing red lines, brighter glow only for what changed.

#if !INLY_ADMIN
#error("InlyAdmin/ code is admin-only: it must be built by the InlyAdmin target with INLY_ADMIN defined.")
#endif

import Observation
import SwiftData
import SwiftUI

@MainActor
@Observable
final class LivePictureRouter {
    static let shared = LivePictureRouter()
    var shown = false
}

/// Presents the board over Inly SI. One modifier, so CompanionView only gets a one-line hook.
struct LivePictureHost: ViewModifier {
    @State private var router = LivePictureRouter.shared

    func body(content: Content) -> some View {
        content
            .fullScreenCover(isPresented: $router.shown) {
                LivePictureBoard { router.shown = false }
            }
            #if DEBUG
            .onAppear {
                if UserDefaults.standard.bool(forKey: "inlyLivePictureDemo") {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { router.shown = true }
                }
            }
            #endif
    }
}

struct LivePictureBoard: View {
    var onClose: () -> Void
    @Environment(\.modelContext) private var context
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var timeline: [LPSnapshot] = []
    @State private var index: Int?
    @State private var focus: LPFocus = LPFocus.saved
    @State private var loading = true
    @State private var modelLine: String?
    @State private var summarizing = false
    @State private var showSources = false
    @State private var showFocus = false
    @State private var goalDraft = ""
    @State private var weatherNote: String?
    @State private var confirmErase = false
    @State private var pulse = false

    private var current: LPSnapshot? {
        guard !timeline.isEmpty else { return nil }
        return timeline[min(index ?? timeline.count - 1, timeline.count - 1)]
    }
    private var isLive: Bool { index == nil || index == timeline.count - 1 }
    private var observations: [LPObservation] { LPEngine.observations(timeline, at: index, focus: focus) }
    private var anySource: Bool { LPSource.allCases.contains { LPPrefs.isOn($0) } }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    header
                    if current?.crisisSeen == true { crisisFirst }
                    focusRow
                    summaryBlock
                    if !anySource && !(current?.demo ?? false) { emptySources }
                    let obs = observations
                    let changed = obs.filter(\.changed)
                    let holding = obs.filter { !$0.changed }
                    if !changed.isEmpty {
                        sectionTitle("Changing now", hot: true)
                        ForEach(changed) { observationCard($0) }
                    }
                    if !holding.isEmpty {
                        sectionTitle("Like your usual", hot: false)
                        ForEach(holding) { observationCard($0) }
                    }
                    if let weatherNote {
                        Text(weatherNote).font(.inly(12)).foregroundStyle(HubTheme.muted)
                    }
                    footer
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 140)
            }
            .scrollIndicators(.hidden)
            .background(Color.black.ignoresSafeArea())
            .overlay(alignment: .top) { AdminCrossFieldLite().allowsHitTesting(false) }
            .safeAreaInset(edge: .bottom, spacing: 0) { scrubber }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { onClose() } label: { Image(systemName: "xmark").font(.system(size: 14, weight: .semibold)) }
                        .accessibilityLabel("Close live picture")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showSources = true } label: { Image(systemName: "slider.horizontal.3").font(.system(size: 14, weight: .semibold)) }
                        .accessibilityLabel("Sources")
                        .accessibilityIdentifier("livepicture.sources")
                }
            }
            .toolbarColorScheme(.dark, for: .navigationBar)
            .tint(HubTheme.fg)
            .sheet(isPresented: $showSources, onDismiss: { Task { await refresh() } }) {
                LPSourcesSheet(onErase: { confirmErase = true })
                    .presentationDetents([.large])
            }
            .sheet(isPresented: $showFocus) { focusSheet.presentationDetents([.medium]) }
            .confirmationDialog("Delete the live picture's history?", isPresented: $confirmErase, titleVisibility: .visible) {
                Button("Delete history", role: .destructive) { LPStore.erase(); timeline = []; index = nil }
                Button("Keep it", role: .cancel) {}
            } message: { Text("Only the board's own moments are deleted. Your chats, Health data and calendar are not touched.") }
        }
        .preferredColorScheme(.dark)
        .task { await refresh() }
    }

    // MARK: Pieces

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Live picture")
                .font(.inly(28, weight: .light, relativeTo: .largeTitle))
                .foregroundStyle(HubTheme.fg)
                .accessibilityAddTraits(.isHeader)
            Text("What's changing in you, from what you've allowed. On this iPhone only.")
                .font(.inly(14))
                .foregroundStyle(HubTheme.muted)
            GlowRule(hot: observations.contains(where: \.changed))
                .padding(.top, 6)
        }
    }

    private var crisisFirst: some View {
        VStack(alignment: .leading, spacing: 8) {
            CrisisResourceCard()
            Text("This comes first. Everything else on this board can wait.")
                .font(.inly(12)).foregroundStyle(HubTheme.muted)
        }
        .accessibilityIdentifier("livepicture.crisis")
    }

    private var focusRow: some View {
        Button { goalDraft = focus.goalText ?? ""; showFocus = true } label: {
            HStack(spacing: 8) {
                Image(systemName: "scope").font(.system(size: 12))
                Text(focus == .none ? "Set a focus" : "Watching: \(focus.label)")
                    .font(.inly(13, weight: .medium))
                Spacer()
                Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(HubTheme.dim)
            }
            .foregroundStyle(focus == .none ? HubTheme.muted : HubTheme.fg)
            .padding(.horizontal, 14)
            .frame(height: 44)
            .overlay(Capsule().stroke(HubTheme.mark.opacity(focus == .none ? 0.45 : 0.9), lineWidth: 0.6)
                .shadow(color: HubTheme.markHot.opacity(focus == .none ? 0.2 : 0.6), radius: 3))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("livepicture.focus")
    }

    private var summaryBlock: some View {
        VStack(alignment: .leading, spacing: 8) {
            if loading && timeline.isEmpty {
                Text("Putting the picture together…").font(.inly(17)).foregroundStyle(HubTheme.muted)
            } else {
                Text(modelLine ?? LPEngine.summary(observations, focus: focus))
                    .font(.inly(19, weight: .regular))
                    .foregroundStyle(HubTheme.fg)
                    .fixedSize(horizontal: false, vertical: true)
                    .contentTransition(.opacity)
                HStack(spacing: 12) {
                    SourceTag(info: SourceConfidence(
                        sources: [modelLine == nil ? InlySource(kind: .rules, detail: "Plain rules comparing today with your own recent days.")
                                                   : InlySource(kind: .model, detail: "The on-device model rephrased the observations below. The facts come from the rules.")],
                        confidence: nil, why: "The observations below carry their own sources and confidence."))
                    Spacer()
                    if CompanionModels.make().backend != .rules, observations.contains(where: \.changed), modelLine == nil {
                        Button(summarizing ? "Summarizing…" : "Say it simply") { Task { await summarize() } }
                            .font(.inly(12, weight: .medium))
                            .foregroundStyle(HubTheme.markHot)
                            .disabled(summarizing)
                    }
                }
            }
            if !isLive, let at = current?.at {
                Text("Looking back to \(at.formatted(date: .abbreviated, time: .shortened))")
                    .font(.inly(12, weight: .medium)).foregroundStyle(HubTheme.markHot)
            }
        }
    }

    private var emptySources: some View {
        Button { showSources = true } label: {
            VStack(alignment: .leading, spacing: 6) {
                Text("Choose what Inly may look at").font(.inly(15, weight: .medium)).foregroundStyle(HubTheme.fg)
                Text("Sleep and heart, calendar, places, weather, your chats. Each one is off until you turn it on, and iOS asks you first.")
                    .font(.inly(13)).foregroundStyle(HubTheme.muted).multilineTextAlignment(.leading)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(HubTheme.mark.opacity(0.6), lineWidth: 0.6))
        }
        .buttonStyle(.plain)
    }

    private func sectionTitle(_ t: String, hot: Bool) -> some View {
        Text(t)
            .font(.inly(11, weight: .semibold, relativeTo: .caption))
            .tracking(1.6)
            .textCase(.uppercase)
            .foregroundStyle(hot ? HubTheme.markHot : HubTheme.muted)
            .padding(.top, 6)
            .accessibilityAddTraits(.isHeader)
    }

    private func observationCard(_ o: LPObservation) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Rectangle()
                .fill(o.changed ? HubTheme.markHot : HubTheme.mark.opacity(0.55))
                .frame(width: o.changed ? 1.2 : 0.7)
                .shadow(color: HubTheme.markHot.opacity(o.changed ? (pulse ? 0.95 : 0.6) : 0.25), radius: o.changed ? 5 : 2)
            VStack(alignment: .leading, spacing: 6) {
                Text(o.title).font(.inly(16, weight: .medium)).foregroundStyle(HubTheme.fg)
                Text(o.detail).font(.inly(14)).foregroundStyle(HubTheme.muted).fixedSize(horizontal: false, vertical: true)
                SourceTag(info: o.source)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("livepicture.obs.\(o.id)")
        .onAppear {
            guard o.changed, !reduceMotion, !pulse else { return }
            withAnimation(.easeInOut(duration: 2.4).repeatForever(autoreverses: true)) { pulse = true }
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 6) {
            GlowRule()
            Text("Observations, not a diagnosis. If something about your health worries you, talk to a doctor. If you're in danger, call or text 988.")
                .font(.inly(12)).foregroundStyle(HubTheme.dim).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 12)
    }

    // MARK: Scrubber

    private var scrubber: some View {
        VStack(spacing: 8) {
            if timeline.count > 1 {
                LPScrubber(count: timeline.count, index: Binding(get: { index ?? timeline.count - 1 }, set: { v in
                    index = v >= timeline.count - 1 ? nil : v
                    modelLine = nil
                }), changedAt: timeline.indices.map { i in LPEngine.observations(timeline, at: i, focus: focus).contains(where: \.changed) })
                HStack {
                    Text(timeline.first.map { $0.at.formatted(.dateTime.month(.abbreviated).day()) } ?? "")
                    Spacer()
                    Text(isLive ? "Live" : (current?.at.formatted(date: .abbreviated, time: .shortened) ?? ""))
                        .foregroundStyle(isLive ? HubTheme.markHot : HubTheme.fg)
                }
                .font(.inly(11, weight: .medium))
                .foregroundStyle(HubTheme.muted)
            } else {
                Text("A timeline builds up as you come back. Each visit adds one moment.")
                    .font(.inly(12)).foregroundStyle(HubTheme.dim)
            }
        }
        .padding(.horizontal, 22)
        .padding(.top, 12)
        .padding(.bottom, 14)
        .background(LinearGradient(colors: [.clear, .black.opacity(0.92), .black], startPoint: .top, endPoint: .center).ignoresSafeArea())
    }

    // MARK: Focus

    private var focusSheet: some View {
        NavigationStack {
            List {
                Section {
                    focusOption(.none, "Everything", "Show every source you've turned on.")
                    focusOption(.sleep, "Sleep", "Last night's sleep and what usually goes with it.")
                    focusOption(.stress, "Tension signs", "Heart readings, how full your day is and the words in your chats. Signs, not a measure of stress.")
                }
                Section("A goal") {
                    TextField("A word for your goal, like \u{201C}run\u{201D}", text: $goalDraft)
                        .textInputAutocapitalization(.never)
                    Button("Watch this goal") {
                        let g = goalDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !g.isEmpty, RacismGuard.match(g) == nil else { return }
                        setFocus(.goal(String(g.prefix(40))))
                    }
                    .disabled(goalDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.black)
            .navigationTitle("Set a focus")
            .navigationBarTitleDisplayMode(.inline)
        }
        .preferredColorScheme(.dark)
    }

    private func focusOption(_ f: LPFocus, _ title: String, _ detail: String) -> some View {
        Button { setFocus(f) } label: {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).foregroundStyle(HubTheme.fg)
                    Text(detail).font(.inly(12)).foregroundStyle(HubTheme.muted)
                }
                Spacer()
                if focus == f { Image(systemName: "checkmark").foregroundStyle(HubTheme.markHot) }
            }
        }
    }

    private func setFocus(_ f: LPFocus) {
        focus = f
        LPFocus.saved = f
        modelLine = nil
        showFocus = false
        InlySICoreBridge.post(.livePictureFocus, ["focus": f.label])
        Task { await refresh() }
    }

    // MARK: Work

    private func refresh() async {
        loading = true
        defer { loading = false }
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "inlyLivePictureDemo") {
            timeline = LPStore.demoTimeline()
            if case .goal = focus {} else if let f = UserDefaults.standard.string(forKey: "inlyLivePictureFocus") {
                focus = f == "sleep" ? .sleep : f == "stress" ? .stress : f == "goal" ? .goal("run") : .none
            }
            if UserDefaults.standard.bool(forKey: "inlyLivePictureCrisis") { timeline[timeline.count - 1].crisisSeen = true }
            if let i = UserDefaults.standard.string(forKey: "inlyLivePictureScrub").flatMap(Int.init) { index = max(0, timeline.count - 1 - i) }
            return
        }
        #endif
        let snap = await LPCollector.snapshot(in: context, focusGoal: focus.goalText)
        if LPPrefs.isOn(.weather), case .unavailable(let why) = await InlyWeather.current() { weatherNote = why } else { weatherNote = nil }
        timeline = LPStore.append(snap)
        index = nil
        InlySICoreBridge.post(.livePictureSnapshot, ["changed": observations.filter(\.changed).map(\.area.rawValue).joined(separator: ","), "focus": focus.label])
    }

    private func summarize() async {
        summarizing = true
        defer { summarizing = false }
        let model = CompanionModels.make()
        guard model.backend != .rules else { return }
        let prompt = LPEngine.modelPrompt(observations, extra: InlySICoreBridge.contextProvider?() ?? [])
        var text = ""
        do {
            for try await chunk in model.reply(to: prompt, context: CompanionContext(summary: "", recent: [])) { text = chunk }
        } catch { return }
        if let clean = InlySIUnsureGate.screen(reply: text, message: prompt), clean.count < 400 {
            withAnimation(.easeOut(duration: 0.3)) { modelLine = clean }
        }
    }
}

/// Faint Inly cross behind the board header (same language as Admin, kept very low).
struct AdminCrossFieldLite: View {
    var body: some View { AdminCrossField(intense: 0.08).frame(height: 260).ignoresSafeArea() }
}

/// The timeline: a thin red line, one tick per moment, brighter ticks where something changed.
struct LPScrubber: View {
    var count: Int
    @Binding var index: Int
    var changedAt: [Bool]

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let step = count > 1 ? w / CGFloat(count - 1) : 0
            ZStack(alignment: .leading) {
                Rectangle().fill(HubTheme.mark.opacity(0.7)).frame(height: 0.6)
                    .shadow(color: HubTheme.markHot.opacity(0.5), radius: 3)
                ForEach(0..<count, id: \.self) { i in
                    let hot = i < changedAt.count && changedAt[i]
                    Rectangle()
                        .fill(hot ? HubTheme.markHot : HubTheme.mark.opacity(0.6))
                        .frame(width: hot ? 1.2 : 0.7, height: hot ? 12 : 7)
                        .shadow(color: HubTheme.markHot.opacity(hot ? 0.9 : 0), radius: 3)
                        .offset(x: CGFloat(i) * step - 0.5)
                }
                Circle()
                    .fill(HubTheme.markCore)
                    .frame(width: 9, height: 9)
                    .shadow(color: HubTheme.markHot, radius: 6)
                    .offset(x: CGFloat(index) * step - 4.5)
            }
            .frame(height: 28)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { g in
                guard step > 0 else { return }
                let i = Int((g.location.x / step).rounded())
                let v = max(0, min(count - 1, i))
                if v != index { index = v; UISelectionFeedbackGenerator().selectionChanged() }
            })
        }
        .frame(height: 28)
        .accessibilityElement()
        .accessibilityLabel("Timeline")
        .accessibilityValue(index >= count - 1 ? "Live" : "\(count - 1 - index) moments back")
        .accessibilityAdjustableAction { dir in
            switch dir {
            case .increment: index = min(count - 1, index + 1)
            case .decrement: index = max(0, index - 1)
            @unknown default: break
            }
        }
        .accessibilityIdentifier("livepicture.scrubber")
    }
}

/// Each source, its own switch. Turning one on shows Apple's prompt.
struct LPSourcesSheet: View {
    var onErase: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var on: [LPSource: Bool] = Dictionary(uniqueKeysWithValues: LPSource.allCases.map { ($0, LPPrefs.isOn($0)) })
    @State private var note: String?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(LPSource.allCases) { s in
                        Toggle(isOn: Binding(get: { on[s] ?? false }, set: { v in toggle(s, v) })) {
                            VStack(alignment: .leading, spacing: 3) {
                                Label(s.title, systemImage: s.symbol).foregroundStyle(HubTheme.fg)
                                Text(s.detail).font(.inly(12)).foregroundStyle(HubTheme.muted)
                                if s.usesNetwork { Text("Off by default. Uses the network.").font(.inly(11, weight: .medium)).foregroundStyle(HubTheme.markHot) }
                            }
                        }
                        .tint(HubTheme.mark)
                        .accessibilityIdentifier("livepicture.source.\(s.rawValue)")
                    }
                } footer: {
                    Text("Everything the board keeps stays on this iPhone and isn't backed up to iCloud. Turning a source off stops new readings right away.")
                }
                if let note { Section { Text(note).font(.inly(13)).foregroundStyle(HubTheme.muted) } }
                Section {
                    Button("Delete the board's history", role: .destructive) { dismiss(); onErase() }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.black)
            .navigationTitle("What Inly may look at")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .preferredColorScheme(.dark)
    }

    private func toggle(_ s: LPSource, _ v: Bool) {
        if !v { on[s] = false; LPPrefs.set(s, false); return }
        Task {
            let ok = await LPCollector.request(s)
            on[s] = ok
            LPPrefs.set(s, ok)
            if !ok {
                note = s == .health ? "Apple Health isn't available here, or access wasn't allowed. You can change it in Settings > Health > Data Access."
                    : "iOS didn't allow it. You can change it in Settings > Inly Admin."
            }
        }
    }
}
