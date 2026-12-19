// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
//
// Word of the Day and Person of the Day. Bundled, on-device, no network.
// New files only; see Daily/INTEGRATION.md before touching existing targets.

import SwiftUI

/// Accent for type on black. Brand mark `#8B0D16` is for the logo and glow only (~2.2:1 on black).
enum DailyInk {
    #if INLY_ADMIN
    static let accent = Color(red: 232 / 255, green: 90 / 255, blue: 90 / 255) // #E85A5A, ~6:1 on black
    #else
    /// Text on black. Inly red stays on the logo and glows; this grey clears contrast.
    static let accent = Color(white: 0.92)
    #endif
}

enum DailyKind: String, CaseIterable, Identifiable {
    case word
    case person
    var id: String { rawValue }
    var title: String {
        switch self {
        case .word: return String(localized: "Word of the Day")
        case .person: return String(localized: "Person of the Day")
        }
    }
}

/// Full-screen Word / Person container. Push this from the home feed
/// or present it as a sheet; see INTEGRATION.md.
struct DailyHubView: View {
    var store: DailyStore? = nil
    var initial: DailyKind = .word
    var date: Date = .now
    var calendar: Calendar = .current
    var onClose: (() -> Void)? = nil
    var onReflect: ((String) -> Void)? = nil

    @State private var kind: DailyKind
    @State private var pageDrag: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(
        store: DailyStore? = nil,
        initial: DailyKind = .word,
        date: Date = .now,
        calendar: Calendar = .current,
        onClose: (() -> Void)? = nil,
        onReflect: ((String) -> Void)? = nil
    ) {
        self.store = store
        self.initial = initial
        self.date = date
        self.calendar = calendar
        self.onClose = onClose
        self.onReflect = onReflect
        _kind = State(initialValue: initial)
    }

    private var resolvedStore: DailyStore { store ?? DailyStore.shared }

    var body: some View {
        VStack(spacing: 0) {
            header
            DailyKindSwitch(kind: $kind)
                .padding(.horizontal, 28)
                .padding(.bottom, 8)
            // nav-bugs (Spot the Bugs, video 4): the page-style TabView drifted half a page off its selection while the
            // sheet settled, so the switch said Word while Person showed (and the other page peeked in). Now one
            // offset, computed from `kind` and this view's own width, places the pages: they cannot disagree.
            GeometryReader { g in
                let w = g.size.width
                HStack(spacing: 0) {
                    WordOfTheDayView(
                        entry: resolvedStore.word(on: date, calendar: calendar),
                        date: date,
                        calendar: calendar,
                        onReflect: onReflect
                    )
                    .frame(width: w)
                    .accessibilityHidden(kind != .word)
                    PersonOfTheDayView(
                        entry: resolvedStore.person(on: date, calendar: calendar),
                        date: date,
                        calendar: calendar
                    )
                    .frame(width: w)
                    .accessibilityHidden(kind != .person)
                }
                .frame(width: w, alignment: .leading)
                .offset(x: (kind == .word ? 0 : -w) + pageDrag)
                .animation(reduceMotion ? nil : HubTheme.ease, value: kind)
                .clipped()
                .contentShape(Rectangle())
                .simultaneousGesture(
                    DragGesture(minimumDistance: 16)
                        .onChanged { v in
                            guard abs(v.translation.width) > abs(v.translation.height) * 1.4 else { return }
                            let t = v.translation.width
                            // Rubber band past the ends.
                            pageDrag = (kind == .word && t > 0) || (kind == .person && t < 0) ? t / 4 : t
                        }
                        .onEnded { v in
                            let t = v.predictedEndTranslation.width
                            let next: DailyKind = t < -w / 3 ? .person : (t > w / 3 ? .word : kind)
                            withAnimation(reduceMotion ? nil : HubTheme.ease) {
                                pageDrag = 0
                                if next != kind { kind = next; HubHaptics.select() }
                            }
                        }
                )
            }
        }
        // Native iOS 26 sheet (Ry, 14 Dec 2026): the system draws the glass sheet and its top edge.
        .presentationDetents([.large])
        .preferredColorScheme(.dark)
        .tint(DailyInk.accent)
    }

    private var header: some View {
        HStack {
            if let onClose {
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.inly(16, weight: .medium))
                        .foregroundStyle(HubTheme.fg)
                        .frame(width: 36, height: 36)
                        .contentShape(Rectangle())
                        .accessibilityLabel("Close")
                }
                .buttonStyle(.plain)
            }
            Text(DailyCalendar.feedDateText(for: date, calendar: calendar))
                .font(.inly(11, weight: .medium))
                .tracking(2)
                .textCase(.uppercase)
                .foregroundStyle(HubTheme.muted)
            Spacer()
        }
        .padding(.horizontal, onClose == nil ? 28 : 16)
        .padding(.top, 8)
        .padding(.bottom, 10)
    }
}

