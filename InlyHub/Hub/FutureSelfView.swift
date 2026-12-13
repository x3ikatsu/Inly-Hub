// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).

import SwiftData
import SwiftUI

/// Write who you're becoming and one small step for tomorrow.
/// settings-native (Ry t884u, 19 Nov 2026): app style. Pushed from Settings it uses the native back button and
/// title; as a sheet it gets the same Photos-style top row (round glass close, centred title). Native grouped
/// fields, Apple's grouped grays, and a Save that looks enabled and is disabled only when both fields are empty.
struct FutureSelfView: View {
    var embedded: Bool = false
    var onClose: () -> Void
    var onWindDown: () -> Void
    @Environment(\.modelContext) private var context
    @State private var becoming = ""
    @State private var step = ""
    @State private var saved = false
    @State private var latest: JournalEntry?

    private var empty: Bool {
        becoming.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && step.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    #if !INLY_ADMIN
    @State private var reminderOn = FutureSelfReminder.isEnabled
    @FocusState private var focused: Int?
    #endif

    @ViewBuilder
    private var page: some View {
        #if INLY_ADMIN
        form
        #else
        calmForm
        #endif
    }

    var body: some View {
        if embedded {
            page
        } else {
            NavigationStack {
                page
                    .toolbar {
                        ToolbarItem(placement: .topBarLeading) {
                            Button(action: onClose) {
                                Label("Close", systemImage: "xmark").labelStyle(.iconOnly)
                            }
                            .accessibilityLabel("Close")
                        }
                    }
            }
            .preferredColorScheme(.dark)
        }
    }

    private var form: some View {
        Form {
            Section("Who you're becoming") {
                TextField("A sentence about who you're becoming", text: $becoming, axis: .vertical)
                        #if !INLY_ADMIN
                        .inlySensitiveInput()
                        #endif
                    .lineLimit(3...6)
                    .accessibilityIdentifier("futureSelf.becoming")
            }
            .listRowBackground(InlySettingsView.card)
            Section("One small step for tomorrow") {
                TextField("One small step for tomorrow", text: $step, axis: .vertical)
                        #if !INLY_ADMIN
                        .inlySensitiveInput()
                        #endif
                    .lineLimit(2...4)
                    .accessibilityIdentifier("futureSelf.step")
            }
            .listRowBackground(InlySettingsView.card)
            Section {
                Button(action: save) {
                    Text(saved ? "Saved on this iPhone" : "Save")
                        .font(.inly(17, weight: .semibold, relativeTo: .body))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(InlyCrimson.brand.opacity(empty ? 0.35 : 1), in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(empty)
                .accessibilityIdentifier("futureSelf.save")
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }
            Section {
                SettingsNavRow(title: String(localized: "Wind down with this"), symbol: "moon.stars.fill",
                               tint: Color(red: 0.17, green: 0.18, blue: 0.24), action: onWindDown)
                    .accessibilityHint("Starts a wind-down session with this Future Self")
            } footer: {
                Text("The bedtime reminder is off unless you turn it on in Settings. Nothing leaves this iPhone.")
            }
            .listRowBackground(InlySettingsView.card)
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .background(InlySettingsView.page)
        .tint(InlyCrimson.brand)
        .navigationTitle("Future Self")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: becoming) { _, _ in saved = false }
        .onChange(of: step) { _, _ in saved = false }
        .onAppear {
            latest = FutureSelfStore.latest(in: context)
            if becoming.isEmpty { becoming = latest?.text ?? "" }
            if step.isEmpty { step = latest?.step ?? "" }
        }
    }

    private func save() {
        _ = FutureSelfStore.save(becoming: becoming, step: step, in: context)
        saved = true
        #if INLY_ADMIN
        HubHaptics.select()
        #else
        HubHaptics.success()
        #endif
    }

    #if !INLY_ADMIN
    // MARK: 271074 calm Future Self (mockup 07)
    // The logo's light is the progress: dim when empty, warm with "who you're becoming", full with the step.
    private var glow: CGFloat {
        let b = !becoming.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let s = !step.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return b && s ? 1 : (b || s ? 0.6 : 0.2)
    }

    private var calmForm: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                CalmLogoHalo(size: 64, glow: glow)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 22)
                    .animation(.easeInOut(duration: 0.8), value: glow)
                    .accessibilityElement()
                    .accessibilityLabel("Progress")
                    .accessibilityValue(glow >= 1 ? "Both written" : (glow > 0.5 ? "One of two written" : "Not started"))
                calmField(symbol: "sunrise", prompt: String(localized: "Who you're becoming"), text: $becoming, lines: 1...5, tag: 0, id: "futureSelf.becoming")
                calmField(symbol: "figure.walk", prompt: String(localized: "Tomorrow's one step"), text: $step, lines: 1...3, tag: 1, id: "futureSelf.step")
                HStack(spacing: 12) {
                    Button(action: save) {
                        Text(saved ? "Saved on this iPhone" : "Save")
                            .font(.inly(17, weight: .semibold, relativeTo: .body))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 13)
                            .background(InlyCrimson.brand.opacity(empty ? 0.35 : 1), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(empty)
                    .accessibilityIdentifier("futureSelf.save")
                    Button(action: onWindDown) {
                        Image(systemName: "moon.stars")
                            .font(.inly(19, weight: .regular))
                            .foregroundStyle(HubTheme.fg)
                            .frame(width: 50, height: 50)
                            .overlay(Circle().stroke(HubTheme.fg.opacity(0.25), lineWidth: 1))
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Wind down with this")
                    .accessibilityHint("Starts a wind-down session with this Future Self")
                    .accessibilityIdentifier("futureSelf.windDown")
                }
                Label(reminderOn ? "Reminder on. Stays on this iPhone." : "Reminder off. Stays on this iPhone.",
                      systemImage: reminderOn ? "moon" : "moon.zzz")
                    .font(.inly(13))
                    .foregroundStyle(HubTheme.muted)
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel(reminderOn ? "The bedtime reminder is on. Nothing leaves this iPhone."
                                        : "The bedtime reminder is off unless you turn it on in Settings. Nothing leaves this iPhone.")
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 28)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Color.black)
        .tint(InlyCrimson.brand)
        .navigationTitle("Future Self")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: becoming) { _, _ in saved = false }
        .onChange(of: step) { _, _ in saved = false }
        .onAppear {
            latest = FutureSelfStore.latest(in: context)
            if becoming.isEmpty { becoming = latest?.text ?? "" }
            if step.isEmpty { step = latest?.step ?? "" }
            reminderOn = FutureSelfReminder.isEnabled
        }
    }

