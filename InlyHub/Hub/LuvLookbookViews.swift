// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Unified LUV house flow remodeled to match Feed v6's Apple-native iOS 26 liquid glass architecture.
// Every frame is shown whole (aspect fit, never cropped, never recoloured: the photograph carries the #690008)
// and carries the CONCEPT chip. No price, no buy, no dates. Public only; Admin keeps its own LUV pages.

#if !INLY_ADMIN
import SwiftUI

/// The CONCEPT chip on every LUV image. White on black glass, so #690008 stays the only red on screen.
struct LuvConceptChip: View {
    var body: some View {
        Text(LuvLookbook.label)
            .font(.inly(10, weight: .semibold))
            .tracking(1.6)
            .foregroundStyle(HubTheme.fg)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Capsule().fill(Color.black.opacity(0.55)))
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.22), lineWidth: 0.5))
            .accessibilityHidden(true)   // the image's own label starts with "LUV concept."
    }
}

/// One concept image, whole, with its chip. `boxAspect` (width / height) letterboxes it on black inside a fixed box
/// so pages of different shapes line up; nil sizes the box to the image itself.
struct LuvConceptFrame: View {
    var look: LuvLook
    var boxAspect: Double? = nil

    var body: some View {
        ZStack {
            HubTheme.bg
            Image(look.asset)
                .resizable()
                .interpolation(.high)
                .aspectRatio(CGFloat(look.aspect), contentMode: .fit)
        }
        .aspectRatio(CGFloat(boxAspect ?? look.aspect), contentMode: .fit)
        .frame(maxWidth: .infinity)
        .overlay(alignment: .topLeading) {
            LuvConceptChip().padding(12)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(look.spokenDescription)
        .accessibilityAddTraits(.isImage)
    }
}

/// Optional contextual banner when entering LUV via a specific hold-menu room.
enum LuvRoomBanner: String, Equatable, Sendable {
    case collections
    case lookbook
    case drops

    var title: String {
        switch self {
        case .collections: "Collections"
        case .lookbook: "Lookbook"
        case .drops: "Drops"
        }
    }

    var line: String {
        switch self {
        case .collections: LuvLookbook.collectionsLine
        case .lookbook: LuvLookbook.lookbookLine
        case .drops: LuvLookbook.dropsLine
        }
    }
}

// MARK: - Unified LUV House Root (Feed v6 Liquid Glass Architecture)

/// Full-bleed LUV house experience anchored behind the floating bottom liquid glass nav bar.
struct LuvHouseRootView<BrandMark: View>: View {
    var initialChapter: LuvChapter = .all
    var roomBanner: LuvRoomBanner? = nil
    var store: LuvHouseStore = .shared
    @ViewBuilder var brandMark: () -> BrandMark

    @State private var initialized = false
    @State private var scrollTarget: LuvLook? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var spring: Animation {
        reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.34, dampingFraction: 0.78)
    }

    var body: some View {
        GeometryReader { geo in
            let W = geo.size.width
            let H = geo.size.height
            let bottomReserve = HubTheme.dockClearance + (store.pinnedLook != nil ? 96 : 16)

            ZStack(alignment: .bottom) {
                // Full-bleed house backdrop anchored to screen edges behind floating nav.
                ZStack {
                    Inly.Color.pfpBlack
                    InlyPointField()
                }
                .ignoresSafeArea()

                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 20) {
                            Color.clear
                                .frame(height: 0)
                                .id("luv-house-top")

                            topHeaderBar

                            chapterFilterRow

                            if let banner = roomBanner {
                                roomBannerCard(banner)
                            }

                            LuvRunwayStrip(
                                looks: LuvLookbook.pages,
                                activeLook: store.inspectingLook ?? store.pinnedLook,
                                onSelect: { look in
                                    HubHaptics.select()
                                    if store.selectedChapter != .all && !store.visibleLooks.contains(look) {
                                        withAnimation(spring) { store.selectedChapter = .all }
                                    }
                                    withAnimation(spring) {
                                        proxy.scrollTo(look, anchor: .top)
                                    }
                                },
                                onInspect: { look in
                                    HubHaptics.select()
                                    withAnimation(spring) {
                                        store.openInspector(for: look, detent: .half)
                                    }
                                }
                            )

                            editorialStream
                        }
                        .padding(.top, 8)
                        .padding(.bottom, 24)
                    }
                    .scrollIndicators(.hidden)
                    .safeAreaInset(edge: .bottom, spacing: 0) {
                        Color.clear
                            .frame(height: bottomReserve)
                            .allowsHitTesting(false)
                    }
                    .onChange(of: scrollTarget) { _, target in
                        guard let target else { return }
                        withAnimation(spring) {
                            proxy.scrollTo(target, anchor: .top)
                        }
                        scrollTarget = nil
                    }
                }

                // Progressive liquid-glass blur scrim behind the floating nav bar (Feed v6 parity).
                luvNavBlurScrim(height: HubTheme.dockClearance + 28)

