// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// pub-source-confidence. One shared, quiet "where this came from and how sure Inly is" tag.
// Used by feed cards, For you, the calm map, Goals, Inly SI answers, the live picture and the living worlds.
// Admin preview only (InlyAdmin target, INLY_ADMIN). Nothing here touches the network.

#if !INLY_ADMIN
#error("InlyAdmin/ code is admin-only: it must be built by the InlyAdmin target with INLY_ADMIN defined.")
#endif

import SwiftUI

/// How sure Inly is, in four plain steps. Never a percentage dressed up as precision.
enum InlyConfidence: Int, Codable, Sendable, Comparable, CaseIterable {
    case low = 1, some = 2, fair = 3, high = 4

    static func < (a: InlyConfidence, b: InlyConfidence) -> Bool { a.rawValue < b.rawValue }

    init(score: Double) {
        switch score {
        case ..<0.35: self = .low
        case ..<0.6: self = .some
        case ..<0.85: self = .fair
        default: self = .high
        }
    }

    var label: String {
        switch self {
        case .low: return "Not sure"
        case .some: return "Somewhat sure"
        case .fair: return "Fairly sure"
        case .high: return "Sure"
        }
    }

    /// Label used inside the stories, where the question is how far to trust a source.
    var storyLabel: String {
        switch self {
        case .low: return "Unreliable"
        case .some: return "Doubtful"
        case .fair: return "Fairly reliable"
        case .high: return "Reliable"
        }
    }

    var detail: String {
        switch self {
        case .low: return "There's very little to go on, or the signals disagree. Treat it as a guess."
        case .some: return "Some signs point this way, but there isn't much history to compare with yet."
        case .fair: return "Several signs agree and there's enough history to compare with."
        case .high: return "It comes straight from the source, or it's plain math on numbers you gave."
        }
    }
}

struct InlySource: Codable, Hashable, Sendable, Identifiable {
    enum Kind: String, Codable, Sendable {
        case sleep, heart, calendar, reminders, places, location, weather, chats, memory
        case rules, model, unsure, maps, daily, goals, story, moon, clock

        var title: String {
            switch self {
            case .sleep: return "Apple Health · sleep"
            case .heart: return "Apple Health · heart"
            case .calendar: return "Calendar"
            case .reminders: return "Reminders"
            case .places: return "Your saved places"
            case .location: return "Where you are"
            case .weather: return "Local weather"
            case .chats: return "Your Inly SI chats"
            case .memory: return "What Inly remembers"
            case .rules: return "Basic rules"
            case .model: return "Inly SI model"
            case .unsure: return "\u{201C}I'm unsure\u{201D} check"
            case .maps: return "Apple Maps"
            case .daily: return "Inly Daily"
            case .goals: return "Goals"
            case .story: return "In-story source"
            case .moon: return "Moon phase"
            case .clock: return "Local time"
            }
        }

        var symbol: String {
            switch self {
            case .sleep: return "bed.double"
            case .heart: return "heart"
            case .calendar: return "calendar"
            case .reminders: return "checklist"
            case .places: return "mappin"
            case .location: return "location"
            case .weather: return "cloud.rain"
            case .chats: return "bubble.left"
            case .memory: return "text.book.closed"
            case .rules: return "function"
            case .model: return "cpu"
            case .unsure: return "questionmark"
            case .maps: return "map"
            case .daily: return "sun.horizon"
            case .goals: return "target"
            case .story: return "book.closed"
            case .moon: return "moon"
            case .clock: return "clock"
            }
        }
    }

    var kind: Kind
    var detail: String
    var at: Date?
    /// Overrides the kind's title (in-story sources have their own names).
    var name: String?

    init(kind: Kind, name: String? = nil, detail: String, at: Date? = nil) {
        self.kind = kind
        self.name = name
        self.detail = detail
        self.at = at
    }

    var id: String { kind.rawValue + "|" + (name ?? "") + "|" + detail }
    var title: String { name ?? kind.title }
}

