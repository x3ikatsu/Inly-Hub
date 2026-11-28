// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// "Three brains": every recent Inly SI answer with its draft, Brain A's and Brain B's votes and reasons, what went
// out, and how long each step took. Plus a test box to watch the three brains run. Admin look: black field,
// thin glowing red line.

#if !INLY_ADMIN
#error("InlyAdmin/ code is admin-only: it must be built by the InlyAdmin target with INLY_ADMIN defined.")
#endif

import SwiftUI
import InlySICore

struct ThreeBrainsView: View {
    var onClose: () -> Void
    @State private var store = ThreeBrainsStore.shared
    @State private var prompt = ""
    @State private var draft = ""
    @State private var didAutoRun = false
    @FocusState private var focused: Bool

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    header
                    flow
                    testBox
                    recent
                    footer
                }
                .padding(16)
                .padding(.bottom, 30)
            }
            // A new answer scrolls into view, so its votes are on screen right away.
            .onChange(of: store.runs.first?.id) { _, id in
                guard let id else { return }
                withAnimation(AdminTheme.ease) { proxy.scrollTo(id, anchor: .top) }
            }
        }
        .background(AdminTheme.bg.ignoresSafeArea())
        .background(AdminCrossField(intense: 0.1).ignoresSafeArea())
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .preferredColorScheme(.dark)
        .accessibilityIdentifier("admin.threeBrains")
        .onAppear(perform: autoRun)
    }

    // MARK: sections

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                label("THREE BRAINS")
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark").font(.system(size: 14, weight: .semibold)).foregroundStyle(AdminTheme.fg)
                        .frame(width: 32, height: 32).background(Circle().stroke(AdminTheme.line.opacity(0.7), lineWidth: 0.6))
                }
                .accessibilityLabel("Close")
            }
            Text("Inly SI drafts. Core's two brains check it. Both approve and it's sent. If either holds, you get \u{201C}I'm unsure\u{201D} instead.")
                .font(AdminTheme.text(17, weight: .semibold))
                .foregroundStyle(AdminTheme.fg)
                .fixedSize(horizontal: false, vertical: true)
            Text(AdminThreeBrains.engineNote)
                .font(AdminTheme.mono(11))
                .foregroundStyle(AdminTheme.muted)
                .fixedSize(horizontal: false, vertical: true)
            redRule
        }
    }

    private var flow: some View {
        HStack(alignment: .top, spacing: 8) {
            node("INLY SI", "the voice\ndrafts the answer")
            arrow
            VStack(spacing: 8) {
                node("BRAIN A", "helpful, true,\non your side")
                node("BRAIN B", "faith, racism,\nmedical, words")
            }
            arrow
            node("OUT", "both yes: sent\nany no: I'm unsure")
        }
        .accessibilityElement(children: .combine)
    }

    private var testBox: some View {
        VStack(alignment: .leading, spacing: 10) {
            label("TRY IT")
            field("Ask Inly SI something", text: $prompt, id: "threeBrains.prompt")
            field("Test a draft reply (optional)", text: $draft, id: "threeBrains.draft")
            HStack(spacing: 12) {
                Button {
                    run()
                } label: {
                    Text(store.running ? "Brains thinking\u{2026}" : "Run the three brains")
                        .font(AdminTheme.text(14, weight: .semibold))
                        .foregroundStyle(AdminTheme.fg)
                        .padding(.horizontal, 14).padding(.vertical, 9)
                        .background(Capsule().stroke(AdminTheme.lineHot, lineWidth: 0.8).shadow(color: AdminTheme.lineHot.opacity(0.6), radius: 4))
                }
                .buttonStyle(.plain)
                .disabled(store.running || prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityIdentifier("threeBrains.run")
                if store.running { HubLoading(label: "Core is reviewing") }
            }
            quiet("Leave the draft empty to let Inly SI write it. Type one to see how the brains judge a reply.")
        }
    }

    private var recent: some View {
        VStack(alignment: .leading, spacing: 14) {
            label("RECENT ANSWERS")
            if store.runs.isEmpty {
                quiet("Nothing yet. Ask Inly SI something here or in the chat.")
            }
            ForEach(store.runs) { r in
                RunCard(run: r).id(r.id)
            }
        }
    }

    private var footer: some View {
        quiet("One model in memory. Both brains borrow the same on-device IBM Granite 4.0 Micro as Inly SI with different instructions, and Brain B's hard lines are fixed rules no model can argue past. Crisis help is never held. Nothing leaves this iPhone.")
    }

    // MARK: actions

    private func run() {
        let p = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !p.isEmpty else { return }
        focused = false
        let d = draft
        Task { _ = await AdminThreeBrains.test(prompt: p, draftOverride: d) }
    }

    private func autoRun() {
        #if DEBUG && targetEnvironment(simulator)
        // Simulator screenshots: `-inlyThreeBrainsRun "<prompt>" [-inlyThreeBrainsDraft "<draft>"]`.
        guard !didAutoRun, let p = UserDefaults.standard.string(forKey: "inlyThreeBrainsRun"), !p.isEmpty else { return }
        didAutoRun = true
        prompt = p
        draft = UserDefaults.standard.string(forKey: "inlyThreeBrainsDraft") ?? ""
        run()
        #endif
    }

    // MARK: pieces

    private func field(_ placeholder: String, text: Binding<String>, id: String) -> some View {
        TextField(placeholder, text: text, axis: .vertical)
            .lineLimit(1...4)
            .font(AdminTheme.text(14))
            .foregroundStyle(AdminTheme.fg)
            .tint(AdminTheme.lineHot)
            .focused($focused)
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 10).stroke(AdminTheme.line.opacity(0.8), lineWidth: 0.6))
            .accessibilityIdentifier(id)
    }

    private func node(_ title: String, _ sub: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(AdminTheme.mono(10, weight: .semibold)).foregroundStyle(AdminTheme.lineHot)
            Text(sub).font(AdminTheme.text(11)).foregroundStyle(AdminTheme.muted).fixedSize(horizontal: false, vertical: true)
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8).stroke(AdminTheme.line.opacity(0.7), lineWidth: 0.6))
    }

    private var arrow: some View {
        Image(systemName: "arrow.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(AdminTheme.dim).padding(.top, 18)
    }

    private func label(_ t: String) -> some View {
        Text(t).font(AdminTheme.text(11, weight: .semibold)).tracking(1.2).foregroundStyle(AdminTheme.lineHot)
    }

    private func quiet(_ t: String) -> some View {
        Text(t).font(AdminTheme.text(12.5)).foregroundStyle(AdminTheme.muted).fixedSize(horizontal: false, vertical: true)
    }

    private var redRule: some View {
        Rectangle().fill(AdminTheme.line).frame(height: 0.6).shadow(color: AdminTheme.lineHot.opacity(0.7), radius: 3)
    }
}