    private func calmField(symbol: String, prompt: String, text: Binding<String>, lines: ClosedRange<Int>, tag: Int, id: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            CalmHaloIcon(symbol: symbol, size: 30)
                .alignmentGuide(.firstTextBaseline) { d in d[VerticalAlignment.center] + 6 }
            VStack(spacing: 8) {
                TextField(prompt, text: text, axis: .vertical)
                    .inlySensitiveInput()
                    .font(.inly(17))
                    .foregroundStyle(HubTheme.fg)
                    .lineLimit(lines)
                    .focused($focused, equals: tag)
                    .accessibilityIdentifier(id)
                Rectangle()
                    .fill(focused == tag ? InlyCrimson.brand : HubTheme.fg.opacity(0.22))
                    .frame(height: 1)
            }
        }
    }
    #endif
}

/// Evening playback: the latest Future Self, slow breathing, crimson on black. Starts a Wind down Live Activity.
struct WindDownView: View {
    var onClose: () -> Void
    @Environment(\.modelContext) private var context
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var session = CalmSession.shared
    @State private var entry: JournalEntry?

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: 28) {
                BreathingLogoIndicator(session: session, reduceMotion: reduceMotion)
                    .frame(width: 200, height: 200)
                if let becoming = entry?.text, !becoming.isEmpty {
                    Text(becoming)
                        .font(.inly(20, weight: .semibold))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let step = entry?.step, !step.isEmpty {
                    Text("Tomorrow: \(step)")
                        .font(.inly(16, weight: .regular))
                        .foregroundStyle(.white.opacity(0.75))
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text(session.phase.label)
                    .font(.inly(15, weight: .medium))
                    .tracking(1.4)
                    .textCase(.uppercase)
                    .foregroundStyle(HubTheme.muted)
                Text(timerInterval: session.sessionRange, countsDown: true)
                    .monospacedDigit()
                    .font(.inly(15, weight: .medium))
                    .foregroundStyle(.white.opacity(0.7))
                Button {
                    session.end()
                    onClose()
                } label: {
                    Text("End")
                        .font(.inly(16, weight: .medium))
                        .foregroundStyle(HubTheme.fg)
                        .padding(.horizontal, 26)
                        .padding(.vertical, 10)
                        .hubGlass(.regular, in: Capsule())
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 32)
        }
        .onAppear {
            entry = FutureSelfStore.latest(in: context)
            if !session.isActive || session.kind != .windDown {
                session.start(kind: .windDown)
            }
        }
        .onChange(of: session.phase) { _, _ in
            HubHaptics.select()
        }
        .onChange(of: session.isActive) { _, active in
            if !active { onClose() }
        }
        .preferredColorScheme(.dark)
    }
}
