// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
//
// Word of the Day and Person of the Day. Bundled, on-device, no network.
// New files only; see Daily/INTEGRATION.md before touching existing targets.

import SwiftUI

#if canImport(UIKit)
import UIKit
#endif

enum DailySharePayload {
    case word(WordOfTheDayEntry, date: Date, calendar: Calendar)
    case person(PersonOfTheDayEntry, date: Date, calendar: Calendar)

    var shareTitle: String {
        switch self {
        case .word(let entry, _, _): return "Inly · \(entry.word)"
        case .person(let entry, _, _): return "Inly · \(entry.name)"
        }
    }
}

struct DailyShareButton: View {
    var payload: DailySharePayload
    @State private var item: DailyShareFile?

    var body: some View {
        Button {
            HubHaptics.select()
            item = DailyShareRenderer.file(for: payload)
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "square.and.arrow.up")
                    .font(.inly(14, weight: .semibold))
                Text("Share")
                    .font(.inly(16, weight: .medium))
            }
            .foregroundStyle(HubTheme.fg)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .hubGlass(.regular, in: Capsule(), interactive: true)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Share a branded card")
        .sheet(item: $item) { file in
            DailyShareSheet(url: file.url, title: payload.shareTitle)
                .ignoresSafeArea()
                .preferredColorScheme(.dark)
        }
    }
}

struct DailyShareFile: Identifiable {
    let id = UUID()
    let url: URL
}

#if canImport(UIKit)
struct DailyShareSheet: UIViewControllerRepresentable {
    var url: URL
    var title: String

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        return controller
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
#else
struct DailyShareSheet: View {
    var url: URL
    var title: String
    var body: some View {
        ShareLink(item: url, subject: Text(title)) {
            Text("Share")
        }
        .padding()
        .background(HubTheme.bg)
    }
}
#endif

enum DailyShareRenderer {
    static let cardWidth: CGFloat = 390
    static let cardHeight: CGFloat = 520

    @MainActor
    static func file(for payload: DailySharePayload) -> DailyShareFile? {
        guard let data = png(for: payload) else { return nil }
        let name: String
        switch payload {
        case .word(let entry, _, _):
            name = "Inly-Word-\(sanitized(entry.word)).png"
        case .person(let entry, _, _):
            name = "Inly-Person-\(sanitized(entry.name)).png"
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        do {
            try data.write(to: url, options: .atomic)
            return DailyShareFile(url: url)
        } catch {
            return nil
        }
    }

    @MainActor
    static func png(for payload: DailySharePayload) -> Data? {
        let card = DailyShareCard(payload: payload)
            .frame(width: cardWidth, height: cardHeight)
        let renderer = ImageRenderer(content: card)
        renderer.scale = 3
        renderer.proposedSize = ProposedViewSize(width: cardWidth, height: cardHeight)
        #if canImport(UIKit)
        return renderer.uiImage?.pngData()
        #else
        return nil
        #endif
    }

    static func sanitized(_ raw: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        let mapped = String(raw.unicodeScalars.map { scalar -> Character in
            if scalar == " " { return "-" }
            return allowed.contains(scalar) ? Character(scalar) : "-"
        })
        let clipped = String(mapped.trimmingCharacters(in: CharacterSet(charactersIn: "-")).prefix(40))
        return clipped.isEmpty ? "Card" : clipped
    }
}

struct DailyShareCard: View {
    var payload: DailySharePayload