                // Docked / pinned look compare card floating cleanly above the bottom nav.
                if let pinned = store.pinnedLook, store.inspectingLook == nil {
                    LuvPinnedLookCard(
                        look: pinned,
                        store: store,
                        onInspect: {
                            HubHaptics.select()
                            withAnimation(spring) {
                                store.openInspector(for: pinned, detent: .half)
                            }
                        },
                        onUnpin: {
                            HubHaptics.select()
                            withAnimation(spring) { store.unpin() }
                        }
                    )
                    .padding(.horizontal, 12)
                    .padding(.bottom, HubTheme.dockClearance + 6)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .zIndex(15)
                }

                // Unified draggable Look Inspector sheet anchored to the bottom edge.
                if let inspecting = store.inspectingLook {
                    LuvLookInspectorSheet(
                        look: inspecting,
                        store: store,
                        containerWidth: W,
                        containerHeight: H
                    )
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .zIndex(25)
                }
            }
            .animation(spring, value: store.pinnedLook)
            .animation(spring, value: store.inspectingLook)
        }
        .sheet(item: Binding(
            get: { store.notesSheetLook },
            set: { store.notesSheetLook = $0 }
        )) { look in
            LuvLookNotesSheet(look: look, store: store)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                .presentationBackground(Inly.Color.pfpBlack)
        }
        .onAppear {
            if !initialized {
                initialized = true
                store.selectedChapter = initialChapter
            }
        }
    }

    // MARK: - Top Floating Liquid Glass Header

    private var topHeaderBar: some View {
        GlassEffectContainer(spacing: 10) {
            HStack(spacing: 12) {
                HStack(spacing: 10) {
                    brandMark()
                        .frame(height: 26)
                        .accessibilityLabel("LUV")
                        .accessibilityAddTraits(.isHeader)

                    Text(LuvLookbook.label)
                        .font(.inly(10, weight: .semibold))
                        .tracking(1.6)
                        .foregroundStyle(Color.white.opacity(0.62))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(Color.white.opacity(0.08)))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .glassEffect(.regular.tint(Color.black.opacity(0.35)), in: Capsule())

                Spacer(minLength: 8)

                Menu {
                    Section("Chapters") {
                        ForEach(LuvChapter.allCases) { chapter in
                            Button {
                                HubHaptics.select()
                                withAnimation(spring) { store.selectedChapter = chapter }
                            } label: {
                                if store.selectedChapter == chapter {
                                    Label(chapter.title, systemImage: "checkmark")
                                } else {
                                    Text(chapter.title)
                                }
                            }
                        }
                    }

                    Section("Locked Finals") {
                        Button {
                            HubHaptics.select()
                            withAnimation(spring) {
                                store.openInspector(for: .campaignVoid, detent: .half)
                            }
                        } label: {
                            Label("Plate 07 · The Void", systemImage: "sparkles")
                        }
                        Button {
                            HubHaptics.select()
                            withAnimation(spring) {
                                store.openInspector(for: .campaignStairTrain, detent: .half)
                            }
                        } label: {
                            Label("Plate 09 · Stair Train", systemImage: "sparkles")
                        }
                    }

                    if store.pinnedLook != nil {
                        Section {
                            Button(role: .destructive) {
                                HubHaptics.select()
                                withAnimation(spring) { store.unpin() }
                            } label: {
                                Label("Unpin Pinned Look", systemImage: "pin.slash")
                            }
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Color.white)
                        .frame(width: 40, height: 40)
                }
                .glassEffect(.regular.interactive(), in: Circle())
                .accessibilityLabel("LUV House Options")
                .accessibilityIdentifier("luv.header.menu")
            }
        }
        .padding(.horizontal, 18)
    }

    // MARK: - Chapter Filter Pills

    private var chapterFilterRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    ForEach(LuvChapter.allCases) { chapter in
                        let selected = store.selectedChapter == chapter
                        let savedCount = chapter == .saved ? store.saved.count : 0
                        Button {
                            HubHaptics.select()
                            withAnimation(spring) { store.selectedChapter = chapter }
                        } label: {
                            HStack(spacing: 5) {
                                Text(chapter.title)
                                    .font(.inly(13, weight: selected ? .semibold : .medium))
                                if chapter == .saved && savedCount > 0 {
                                    Text("\(savedCount)")
                                        .font(.inly(11, weight: .semibold).monospacedDigit())
                                        .foregroundStyle(Color.white.opacity(selected ? 0.92 : 0.65))
                                }
                            }
                            .foregroundStyle(Color.white.opacity(selected ? 1 : 0.78))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                        }
                        .buttonStyle(.plain)
                        .glassEffect(
                            selected
                                ? .regular.tint(Color.hubInlyRed.opacity(0.75)).interactive()
                                : .regular.tint(Color.black.opacity(0.32)).interactive(),
                            in: Capsule()
                        )
                        .accessibilityLabel("\(chapter.title) chapter")
                        .accessibilityAddTraits(selected ? .isSelected : [])
                        .accessibilityIdentifier("luv.chapter.\(chapter.rawValue)")
                    }
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 2)
        }
        .scrollClipDisabled()
    }

    // MARK: - Room Status Banner (Collections / Lookbook / Drops)

    private func roomBannerCard(_ banner: LuvRoomBanner) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(banner.title)
                    .font(.inly(12, weight: .semibold))
                    .tracking(1.4)
                    .textCase(.uppercase)
                    .foregroundStyle(Color.hubInlyRed)
                Text(banner.line)
                    .font(.inly(14))
                    .foregroundStyle(Color.white.opacity(0.84))
            }
            Spacer(minLength: 8)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .glassEffect(.regular.tint(Color.black.opacity(0.38)), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .padding(.horizontal, 18)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("luv.room.banner.\(banner.rawValue)")
    }

    // MARK: - Editorial Lookbook Stream

    @ViewBuilder
    private var editorialStream: some View {
        let looks = orderedLooks
        if looks.isEmpty {
            VStack(spacing: 12) {
                Image(systemName: "bookmark")
                    .font(.system(size: 28, weight: .light))
                    .foregroundStyle(Color.white.opacity(0.45))
                Text("No saved plates yet")
                    .font(.inly(15, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.85))
                Text("Tap the bookmark on any LUV concept plate to collect it here.")
                    .font(.inly(13))
                    .foregroundStyle(Color.white.opacity(0.55))
                    .multilineTextAlignment(.center)
                Button {
                    HubHaptics.select()
                    withAnimation(spring) { store.selectedChapter = .all }
                } label: {
                    Text("Browse All Plates")
                        .font(.inly(13, weight: .semibold))
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 9)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.tint(Color.hubInlyRed.opacity(0.75)).interactive(), in: Capsule())
                .padding(.top, 4)
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 28)
            .padding(.vertical, 48)
        } else {
            LazyVStack(spacing: 26) {
                ForEach(looks) { look in
                    LuvLookCardView(
                        look: look,
                        store: store,
                        onInspect: {
                            HubHaptics.select()
                            withAnimation(spring) {
                                store.openInspector(for: look, detent: .half)
                            }
                        },
                        onOpenNotes: {
                            HubHaptics.select()
                            store.notesSheetLook = look
                        }
                    )
                    .id(look)
                }
            }
        }
    }

    /// Ensures Drops leads with Plate 07 (dropsConcept) and main LUV leads with Plate 09 (hero) when on All.
    private var orderedLooks: [LuvLook] {
        var list = store.visibleLooks
        if roomBanner == .drops, let idx = list.firstIndex(of: LuvLookbook.dropsConcept), idx != 0 {
            list.remove(at: idx)
            list.insert(LuvLookbook.dropsConcept, at: 0)
        } else if roomBanner == nil, store.selectedChapter == .all,
                  let idx = list.firstIndex(of: LuvLookbook.hero), idx != 0 {
            list.remove(at: idx)
            list.insert(LuvLookbook.hero, at: 0)
        }
        return list
    }

    /// Progressive liquid-glass blur scrim behind the floating nav bar, matching Feed v6's `feedNavBlurScrim`.
    private func luvNavBlurScrim(height: CGFloat) -> some View {
        Rectangle()
            .fill(.ultraThinMaterial)
            .mask(
                LinearGradient(stops: [
                    .init(color: .clear, location: 0),
                    .init(color: .black.opacity(0.45), location: 0.4),
                    .init(color: .black, location: 0.8),
                    .init(color: .black, location: 1),
                ], startPoint: .top, endPoint: .bottom)
            )
            .frame(height: max(0, height))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

extension LuvHouseRootView where BrandMark == AnyView {
    init(initialChapter: LuvChapter = .all, roomBanner: LuvRoomBanner? = nil, store: LuvHouseStore = .shared) {
        self.initialChapter = initialChapter
        self.roomBanner = roomBanner
        self.store = store
        self.brandMark = {
            AnyView(
                Image("LogoLUVv2")
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
            )
        }
    }
}

// MARK: - Runway / Chapter Strip (Echoing Feed v6 Stories Rail)

struct LuvRunwayStrip: View {
    let looks: [LuvLook]
    let activeLook: LuvLook?
    let onSelect: (LuvLook) -> Void
    let onInspect: (LuvLook) -> Void

    private let thumbSize: CGFloat = 62

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: 14) {
                ForEach(looks) { look in
                    let highlighted = look == activeLook || look.isLockedFinal
                    Button {
                        onSelect(look)
                    } label: {
                        VStack(spacing: 6) {
                            ZStack {
                                Circle().fill(HubTheme.bg)
                                Image(look.asset)
                                    .resizable()
                                    .interpolation(.high)
                                    .aspectRatio(contentMode: .fit)
                                    .padding(4)
                            }
                            .frame(width: thumbSize, height: thumbSize)
                            .clipShape(Circle())
                            .padding(3.5)
                            .overlay {
                                Circle().strokeBorder(
                                    highlighted ? Color.hubInlyRed : Color.white.opacity(0.24),
                                    lineWidth: highlighted ? 2.5 : 1.5
                                )
                            }

                            Text(look.shortNumber)
                                .font(.inly(11, weight: look.isLockedFinal ? .semibold : .medium).monospacedDigit())
                                .foregroundStyle(Color.white.opacity(highlighted ? 0.92 : 0.68))
                        }
                    }
                    .buttonStyle(.plain)
                    .simultaneousGesture(
                        LongPressGesture(minimumDuration: 0.35).onEnded { _ in
                            onInspect(look)
                        }
                    )
                    .accessibilityLabel("\(look.plateCode), \(look.editorialTitle)")
                    .accessibilityIdentifier("luv.runway.\(look.shortNumber)")
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 2)
        }
        .scrollClipDisabled()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("luv.runway.strip")
    }
}