struct SourceConfidence: Codable, Hashable, Sendable {
    var sources: [InlySource]
    var confidence: InlyConfidence?
    /// One plain sentence: why Inly thinks this.
    var why: String
    /// Bloodbook / RR reports. Shown as fiction, confidence reads as reliability.
    var fictional: Bool = false
    /// Something is different from usual: the tag glows a little brighter.
    var changed: Bool = false

    var summary: String {
        let head = sources.first?.title ?? "Inly"
        let more = sources.count > 1 ? " +\(sources.count - 1)" : ""
        guard let c = confidence else { return head + more }
        return head + more + " · " + (fictional ? c.storyLabel : c.label)
    }

    var accessibility: String {
        var s = (fictional ? "In-story source: " : "Source: ") + sources.map(\.title).joined(separator: ", ")
        if let c = confidence { s += ". " + (fictional ? c.storyLabel : c.label) }
        return s
    }
}

/// Four thin glowing red ticks. Filled ticks = confidence. Brighter glow when something changed.
struct ConfidenceTicks: View {
    var level: InlyConfidence?
    var changed: Bool = false
    var height: CGFloat = 9

    var body: some View {
        HStack(spacing: 2) {
            ForEach(1...4, id: \.self) { i in
                let on = (level?.rawValue ?? 0) >= i
                Capsule()
                    .fill(on ? HubTheme.markHot : Color.white.opacity(0.16))
                    .frame(width: 1.5, height: height * (0.55 + 0.15 * CGFloat(i)))
                    .shadow(color: on ? HubTheme.markHot.opacity(changed ? 0.95 : 0.45) : .clear, radius: changed ? 3.5 : 2)
            }
        }
        .frame(height: height, alignment: .bottom)
        .accessibilityHidden(true)
    }
}

/// The shared tag. Quiet by default (one caption line), tap for the full story.
struct SourceTag: View {
    var info: SourceConfidence
    var tint: Color = HubTheme.muted
    @State private var open = false