    var body: some View {
        ZStack {
            HubTheme.bg
            RadialGradient(
                colors: [InlyPalette.deep.opacity(0.55), .clear],
                center: UnitPoint(x: 0.18, y: 0.22),
                startRadius: 4,
                endRadius: 260
            )
            .allowsHitTesting(false)
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    DailyShareMark()
                        .frame(width: 28, height: 28)
                    Spacer()
                    Text(dateText)
                        .font(.inlyText(10, weight: .medium, admin: .system(size: 10, weight: .medium, design: .default)))
                        .tracking(1.8)
                        .textCase(.uppercase)
                        .foregroundStyle(HubTheme.muted)
                }
                Text(kicker)
                    .font(.inlyText(11, weight: .semibold, admin: .system(size: 11, weight: .semibold)))
                    .tracking(2)
                    .textCase(.uppercase)
                    .foregroundStyle(DailyInk.accent)
                    .padding(.top, 36)
                Text(title)
                    #if INLY_ADMIN
                    .font(.inlyText(titleSize, weight: .regular, admin: .system(size: titleSize, weight: .regular, design: .serif)))
                    #else
                    .font(.inly(titleSize, weight: .regular))  // whole-hub: Inter Tight, not the system serif
                    #endif
                    .foregroundStyle(HubTheme.fg)
                    .lineLimit(4)
                    .minimumScaleFactor(0.7)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 8)
                if let line = subline {
                    Text(line)
                        .font(.system(size: 14, weight: .regular).italic())
                        .foregroundStyle(HubTheme.muted)
                        .padding(.top, 8)
                }
                Rectangle()
                    .fill(InlyPalette.mark.opacity(0.85))
                    .frame(width: 36, height: 1.5)
                    .padding(.top, 22)
                    .padding(.bottom, 18)
                Text(bodyText)
                    .font(.inlyText(15, weight: .regular, admin: .system(size: 15, weight: .regular)))
                    .foregroundStyle(HubTheme.fg)
                    .lineSpacing(4)
                    .lineLimit(8)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 16)
                Text("INLY")
                    .font(.inlyText(11, weight: .semibold, admin: .system(size: 11, weight: .semibold)))
                    .tracking(3)
                    .foregroundStyle(HubTheme.muted)
            }
            .padding(32)
        }
        .frame(width: DailyShareRenderer.cardWidth, height: DailyShareRenderer.cardHeight)
        .preferredColorScheme(.dark)
        .environment(\.colorScheme, .dark)
    }

    private var kicker: String {
        switch payload {
        case .word: return "Word of the Day"
        case .person: return "Person of the Day"
        }
    }

    private var title: String {
        switch payload {
        case .word(let entry, _, _): return entry.word
        case .person(let entry, _, _): return entry.name
        }
    }

    private var titleSize: CGFloat {
        switch payload {
        case .word: return 44
        case .person: return title.count > 22 ? 32 : 38
        }
    }

    private var subline: String? {
        switch payload {
        case .word(let entry, _, _):
            return "\(entry.pronunciation)  ·  \(entry.partOfSpeech)"
        case .person(let entry, _, _):
            return "\(entry.years)  ·  \(entry.who)"
        }
    }

    private var bodyText: String {
        switch payload {
        case .word(let entry, _, _): return entry.definition
        case .person(let entry, _, _): return entry.story
        }
    }

    private var dateText: String {
        switch payload {
        case .word(_, let date, let calendar), .person(_, let date, let calendar):
            return DailyCalendar.feedDateText(for: date, calendar: calendar)
        }
    }
}

struct DailyShareMark: View {
    var body: some View {
        Canvas { ctx, size in
            InlyNeonMark.draw(&ctx, in: size, midWidth: max(1.8, size.width * 0.10))
        }
        .accessibilityHidden(true)
    }
}

#if !INLY_ADMIN
/// Widget-ready snapshot. No network. Compute on the device from the bundled catalog.
struct DailyWidgetSnapshot: Hashable, Sendable {
    var date: Date
    var kind: DailyKind
    var title: String
    var detail: String
    var kicker: String

    @MainActor
    static func word(on date: Date, calendar: Calendar, store: DailyStore) -> DailyWidgetSnapshot? {
        guard let entry = store.word(on: date, calendar: calendar) else { return nil }
        return DailyWidgetSnapshot(
            date: date,
            kind: .word,
            title: entry.word,
            detail: entry.definition,
            kicker: "Word of the Day"
        )
    }

    @MainActor
    static func person(on date: Date, calendar: Calendar, store: DailyStore) -> DailyWidgetSnapshot? {
        guard let entry = store.person(on: date, calendar: calendar) else { return nil }
        return DailyWidgetSnapshot(
            date: date,
            kind: .person,
            title: entry.name,
            detail: entry.who,
            kicker: "Person of the Day"
        )
    }
}
#endif