// MARK: - Editorial Feed-Style Look Card (Zero Heavy Outer Borders)

struct LuvLookCardView: View {
    let look: LuvLook
    var store: LuvHouseStore
    let onInspect: () -> Void
    let onOpenNotes: () -> Void

    var body: some View {
        let liked = store.isLiked(look)
        let saved = store.isSaved(look)
        let pinned = store.pinnedLook == look
        let likeCount = store.likeCount(for: look)
        let saveCount = store.saveCount(for: look)
        let noteCount = store.noteCount(for: look)
        let notes = store.notes(for: look)

        VStack(alignment: .leading, spacing: 10) {
            // Card Header (Feed v6 parity: avatar, title, tag, native "..." menu top right).
            HStack(spacing: 10) {
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [Color.hubInlyRed.opacity(0.85), Color.white.opacity(0.14)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 34, height: 34)
                    .overlay {
                        Text(look.shortNumber)
                            .font(.inly(11, weight: .semibold).monospacedDigit())
                            .foregroundStyle(Color.white)
                    }
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 6) {
                        Text(look.editorialTitle)
                            .font(.inly(14, weight: .semibold))
                            .foregroundStyle(Color.white)
                            .lineLimit(1)
                    }
                    Text("\(look.plateCode) · \(look.silhouetteTag)")
                        .font(.inly(12))
                        .foregroundStyle(Color.white.opacity(0.56))
                        .lineLimit(1)
                }

                Spacer(minLength: 8)

                Menu {
                    Button {
                        onInspect()
                    } label: {
                        Label("Inspect Plate", systemImage: "arrow.up.left.and.arrow.down.right")
                    }
                    Button {
                        HubHaptics.select()
                        store.togglePin(look)
                    } label: {
                        Label(pinned ? "Unpin Look" : "Pin to Compare", systemImage: pinned ? "pin.slash" : "pin")
                    }
                    Button {
                        HubHaptics.select()
                        store.toggleSave(look)
                    } label: {
                        Label(saved ? "Remove from Saved" : "Save Plate", systemImage: saved ? "bookmark.slash" : "bookmark")
                    }
                    Button {
                        onOpenNotes()
                    } label: {
                        Label("Look Notes", systemImage: "note.text")
                    }
                    ShareLink(item: look.shareSummary) {
                        Label("Share Concept", systemImage: "square.and.arrow.up")
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.72))
                        .frame(width: 34, height: 34)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Options for \(look.editorialTitle)")
                .accessibilityIdentifier("luv.card.menu.\(look.shortNumber)")
            }
            .padding(.horizontal, 18)

