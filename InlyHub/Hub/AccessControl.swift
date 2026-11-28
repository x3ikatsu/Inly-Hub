// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// On-device access choices, a pre-permission explainer, and an access log. No network.

import SwiftData
import SwiftUI

enum InlyCapability: String, CaseIterable, Identifiable, Sendable {
    case health, photos, camera, microphone, journal

    var id: String { rawValue }

    var title: String {
        switch self {
        case .health: return "Apple Health"
        case .photos: return "Photos"
        case .camera: return "Camera"
        case .microphone: return "Microphone"
        case .journal: return "Journal"
        }
    }

    var symbol: String {
        switch self {
        case .health: return "heart"
        case .photos: return "photo.on.rectangle"
        case .camera: return "camera"
        case .microphone: return "mic"
        case .journal: return "book"
        }
    }

    var explainer: String {
        switch self {
        case .health:
            return "Inly SI can read recent sleep and movement from Apple Health on this iPhone, and can save a State of Mind entry if you ask. It does not send Health data anywhere."
        case .photos:
            return "Inly SI can look at the photos or videos you pick, so it can talk about them with you. It uses Apple's picker, not your full library."
        case .camera:
            return "Inly SI can take a photo you choose to send in the chat. The picture stays on this iPhone unless you share it yourself."
        case .microphone:
            return "Inly SI can listen on this iPhone so it can turn your speech into text, on the device. Nothing is sent away to be transcribed."
        case .journal:
            return "Inly SI can save a line to your journal on this iPhone when you ask it to. Your journal does not leave the device."
        }
    }

    var activityLine: String {
        switch self {
        case .health: return "Reading Apple Health"
        case .photos: return "Opening photos you pick"
        case .camera: return "Using the camera"
        case .microphone: return "Listening on this iPhone"
        case .journal: return "Saving to your journal"
        }
    }
}

enum InlyAccessStore {
    private static func key(_ cap: InlyCapability) -> String { "inly.access.\(cap.rawValue)" }

    static func choice(for cap: InlyCapability) -> InlyAccessChoice {
        let raw = UserDefaults.standard.string(forKey: key(cap)) ?? ""
        if let value = InlyAccessChoice(rawValue: raw) { return value }
        #if INLY_ADMIN
        return cap == .photos ? .always : .ask
        #else
        // Ry, 26 Nov 2026: new users start on "Ask each time" for Photos too, like everything else.
        // Existing users keep what they had: see settlePhotosDefault().
        return .ask
        #endif
    }

    #if !INLY_ADMIN
    static let photosDefaultMarker = "inly.access.photosDefaultAsk.v1"

    /// Runs once per install, at launch, before anything reads Settings › Access. Until this build Photos had no
    /// stored choice and fell back to Always. Someone who already used Inly and never touched Photos keeps Always
    /// (it is written down for them, so nothing changes for them); a saved choice is never touched; a new install
    /// gets the new default, Ask each time.
    static func settlePhotosDefault(_ d: UserDefaults = .standard) {
        guard !d.bool(forKey: photosDefaultMarker) else { return }
        if d.string(forKey: key(.photos)) == nil, InlyTutorialMemory.opening(d) == .returning {
            d.set(InlyAccessChoice.always.rawValue, forKey: key(.photos))
        }
        d.set(true, forKey: photosDefaultMarker)
    }
    #endif

    static func set(_ cap: InlyCapability, to choice: InlyAccessChoice) {
        UserDefaults.standard.set(choice.rawValue, forKey: key(cap))
    }

    static func allows(_ cap: InlyCapability) -> Bool { choice(for: cap) == .always }
    static func needsAsk(_ cap: InlyCapability) -> Bool { choice(for: cap) == .ask }
    static func isOff(_ cap: InlyCapability) -> Bool { choice(for: cap) == .off }

    static func apply(to policy: inout ToolPolicy) {
        policy.healthAccess = choice(for: .health)
        policy.journalAccess = choice(for: .journal)
        policy.photosAccess = choice(for: .photos)
        policy.cameraAccess = choice(for: .camera)
        policy.microphoneAccess = choice(for: .microphone)
    }
}

@Model
final class AccessLogEntry {
    @Attribute(.unique) var id: UUID
    var date: Date
    var capabilityRaw: String
    var detail: String

    init(id: UUID = UUID(), date: Date = .now, capability: InlyCapability, detail: String) {
        self.id = id
        self.date = date
        self.capabilityRaw = capability.rawValue
        self.detail = detail
    }

    var capability: InlyCapability { InlyCapability(rawValue: capabilityRaw) ?? .journal }
}