struct DailyKindSwitch: View {
    @Binding var kind: DailyKind

    var body: some View {
        // Native segmented control (Ry, 14 Dec 2026: use what Apple provides; iOS 26 draws it as Liquid Glass).
        Picker("Daily kind", selection: $kind) {
            ForEach(DailyKind.allCases) { item in
                Text(item == .word ? "Word" : "Person").tag(item)
            }
        }
        .pickerStyle(.segmented)
        .onChange(of: kind) { _, _ in HubHaptics.select() }
        .accessibilityLabel("Daily kind")
    }
}

struct WordOfTheDayView: View {
    var entry: WordOfTheDayEntry?
    var date: Date = .now
    var calendar: Calendar = .current
    var onReflect: ((String) -> Void)? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false
    @ScaledMetric(relativeTo: .largeTitle) private var wordSize: CGFloat = 48

    var body: some View {
        Group {
            if let entry {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        hero(entry)
                        Text(entry.definition)
                            .font(.inly(17))
                            .foregroundStyle(HubTheme.fg)
                            .lineSpacing(5)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, 28)
                            .accessibilityLabel("Definition. \(entry.definition)")
                        Text(entry.origin)
                            .font(.inly(13))
                            .foregroundStyle(HubTheme.muted)
                            .lineSpacing(3)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, 14)
                            .accessibilityLabel("Origin. \(entry.origin)")
                        promptCard(entry)
                            .padding(.top, 28)
                        actions(entry)
                            .padding(.top, 24)
                    }
                    .padding(.horizontal, 28)
                    .padding(.top, 12)
                    .padding(.bottom, 48)
                    .opacity(appeared || reduceMotion ? 1 : 0)
                    .offset(y: appeared || reduceMotion ? 0 : 10)
                }
                .scrollIndicators(.hidden)
            } else {
                DailyUnavailableView(kind: .word)
            }
        }
        .onAppear { reveal() }
    }

    private func hero(_ entry: WordOfTheDayEntry) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Word of the Day")
                .font(.inly(11, weight: .semibold))
                .tracking(2)
                .textCase(.uppercase)
                .foregroundStyle(HubTheme.muted)
            ZStack(alignment: .leading) {
                if !reduceMotion {
                    DailyGlow()
                        .frame(height: wordSize * 1.35)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
                Text(entry.word)
                    .font(.inly(wordSize, weight: .regular))
                    .foregroundStyle(HubTheme.fg)
                    .lineLimit(3)
                    .minimumScaleFactor(0.6)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(entry.pronunciation)
                    .font(.inly(15, weight: .regular).italic())
                    .foregroundStyle(HubTheme.muted)
                Text(entry.partOfSpeech)
                    .font(.inly(12, weight: .semibold))
                    .tracking(1.2)
                    .textCase(.uppercase)
                    .foregroundStyle(DailyInk.accent)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Word of the day. \(entry.word). \(entry.partOfSpeech). Pronounced \(entry.pronunciation).")
    }

    private func promptCard(_ entry: WordOfTheDayEntry) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Reflect")
                .font(.inly(11, weight: .semibold))
                .tracking(1.6)
                .textCase(.uppercase)
                .foregroundStyle(DailyInk.accent)
            Text(entry.prompt)
                .font(.inly(16))
                .foregroundStyle(HubTheme.fg)
                .lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Reflect. \(entry.prompt)")
    }

    private func actions(_ entry: WordOfTheDayEntry) -> some View {
        HStack(spacing: 10) {
            DailyShareButton(payload: .word(entry, date: date, calendar: calendar))
            if let onReflect {
                Button {
                    HubHaptics.select()
                    onReflect(entry.prompt)
                } label: {
                    Text("Write")
                        .font(.inly(16, weight: .medium))
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.glass)
                .accessibilityLabel("Write this reflection")
                .accessibilityHint("Opens a journal with this prompt")
            }
        }
    }

    private func reveal() {
        if reduceMotion {
            appeared = true
        } else {
            withAnimation(HubTheme.ease) { appeared = true }
        }
    }
}