            // Full-width rounded high-resolution concept plate (uncropped, zero heavy outer border).
            Button(action: onInspect) {
                LuvConceptFrame(look: look)
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 14)
            .accessibilityHint("Opens full look inspector")
            .accessibilityIdentifier("luv.card.plate.\(look.shortNumber)")

            // Editorial study caption.
            Text(look.editorialNote)
                .font(.inly(13.5))
                .foregroundStyle(Color.white.opacity(0.78))
                .lineSpacing(2)
                .padding(.horizontal, 18)

            // Feed v6 Action Row: Heart, Notes/Marks, Save, Pin on left; Share on far right. Real 0-based counts.
            HStack(spacing: 18) {
                Button {
                    HubHaptics.select()
                    withAnimation(.easeOut(duration: 0.15)) { store.toggleLike(look) }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: liked ? "heart.fill" : "heart")
                            .font(.system(size: 16, weight: .regular))
                            .foregroundStyle(liked ? Color.hubInlyRed : Color.white.opacity(0.75))
                        Text("\(likeCount)")
                            .font(.inly(13, weight: .medium).monospacedDigit())
                            .foregroundStyle(liked ? Color.hubInlyRed : Color.white.opacity(0.72))
                    }
                    .frame(minHeight: 34)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(liked ? "Unlike, \(likeCount)" : "Like, \(likeCount)")
                .accessibilityIdentifier("luv.card.like.\(look.shortNumber)")

