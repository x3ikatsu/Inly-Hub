// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
//
// The in-chat card under Zoey's "Here's everything I keep about you" and "Which one should I forget?" lines. Planned,
// not live: compiled only with INLY_ADMIN or INLY_ZOEY_CHAT, so public Hub is unchanged and claims nothing. It is not a
// settings screen or a sheet (privacy spec §5); it sits in the chat. Rows are read live from the sealed store, so a
// forgotten item disappears at once and the chat transcript never holds a copy. Black and white; #690008 is the only
// red (the Forget control). No blue, no system tint.

#if INLY_ADMIN || INLY_ZOEY_CHAT
import SwiftUI

/// Local tokens so the card builds in Hub and in Inly Admin (whose Theme copy differs). #690008 is the only red.
enum InlyMindMemoryInk {
    static let red = Color(red: 105.0 / 255.0, green: 0, blue: 8.0 / 255.0)   // #690008
    static let text = Color(red: 0.953, green: 0.953, blue: 0.953)
    static let quiet = Color.white.opacity(0.64)
    static let hairline = Color.white.opacity(0.26)
    static let ease = Animation.timingCurve(0.16, 1, 0.3, 1, duration: 0.22)
}

struct InlyMindMemoryCard: View {
    /// The chat line this card sits under: the full list, or the choices for an ambiguous forget.
    let line: String
    var chat: InlyMindMemoryChat = InlyMindMemoryVault.chat
    @State private var rows: [InlyMindMemoryItem] = []
    @State private var note: String?

    static func shows(_ text: String) -> Bool {
        text == InlyMindMemoryOutcome.listLine || text == InlyMindMemoryOutcome.chooseLine
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(rows) { item in
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(item.text)
                        .font(.system(size: 15))
                        .foregroundStyle(InlyMindMemoryInk.text)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button("Forget") { forget(item) }
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(InlyMindMemoryInk.red)
                        .buttonStyle(.plain)
                        .accessibilityHint("Deletes it from this iPhone now.")
                }
                .padding(.vertical, 10)
                if item.id != rows.last?.id {
                    Rectangle().fill(InlyMindMemoryInk.hairline.opacity(0.5)).frame(height: 0.5)
                }
            }
            if rows.isEmpty {
                Text(note ?? "Nothing stored.")
                    .font(.system(size: 14))
                    .foregroundStyle(InlyMindMemoryInk.quiet)
                    .padding(.vertical, 10)
            }
        }
        .padding(.horizontal, 14)
        .background(Color.black)
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(InlyMindMemoryInk.hairline, lineWidth: 0.5))
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .tint(.white)
        .onAppear(perform: reload)
    }

    private func reload() {
        if line == InlyMindMemoryOutcome.chooseLine {
            rows = chat.pendingChoices()
        } else if case .items(let all) = chat.store.list() {
            rows = all
        } else {
            rows = []
            note = InlyMindMemoryOutcome.locked.line
        }
    }

    private func forget(_ item: InlyMindMemoryItem) {
        let outcome = chat.choose(item.id)
        note = outcome.line
        withAnimation(InlyMindMemoryInk.ease) { reload() }
        if line == InlyMindMemoryOutcome.chooseLine { rows = [] }
    }
}

/// The one clear confirm for "forget everything". Nothing is deleted until Forget everything is tapped (or "yes").
struct InlyMindMemoryForgetAllConfirm: View {
    var chat: InlyMindMemoryChat = InlyMindMemoryVault.chat
    @State private var done: String?

    var body: some View {
        if let done {
            Text(done).font(.system(size: 14)).foregroundStyle(InlyMindMemoryInk.quiet)
        } else if chat.pending == InlyMindMemoryChat.Pending.forgetAll {
            HStack(spacing: 18) {
                Button("Forget everything") { done = chat.confirmForgetAll().line }
                    .foregroundStyle(InlyMindMemoryInk.red)
                Button("Keep") { done = chat.cancel().line }
                    .foregroundStyle(InlyMindMemoryInk.text)
            }
            .font(.system(size: 14, weight: .semibold))
            .buttonStyle(.plain)
        }
    }
}
#endif