enum AccessLog {
    static func record(_ capability: InlyCapability, detail: String, in context: ModelContext) {
        context.insert(AccessLogEntry(capability: capability, detail: detail))
        try? context.save()
    }

    static func all(in context: ModelContext) -> [AccessLogEntry] {
        let descriptor = FetchDescriptor<AccessLogEntry>(sortBy: [SortDescriptor(\.date, order: .reverse)])
        return (try? context.fetch(descriptor)) ?? []
    }

    static func clear(in context: ModelContext) {
        try? context.delete(model: AccessLogEntry.self)
        try? context.save()
    }
}

#if !INLY_ADMIN
/// Glass review shown before an iOS permission prompt, or before a tool when the choice is Ask each time.
struct AccessExplainer: View {
    var capability: InlyCapability
    var onContinue: () -> Void
    var onNotNow: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                Image(systemName: capability.symbol)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(HubTheme.mark)
                Text(capability.title)
                    .font(.inly(17, weight: .semibold))
                    .foregroundStyle(HubTheme.fg)
            }
            Text(capability.explainer)
                .font(.inly(16))
                .foregroundStyle(HubTheme.fg)
                .fixedSize(horizontal: false, vertical: true)
            Text("Stays on this iPhone.")
                .font(.inly(13, weight: .medium))
                .foregroundStyle(HubTheme.muted)
            HStack(spacing: 12) {
                Button("Not now", action: onNotNow)
                    .font(.inly(16, weight: .medium))
                    .foregroundStyle(HubTheme.muted)
                    .buttonStyle(HubPressStyle())
                Spacer()
                Button("Continue", action: onContinue)
                    .font(.inly(16, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .background(HubTheme.mark, in: Capsule())
                    .buttonStyle(HubPressStyle())
            }
        }
        .padding(20)
        .hubGlass(.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .padding(.horizontal, 20)
        .accessibilityElement(children: .contain)
    }
}
#endif

struct AccessConfirmCard: View {
    var tool: CompanionToolName
    var detail: String
    var onConfirm: () -> Void
    var onCancel: () -> Void

    private var title: String {
        switch tool {
        case .healthSummary: return "Read Apple Health?"
        case .saveJournal: return "Save this to your journal?"
        case .saveStateOfMind: return "Save this to Apple Health?"
        default: return "Allow this?"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.inly(16, weight: .semibold))
                .foregroundStyle(HubTheme.fg)
            if !detail.isEmpty {
                Text(detail)
                    .font(.inly(15))
                    .foregroundStyle(HubTheme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text("Stays on this iPhone.")
                .font(.inly(13, weight: .medium))
                .foregroundStyle(HubTheme.muted)
            HStack(spacing: 12) {
                Button("Not now", action: onCancel)
                    .font(.inly(15, weight: .medium))
                    .foregroundStyle(HubTheme.muted)
                    .buttonStyle(HubPressStyle())
                Spacer()
                Button("Allow", action: onConfirm)
                    .font(.inly(15, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(HubTheme.mark, in: Capsule())
                    .buttonStyle(HubPressStyle())
            }
        }
        .padding(16)
        .hubGlass(.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

struct AccessLogView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \AccessLogEntry.date, order: .reverse) private var entries: [AccessLogEntry]
    @State private var confirmClear = false

    var body: some View {
        List {
            if entries.isEmpty {
                Text("Nothing has been recorded yet. When Inly SI reads Health, uses a tool, or saves to your journal, it will show up here.")
                    .font(.inly(16))
                    .foregroundStyle(HubTheme.muted)
                    .listRowBackground(Color.clear)
            } else {
                ForEach(entries) { entry in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(entry.capability.title)
                            .font(.inly(16, weight: .medium))
                            .foregroundStyle(HubTheme.fg)
                        Text(entry.detail)
                            .font(.inly(14))
                            .foregroundStyle(HubTheme.muted)
                        Text(entry.date, format: .dateTime.month().day().hour().minute())
                            .font(.inly(12))
                            .foregroundStyle(HubTheme.dim)
                    }
                    .listRowBackground(Color.white.opacity(0.04))
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(HubTheme.bg)
        .navigationTitle("Access log")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            if !entries.isEmpty {
                ToolbarItem(placement: .bottomBar) {
                    Button("Clear log", role: .destructive) { confirmClear = true }
                        .foregroundStyle(HubTheme.mark)
                }
            }
        }
        .confirmationDialog("Clear the access log on this iPhone?", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("Clear log", role: .destructive) { HubHaptics.warning(); AccessLog.clear(in: context) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This only removes the log. It does not change your permissions or delete your chats or journal.")
        }
    }
}