                Button(action: onOpenNotes) {
                    HStack(spacing: 5) {
                        Image(systemName: "bubble.left")
                            .font(.system(size: 15.5, weight: .regular))
                            .foregroundStyle(noteCount > 0 ? Color.white : Color.white.opacity(0.75))
                        Text("\(noteCount)")
                            .font(.inly(13, weight: .medium).monospacedDigit())
                            .foregroundStyle(noteCount > 0 ? Color.white : Color.white.opacity(0.72))
                    }
                    .frame(minHeight: 34)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Notes, \(noteCount)")
                .accessibilityIdentifier("luv.card.notes.\(look.shortNumber)")

                Button {
                    HubHaptics.select()
                    withAnimation(.easeOut(duration: 0.15)) { store.toggleSave(look) }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: saved ? "bookmark.fill" : "bookmark")
                            .font(.system(size: 15.5, weight: .regular))
                            .foregroundStyle(saved ? Color.hubInlyRed : Color.white.opacity(0.75))
                        Text("\(saveCount)")
                            .font(.inly(13, weight: .medium).monospacedDigit())
                            .foregroundStyle(saved ? Color.hubInlyRed : Color.white.opacity(0.72))
                    }
                    .frame(minHeight: 34)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(saved ? "Unsave, \(saveCount)" : "Save, \(saveCount)")
                .accessibilityIdentifier("luv.card.save.\(look.shortNumber)")

                Button {
                    HubHaptics.select()
                    withAnimation(.easeOut(duration: 0.15)) { store.togglePin(look) }
                } label: {
                    Image(systemName: pinned ? "pin.fill" : "pin")
                        .font(.system(size: 15, weight: .regular))
                        .foregroundStyle(pinned ? Color.hubInlyRed : Color.white.opacity(0.72))
                        .frame(minWidth: 30, minHeight: 34)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(pinned ? "Unpin look" : "Pin look to compare")
                .accessibilityIdentifier("luv.card.pin.\(look.shortNumber)")

                Spacer(minLength: 4)

                ShareLink(item: look.shareSummary) {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 16, weight: .regular))
                        .foregroundStyle(Color.white.opacity(0.75))
                        .frame(minWidth: 34, minHeight: 34, alignment: .trailing)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Share \(look.editorialTitle)")
                .accessibilityIdentifier("luv.card.share.\(look.shortNumber)")
            }
            .padding(.horizontal, 18)

            // Latest local atelier note preview when present.
            if let latest = notes.first {
                Button(action: onOpenNotes) {
                    HStack(spacing: 8) {
                        Image(systemName: "note.text")
                            .font(.system(size: 12))
                            .foregroundStyle(Color.hubInlyRed)
                        Text(latest.text)
                            .font(.inly(13))
                            .foregroundStyle(Color.white.opacity(0.72))
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white.opacity(0.06)))
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 18)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("luv.card.\(look.shortNumber)")
    }
}

// MARK: - Unified Draggable Look Inspector Sheet (Feed v6 Detents + Zoom)

struct LuvLookInspectorSheet: View {
    let look: LuvLook
    var store: LuvHouseStore
    let containerWidth: CGFloat
    let containerHeight: CGFloat