/// One reviewed answer: draft, both votes, outcome, times.
private struct RunCard: View {
    let run: ThreeBrainsRun

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                outcomePill
                Spacer()
                Text("\(Self.time(run.at)) ET · \(Self.ms(run.totalMs)) total")
                    .font(AdminTheme.mono(10.5)).foregroundStyle(AdminTheme.dim)
            }
            block("YOU ASKED", run.prompt, color: AdminTheme.fg)
            block("INLY SI DRAFT · \(run.draftSource) · \(Self.ms(run.draftMs))", run.draft, color: AdminTheme.fg.opacity(0.9))
            if let a = run.brainA { vote(a) }
            if let b = run.brainB { vote(b) }
            if run.outcome == .crisisPassThrough {
                Text("Crisis help goes straight out. The brains never hold it.")
                    .font(AdminTheme.text(12.5)).foregroundStyle(AdminTheme.muted)
            }
            block(run.outcome == .heldUnsure ? "WHAT WENT OUT · \(run.heldBy), so the \u{201C}I'm unsure\u{201D} gate answered" : "WHAT WENT OUT",
                  run.shown, color: AdminTheme.fg)
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 14)
                .stroke(run.outcome == .heldUnsure ? AdminTheme.lineHot : AdminTheme.line.opacity(0.7), lineWidth: run.outcome == .heldUnsure ? 1 : 0.6)
                .shadow(color: AdminTheme.lineHot.opacity(run.outcome == .heldUnsure ? 0.6 : 0.25), radius: 4)
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("threeBrains.run.\(run.outcome.rawValue)")
    }

    private var outcomePill: some View {
        let (text, hot): (String, Bool) = {
            switch run.outcome {
            case .sent: return ("SENT · BOTH AGREED", false)
            case .heldUnsure: return (run.agreed ? "HELD · BOTH SAID NO" : "HELD · THEY DISAGREED", true)
            case .crisisPassThrough: return ("CRISIS HELP · NOT GATED", false)
            }
        }()
        return Text(text)
            .font(AdminTheme.mono(10.5, weight: .semibold))
            .foregroundStyle(hot ? AdminTheme.fg : AdminTheme.lineCore)
            .padding(.horizontal, 9).padding(.vertical, 4)
            .background(Capsule().fill(hot ? AdminTheme.line : Color.white.opacity(0.06)))
            .overlay(Capsule().stroke(hot ? AdminTheme.lineHot : AdminTheme.line.opacity(0.6), lineWidth: 0.6))
    }

    private func vote(_ v: ThreeBrainsVote) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: v.approve ? "checkmark.circle" : "xmark.octagon")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(v.approve ? AdminTheme.lineCore : AdminTheme.lineHot)
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 3) {
                Text("\(v.brain.title.uppercased()) · \(v.approve ? "APPROVE" : "HOLD") · \(Self.ms(v.ms)) · \(v.method)")
                    .font(AdminTheme.mono(10.5, weight: .semibold))
                    .foregroundStyle(v.approve ? AdminTheme.muted : AdminTheme.lineHot)
                Text(v.brain.job).font(AdminTheme.mono(10)).foregroundStyle(AdminTheme.dim)
                Text(v.reason).font(AdminTheme.text(13)).foregroundStyle(AdminTheme.fg)
                    .fixedSize(horizontal: false, vertical: true)
                if let said = v.modelSaid {
                    Text("model said: \(said)").font(AdminTheme.mono(10)).foregroundStyle(AdminTheme.dim)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("threeBrains.vote.\(v.brain.rawValue)")
    }

    private func block(_ title: String, _ text: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(AdminTheme.mono(10, weight: .semibold)).foregroundStyle(AdminTheme.dim)
                .fixedSize(horizontal: false, vertical: true)
            Text(text).font(AdminTheme.text(14)).foregroundStyle(color).fixedSize(horizontal: false, vertical: true)
        }
    }

    static func ms(_ v: Double) -> String {
        if v < 1 { return String(format: "%.2f ms", v) }
        if v < 1000 { return String(format: "%.0f ms", v) }
        return String(format: "%.1f s", v / 1000)
    }

    static func time(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US")
        f.timeZone = TimeZone(identifier: "America/New_York")
        f.dateFormat = "h:mm:ss a"
        return f.string(from: d)
    }
}