struct PersonOfTheDayView: View {
    var entry: PersonOfTheDayEntry?
    var date: Date = .now
    var calendar: Calendar = .current

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.openURL) private var openURL
    @State private var appeared = false
    @ScaledMetric(relativeTo: .largeTitle) private var nameSize: CGFloat = 36

    var body: some View {
        Group {
            if let entry {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        hero(entry)
                        Text(entry.story)
                            .font(.inly(17))
                            .foregroundStyle(HubTheme.fg)
                            .lineSpacing(5)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, 24)
                            .accessibilityLabel("Story. \(entry.story)")
                        if let quote = entry.quote {
                            quoteBlock(quote)
                                .padding(.top, 24)
                        }
                        sourceRow(entry)
                            .padding(.top, 22)
                        DailyShareButton(payload: .person(entry, date: date, calendar: calendar))
                            .padding(.top, 24)
                    }
                    .padding(.horizontal, 28)
                    .padding(.top, 12)
                    .padding(.bottom, 48)
                    .opacity(appeared || reduceMotion ? 1 : 0)
                    .offset(y: appeared || reduceMotion ? 0 : 10)
                }
                .scrollIndicators(.hidden)
            } else {
                DailyUnavailableView(kind: .person)
            }
        }
        .onAppear { reveal() }
    }

    private func hero(_ entry: PersonOfTheDayEntry) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Person of the Day")
                .font(.inly(11, weight: .semibold))
                .tracking(2)
                .textCase(.uppercase)
                .foregroundStyle(HubTheme.muted)
            ZStack(alignment: .leading) {
                if !reduceMotion {
                    DailyGlow()
                        .frame(height: nameSize * 1.4)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
                Text(entry.name)
                    .font(.inly(nameSize, weight: .regular))
                    .foregroundStyle(HubTheme.fg)
                    .lineLimit(4)
                    .minimumScaleFactor(0.6)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(entry.years)
                .font(.inly(14, weight: .medium))
                .tracking(0.6)
                .foregroundStyle(HubTheme.muted)
            Text(entry.who)
                .font(.inly(16, weight: .medium))
                .foregroundStyle(HubTheme.fg)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Person of the day. \(entry.name), \(entry.years). \(entry.who).")
    }

    private func quoteBlock(_ quote: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            RoundedRectangle(cornerRadius: 1, style: .continuous)
                .fill(DailyInk.accent)
                .frame(width: 2)
                .padding(.vertical, 2)
            Text("“\(quote)”")
                .font(.inly(17, weight: .regular).italic())
                .foregroundStyle(HubTheme.fg)
                .lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Quote. \(quote)")
    }

    private func sourceRow(_ entry: PersonOfTheDayEntry) -> some View {
        Button {
            // WebPipe everywhere: only https sources the Firewall egress policy allows are opened.
            openURL.callFirewallChecked(entry.sourceURL)
        } label: {
            HStack(spacing: 8) {
                Text("Source")
                    .font(.inly(14, weight: .medium))
                    .foregroundStyle(HubTheme.fg)
                Spacer()
                Text(entry.sourceURL.host?.replacingOccurrences(of: "www.", with: "") ?? "Open")
                    .font(.inly(13, weight: .medium))
                    .foregroundStyle(HubTheme.muted)
                    .lineLimit(1)
                Image(systemName: "arrow.up.right")
                    .font(.inly(11, weight: .semibold))
                    .foregroundStyle(HubTheme.muted)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .hubGlass(.regular, in: RoundedRectangle(cornerRadius: 16, style: .continuous), interactive: true)
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(Color.white.opacity(0.10), lineWidth: 0.5)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Source, \(entry.sourceURL.host ?? "open link")")
        .accessibilityHint("Opens the source in a browser. Uses the network only if you tap.")
    }

    private func reveal() {
        if reduceMotion {
            appeared = true
        } else {
            withAnimation(HubTheme.ease) { appeared = true }
        }
    }
}

/// Compact home-feed pair. Wire into `HomeFeed` via INTEGRATION.md.
struct DailyFeedCards: View {
    var store: DailyStore? = nil
    var date: Date = .now
    var calendar: Calendar = .current
    var onOpen: (DailyKind) -> Void
    /// Hub v6: the share button on a post. nil hides it (Admin never passes it).
    var onShare: ((DailyKind) -> Void)? = nil

    private var resolvedStore: DailyStore { store ?? DailyStore.shared }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(DailyCalendar.feedDateText(for: date, calendar: calendar))
                .font(.inly(11, weight: .medium))
                .tracking(2)
                .textCase(.uppercase)
                .foregroundStyle(HubTheme.muted)
            if let word = resolvedStore.word(on: date, calendar: calendar) {
                DailyFeedCard(
                    kicker: String(localized: "Word of the Day"),
                    title: word.word,
                    detail: word.definition,
                    serif: true,
                    action: {
                        #if INLY_ADMIN
                        onOpen(.word)
                        #else
                        InlyFeedMarkStore.shared.openFromPost("word")
                        #endif
                    },
                    onShare: onShare.map { f in { f(.word) } }
                )
                #if !INLY_ADMIN
                InlyFeedMarkSection(post: "word")
                #endif
            }
            if let person = resolvedStore.person(on: date, calendar: calendar) {
                DailyFeedCard(
                    kicker: String(localized: "Person of the Day"),
                    title: person.name,
                    detail: person.who,
                    serif: true,
                    action: {
                        #if INLY_ADMIN
                        onOpen(.person)
                        #else
                        InlyFeedMarkStore.shared.openFromPost("person")
                        #endif
                    },
                    onShare: onShare.map { f in { f(.person) } },
                    onProfile: {
                        #if !INLY_ADMIN
                        HubV6FeedState.shared.activeProfile = InlyFeedAuthorProfile.from(person: person)
                        #endif
                    }
                )
                #if !INLY_ADMIN
                InlyFeedMarkSection(post: "person")
                #endif
            }
            if calendar.component(.weekday, from: date) == 2 {
                DailyFeedCard(
                    kicker: String(localized: "This week's check-in"),
                    title: "Bloodbook",
                    mark: "LogoBloodbookv2",
                    detail: String(localized: "A short check-in for this week. Take a minute when you're ready."),
                    serif: false,
                    action: { NotificationCenter.default.post(name: .inlyOpenWeeklyCheckIn, object: "open") }
                )
            }
        }
        .padding(.horizontal, 28)
        .padding(.top, 18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
    }
}

struct DailyFeedCard: View {
    var kicker: String
    var title: String
    /// Logos only (Ry, Nov 29): a world card shows its mark in place of the title; the title stays for VoiceOver.
    var mark: String? = nil
    var detail: String
    var serif: Bool
    var action: () -> Void
    /// Hub v6 share button (top right of the post). nil hides it.
    var onShare: (() -> Void)? = nil
    /// Hub v6 profile button (opens the author's native iOS Contact profile in the Feed).
    var onProfile: (() -> Void)? = nil

    var body: some View {
        card
            #if !INLY_ADMIN
            .overlay(alignment: .topTrailing) {
                HStack(spacing: 4) {
                    if let onProfile {
                        Button(action: onProfile) {
                            Image(systemName: "person.crop.circle")
                                .font(.inly(14, weight: .medium))
                                .foregroundStyle(Color.white.opacity(0.85))
                                .frame(width: 32, height: 32)
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .glassEffect(.regular.interactive(), in: Circle())
                        .accessibilityLabel("Open profile")
                        .accessibilityIdentifier("feed.card.openProfile")
                    }
                    if let onShare { HubV6PostShareButton(action: onShare) }
                }
                .padding(.top, 6)
                .padding(.trailing, 6)
            }
            #endif
    }

    private var card: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                Text(kicker)
                    .font(.inly(11, weight: .semibold))
                    .tracking(1.6)
                    .textCase(.uppercase)
                    .foregroundStyle(DailyInk.accent)
                if let mark {
                    Image(mark)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 28, height: 28)
                } else {
                    Text(title)
                        .font(serif ? .inly(26, weight: .regular) : .inly(22, weight: .medium))
                        .foregroundStyle(HubTheme.fg)
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                }
                Text(detail)
                    .font(.inly(15))
                    .foregroundStyle(HubTheme.muted)
                    .lineSpacing(3)
                    .lineLimit(3)
                #if INLY_ADMIN
                SourceTag(info: SourceTags.daily(kicker: kicker))
                #endif
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            #if INLY_ADMIN
            // home-black: #000000 card, separated only by the 0.5 pt hairline below (no grey glass).
            .background(Inly.Color.pfpBlack, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(Color.white.opacity(0.10), lineWidth: 0.5)
            )
            #else
            // Ry, Dec 18 2026, 1:10 AM: "fix all harsh borders". Public Hub cards use soft glass, no outline.
            .glassEffect(.regular.tint(Color.black.opacity(0.35)), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            #endif
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(kicker). \(title). \(detail)")
        #if INLY_ADMIN
        .accessibilityHint("Opens the full entry")
        #else
        .accessibilityHint("Shows this post's comments")
        #endif
        .accessibilityAddTraits(.isButton)
    }
}

struct DailyUnavailableView: View {
    var kind: DailyKind
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(kind.title)
                .font(.inly(32, weight: .regular))
                .foregroundStyle(HubTheme.fg)
            Text("The catalog isn’t on this iPhone yet. Nothing was requested from the network.")
                .font(.inly(16))
                .foregroundStyle(HubTheme.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 28)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .combine)
    }
}

/// Soft crimson bloom behind the display type. Hidden when Reduce Motion is on.
struct DailyGlow: View {
    @State private var pulse = false
    var body: some View {
        RadialGradient(
            colors: [
                InlyPalette.mark.opacity(pulse ? 0.34 : 0.20),
                InlyPalette.deep.opacity(pulse ? 0.18 : 0.08),
                .clear
            ],
            center: UnitPoint(x: 0.2, y: 0.55),
            startRadius: 4,
            endRadius: 180
        )
        .blur(radius: 18)
        .onAppear {
            withAnimation(.easeInOut(duration: 3.6).repeatForever(autoreverses: true)) {
                pulse = true
            }
        }
    }
}