    @State private var dragOffset: CGFloat = 0
    @State private var zoomScale: CGFloat = 1
    @State private var lastZoomScale: CGFloat = 1
    @State private var panOffset: CGSize = .zero
    @State private var lastPanOffset: CGSize = .zero
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var spring: Animation {
        reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.34, dampingFraction: 0.78)
    }

    private var baseHeight: CGFloat {
        containerHeight * CGFloat(store.inspectorDetent.heightFraction)
    }

    private var currentHeight: CGFloat {
        max(160, min(containerHeight * 0.94, baseHeight - dragOffset))
    }

    private var currentScale: Double {
        Double(currentHeight / max(1, containerHeight))
    }

    private var actionReveal: Double {
        LuvHouseFlowPolicy.actionReveal(sheetScale: currentScale)
    }

    var body: some View {
        let shape = UnevenRoundedRectangle(
            topLeadingRadius: 28,
            bottomLeadingRadius: 0,
            bottomTrailingRadius: 0,
            topTrailingRadius: 28,
            style: .continuous
        )

        ZStack(alignment: .bottom) {
            Color.black.opacity(0.45 * min(1, currentScale))
                .ignoresSafeArea()
                .onTapGesture {
                    withAnimation(spring) { store.closeInspector() }
                }

            VStack(spacing: 0) {
                // Draggable top pill grabber (turns #690008 Inly Red while dragging).
                VStack(spacing: 10) {
                    Capsule()
                        .fill(dragOffset != 0 ? Color.hubInlyRed : Color.white.opacity(0.45))
                        .frame(width: 40, height: 5)
                        .padding(.top, 10)

                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(look.plateCode)
                                .font(.inly(11, weight: .semibold))
                                .tracking(1.4)
                                .foregroundStyle(Color.hubInlyRed)
                            Text(look.editorialTitle)
                                .font(.inly(16, weight: .semibold))
                                .foregroundStyle(Color.white)
                                .lineLimit(1)
                        }

                        Spacer(minLength: 8)

                        HStack(spacing: 8) {
                            Button {
                                HubHaptics.select()
                                resetZoom()
                                withAnimation(spring) { store.stepInspector(delta: -1) }
                            } label: {
                                Image(systemName: "chevron.left")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(Color.white)
                                    .frame(width: 32, height: 32)
                            }
                            .buttonStyle(.plain)
                            .glassEffect(.regular.interactive(), in: Circle())
                            .accessibilityLabel("Previous plate")

                            Button {
                                HubHaptics.select()
                                resetZoom()
                                withAnimation(spring) { store.stepInspector(delta: 1) }
                            } label: {
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(Color.white)
                                    .frame(width: 32, height: 32)
                            }
                            .buttonStyle(.plain)
                            .glassEffect(.regular.interactive(), in: Circle())
                            .accessibilityLabel("Next plate")

                            Button {
                                HubHaptics.select()
                                withAnimation(spring) { store.closeInspector() }
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(Color.white)
                                    .frame(width: 32, height: 32)
                            }
                            .buttonStyle(.plain)
                            .glassEffect(.regular.interactive(), in: Circle())
                            .accessibilityLabel("Close look inspector")
                        }
                    }
                    .padding(.horizontal, 18)
                }
                .contentShape(Rectangle())
                .gesture(sheetDragGesture)

                // Zoomable full-resolution concept plate (uncropped at 1x, pinch up to 3x).
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        LuvConceptFrame(look: look)
                            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                            .scaleEffect(zoomScale)
                            .offset(panOffset)
                            .gesture(
                                MagnifyGesture()
                                    .onChanged { value in
                                        zoomScale = min(3.0, max(1.0, lastZoomScale * value.magnification))
                                    }
                                    .onEnded { _ in
                                        lastZoomScale = zoomScale
                                        if zoomScale <= 1.02 { resetZoom() }
                                    }
                            )
                            .simultaneousGesture(
                                DragGesture()
                                    .onChanged { value in
                                        guard zoomScale > 1.02 else { return }
                                        panOffset = CGSize(
                                            width: lastPanOffset.width + value.translation.width,
                                            height: lastPanOffset.height + value.translation.height
                                        )
                                    }
                                    .onEnded { _ in
                                        lastPanOffset = panOffset
                                    }
                            )
                            .onTapGesture(count: 2) {
                                withAnimation(spring) {
                                    if zoomScale > 1.05 {
                                        resetZoom()
                                    } else {
                                        zoomScale = 2.0
                                        lastZoomScale = 2.0
                                    }
                                }
                            }
                            .padding(.horizontal, 14)
                            .padding(.top, 10)

                        // Editorial details & geometry metadata.
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 8) {
                                Text(look.silhouetteTag)
                                    .font(.inly(11, weight: .semibold))
                                    .foregroundStyle(Color.white.opacity(0.88))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(Capsule().fill(Color.white.opacity(0.1)))

                                Text(look.aspectLabel)
                                    .font(.inly(11, weight: .medium).monospacedDigit())
                                    .foregroundStyle(Color.white.opacity(0.62))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(Capsule().fill(Color.white.opacity(0.06)))

                                Spacer(minLength: 0)

                                Button {
                                    HubHaptics.select()
                                    withAnimation(spring) {
                                        store.inspectorDetent = store.inspectorDetent == .full ? .half : .full
                                    }
                                } label: {
                                    Image(systemName: store.inspectorDetent == .full
                                          ? "arrow.down.right.and.arrow.up.left"
                                          : "arrow.up.left.and.arrow.down.right")
                                        .font(.system(size: 13, weight: .medium))
                                        .foregroundStyle(Color.white.opacity(0.8))
                                        .frame(width: 32, height: 32)
                                }
                                .buttonStyle(.plain)
                                .glassEffect(.regular.interactive(), in: Circle())
                                .accessibilityLabel(store.inspectorDetent == .full ? "Half height" : "Full height")
                            }

                            Text(look.editorialNote)
                                .font(.inly(14))
                                .foregroundStyle(Color.white.opacity(0.82))
                                .lineSpacing(2)
                        }
                        .padding(.horizontal, 18)

                        // Secondary action row: fades & collapses smoothly as sheet scales down (Feed v6 parity).
                        if actionReveal > 0.05 {
                            inspectorActionBar
                                .opacity(actionReveal)
                                .scaleEffect(y: max(0.01, actionReveal), anchor: .top)
                                .padding(.horizontal, 18)
                                .padding(.top, 2)
                        }
                    }
                    .padding(.bottom, HubTheme.dockClearance + 24)
                }
                .scrollIndicators(.hidden)
            }
            .frame(width: containerWidth, height: currentHeight)
            .background {
                shape.fill(Color.black.opacity(0.62))
                    .glassEffect(.regular.tint(Color.black.opacity(0.45)), in: shape)
            }
            .clipShape(shape)
            .ignoresSafeArea(edges: .bottom)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("luv.inspector.sheet")
    }

    private var inspectorActionBar: some View {
        let liked = store.isLiked(look)
        let saved = store.isSaved(look)
        let pinned = store.pinnedLook == look
        return GlassEffectContainer(spacing: 10) {
            HStack(spacing: 10) {
                Button {
                    HubHaptics.select()
                    withAnimation(.easeOut(duration: 0.15)) { store.toggleLike(look) }
                } label: {
                    Label("\(store.likeCount(for: look))", systemImage: liked ? "heart.fill" : "heart")
                        .font(.inly(13, weight: .semibold).monospacedDigit())
                        .foregroundStyle(liked ? Color.hubInlyRed : Color.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: Capsule())

                Button {
                    HubHaptics.select()
                    withAnimation(.easeOut(duration: 0.15)) { store.toggleSave(look) }
                } label: {
                    Label(saved ? "Saved" : "Save", systemImage: saved ? "bookmark.fill" : "bookmark")
                        .font(.inly(13, weight: .semibold))
                        .foregroundStyle(saved ? Color.hubInlyRed : Color.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: Capsule())

                Button {
                    HubHaptics.select()
                    store.notesSheetLook = look
                } label: {
                    Label("\(store.noteCount(for: look))", systemImage: "bubble.left")
                        .font(.inly(13, weight: .semibold).monospacedDigit())
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: Capsule())

                Spacer(minLength: 0)

                Button {
                    HubHaptics.select()
                    withAnimation(spring) { store.togglePin(look) }
                } label: {
                    Image(systemName: pinned ? "pin.fill" : "pin")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(pinned ? Color.hubInlyRed : Color.white)
                        .frame(width: 36, height: 36)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: Circle())
                .accessibilityLabel(pinned ? "Unpin look" : "Pin look")

                ShareLink(item: look.shareSummary) {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Color.white)
                        .frame(width: 36, height: 36)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: Circle())
            }
        }
    }

    private var sheetDragGesture: some Gesture {
        DragGesture(minimumDistance: 6)
            .onChanged { value in
                dragOffset = value.translation.height
            }
            .onEnded { value in
                let projectedHeight = baseHeight - value.predictedEndTranslation.height * 0.35 - value.translation.height * 0.65
                let projectedFraction = Double(projectedHeight / max(1, containerHeight))
                withAnimation(spring) {
                    dragOffset = 0
                    if projectedFraction < 0.34 || value.translation.height > 150 {
                        store.closeInspector()
                    } else {
                        store.inspectorDetent = LuvHouseFlowPolicy.nearestDetent(heightFraction: projectedFraction)
                    }
                }
            }
    }

    private func resetZoom() {
        zoomScale = 1
        lastZoomScale = 1
        panOffset = .zero
        lastPanOffset = .zero
    }
}

