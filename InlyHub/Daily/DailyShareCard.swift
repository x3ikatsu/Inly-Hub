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

    /// The share, in the one shared model. The public ID is the catalog entry's own ID; nothing about the user.
    var shareItem: InlyShareItem {
        switch self {
        case .word(let entry, _, _):
            return InlyShareItem(kind: .wordOfTheDay, publicID: entry.id, title: shareTitle,
                                 caption: "Word of the Day: \(entry.word). \(entry.definition)")
        case .person(let entry, _, _):
            return InlyShareItem(kind: .personOfTheDay, publicID: entry.id, title: shareTitle,
                                 caption: "Person of the Day: \(entry.name), \(entry.years). \(entry.who)")
        }
    }
}

/// Share button for Word and Person of the Day. Opens the one share sheet (Post / Story, Share, Save Image).
struct DailyShareButton: View {
    var payload: DailySharePayload

    var body: some View {
        #if canImport(UIKit)
        InlyShareButton(item: payload.shareItem, card: { format in
            AnyView(DailyShareCard(payload: payload, format: format))
        }) {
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
        .accessibilityLabel("Share a branded card")
        #else
        EmptyView()
        #endif
    }
}

/// The card. Same look as before (black, the red glow, the kicker, the title, the story); laid out for a 4:5 post or a
/// 9:16 Story. The corner mark is the shipped Inly logo file, never a redraw.
struct DailyShareCard: View {
    var payload: DailySharePayload
    var format: InlyShareFormat = .feed

    var body: some View {
        ZStack {
            HubTheme.bg
            RadialGradient(
                colors: [InlyPalette.deep.opacity(0.55), .clear],
                center: UnitPoint(x: 0.18, y: 0.22),
                startRadius: 4,
                endRadius: 260 * CGFloat(format.pointHeight / 450)
            )
            .allowsHitTesting(false)
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    DailyShareMark()
                        .frame(width: 34, height: 34)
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
                    .padding(.top, format == .story ? 56 : 28)
                Text(title)
                    #if INLY_ADMIN
                    .font(.inlyText(titleSize, weight: .regular, admin: .system(size: titleSize, weight: .regular, design: .serif)))
                    #else
                    .font(.inly(titleSize, weight: .regular))  // whole-hub: Inter Tight, not the system serif
                    #endif
                    .foregroundStyle(HubTheme.fg)
                    .lineLimit(3)
                    .minimumScaleFactor(0.6)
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
                    .padding(.top, 20)
                    .padding(.bottom, 16)
                Text(bodyText)
                    .font(.inlyText(bodySize, weight: .regular, admin: .system(size: bodySize, weight: .regular)))
                    .foregroundStyle(HubTheme.fg)
                    .lineSpacing(4)
                    .minimumScaleFactor(0.55)
                    .frame(maxHeight: .infinity, alignment: .top)
                Text("INLY")
                    .font(.inlyText(11, weight: .semibold, admin: .system(size: 11, weight: .semibold)))
                    .tracking(3)
                    .foregroundStyle(HubTheme.muted)
                    .padding(.top, 12)
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 28 + CGFloat(format.safeVertical))
        }
        .frame(width: CGFloat(format.pointWidth), height: CGFloat(format.pointHeight))
        .preferredColorScheme(.dark)
        .environment(\.colorScheme, .dark)
    }

    private var bodySize: CGFloat { format == .story ? 17 : 15 }

    private var kicker: String {
        switch payload {
        case .word: return String(localized: "Word of the Day")
        case .person: return String(localized: "Person of the Day")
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

/// The shipped Inly logo file. It is not drawn here, so it can never drift from the master.
struct DailyShareMark: View {
    var body: some View {
        InlyAppLogo()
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
            kicker: String(localized: "Word of the Day")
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
            kicker: String(localized: "Person of the Day")
        )
    }
}
#endif