    var body: some View {
        HStack(spacing: 6) {
            ConfidenceTicks(level: info.confidence, changed: info.changed)
            Text(info.summary)
                .font(.inly(11, weight: .medium, relativeTo: .caption))
                .foregroundStyle(info.changed ? HubTheme.fg.opacity(0.78) : tint)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .highPriorityGesture(TapGesture().onEnded { open = true })
        .popover(isPresented: $open, arrowEdge: .bottom) {
            SourceDetail(info: info)
                .presentationCompactAdaptation(.popover)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(info.accessibility)
        .accessibilityHint("Shows where this came from and how sure Inly is")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { open = true }
        .accessibilityIdentifier("source.tag")
    }
}

struct SourceDetail: View {
    var info: SourceConfidence

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(info.fictional ? "Where this report came from" : "Where this came from")
                .font(.inly(12, weight: .semibold, relativeTo: .caption))
                .tracking(1.2)
                .textCase(.uppercase)
                .foregroundStyle(HubTheme.markHot)
            VStack(alignment: .leading, spacing: 10) {
                ForEach(info.sources) { s in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Image(systemName: s.kind.symbol)
                            .font(.system(size: 12, weight: .regular))
                            .foregroundStyle(HubTheme.markHot)
                            .frame(width: 16)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(s.title)
                                .font(.inly(14, weight: .medium))
                                .foregroundStyle(HubTheme.fg)
                            Text(s.detail)
                                .font(.inly(13))
                                .foregroundStyle(HubTheme.muted)
                                .fixedSize(horizontal: false, vertical: true)
                            if let at = s.at {
                                Text(at, format: .relative(presentation: .named))
                                    .font(.inly(11))
                                    .foregroundStyle(HubTheme.dim)
                            }
                        }
                    }
                }
            }
            GlowRule()
            if let c = info.confidence {
                HStack(spacing: 8) {
                    ConfidenceTicks(level: c, changed: info.changed, height: 12)
                    Text(info.fictional ? c.storyLabel : c.label)
                        .font(.inly(14, weight: .medium))
                        .foregroundStyle(HubTheme.fg)
                }
                Text(info.fictional ? "How far this source can be trusted inside the story. Some sources are wrong on purpose. You decide what to believe." : c.detail)
                    .font(.inly(13))
                    .foregroundStyle(HubTheme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !info.why.isEmpty {
                Text(info.why)
                    .font(.inly(13))
                    .foregroundStyle(HubTheme.fg.opacity(0.86))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(info.fictional ? "Fiction. Nothing in this report is real." : "Worked out on this iPhone.")
                .font(.inly(11))
                .foregroundStyle(HubTheme.dim)
        }
        .padding(18)
        .frame(width: 300, alignment: .leading)
        .background(Color.black)
        .preferredColorScheme(.dark)
        .accessibilityElement(children: .contain)
    }
}

/// A single thin glowing red hairline, the Inly line.
struct GlowRule: View {
    var hot: Bool = false
    var body: some View {
        Rectangle()
            .fill(HubTheme.mark.opacity(hot ? 1 : 0.7))
            .frame(height: 0.6)
            .shadow(color: HubTheme.markHot.opacity(hot ? 0.9 : 0.4), radius: hot ? 4 : 2.5)
            .accessibilityHidden(true)
    }
}

// MARK: - Ready-made tags for existing surfaces

enum SourceTags {
    static func forYou(_ card: ForYouCard) -> SourceConfidence {
        let raw = card.kind.rawValue.lowercased()
        if raw.contains("calendar") || raw.contains("event") {
            return SourceConfidence(sources: [InlySource(kind: .calendar, detail: "An event on this iPhone's calendar, read only because Calendar is on for For you.")], confidence: .high, why: "It's on your calendar, so it's shown as it is.")
        }
        if raw.contains("remind") {
            return SourceConfidence(sources: [InlySource(kind: .reminders, detail: "A reminder on this iPhone, read only because Reminders is on for For you.")], confidence: .high, why: "It's in your reminders, so it's shown as it is.")
        }
        if raw.contains("leave") || raw.contains("travel") {
            var s = [InlySource(kind: .places, detail: "Your saved places and the trip times Inly learned from what you told it.")]
            if InlyMapsPrefs.isOn { s.append(InlySource(kind: .maps, detail: "Apple Maps travel times are on (opt-in).")) }
            return SourceConfidence(sources: s, confidence: .fair, why: "A recent chat asked when to leave, and your usual trip time fits this hour.")
        }
        return SourceConfidence(sources: [InlySource(kind: .chats, detail: "A recent Inly SI chat on this iPhone.")], confidence: .some, why: "You talked about this recently, so it might be worth picking up again.")
    }

    static func daily(kicker: String) -> SourceConfidence {
        if kicker.lowercased().contains("person") {
            return SourceConfidence(sources: [InlySource(kind: .daily, detail: "Inly's daily set, bundled in the app and checked against the linked source when it was written.")], confidence: .high, why: "Picked for today from the same set everyone gets. Open it to see the source link.")
        }
        return SourceConfidence(sources: [InlySource(kind: .daily, detail: "Inly's daily set, bundled in the app.")], confidence: .high, why: "Picked for today from the same set everyone gets.")
    }

    static func calmMap(found: Int, crisis: Bool) -> SourceConfidence {
        SourceConfidence(
            sources: [InlySource(kind: .maps, detail: "Apple Maps nearby search (opt-in). Only a place type and your rough location went to Apple."),
                      InlySource(kind: .location, detail: "Your location while the app is open. Not saved.")],
            confidence: found > 0 ? .fair : .low,
            why: crisis ? "These are real places from Apple Maps. If you're in danger, call or text 988 first." : (found > 0 ? "These are real places from Apple Maps near you. Opening hours can be out of date." : "Apple Maps didn't find anything close by.")
        )
    }

    static func goals(lastRun: String?) -> SourceConfidence {
        SourceConfidence(sources: [InlySource(kind: .goals, detail: "Your Goals list and tonight's queue, sent from your Mac over the paired, encrypted local link." + (lastRun.map { " Last run: \($0)." } ?? ""))], confidence: .high, why: "Counted straight from the Goals list. Nothing is estimated.")
    }
}