// MARK: - Docked / Pinned Look Compare Pill (Hovering Above Floating Nav)

struct LuvPinnedLookCard: View {
    let look: LuvLook
    var store: LuvHouseStore
    let onInspect: () -> Void
    let onUnpin: () -> Void

    @State private var swipeX: CGFloat = 0
    @State private var dragY: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var spring: Animation {
        reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.34, dampingFraction: 0.78)
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        let cardHeight = max(68, 76 - dragY * 0.3)
        let reveal = LuvHouseFlowPolicy.dockActionReveal(cardHeight: Double(cardHeight + 48))

        HStack(spacing: 12) {
            ZStack {
                HubTheme.bg
                Image(look.asset)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
            }
            .frame(width: 52, height: 52)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Image(systemName: "pin.fill")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Color.hubInlyRed)
                    Text(look.plateCode)
                        .font(.inly(11, weight: .semibold))
                        .tracking(1.1)
                        .foregroundStyle(Color.hubInlyRed)
                }
                Text(look.editorialTitle)
                    .font(.inly(14, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            if reveal > 0.05 {
                Button(action: onInspect) {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color.white)
                        .frame(width: 32, height: 32)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: Circle())
                .opacity(reveal)
                .accessibilityLabel("Inspect pinned look")
            }

            Button(action: onUnpin) {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.85))
                    .frame(width: 32, height: 32)
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: Circle())
            .accessibilityLabel("Unpin look")
            .accessibilityIdentifier("luv.pinned.close")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(height: cardHeight)
        .background {
            shape.fill(Color.black.opacity(0.56))
                .glassEffect(.regular.tint(Color.black.opacity(0.42)), in: shape)
        }
        .clipShape(shape)
        .offset(x: swipeX, y: max(0, dragY))
        .contentShape(shape)
        .onTapGesture(perform: onInspect)
        .gesture(
            DragGesture(minimumDistance: 8)
                .onChanged { value in
                    if abs(value.translation.width) > abs(value.translation.height) * 1.2 {
                        swipeX = value.translation.width
                        dragY = 0
                    } else {
                        dragY = max(0, value.translation.height)
                        swipeX = 0
                    }
                }
                .onEnded { value in
                    let flungX = abs(value.translation.width) > 80 || abs(value.predictedEndTranslation.width) > 180
                    let flungDown = value.translation.height > 48 || value.predictedEndTranslation.height > 160
                    withAnimation(spring) {
                        swipeX = 0
                        dragY = 0
                        if flungX || flungDown {
                            onUnpin()
                        }
                    }
                }
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("luv.pinned.card")
    }
}

// MARK: - Native iOS 26 Notes-Style Look Notes Sheet

