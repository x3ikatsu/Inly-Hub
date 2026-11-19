// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).

import SwiftData
import SwiftUI

/// Write who you're becoming and one small step for tomorrow.
struct FutureSelfView: View {
    var onClose: () -> Void
    var onWindDown: () -> Void
    @Environment(\.modelContext) private var context
    @State private var becoming = ""
    @State private var step = ""
    @State private var saved = false
    @State private var latest: JournalEntry?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text("Who you're becoming")
                        .font(.inly(13, weight: .semibold))
                        .tracking(1.2)
                        .textCase(.uppercase)
                        .foregroundStyle(HubTheme.muted)
                    TextField("", text: $becoming, prompt: Text("A sentence about who you're becoming").foregroundStyle(HubTheme.muted), axis: .vertical)
                        .font(.inly(17))
                        .foregroundStyle(HubTheme.fg)
                        .tint(HubTheme.caret)
                        .lineLimit(3...6)
                        .padding(14)
                        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .stroke(Color.white.opacity(0.16), lineWidth: 1)
                        )
                        .shadow(color: HubTheme.caret.opacity(becoming.isEmpty ? 0 : 0.22), radius: 10)
                    Text("One small step for tomorrow")
                        .font(.inly(13, weight: .semibold))
                        .tracking(1.2)
                        .textCase(.uppercase)
                        .foregroundStyle(HubTheme.muted)
                    TextField("", text: $step, prompt: Text("One small step for tomorrow").foregroundStyle(HubTheme.muted), axis: .vertical)
                        .font(.inly(17))
                        .foregroundStyle(HubTheme.fg)
                        .tint(HubTheme.caret)
                        .lineLimit(2...4)
                        .padding(14)
                        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .stroke(Color.white.opacity(0.16), lineWidth: 1)
                        )
                        .shadow(color: HubTheme.caret.opacity(step.isEmpty ? 0 : 0.22), radius: 10)
                    Button {
                        save()
                    } label: {
                        Text(saved ? "Saved on this iPhone" : "Save")
                            .font(.inly(16, weight: .medium))
                            .foregroundStyle(HubTheme.fg)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(HubTheme.mark.opacity(saved ? 0.6 : 0.95), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(becoming.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && step.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .opacity((becoming.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && step.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) ? 0.4 : 1)
                    Button(action: onWindDown) {
                        HStack {
                            Text("Wind down with this")
                                .font(.inly(16, weight: .medium))
                                .foregroundStyle(HubTheme.fg)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.inly(13, weight: .semibold))
                                .foregroundStyle(HubTheme.muted)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 14)
                        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .stroke(Color.white.opacity(0.14), lineWidth: 1)
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Starts a wind-down session with this Future Self")
                    Text("The bedtime reminder is off unless you turn it on in Settings. Nothing leaves this iPhone.")
                        .font(.inly(13))
                        .foregroundStyle(HubTheme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 28)
                .padding(.top, 12)
                .padding(.bottom, 40)
            }
        }
        .background(HubTheme.bg.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .onAppear {
            latest = FutureSelfStore.latest(in: context)
            if becoming.isEmpty { becoming = latest?.text ?? "" }
            if step.isEmpty { step = latest?.step ?? "" }
        }
    }

    private var header: some View {
        ZStack {
            Text("Future Self")
                .font(.inly(13, weight: .semibold))
                .tracking(2)
                .textCase(.uppercase)
                .foregroundStyle(HubTheme.muted)
            HStack {
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.inly(16, weight: .medium))
                        .foregroundStyle(HubTheme.fg)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close")
                Spacer()
            }
        }
        .padding(.horizontal, 6)
        .padding(.top, 10)
        .padding(.bottom, 6)
    }

    private func save() {
        _ = FutureSelfStore.save(becoming: becoming, step: step, in: context)
        saved = true
        HubHaptics.select()
    }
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
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let step = entry?.step, !step.isEmpty {
                    Text("Tomorrow: \(step)")
                        .font(.system(size: 16, weight: .regular))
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
                    .font(.system(size: 15, weight: .medium))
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