struct LuvLookNotesSheet: View {
    let look: LuvLook
    var store: LuvHouseStore

    @State private var draft = ""
    @State private var previousDraft = ""
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focused: Bool

    private var canSave: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(spacing: 0) {
            // Floating liquid glass Notes-style top controls (back, undo, done check).
            GlassEffectContainer(spacing: 10) {
                HStack(spacing: 10) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Color.white)
                            .frame(width: 36, height: 36)
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.regular.interactive(), in: Circle())
                    .accessibilityLabel("Close notes")

                    VStack(alignment: .leading, spacing: 1) {
                        Text(look.plateCode)
                            .font(.inly(11, weight: .semibold))
                            .tracking(1.2)
                            .foregroundStyle(Color.hubInlyRed)
                        Text(look.editorialTitle)
                            .font(.inly(14, weight: .semibold))
                            .foregroundStyle(Color.white)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 8)

                    if !previousDraft.isEmpty || !draft.isEmpty {
                        Button {
                            let temp = draft
                            draft = previousDraft
                            previousDraft = temp
                        } label: {
                            Image(systemName: "arrow.uturn.backward")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(Color.white.opacity(0.85))
                                .frame(width: 36, height: 36)
                        }
                        .buttonStyle(.plain)
                        .glassEffect(.regular.interactive(), in: Circle())
                        .accessibilityLabel("Undo note edit")
                    }

                    Button {
                        saveNote()
                    } label: {
                        Image(systemName: "checkmark")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(Color.white)
                            .frame(width: 36, height: 36)
                    }
                    .buttonStyle(.plain)
                    .disabled(!canSave)
                    .glassEffect(
                        canSave
                            ? .regular.tint(Color.hubInlyRed.opacity(0.85)).interactive()
                            : .regular.tint(Color.black.opacity(0.35)),
                        in: Circle()
                    )
                    .accessibilityLabel("Save note")
                    .accessibilityIdentifier("luv.notes.save")
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 16)
            .padding(.bottom, 12)

            // Clean writing canvas.
            TextField("Write an atelier note on this plate...", text: $draft, axis: .vertical)
                .focused($focused)
                .font(.inly(15))
                .foregroundStyle(Color.white)
                .tint(Color.hubInlyRed)
                .lineLimit(3...8)
                .padding(14)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white.opacity(0.06)))
                .padding(.horizontal, 18)
                .onChange(of: draft) { old, _ in
                    if previousDraft.isEmpty && !old.isEmpty {
                        previousDraft = old
                    }
                }

            // Saved on-device notes for this plate.
            let notes = store.notes(for: look)
            ScrollView {
                if notes.isEmpty {
                    Text("No notes on \(look.plateCode) yet.")
                        .font(.inly(13))
                        .foregroundStyle(Color.white.opacity(0.45))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 20)
                        .padding(.top, 18)
                } else {
                    LazyVStack(spacing: 10) {
                        ForEach(notes) { note in
                            HStack(alignment: .top, spacing: 10) {
                                Text(note.text)
                                    .font(.inly(14))
                                    .foregroundStyle(Color.white.opacity(0.88))
                                    .frame(maxWidth: .infinity, alignment: .leading)

                                Button {
                                    HubHaptics.select()
                                    withAnimation(.easeOut(duration: 0.15)) {
                                        store.deleteNote(id: note.id, for: look)
                                    }
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.system(size: 13))
                                        .foregroundStyle(Color.white.opacity(0.5))
                                        .frame(width: 30, height: 30)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Delete note")
                            }
                            .padding(12)
                            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.06)))
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 14)
                }
            }
            .scrollIndicators(.hidden)
        }
        .background(Inly.Color.pfpBlack.ignoresSafeArea())
        .onAppear { focused = true }
    }

    private func saveNote() {
        guard canSave else { return }
        HubHaptics.select()
        store.addNote(draft, for: look)
        previousDraft = draft
        draft = ""
    }
}

// MARK: - Public LUV Entry Pages (Preserving All Existing Call Sites)

/// LUV's own page: unified Feed-v6 liquid glass house flow leading with the stair train final.
struct LuvHeroPage: View {
    var body: some View {
        LuvHouseRootView(initialChapter: .all, roomBanner: nil)
    }
}

/// Collections room (hold LUV -> Collections): unified liquid glass house with honest Collections status.
struct LuvCollectionsPage: View {
    var body: some View {
        LuvHouseRootView(initialChapter: .all, roomBanner: .collections)
    }
}

/// Lookbook room (hold LUV -> Lookbook): full editorial stream & runway strip across all 8 concept plates.
struct LuvLookbookPage: View {
    var body: some View {
        LuvHouseRootView(initialChapter: .all, roomBanner: .lookbook)
    }
}

/// Drops room (hold LUV -> Drops): leads with Plate 07 (The Void) and the honest line that no drop is out yet.
struct LuvDropsPage: View {
    var body: some View {
        LuvHouseRootView(initialChapter: .campaign, roomBanner: .drops)
    }
}
#endif
