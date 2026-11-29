// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// On-device list of finished public-app updates waiting for Ry's Face ID confirmation.
// Standing rule: nothing moves to the public app until he confirms that specific item.
// Seeded with already-built work; later finished items are merged in without wiping his decisions.
// Local only. Not compiled into the public app.

import Foundation
import SwiftUI

struct PublicUpdateItem: Codable, Identifiable, Hashable {
    var id: String
    var title: String
    var summary: String
    var publicBuild: String
    var files: [String]
    var state: String          // awaiting-confirm, confirmed-for-public, held
    var holdReason: String?
    var architecture: ArchGraph?
    var testsLine: String
    /// Bundled review screenshots (file names in the Admin bundle, "Before · ..." / "After · ..." order). Optional so
    /// items saved before 19 Nov 2026 still decode.
    var screenshots: [String]? = nil
}

@MainActor
@Observable
final class PublicUpdateStore {
    private(set) var items: [PublicUpdateItem] = []
    private let key = "inly.admin.publicUpdates.v1"

    init() {
        load()
        mergeSeeds(Self.seeds)
        requeueV2r2ForReviewIfNeeded()
    }

    var awaiting: [PublicUpdateItem] { items.filter { $0.state == "awaiting-confirm" } }
    var confirmed: [PublicUpdateItem] { items.filter { $0.state == "confirmed-for-public" } }

    func confirm(_ id: String) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        items[i].state = "confirmed-for-public"
        items[i].holdReason = nil
        persist()
    }

    func hold(_ id: String, reason: String) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        items[i].state = "held"
        items[i].holdReason = reason
        persist()
    }

    /// Later finished work (Maps, Sessions, and so on) is added; existing confirmations stay.
    func mergeSeeds(_ seeds: [PublicUpdateItem]) {
        for s in seeds {
            if let i = items.firstIndex(where: { $0.id == s.id }) {
                if items[i].state == "awaiting-confirm" {
                    items[i].title = s.title
                    items[i].summary = s.summary
                    items[i].publicBuild = s.publicBuild
                    items[i].files = s.files
                    items[i].architecture = s.architecture
                    items[i].testsLine = s.testsLine
                    items[i].screenshots = s.screenshots
                }
            } else {
                items.append(s)
            }
        }
        // Items Ry confirmed outside the app (in chat). Only these ids; every other item still needs Face ID here.
        for (id, note) in Self.confirmedByRy {
            if let i = items.firstIndex(where: { $0.id == id }), items[i].state == "awaiting-confirm" {
                items[i].state = "confirmed-for-public"
                items[i].holdReason = nil
                items[i].testsLine = note
            }
        }
        persist()
    }

    /// Ry confirmed these in chat: "it goes public" (Nov 17 2026, 2:53 PM ET) for the on-device model + unsure gate only.
    static let confirmedByRy: [String: String] = [
        "pub-inlysi-runtime": "Confirmed by Ry in chat, Nov 17 2:53 PM ET · in public build 271054",
    ]

    private func load() {
        guard let d = UserDefaults.standard.data(forKey: key),
              let list = try? AdminCoding.decode([PublicUpdateItem].self, d) else { return }
        items = list
    }

    private func persist() {
        if let d = try? AdminCoding.encode(items) {
            UserDefaults.standard.set(d, forKey: key)
        }
    }

    /// Admin 27 added pub-v2r2-271058, then it was Face ID-confirmed 2 seconds after
    /// the review opened — not enough time to open "Show details" and read the
    /// changelog or before/after shots (those start collapsed, with Confirm
    /// immediately below). Re-queue that one item once so it shows as a pending
    /// Face ID review. Other items are left alone; a later Face ID confirm sticks.
    private let requeueV2r2Key = "inly.admin.requeue.pub-v2r2-271058.v1"
    private func requeueV2r2ForReviewIfNeeded() {
        guard !UserDefaults.standard.bool(forKey: requeueV2r2Key) else { return }
        UserDefaults.standard.set(true, forKey: requeueV2r2Key)
        guard let i = items.firstIndex(where: { $0.id == "pub-v2r2-271058" }),
              items[i].state == "confirmed-for-public" else { return }
        items[i].state = "awaiting-confirm"
        items[i].holdReason = nil
        persist()
    }

    static func graph(modules: [String], views: [String], services: [String], changed: [String]) -> ArchGraph {
        func nodes(_ mark: Bool) -> [ArchNode] {
            var n: [ArchNode] = []
            n += modules.map { ArchNode(id: "m:\($0)", title: $0, kind: "module", changed: mark && changed.contains($0)) }
            n += views.map { ArchNode(id: "v:\($0)", title: $0, kind: "view", changed: mark && changed.contains($0)) }
            n += services.map { ArchNode(id: "s:\($0)", title: $0, kind: "service", changed: mark && changed.contains($0)) }
            return n
        }
        func edges() -> [ArchEdge] {
            var e: [ArchEdge] = []
            for v in views {
                if let m = modules.first { e.append(ArchEdge(from: "v:\(v)", to: "m:\(m)")) }
            }
            for s in services {
                if let m = modules.first { e.append(ArchEdge(from: "s:\(s)", to: "m:\(m)")) }
                if let v = views.first { e.append(ArchEdge(from: "v:\(v)", to: "s:\(s)")) }
            }
            return e
        }
        let cur = ArchSide(nodes: nodes(false), edges: edges())
        let prop = ArchSide(nodes: nodes(true), edges: edges())
        return ArchGraph(current: cur, proposed: prop)
    }

    /// Finished public-app updates already in the tree, waiting for Ry to confirm each one.
    static let seeds: [PublicUpdateItem] = [
        PublicUpdateItem(
            id: "pub-271052-practical",
            title: "Basic practical answers",
            summary: "Build 271052. Inly SI in Basic mode now parses the numbers you give it and works out practical answers on the phone — time, splits, and similar everyday math — instead of a fixed reply.",
            publicBuild: "271052",
            files: ["InlyHub/Hub/CompanionPractical.swift", "InlyHub/Hub/CompanionRules.swift"],
            state: "awaiting-confirm",
            holdReason: nil,
            architecture: graph(modules: ["Inly SI"], views: ["CompanionView"], services: ["CompanionPractical", "CompanionRules"], changed: ["CompanionPractical"]),
            testsLine: "CompanionEval included · awaiting your confirm"
        ),
        PublicUpdateItem(
            id: "pub-calm-distress",
            title: "Calm card only on distress",
            summary: "The Calm card in Inly SI is offered when you are in distress, not as a standing suggestion on every chat.",
            publicBuild: "271052",
            files: ["InlyHub/Hub/CompanionView.swift", "InlyHub/Hub/CompanionSession.swift"],
            state: "awaiting-confirm",
            holdReason: nil,
            architecture: graph(modules: ["Inly SI"], views: ["CompanionView", "CalmBreathingView"], services: ["CompanionSession"], changed: ["CompanionView"]),
            testsLine: "CompanionEval included · awaiting your confirm"
        ),
        PublicUpdateItem(
            id: "pub-steady-copy",
            title: "Remove that word from the copy",
            summary: "User-facing copy no longer uses the reserved product word. The Calm breathing session and related screens were reviewed and reworded.",
            publicBuild: "271052",
            files: ["InlyHub/Hub/CalmBreathingView.swift", "InlyHub/Hub/CompanionView.swift"],
            state: "awaiting-confirm",
            holdReason: nil,
            architecture: graph(modules: ["Hub"], views: ["CalmBreathingView", "CompanionView"], services: [], changed: ["CalmBreathingView"]),
            testsLine: "Copy review · awaiting your confirm"
        ),
        PublicUpdateItem(
            id: "pub-basic-explainer",
            title: "Basic mode explainer",
            summary: "A short, clear explanation of Basic mode: Inly SI runs on the phone with plain rules, because this iPhone has no built-in replies.",
            publicBuild: "271052",
            files: ["InlyHub/Hub/CompanionView.swift", "InlyHub/Hub/InlySettingsView.swift"],
            state: "awaiting-confirm",
            holdReason: nil,
            architecture: graph(modules: ["Inly SI"], views: ["CompanionView", "InlySettingsView"], services: ["CompanionRules"], changed: ["CompanionView"]),
            testsLine: "CompanionEval included · awaiting your confirm"
        ),
        PublicUpdateItem(
            id: "pub-pill-tap",
            title: "Pill-tap fix",
            summary: "Tapping a dock pill now selects the right tab reliably, including after a swipe or a split view.",
            publicBuild: "271052",
            files: ["InlyHub/Hub/CapsuleBar.swift"],
            state: "awaiting-confirm",
            holdReason: nil,
            architecture: graph(modules: ["Hub"], views: ["CapsuleBar", "HubRootView"], services: [], changed: ["CapsuleBar"]),
            testsLine: "UI interaction check · awaiting your confirm"
        ),
        PublicUpdateItem(
            id: "pub-maps-travel",
            title: "Apple Maps travel times",
            summary: "Opt-in Apple Maps travel times, off by default, in the same spirit as Shazam: you choose to turn it on. Inly SI can then use leave-by times without sending your words off the phone.",
            publicBuild: "271053",
            files: ["InlyHub/Hub/InlyMaps.swift", "InlyHub/Hub/CompanionTravel.swift", "InlyHub/Hub/InlySettingsView.swift"],
            state: "awaiting-confirm",
            holdReason: nil,
            architecture: graph(modules: ["Inly SI"], views: ["InlySettingsView", "CompanionView"], services: ["InlyMaps", "CompanionTravel"], changed: ["InlyMaps", "CompanionTravel"]),
            testsLine: "Built in the public tree · awaiting your confirm"
        ),
        PublicUpdateItem(
            id: "pub-calm-map",
            title: "Calm map",
            summary: "If you ask for somewhere quiet or for air, Inly SI can show real places nearby — a park, the waterfront, a library — with a short reason and a walk time. Crisis help still comes first. Sits behind the same Apple Maps toggle, off by default.",
            publicBuild: "271053",
            files: ["InlyHub/Hub/InlyCalmMap.swift", "InlyHub/Hub/CompanionCalmMap.swift"],
            state: "awaiting-confirm",
            holdReason: nil,
            architecture: graph(modules: ["Inly SI"], views: ["CompanionView"], services: ["InlyCalmMap", "CompanionCalmMap"], changed: ["InlyCalmMap", "CompanionCalmMap"]),
            testsLine: "UI test in progress on the Mac · awaiting your confirm"
        ),
        PublicUpdateItem(
            id: "pub-your-sessions",
            title: "Your Sessions",
            summary: "Your Sessions, in a sparse and a dense layout, so a week is clear at a glance and a full history still reads well.",
            publicBuild: "271053",
            files: ["InlyHub/Hub/InlySessionsView.swift", "InlyHub/Hub/InlySessionLayout.swift", "InlyHub/Hub/InlySessionSwarm.swift"],
            state: "awaiting-confirm",
            holdReason: nil,
            architecture: graph(modules: ["Hub"], views: ["InlySessionsView", "HistoryView"], services: ["InlySessionLayout", "InlySessionSwarm"], changed: ["InlySessionsView", "InlySessionLayout"]),
            testsLine: "Built in the public tree · awaiting your confirm"
        ),
        PublicUpdateItem(
            id: "pub-profile-bar",
            title: "Profile bar persistence",
            summary: "The name, photo and bio in the profile bar now save on the phone and come back after you close the app and reopen it.",
            publicBuild: "271053",
            files: ["InlyHub/Hub/ProfileView.swift", "InlyHub/Hub/HubRootView.swift"],
            state: "awaiting-confirm",
            holdReason: nil,
            architecture: graph(modules: ["Hub"], views: ["ProfileView", "HubRootView"], services: ["IntroMemory"], changed: ["ProfileView"]),
            testsLine: "Relaunch check requested · awaiting your confirm"
        ),
        PublicUpdateItem(
            id: "pub-inlysi-runtime",
            title: "Inly SI on-device model + I'm unsure gate",
            summary: "On an iPhone without built-in replies, Inly SI runs a small model bundled in the app (Qwen3-1.7B, 4-bit, Apache 2.0) instead of Basic. Nothing leaves the phone and nothing is downloaded. A value probe reads the model's own signals before it answers; when it is about to be wrong, Inly SI asks you instead of guessing. Crisis help and the racism rule still come first. Adds about 1 GB to the app (the model is 968 MB); you confirmed that size.",
            publicBuild: "271054",
            files: ["InlyHub/OnDeviceModel/", "InlyHub/Hub/CompanionModel.swift", "InlyHub/Hub/CompanionSession.swift"],
            state: "held",
            holdReason: "Superseded by pub-inlysi-retired-model. Qwen is made by Alibaba (China). Ry ordered Inly SI off it on 18 Nov 2026. Public InlyHub build 271054 is unchanged until you confirm the retired-model swap with Face ID.",
            architecture: graph(modules: ["Inly SI"], views: ["CompanionView"], services: ["EngineRouter", "InlySIUnsureGate", "InlySIValueProbe", "InlySIruntimeCompanion"], changed: ["InlySIUnsureGate", "InlySIValueProbe", "InlySIruntimeCompanion"]),
            testsLine: "Held · replaced by pub-inlysi-retired-model · Qwen stays in build 271054 until Face ID"
        ),
        PublicUpdateItem(
            id: "pub-inlysi-retired-model",
            title: "Inly SI on-device model: the retired on-device model (US-made)",
            summary: "Replaces Qwen3-1.7B. On an iPhone without built-in replies, Inly SI runs the retired on-device model (4-bit runtime, Apache 2.0, made in the United States) bundled in the app. Nothing leaves the phone and nothing is downloaded. The \"I'm unsure\" gate is refit on this model. Crisis help and the racism rule still come first. The weights are about 1.67 GB, larger than Qwen's 923 MB, so the app will be bigger. Inly now only uses American-made products, SaaS, models and services; a test fails the build if a loadable model is not US-made. Public InlyHub does not switch until you confirm this with Face ID.",
            publicBuild: "271054",
            files: ["SOURCING-POLICY.md", "MODEL-PROVENANCE.json", "InlySICore/Sources/InlySICore/ModelRegistry.swift", "InlyHub/OnDeviceModel/", "InlyHub/Hub/CompanionModel.swift"],
            state: "awaiting-confirm",
            holdReason: nil,
            architecture: graph(modules: ["Inly SI", "InlySICore"], views: ["CompanionView"], services: ["ModelRegistry", "InlySIUnsureGate", "InlySIValueProbe", "InlySIruntimeCompanion"], changed: ["ModelRegistry", "InlySIUnsureGate", "InlySIruntimeCompanion"]),
            testsLine: "Policy and registry are in Core · retired-model eval and Admin sim build waiting on a clear Mac · then your Face ID"
        ),
        PublicUpdateItem(
            id: "pub-calm-whisper",
            title: "Whispered voice and lock screen",
            summary: "During Calm, Inly SI can whisper a few quiet lines in its on-device voice, with rain, wind and distant thunder underneath. Voice and weather volumes are separate, and silence is always available. An optional lock screen Live Activity shows the session.",
            publicBuild: "271053",
            files: ["InlyHub/Hub/CalmWhisper.swift", "InlyHub/Hub/CalmWhisperScript.swift", "InlyHub/Hub/CalmSession.swift", "InlyHubWidgets/CalmSessionLiveActivity.swift", "InlyHub/CalmVoice/"],
            state: "awaiting-confirm",
            holdReason: nil,
            architecture: graph(modules: ["Inly SI", "Widgets"], views: ["CalmBreathingView", "CalmSoundSettings"], services: ["CalmWhisper", "CalmSession"], changed: ["CalmWhisper", "CalmSession"]),
            testsLine: "CompanionEval included · awaiting your confirm"
        ),
        PublicUpdateItem(
            id: "pub-for-you",
            title: "For you on Home",
            summary: "One to three cards at the top of Home, from allowed on-device context: saved places, past Inly SI chats, and, if you turn them on, Calendar and Reminders. Each card says why it's there. Dismissals stay on this iPhone and are used to show those cards less often. Works in Basic mode.",
            publicBuild: "271053",
            files: ["InlyHub/Hub/InlyForYou.swift", "InlyHub/Hub/InlyForYouAccess.swift", "InlyHub/Hub/InlyForYouView.swift", "InlyHub/Hub/Panes.swift"],
            state: "awaiting-confirm",
            holdReason: nil,
            architecture: graph(modules: ["Hub", "Inly SI"], views: ["ForYouSection", "HomeFeed", "ForYouSettingsView"], services: ["ForYouEngine", "ForYouAccess"], changed: ["ForYouEngine", "HomeFeed"]),
            testsLine: "CompanionEval included · awaiting your confirm"
        ),
        PublicUpdateItem(
            id: "pub-voice-choices",
            title: "Voice choices",
            summary: "A Voice page in Inly SI settings for choosing Inly SI's on-device voice. The bundled voice is Inly SI, the same one used for the whispered lines during Calm, kept exactly as it sounds. A preview plays on this iPhone. Cloud voices are not offered.",
            publicBuild: "271053",
            files: ["InlyHub/Hub/InlyVoiceSettings.swift", "InlyHub/Hub/InlySettingsView.swift"],
            state: "awaiting-confirm",
            holdReason: nil,
            architecture: graph(modules: ["Inly SI"], views: ["InlyVoiceSettingsView", "InlySettingsView"], services: ["InlyVoicePrefs"], changed: ["InlyVoiceSettingsView"]),
            testsLine: "CompanionEval included · awaiting your confirm"
        ),
        PublicUpdateItem(
            id: "pub-sheet-grabber",
            title: "Sheet handle and Close button",
            summary: "Every sheet uses one shared chrome: Apple's drag indicator only, with no custom handle under it. The earlier custom capsule on Future Self was already removed in source, but that change never made it into the Admin 19 installed on this iPhone, and public 271054 still has the old handle, which is why the doubled bar was still visible in both apps. Close stays in the leading corner with a 44-point target, and the title stays centered on Future Self and What I remember. The same system handle is now used on Notes, Sessions, Settings, Profile, journal, Daily, Music, Maps, Calm sound, Inly SI about, and Admin pair and goal sheets. Admin preview only; the public app is unchanged until you confirm this item.",
            publicBuild: "271054",
            files: ["InlyHub/Hub/Theme.swift", "InlyHub/Hub/HubRootView.swift", "InlyHub/Hub/FutureSelfView.swift", "InlyHub/Hub/MemoryNotesView.swift", "InlyHub/Hub/ProfileView.swift", "InlyHub/Hub/MusicViews.swift", "InlyHub/Hub/InlyMaps.swift", "InlyHub/Hub/CalmBreathingView.swift", "InlyHub/Hub/CalmWhisper.swift", "InlyHub/Hub/InlyVoiceSettings.swift", "InlyHub/Hub/InlySIFirstUse.swift", "InlyAdmin/InlyAdmin/AdminPipeline/AdminPipelineView.swift"],
            state: "awaiting-confirm",
            holdReason: nil,
            architecture: graph(modules: ["Hub", "Admin"], views: ["FutureSelfView", "MemoryNotesView", "NotesView", "InlySessionsView", "ProfileView"], services: ["hubSheetChrome"], changed: ["hubSheetChrome", "FutureSelfView", "HubRootView"]),
            testsLine: "Simulator screenshots of each sheet · changelog in CHANGELOG-BIGPUSH/pub-sheet-grabber.md · held for the one big push"
        ),
        PublicUpdateItem(
            id: "pub-her-bb-rr",
            title: "H3r BB and RR switch",
            summary: "The BB and RR switch moves to the top of H3r as a compact control: black track, red selected pill, haptic on change. It no longer sits as a second bar above the tab bar. Switching keeps each side's state. RR was a placeholder with a hardcoded date (13 Sep 26); the date is now today's, and the page says RR is the other wing. Nothing here has gone to the public app.",
            publicBuild: "271054",
            files: ["InlyHub/Hub/InlyNativeTabs.swift", "InlyHub/Hub/HubRootView.swift", "InlyHub/Hub/Panes.swift", "InlyHub/Hub/HubModel.swift", "InlyHub/Hub/LaunchView.swift"],
            state: "awaiting-confirm",
            holdReason: nil,
            architecture: graph(modules: ["Hub", "H3r"], views: ["HerWingSwitch", "BloodbookView", "SplitView", "InlyTabShell"], services: [], changed: ["HerWingSwitch", "InlyTabShell", "SplitView"]),
            testsLine: "CompanionEval and LaunchEval · awaiting your confirm"
        ),
        PublicUpdateItem(
            id: "pub-refresh-logo",
            title: "Home refresh logo",
            summary: "The Inly logo stays at the top of Home. As you pull, its two strokes flatten into one horizontal glowing line, tied to how far you pull. While the feed refreshes, that line pulses and throws small red sparks, refined from the earlier particle effect. When the refresh finishes, the line springs back into the crossed logo and the pulse stops. Short pulls fold the logo back without refreshing, and Reduce Motion skips the sparks and uses a simple fade. Admin preview only; public build 271054 is unchanged.",
            publicBuild: "271054",
            files: ["InlyHub/Hub/HomePull.swift", "InlyHub/Hub/HomeMarkView.swift", "InlyHub/Hub/HubRootView.swift"],
            state: "awaiting-confirm",
            holdReason: nil,
            architecture: graph(modules: ["Hub"], views: ["HubRootView", "HomeMarkView", "HomeFeed"], services: ["HomePull"], changed: ["HubRootView", "HomeMarkView", "HomePull"]),
            testsLine: "Simulator pull-to-refresh recording · awaiting your Face ID"
        ),
        PublicUpdateItem(
            id: "pub-headline-checkins",
            title: "Headline check-ins",
            summary: "The Goals morning report and every review item or check-in now open with a one- or two-sentence headline: what changed, and whether it needs you. Details stay collapsed underneath, on the Admin black field with a thin glowing red line. Admin preview only; public build 271054 is unchanged.",
            publicBuild: "271054",
            files: ["InlyAdmin/InlyAdmin/AdminPipeline/AdminHeadline.swift", "InlyAdmin/InlyAdmin/AdminPipeline/GoalsMorningReport.swift", "InlyAdmin/InlyAdmin/AdminPipeline/AdminReviewView.swift", "InlyAdmin/InlyAdmin/AdminPipeline/AdminPipelineView.swift"],
            state: "awaiting-confirm",
            holdReason: nil,
            architecture: graph(modules: ["Admin"], views: ["GoalsMorningReportView", "AdminReviewView", "AdminPipelineView"], services: ["AdminCheckInHeadline"], changed: ["GoalsMorningReportView", "AdminReviewView"]),
            testsLine: "Admin simulator stills · awaiting your Face ID"
        ),
        PublicUpdateItem(
            id: "pub-memory-tidy",
            title: "Nightly memory tidy",
            summary: "Once a night, while this iPhone is charging and idle, Inly SI tidies its memory notes on the phone: it drops notes whose dates have passed, merges duplicates and contradictions while keeping the newest, and ranks what still matters. Nothing leaves the device. Anything it removes is copied to a reversible log first, so your notes are never wiped. Admin shows a short last-tidy summary. Admin preview only; public build 271054 is unchanged.",
            publicBuild: "271054",
            files: ["InlyAdmin/InlyAdmin/AdminPipeline/MemoryTidy.swift"],
            state: "awaiting-confirm",
            holdReason: nil,
            architecture: graph(modules: ["Inly SI", "Admin"], views: ["MemoryTidySection"], services: ["MemoryTidyEngine", "MemoryTidyStore"], changed: ["MemoryTidyEngine", "MemoryTidyStore"]),
            testsLine: "Admin simulator stills · awaiting your Face ID"
        ),
        PublicUpdateItem(
            id: "pub-checkin-tracking",
            title: "Check-in follow-through",
            summary: "Admin now keeps a local count of which check-ins and review items you act on — confirm, hold back, open, or leave. A short line such as “You acted on 7 of 10 this week” appears in Admin, and kinds you usually leave get a lower place in the list. Nothing is sent off this iPhone. Admin preview only; public build 271054 is unchanged.",
            publicBuild: "271054",
            files: ["InlyAdmin/InlyAdmin/AdminPipeline/CheckInTracking.swift", "InlyAdmin/InlyAdmin/AdminPipeline/AdminPipelineView.swift"],
            state: "awaiting-confirm",
            holdReason: nil,
            architecture: graph(modules: ["Admin"], views: ["CheckInTrackingSection", "AdminPipelineView"], services: ["CheckInTracker"], changed: ["CheckInTracker", "CheckInTrackingSection"]),
            testsLine: "Admin simulator stills · awaiting your Face ID"
        ),
        PublicUpdateItem(
            id: "pub-her-living-art",
            title: "Living Bloodbook and RR art",
            summary: "In Bloodbook and RR, only the artwork is alive. Pages, text and controls stay where they are. The image looks as if ink is still being drawn: a slow bleed, a slight warp, grain, and strokes that resolve as you watch. Stay holds the look. Deeper intensifies it and eases the camera into the picture, with a parallax sense of depth and finer ink and grain so the zoom never just looks blurry. Enough eases the camera back out and lets the ink settle. It all runs on this iPhone, with no network, and it pauses when the page is offscreen or Low Power Mode is on. Reduce Motion keeps a still image, fades it in, and crossfades to a closer crop instead of moving the camera. Admin preview only; public build 271054 is unchanged.",
            publicBuild: "271054",
            files: ["InlyHub/Hub/LivingArt.swift", "InlyHub/Hub/LivingArt.metal", "InlyHub/Hub/BBSI/BBSIShaders.swift", "InlyHub/Hub/BBSI/BBSIRenderCore.swift", "InlyHub/Hub/BBSI/BBSIFeedEngine.swift", "InlyHub/Hub/BBSI/BBSIFeedView.swift", "InlyHub/Hub/BBSI/BBSIMetalView.swift", "InlyHub/Hub/BloodbookSky.swift", "InlyHub/Hub/Panes.swift"],
            state: "awaiting-confirm",
            holdReason: nil,
            architecture: graph(modules: ["Hub", "H3r", "Bloodbook"], views: ["BloodbookView", "BBSIFeedView", "RRLivingArtwork", "SplitView"], services: ["LivingArtLook", "BBSIFeedEngine"], changed: ["BBSIFeedView", "BBSIShaders", "RRLivingArtwork", "SplitView"]),
            testsLine: "InlyHub simulator build succeeded · not installed on iPhone (one big push) · awaiting your Face ID"
        ),
        PublicUpdateItem(
            id: "pub-screen-search",
            title: "Find on this screen",
            summary: "When the keyboard is up, a deliberate double-tap of the space bar — under a quarter of a second, with no other key in between — opens a find bar for the current screen, including Memories, Inly SI, a Bloodbook chapter, and Goals. It never opens while you are typing in a field that already has text, and it never treats the iOS period shortcut or a normal double space between words as a search. If it does open from an empty field, any inserted spaces are removed, a light haptic plays, and the find bar is obvious. Matches are highlighted and you can move between them with up and down. With the keyboard down, a magnifying glass opens the same find bar; Home already uses pull to refresh, so the glass is the control there instead of another pull. Everything stays on this iPhone. Admin preview only; public build 271054 is unchanged.",
            publicBuild: "271054",
            files: [
                "InlyAdmin/InlyAdmin/AdminPipeline/ScreenSearch/SpaceSearchDetector.swift",
                "InlyAdmin/InlyAdmin/AdminPipeline/ScreenSearch/ScreenSearchSession.swift",
                "InlyAdmin/InlyAdmin/AdminPipeline/ScreenSearch/ScreenSearchChrome.swift",
                "InlyHub/Hub/HubRootView.swift"
            ],
            state: "awaiting-confirm",
            holdReason: nil,
            architecture: graph(modules: ["Hub", "Admin"], views: ["ScreenSearchChrome", "HubRootView", "CompanionView", "MemoryNotesView", "BloodbookView"], services: ["SpaceSearchDetector", "ScreenSearchIndexer"], changed: ["ScreenSearchChrome", "SpaceSearchDetector", "HubRootView"]),
            testsLine: "SpaceSearchDetectorTests · false-positive cases passed · awaiting your Face ID"
        ),
        PublicUpdateItem(
            id: "pub-inlysi-live-picture",
            title: "Live picture in Inly SI",
            summary: "A quiet board in Inly SI (More, then Live picture) that shows what's changing in you right now, built only from sources you turn on one by one: sleep, heart rate, resting heart rate and heart-rate variability from Apple Health (read only), Calendar, your saved places and where you are while the app is open, local weather, and your Inly SI chats. Each one is off until you switch it on, and iOS shows its own permission prompt. Every observation is plain (\u{201C}You slept about 5 h 10 m, about 1 h 40 m less than your usual\u{201D}) with its source and how sure Inly is. Things that changed glow brighter. A timeline along the bottom lets you scrub back through earlier moments. Set a focus (sleep, tension signs or a goal word) and it watches just that. No diagnoses or medical claims. If your recent chats show signs of risk, crisis help is shown first. Basic mode uses simple rules; with the bundled model, Say it simply rephrases the facts and the reply screen checks it. Everything is stored on this iPhone and excluded from iCloud backup. Local weather is the one network exception: off by default, it sends your rough location (about 1 km) to Apple WeatherKit, and it's in the privacy policy changes. WeatherKit needs the paid developer account, so in this build weather says it isn't available yet. Admin preview only; public build 271054 is unchanged.",
            publicBuild: "271054",
            files: [
                "InlyAdmin/InlyAdmin/AdminPipeline/LivePicture/LivePictureSignals.swift",
                "InlyAdmin/InlyAdmin/AdminPipeline/LivePicture/LivePictureEngine.swift",
                "InlyAdmin/InlyAdmin/AdminPipeline/LivePicture/LivePictureView.swift",
                "InlyAdmin/InlyAdmin/AdminPipeline/LivePicture/InlySICoreBridge.swift",
                "InlyHub/Hub/CompanionView.swift",
                "InlyAdmin/InlyAdmin.xcodeproj/project.pbxproj",
                "LIVEPICTURE-PRIVACY-POLICY-DIFF.txt"
            ],
            state: "awaiting-confirm",
            holdReason: nil,
            architecture: graph(modules: ["Inly SI"], views: ["CompanionView", "LivePictureBoard", "LPSourcesSheet"], services: ["LPCollector", "LPEngine", "LPStore", "InlyWeather", "InlySICoreBridge"], changed: ["CompanionView", "LivePictureBoard", "LPCollector", "LPEngine", "InlyWeather"]),
            testsLine: "Admin simulator build and stills (demo timeline) · not installed on iPhone (one big push) · awaiting your Face ID"
        ),
        PublicUpdateItem(
            id: "pub-her-living-worlds",
            title: "Living Bloodbook and RR worlds",
            summary: "Bloodbook and RR now keep time with the real world. The chapter title follows your local time, the moon phase (worked out on this iPhone), the weather outside (same opt-in as the live picture) and, only if you allow it, whether you're home or out (on this iPhone) and city or rural (only when Apple Maps is also on). A storm outside changes the chapter and leans Bloodbook's sky stormier for that session; the song's mood still wins when the sky follows the song. While you're away the world goes on: when you come back, a seeded simulation on this iPhone catches up every 20 minutes you were gone (up to 7 days), with no background work and no network. A quiet chip shows \u{201C}3 reports while you were away\u{201D}. Each report has an in-story source and how reliable it is, and some are wrong on purpose; you mark Believe or Doubt and the world reacts. Stay keeps the world as it is, Deeper reveals more and less reliable evidence, and Enough always calms it and offers Leave. Everything is labelled fiction. Bloodbook's Stay, Deeper and Enough feed the world through the existing choice callback, and the living artwork renderer (pub-her-living-art) isn't touched, so the two merge cleanly. Admin preview only; public build 271054 is unchanged.",
            publicBuild: "271054",
            files: [
                "InlyAdmin/InlyAdmin/AdminPipeline/LivePicture/LivingWorlds.swift",
                "InlyHub/Hub/BloodbookSky.swift",
                "InlyHub/Hub/Panes.swift"
            ],
            state: "awaiting-confirm",
            holdReason: nil,
            architecture: graph(modules: ["H3r", "Bloodbook"], views: ["BloodbookSkyView", "SplitView", "LivingWorldChip", "LivingWorldBoard"], services: ["LivingWorlds", "LWStory", "InlyWeather", "BBSIFeedEngine"], changed: ["BloodbookSkyView", "SplitView", "LivingWorlds", "LWStory"]),
            testsLine: "Admin simulator build and stills · merges with pub-her-living-art · not installed on iPhone (one big push) · awaiting your Face ID"
        ),
        PublicUpdateItem(
            id: "pub-her-look-around",
            title: "Look around Bloodbook and RR, find the pins",
            summary: "In Bloodbook and RR, a small switch at the top right picks how you look around the living artwork: Drag (move the picture with a finger) or Motion (move your iPhone; it starts from however you were holding it, is smoothed, and never shows past the edge of the artwork). The choice is remembered. Only the picture moves; the title, text, controls and the BB/RR switch stay where they are. Every visit builds a fresh world on this iPhone: a new framing, new pins and reports and a new mix of how reliable they are, seeded from the time, the weather (same opt-in as the live picture), the moon, the living world's own state, how long you were away and what you believed or doubted before, so it evolves instead of being random. It holds for the whole session and is rebuilt on the next visit or after Enough. In Bloodbook, Deeper hides in-story report pins in the scene: thin glowing red marks that get stronger the deeper and closer you look. Tap one, or hold it in the middle of the view, for a light haptic and the report with its in-story source and reliability, then Believe or Doubt. The second Deeper hides more pins that are less reliable, and the count reads like \u{201C}2 of 5 found\u{201D}. Enough eases back out and hides them. Rarely, and only in Deeper (storms, staying deep a long time, or the world's own seeded chance; never during the first-run intro or on a kept Stay), lightning floods the scene, the image tears, and you're cut to a new location; pins you hadn't found are lost, and Inly SI says \u{201C}Suck it up buttercup, someone else is gonna get it.\u{201D} with a caption. One pale flash at most, never saturated red, and Reduce Motion gets a soft fade instead. Reduce Motion also keeps Motion to a subtle shift; Drag always works. Motion pauses offscreen and in Low Power Mode. RR gets look-around and a fresh framing each visit, without pins. Everything is labelled fiction, runs on this iPhone and needs no permission prompt. Admin preview only; public build 271054 is unchanged.",
            publicBuild: "271054",
            files: [
                "InlyAdmin/InlyAdmin/AdminPipeline/LookAround/HerLookAround.swift",
                "InlyAdmin/InlyAdmin/AdminPipeline/LookAround/HerExplore.swift",
                "InlyAdmin/InlyAdmin/AdminPipeline/LookAround/HerWorldGenesis.swift",
                "InlyAdmin/InlyAdmin/AdminPipeline/LookAround/HerPinViews.swift",
                "InlyAdmin/InlyAdmin/AdminPipeline/LookAround/inlysi_buttercup.m4a",
                "InlyAdmin/InlyAdmin/AdminPipeline/LivePicture/LivingWorlds.swift",
                "InlyHub/Hub/LivingArt.swift",
                "InlyHub/Hub/LivingArt.metal",
                "InlyHub/Hub/BBSI/BBSIShaders.swift",
                "InlyHub/Hub/BBSI/BBSIRenderCore.swift",
                "InlyHub/Hub/BBSI/BBSIFeedEngine.swift",
                "InlyHub/Hub/BloodbookSky.swift",
                "InlyHub/Hub/Panes.swift"
            ],
            state: "awaiting-confirm",
            holdReason: nil,
            architecture: graph(modules: ["H3r", "Bloodbook", "Inly SI Core"], views: ["BloodbookSkyView", "SplitView", "LookModeToggle", "HerPinLayer", "HerPinReport", "HerGlitchCaption"], services: ["HerExplore", "LookAroundController", "HerWorld", "LivingArtCamera", "LivingWorlds", "InlySICoreRuntime"], changed: ["LivingArtLook", "BBSIShaders", "BBSIFeedEngine", "BloodbookSkyView", "SplitView", "LivingWorlds"]),
            testsLine: "Merges with pub-her-living-art and pub-her-living-worlds · queued for the full rigorous run · not installed on iPhone (one big push) · awaiting your Face ID"
        ),
        PublicUpdateItem(
            id: "pub-source-confidence",
            title: "Where it came from, how sure Inly is",
            summary: "One shared tag across the app that quietly says where something came from and how sure Inly is: four thin red ticks and a short caption, like \u{201C}Calendar \u{00B7} Sure\u{201D}. Tap it for the sources, how sure Inly is in plain words, and why. It's on For you cards, Daily feed cards, the calm map, the Goals morning report, every live picture observation and every Bloodbook or RR report (where it reads as in-story reliability). Inly SI answers get it only when they relied on context (memory notes, Apple Health, saved places or Apple Maps, plain math) or when the \u{201C}I'm unsure\u{201D} gate asked instead of guessing; ordinary chat gets nothing, and crisis help and the racism rule never get a tag. It's worked out with rules on this iPhone after each reply, and nothing is sent. Admin preview only; public build 271054 is unchanged.",
            publicBuild: "271054",
            files: [
                "InlyAdmin/InlyAdmin/AdminPipeline/LivePicture/SourceConfidence.swift",
                "InlyAdmin/InlyAdmin/AdminPipeline/LivePicture/AnswerProvenance.swift",
                "InlyHub/Hub/CompanionView.swift",
                "InlyHub/Hub/CompanionSession.swift",
                "InlyHub/Hub/InlyForYouView.swift",
                "InlyHub/Hub/InlyCalmMap.swift",
                "InlyHub/Daily/DailyViews.swift",
                "InlyAdmin/InlyAdmin/AdminPipeline/GoalsMorningReport.swift"
            ],
            state: "awaiting-confirm",
            holdReason: nil,
            architecture: graph(modules: ["Hub", "Inly SI"], views: ["SourceTag", "SourceDetail", "ForYouCardView", "DailyFeedCard", "CalmMapCard", "GoalsMorningReportView", "CompanionView"], services: ["AnswerProvenance", "InlySIUnsureGate"], changed: ["SourceTag", "AnswerProvenance", "CompanionView", "ForYouCardView"]),
            testsLine: "Admin simulator build and stills · not installed on iPhone (one big push) · awaiting your Face ID"
        ),
        PublicUpdateItem(
            id: "pub-inlysi-focus-on-me",
            title: "Focus on me time",
            summary: "A one-tap Focus on me time in Inly SI. You just talk about your day, what's on your mind, or what you want. Inly SI listens and turns your speech into text on this iPhone only (SpeechAnalyzer when an on-device model is already installed, otherwise SFSpeechRecognizer with requiresOnDeviceRecognition). If on-device recognition isn't available for your language, Inly tells you and will not use a network speech service. You can keep browsing Memories, Goals or Bloodbook while it listens: a persistent mini bar stays in the app, the recording session keeps running in the background, and a lock-screen Live Activity and Dynamic Island show that it is listening, with a Stop button. When you stop, crisis help is shown first if there are signs of risk. Otherwise Inly writes a few notes with sources and how sure it is (using the shared source-and-confidence tag), adds them to memory and hands them to the live picture and InlySICore without creating a second store, and offers at most one next step only if one genuinely fits — otherwise it stays quiet. The recording is deleted by default; a toggle lets you keep it. The microphone is asked for only at first use. No medical claims. Admin preview only; public build 271054 is unchanged.",
            publicBuild: "271054",
            files: [
                "InlyAdmin/InlyAdmin/AdminPipeline/FocusOnMe/FocusOnMeNotes.swift",
                "InlyAdmin/InlyAdmin/AdminPipeline/FocusOnMe/FocusOnMeRecorder.swift",
                "InlyAdmin/InlyAdmin/AdminPipeline/FocusOnMe/FocusOnMeSession.swift",
                "InlyAdmin/InlyAdmin/AdminPipeline/FocusOnMe/FocusOnMeChrome.swift",
                "InlyAdmin/InlyAdmin/AdminPipeline/FocusOnMe/FocusOnMeCoreAdapter.swift",
                "InlyAdmin/InlyAdmin/AdminPipeline/FocusOnMe/FocusOnMePrefs.swift",
                "Shared/FocusOnMe/FocusOnMeAttributes.swift",
                "Shared/FocusOnMe/EndFocusOnMeIntent.swift",
                "InlyHubWidgets/FocusOnMeLiveActivity.swift",
                "InlyHubWidgets/InlyHubWidgets.swift",
                "InlyHub/Hub/HubRootView.swift",
                "InlyHub/Hub/CompanionView.swift",
                "InlyHub/Hub/InlySettingsView.swift",
                "InlyHub/Hub/MemoryNoteRules.swift",
                "InlyHub/InlyHubApp.swift",
                "InlyHub/Info.plist",
                "FOCUSONME-PRIVACY-POLICY-DIFF.txt",
                "CHANGELOG-BIGPUSH/pub-inlysi-focus-on-me.md"
            ],
            state: "awaiting-confirm",
            holdReason: nil,
            architecture: graph(modules: ["Inly SI", "Admin"], views: ["FocusOnMeBar", "FocusOnMeWrapUp", "FocusOnMeLiveActivity", "CompanionView", "HubRootView"], services: ["FocusOnMeRecorder", "FocusOnMeNotes", "FocusOnMeCoreAdapter", "InlySICore"], changed: ["FocusOnMeSession", "FocusOnMeRecorder", "FocusOnMeChrome", "HubRootView", "CompanionView"]),
            testsLine: "FocusOnMeNotesTests · Admin simulator stills · not installed on iPhone (one big push) · awaiting your Face ID"
        ),
        PublicUpdateItem(
            id: "pub-inlysi-core",
            title: "Inly SI Core: one shared memory for every part of Inly SI",
            summary: "Every part of Inly SI now feeds one private core on this iPhone instead of working alone. Memory notes, what Inly SI noticed in chats, Future Self steps, Calm and Bloodbook sessions, the engine and its \"I'm unsure\" answers, saved places, For you dismissals, Bloodbook's Stay, Deeper and Enough pattern, Goals, the overnight queue, check-ins and the nightly tidy all land in one event log and one memory, each fact with its source, how sure Inly SI is, how much it matters and when it ends. When the chat asks the model something, it now gets the relevant picture from the other parts too, but only the kinds of knowledge you share: Places, Calendar, Wellbeing, Voice and Bloodbook and RR stay private to their own part until you turn them on, and Bloodbook choices never reach your wellbeing picture unless you allow that bridge. A new \"What Inly SI knows\" screen shows everything the core holds, what each part would be told, and lets you forget one thing, everything from one part, or all of it. Encrypted on this iPhone with Data Protection, kept out of backups, nothing sent anywhere. Built as its own package with a versioned spec so Android, the web version, LUV, H3r and future products can share the same Inly SI. Live picture, living worlds, shaped answers, focus on me, screen search, sync and the rest plug in as they land. Admin preview only; public build 271054 is unchanged.",
            publicBuild: "271054",
            files: [
                "InlySICore/Package.swift",
                "InlySICore/Sources/InlySICore/Schema.swift",
                "InlySICore/Sources/InlySICore/CapabilityRegistry.swift",
                "InlySICore/Sources/InlySICore/Permissions.swift",
                "InlySICore/Sources/InlySICore/CoreStorage.swift",
                "InlySICore/Sources/InlySICore/EventLog.swift",
                "InlySICore/Sources/InlySICore/MemoryStore.swift",
                "InlySICore/Sources/InlySICore/ContextAssembler.swift",
                "InlySICore/Sources/InlySICore/InlySICore.swift",
                "InlySICore/spec/inly-si-core.v1.json",
                "InlyAdmin/InlyAdmin/SICore/InlySICoreRuntime.swift",
                "InlyAdmin/InlyAdmin/SICore/InlySICoreAdapters.swift",
                "InlyAdmin/InlyAdmin/SICore/InlySICoreHooks.swift",
                "InlyAdmin/InlyAdmin/SICore/WhatInlySIKnowsView.swift",
                "InlyAdmin/InlyAdmin/AdminPipeline/AdminPipelineView.swift",
                "InlyHub/Hub/CompanionSession.swift",
                "InlyAdmin/InlyAdmin.xcodeproj/project.pbxproj"
            ],
            state: "awaiting-confirm",
            holdReason: nil,
            architecture: graph(modules: ["Inly SI", "InlySICore", "Admin"], views: ["WhatInlySIKnowsView", "InlySICoreEntry", "CompanionView"], services: ["EventLog", "MemoryStore", "ContextAssembler", "CapabilityRegistry", "InlySICoreAdapters"], changed: ["InlySICore", "WhatInlySIKnowsView", "InlySICoreEntry", "EventLog", "MemoryStore", "ContextAssembler", "CapabilityRegistry", "InlySICoreAdapters"]),
            testsLine: "InlySICoreTests 19/19 · Admin simulator still · awaiting your Face ID"
        ),
        PublicUpdateItem(
            id: "pub-inlysi-shaped-answers",
            title: "Inly SI answers that shape themselves",
            summary: "For questions that are easier to answer with a small control than with a paragraph, Inly SI answers with a short line plus one of Inly's own parts, drawn in thin glowing red on black: a leave-time slider, a breath surface with rain, choice pills, a checklist, a length dial, a timeline of your own times, a trip line, or compare cards. Ask 'when should I leave for work at 9, 20 min walk' and you get 'Leave between 8:30 AM and 8:40 AM' with a slider you can drag (it uses Apple Maps' real travel time when that's turned on, otherwise your own minutes). Say you can't sleep and you get a dimmed rain surface with a single breath control, no list of tips. Fuzzy chips like 'A little later' or 'Less rain' nudge the answer, and you can type them too. Picking a pill or tapping Leave at / Set / All set tells Inly SI in the chat, so it stays a conversation. Common questions are shaped by fixed rules on the phone (Basic mode); choices, lists, comparisons and plans the rules miss can be shaped by built-in replies or the bundled Inly SI model, but only from a fixed list of parts and only after validation. Anything invalid stays plain text. Crisis help always comes first and never gets a shape; nothing is shaped after the 'I'm unsure' check asks a question; practical questions never get a breathing card. Each shaped answer carries the shared source-and-confidence tag. 'Words' shows the original reply. VoiceOver, Dynamic Type and Reduce Motion are supported. Admin preview only; the public app is unchanged. Not installed on the iPhone (one big push).",
            publicBuild: "271054",
            files: [
                "InlyAdmin/InlyAdmin/AdminPipeline/ShapedAnswers/ShapedSpec.swift",
                "InlyAdmin/InlyAdmin/AdminPipeline/ShapedAnswers/ShapedEngine.swift",
                "InlyAdmin/InlyAdmin/AdminPipeline/ShapedAnswers/ShapedParts.swift",
                "InlyHub/Hub/CompanionSession.swift",
                "InlyHub/Hub/CompanionView.swift",
                "Tools/ShapedAnswersEval/main.swift",
                "Tools/ShapedAnswersEval/run.sh",
                "CHANGELOG-BIGPUSH/pub-inlysi-shaped-answers.md"
            ],
            state: "awaiting-confirm",
            holdReason: nil,
            architecture: graph(modules: ["Inly SI", "Admin"], views: ["ShapedAnswerRow", "ShapedLeaveSlider", "ShapedBreathSurface", "ShapedChoicePills", "ShapedDialPart", "CompanionView"], services: ["ShapedAnswerEngine", "ShapedValidator", "ShapedRules", "SourceTag", "InlySICoreBridge"], changed: ["ShapedAnswerEngine", "ShapedAnswerRow", "CompanionView", "CompanionSession"]),
            testsLine: "ShapedAnswersEval · 42 passed · Admin simulator stills · not installed on iPhone (one big push) · awaiting your Face ID"
        ),
        PublicUpdateItem(
            id: "admin-inlysi-test-runner",
            title: "Inly SI test runner and live feed",
            summary: "Inly SI · Admin › Tests shows the latest rigorous run (about 90 minutes in the simulator, eight timed phases) for every review item in plain words, with where each finding came from and how sure Inly is. Open any test to see every step it took: what it tapped, typed or swiped, the element or screen, what it expected and what actually happened, a screenshot per step and the failure screenshot, timing, console lines, Inly SI's exact prompts and full answers, memory, CPU and network checks. Search everything and filter by item, result and phase. The live feed streams a run as it happens from your Mac over the paired local relay: current phase and test, each step, the latest frame, a running tally, time left, failures highlighted the moment they happen, with Inly SI narrating. With no run going, it shows the last saved report. Counts go to Inly SI Core, never test content. Admin only; the public app is unchanged and nothing is installed on your iPhone until the one big push.",
            publicBuild: "271054",
            files: [
                "InlyAdmin/InlyAdmin/AdminPipeline/TestRunner/RigorousReport.swift",
                "InlyAdmin/InlyAdmin/AdminPipeline/TestRunner/TestRunnerStore.swift",
                "InlyAdmin/InlyAdmin/AdminPipeline/TestRunner/TestRunnerView.swift",
                "InlyAdmin/InlyAdmin/AdminPipeline/TestRunner/LiveFeedView.swift",
                "InlyAdmin/InlyAdmin/AdminPipeline/AdminWire.swift",
                "InlyAdmin/InlyAdmin/AdminPipeline/AdminLink.swift",
                "InlyAdmin/InlyAdmin/AdminPipeline/AdminPipelineView.swift",
                "Tools/InlyAdminRelay/Sources/InlyAdminRelay/TestFeedRelay.swift",
                "TESTING/run-rigorous.sh",
                "TESTING/RigorousUITests"
            ],
            state: "awaiting-confirm",
            holdReason: nil,
            architecture: graph(modules: ["Admin", "Relay", "Inly SI Core"], views: ["TestRunnerSection", "TestRunnerView", "TestDetailView", "LiveFeedView"], services: ["TestRunnerStore", "TestFeedRelay", "AdminLink", "InlySICoreBridge", "SourceTag"], changed: ["TestRunnerView", "LiveFeedView", "TestRunnerStore", "TestFeedRelay"]),
            testsLine: "Rigorous run in the simulator · Admin only · not installed on iPhone (one big push) · awaiting your Face ID"
        ),
        PublicUpdateItem(
            id: "pub-sync-nearby",
            title: "Your devices act as one",
            summary: "Start something on one device and it's already open at the same point on the other: an Inly SI chat, Bloodbook or RR, Goals, or the screen you were on. Open Inly within 30 minutes of using another device and it picks up there, with a short note saying where from. While you're using a device it never jumps on its own; it shows a banner (\u{201C}Ry's Mac is in Goals · Follow\u{201D}). A small chip under the Admin chip always says which device you're on and how many others are nearby; tap it for Devices. Pairing is one time: your Mac is already paired through Inly Admin, and any other device pairs with a 6-digit code checked digit by digit, with the same check code shown on both. Devices find each other on your own Wi-Fi only (Bonjour), connect directly with TLS and a key only the paired devices have, and send just the small changes. If two devices change the same thing, the most recent change wins. No server is involved. Inly SI still thinks only on the iPhone you're holding; sync carries state, not model calls. Chats from another device are added, never deleted, and a Bloodbook stay point from another iPhone is applied only while Bloodbook is closed, after the current one is backed up. Nearby is on by default and can be turned off in Devices. Admin preview only; public build 271054 is unchanged.",
            publicBuild: "271054",
            files: [
                "InlyAdmin/InlyAdmin/Sync/InlySyncCore.swift",
                "InlyAdmin/InlyAdmin/Sync/InlySyncNode.swift",
                "InlyAdmin/InlyAdmin/Sync/InlySyncService.swift",
                "InlyAdmin/InlyAdmin/Sync/InlySyncBridge.swift",
                "InlyAdmin/InlyAdmin/Sync/InlySyncDevicesView.swift",
                "InlyHub/Hub/HubRootView.swift",
                "InlyAdmin/InlyAdmin.xcodeproj/project.pbxproj",
                "Tools/InlyAdminRelay/Sources/InlyAdminRelay/Sync/InlySyncCore.swift",
                "Tools/InlyAdminRelay/Sources/InlyAdminRelay/Sync/InlySyncNode.swift",
                "Tools/InlyAdminRelay/Sources/InlyAdminRelay/Sync/SyncHost.swift",
                "Tools/InlyAdminRelay/Sources/InlyAdminRelay/main.swift",
                "Tools/InlyAdminRelay/Tests/InlyAdminRelayTests/SyncTests.swift",
                "Shared/sync-protocol/INLY-SYNC-PROTOCOL.md",
                "Shared/sync-protocol/inly-sync-state.v1.schema.json",
                "Shared/sync-protocol/inly-sync-messages.v1.schema.json",
                "SYNC-PRIVACY-POLICY-DIFF.txt",
                "CHANGELOG-BIGPUSH/pub-sync-nearby.md"
            ],
            state: "awaiting-confirm",
            holdReason: nil,
            architecture: graph(modules: ["Sync", "Admin", "Relay"], views: ["InlySyncBridge", "InlySyncDevicesView", "HubRootView"], services: ["InlySyncService", "InlySyncNode", "SyncReplica", "SyncHost"], changed: ["HubRootView", "InlySyncBridge", "InlySyncService"]),
            testsLine: "SyncTests 15 passed (pairing, TLS-PSK, last writer wins, replay, strangers refused) · Admin module typecheck clean · not installed on iPhone (one big push) · awaiting your Face ID"
        ),
        PublicUpdateItem(
            id: "pub-sync-icloud",
            title: "iCloud for your devices (on by default)",
            summary: "A second way for your devices to catch up when they aren't on the same Wi-Fi. On by default; you can turn it off in Devices. It keeps the same small state (where you are, chats, Bloodbook stay point, Goals) in your own private iCloud database. Every entry is end-to-end encrypted on the iPhone before upload (ChaChaPoly, with a key only your devices hold through iCloud Keychain), and even the field names are hashed, so Apple stores locked copies only. Nothing goes to Inly or anyone else, and Inly SI still runs only on your iPhone. Turning it off stops all iCloud traffic. Admin preview only; public build 271054 is unchanged.",
            publicBuild: "271054",
            files: [
                "InlyAdmin/InlyAdmin/Sync/InlySyncCloud.swift",
                "InlyAdmin/InlyAdmin/Sync/InlySyncService.swift",
                "InlyAdmin/InlyAdmin/Sync/InlySyncDevicesView.swift",
                "InlyHub/PrivacyInfo.xcprivacy",
                "SYNC-PRIVACY-POLICY-DIFF.txt",
                "CHANGELOG-BIGPUSH/pub-sync-icloud.md"
            ],
            state: "awaiting-confirm",
            holdReason: nil,
            architecture: graph(modules: ["Sync", "Admin"], views: ["InlySyncDevicesView"], services: ["InlySyncCloud", "InlySyncService"], changed: ["InlySyncCloud"]),
            testsLine: "Signed device build passes (iCloud.com.inly.hub.admin, CloudKit, WeatherKit in the signature) · not run against CloudKit on a device yet · awaiting your Face ID"
        ),
        PublicUpdateItem(
            id: "pub-sync-web",
            title: "Inly on the web, from your Mac",
            summary: "A web version of Inly served by your Mac, next to the Inly relay, and reachable only on your own network: http://localhost:8737 on the Mac, or https://<your Mac>.local:8738 from a phone or tablet on your Wi-Fi. Nothing is hosted online, and there is no domain or cloud. It pairs once with a code from Devices › Pair a browser (or a QR code that carries the code in a part of the link browsers never send). Then it shows which device you're on, continues your Inly SI chats, Bloodbook and Goals, and follows or hands off to your iPhone. A message typed on the web is answered by Inly SI on your iPhone, on-device. It's built mobile-first and installable, with an offline copy of what it last saw, and it is the starting point for Android. Admin preview only; public build 271054 is unchanged.",
            publicBuild: "271054",
            files: [
                "Tools/InlyAdminRelay/Web/index.html",
                "Tools/InlyAdminRelay/Web/app.css",
                "Tools/InlyAdminRelay/Web/manifest.webmanifest",
                "Tools/InlyAdminRelay/Web/sw.js",
                "Tools/InlyAdminRelay/Web/js/app.js",
                "Tools/InlyAdminRelay/Web/js/ui.js",
                "Tools/InlyAdminRelay/Web/js/protocol.js",
                "Tools/InlyAdminRelay/Web/js/crypto.js",
                "Tools/InlyAdminRelay/Web/js/replica.js",
                "Tools/InlyAdminRelay/Sources/InlyAdminRelay/Sync/WebGateway.swift",
                "Tools/InlyAdminRelay/Sources/InlyAdminRelay/Sync/WebDemo.swift",
                "Tools/InlyAdminRelay/Sources/InlyAdminRelay/Sync/SyncHost.swift",
                "Tools/InlyAdminRelay/Sources/InlyAdminRelay/main.swift",
                "InlyAdmin/InlyAdmin/Sync/InlySyncDevicesView.swift",
                "CHANGELOG-BIGPUSH/pub-sync-web.md"
            ],
            state: "awaiting-confirm",
            holdReason: nil,
            architecture: graph(modules: ["Web", "Relay", "Sync"], views: ["PairView", "HomeView", "SIView", "BloodbookView", "GoalsView"], services: ["WebGateway", "SyncHost", "Replica"], changed: ["WebGateway", "app.js"]),
            testsLine: "Web gateway tests passed (pairing, sealed state, DNS-rebinding and path checks) · end-to-end in Chrome against the relay demo · not installed (one big push) · awaiting your Face ID"
        ),
        PublicUpdateItem(
            id: "pub-inlysi-adaptive-red",
            title: "Brighter reds in the dark",
            summary: "Inly SI can tell when you're in a dark room and slightly brightens the app's reds so they stay visible, the way a display quietly adapts at night. It never uses the camera or a private light sensor. It infers darkness from this iPhone's screen brightness (including Auto-Brightness), the time, and the sunset estimate already used by living worlds, with a latch so the color never flickers. The lift is small and capped: luminance only, the same crimson, no neon bloom and no change to layout. The fade takes about 1.8 seconds. Reduce Transparency and Increase Contrast skip the extra glow, and contrast is kept within the WCAG AA bar. A switch in Settings, “Brighter reds in the dark,” is on by default. The darkness reading is available to other Inly SI features as a context signal with its source and how sure Inly is, for example “Screen brightness · Likely.” Admin preview only; public build 271054 is unchanged.",
            publicBuild: "271054",
            files: [
                "InlyAdmin/InlyAdmin/AdminPipeline/AdaptiveRed/InlyAdaptiveRedMath.swift",
                "InlyAdmin/InlyAdmin/AdminPipeline/AdaptiveRed/InlyAdaptiveRed.swift",
                "Shared/CalmSession/CalmSessionAttributes.swift",
                "InlyHub/Hub/Theme.swift",
                "InlyHub/Hub/Marks.swift",
                "InlyHub/Hub/InlySettingsView.swift",
                "InlyHub/InlyHubApp.swift",
                "InlyHub/Hub/HubRootView.swift",
                "InlySICore/Sources/InlySICore/Schema.swift",
                "InlySICore/Sources/InlySICore/CapabilityRegistry.swift",
                "InlyAdmin/InlyAdmin/SICore/InlySICoreHooks.swift",
                "CHANGELOG-BIGPUSH/pub-inlysi-adaptive-red.md"
            ],
            state: "awaiting-confirm",
            holdReason: nil,
            architecture: graph(modules: ["Inly SI", "Theme"], views: ["InlySettingsView", "HomeMarkView"], services: ["InlyAdaptiveRed", "InlySICore"], changed: ["InlyAdaptiveRed", "InlyPalette", "Theme", "InlySettingsView"]),
            testsLine: "AdaptiveRedEval logic tests · contrast checks · queued for the full rigorous run · not installed on iPhone (one big push) · awaiting your Face ID"
        ),
        PublicUpdateItem(
            id: "pub-network-ledger",
            title: "What left your phone",
            summary: "A Settings screen lists every network connection the app has ever made, so a claim that Inly SI runs on this iPhone can be checked. Empty, it reads “Nothing has left your phone.” Each row shows the time, the host (never a full URL), the purpose, the size if it is known, and whether you allowed it — never the payload. Live connection alerts, on by default, show a small Apple-like banner while a request is in flight (for example “Syncing to iCloud”). Tapping it opens this list; the banner fades when the request ends. A thin Inly-red loading bar sits inside the banner: determinate when the bytes are known, a soft shimmer otherwise, easing out when the request ends, and still under Reduce Motion. It uses the same crimson as the rest of the app, including brighter reds in the dark, with no neon glow. Admin preview only; public build 271054 is unchanged.",
            publicBuild: "271054",
            files: [
                "InlySICore/Sources/InlySICore/NetworkLedger.swift",
                "InlyHub/Hub/InlyNetwork.swift",
                "InlyHub/Hub/WhatLeftYourPhoneView.swift",
                "InlyHub/Hub/NetworkLivePill.swift",
                "InlyHub/Hub/InlySettingsView.swift",
                "InlyHub/Hub/HubRootView.swift",
                "CHANGELOG-BIGPUSH/pub-network-ledger.md"
            ],
            state: "awaiting-confirm",
            holdReason: nil,
            architecture: graph(modules: ["Inly SI", "Privacy"], views: ["WhatLeftYourPhoneView", "NetworkLivePillView", "InlySettingsView"], services: ["NetworkLedger", "InlyNetwork", "InlySICore"], changed: ["NetworkLedger", "InlyNetwork", "WhatLeftYourPhoneView", "NetworkLivePill"]),
            testsLine: "InlySICore and NetworkLedgerEval logic tests · queued for the next full rigorous run · not installed on iPhone (one big push) · awaiting your Face ID"
        ),
        PublicUpdateItem(
            id: "admin-inly-doctor",
            title: "Inly Doctor",
            summary: "Inly SI · Admin › Inly Doctor runs health checks on this Mac and this iPhone and flags problems before they break a build. Each check is Clear, Look, or Fix, with a plain-language explanation and what to do. It checks free space on this Mac (Look under 6 GB, Fix under 4 GB, and lists the largest caches you can reclaim), the Admin relay (com.inly.adminrelay, ports 8737 and 8738, version), signing and provisioning (team PSX3PDT778, profile expiry, iCloud.com.inly.hub.admin, entitlements), the on-device Qwen3 runtime bundle (present, size, load time), sync, What left your phone, Bloodbook engine drift, and the latest rigorous test run. Mac checks run through the relay once it ships in the one big push, or from Tools/InlyDoctor/collect.py until then. Phone checks run on this iPhone. Admin only; the public app is unchanged and nothing is installed on your iPhone until the one big push.",
            publicBuild: "271054",
            files: [
                "InlySICore/Sources/InlySICore/InlyDoctor.swift",
                "InlyAdmin/InlyAdmin/AdminPipeline/Doctor/InlyDoctorView.swift",
                "InlyAdmin/InlyAdmin/AdminPipeline/Doctor/InlyDoctorStore.swift",
                "InlyAdmin/InlyAdmin/AdminPipeline/Doctor/InlyDoctorCoreAdapter.swift",
                "Tools/InlyDoctor/collect.py",
                "CHANGELOG-BIGPUSH/admin-inly-doctor.md"
            ],
            state: "awaiting-confirm",
            holdReason: nil,
            architecture: graph(modules: ["Admin", "Relay", "Inly SI Core"], views: ["InlyDoctorSection", "InlyDoctorView"], services: ["InlyDoctor", "InlyDoctorStore", "InlyAdminRelay", "NetworkLedger"], changed: ["InlyDoctorView", "InlyDoctor", "InlyDoctorStore"]),
            testsLine: "InlySICore InlyDoctorTests · queued for the next full rigorous run · Admin only · not installed on iPhone (one big push) · awaiting your Face ID"
        ),
        PublicUpdateItem(
            id: "pub-weekly-bloodbook-checkin",
            title: "Weekly Bloodbook check-in",
            summary: "Inly's mission is to give people their time back, so check-ins are weekly, not daily: one short Bloodbook check-in every Monday. Inly SI picks the moment on this iPhone from usual unlock and free times, your calendar if you already allowed it, learned quiet hours, and whether the room looks dark, or uses a Monday 6:30 PM window when there is not enough data. A Bloodbook-style Live Activity (Inly red, no neon) can appear on the lock screen, and a local notification stands in when the app is not running, because nothing leaves this iPhone. The offer is short (“A short check-in for this week. Take a minute when you're ready.” / “Your time is yours.”) and if Monday is missed, the next offer is next Monday. History stays readable in the sheet and in Admin. Word and Person of the Day stay daily; they are not check-ins. Admin preview only; public build 271054 is unchanged.",
            publicBuild: "271054",
            files: [
                "InlySICore/Sources/InlySICore/WeeklyCheckInTiming.swift",
                "InlyHub/Hub/WeeklyCheckIn.swift",
                "InlyHub/Hub/WeeklyCheckInTiming.swift",
                "Shared/CalmSession/CalmSessionAttributes.swift",
                "InlyHubWidgets/CalmSessionLiveActivity.swift",
                "CHANGELOG-BIGPUSH/pub-weekly-bloodbook-checkin.md"
            ],
            state: "awaiting-confirm",
            holdReason: nil,
            architecture: graph(modules: ["Inly SI", "H3r", "Widgets"], views: ["WeeklyCheckInView", "WeeklyCheckInLockScreenView", "DailyFeedCards"], services: ["WeeklyCheckInTiming", "WeeklyCheckInStore", "WeeklyCheckInScheduler", "InlySICore"], changed: ["WeeklyCheckInTiming", "WeeklyCheckInStore", "CalmSessionLiveActivity", "DailyFeedCards"]),
            testsLine: "InlySICore timing tests · WeeklyCheckInEval · queued for the next full rigorous run · not installed on iPhone (one big push) · awaiting your Face ID"
        ),
        PublicUpdateItem(
            id: "pub-work-focus",
            title: "Work Focus mode",
            summary: "Inly is not a social media app, so people can use it at work. When you add the Inly filter to your iOS Work Focus, Inly SI stays practical — planning, timing questions, and a short reset between tasks — and Bloodbook and other horror worlds stay hidden until after hours. The Monday Bloodbook Live Activity is held until Work Focus ends, and if it is still Monday it is shown then; it does not roll to Tuesday. A Privacy row shows whether Work Focus is on. The filter and Focus status are read on this iPhone only. Admin preview only; public build 271054 is unchanged.",
            publicBuild: "271054",
            files: [
                "InlySICore/Sources/InlySICore/WorkFocus.swift",
                "InlyHub/Hub/WorkFocusStore.swift",
                "InlyHub/Hub/WorkFocusFilterIntent.swift",
                "InlyHub/Hub/WorkFocusViews.swift",
                "CHANGELOG-BIGPUSH/pub-work-focus.md"
            ],
            state: "awaiting-confirm",
            holdReason: nil,
            architecture: graph(modules: ["Inly SI", "H3r", "Privacy"], views: ["WorkFocusAfterHoursView", "WorkFocusSettingsSection", "InlySettingsView"], services: ["WorkFocusState", "WorkFocusStore", "InlyWorkFocusFilter", "InlySICore"], changed: ["WorkFocusStore", "WorkFocusAfterHoursView", "ContextAssembler", "CompanionPersona"]),
            testsLine: "InlySICore WorkFocusTests · queued for the next full rigorous run · not installed on iPhone (one big push) · awaiting your Face ID"
        ),
        PublicUpdateItem(
            id: "pub-nav-settings-refresh",
            title: "Nav, chat bar, hold menus, refresh logo and Settings",
            summary: "Inly Hub build 271056 brings seven changes to the same screens, all simulator-tested and waiting for your Face ID. The tab bar is now a smaller Photos-style glass capsule (162 x 48 pt, three tabs 54 pt apart, 64 pt tall touch area), with #690008 as the only red. The Inly SI chat bar floats: the + and the field are their own glass shapes, and the + tray takes the keyboard's place so the bar doesn't jump. Holding a tab opens its menu: Home opens your profile card, LUV's three picks moved into its hold menu (the floating slot bar is gone), and Bloodbook and RR moved into H3r's hold menu (the top switch is gone; Stay, Deeper and Enough stay). Nav fixes: no swipe-back clipping, chat-suggestion ghosting or tab-bar squish, no black flash into Bloodbook, no blank LUV or stray bar, Word and Person sheets stay in sync, and the first LUV tap after launch now opens LUV. The Home refresh logo is heavier: clean #690008 vector strokes with no sparks, dots or glow, an eased-in pull, damped springs and a soft settle tap. Settings now looks like Apple's, with live search, and What I remember and Future Self push inside Settings. New in 271056: the Inly SI chat is solid black edge to edge, so the Home feed no longer shows through under the home indicator, behind the keyboard or the + tray, or during the swipe back (the chat was clipped to the safe area; the bar spacing is unchanged). The LUV to H3r tap that stayed on LUV once in the 6:16 PM run switched correctly in two new runs (the second with touch logging); it hasn't happened again, so its cause is still open. Not installed on iPhone (one big push).",
            publicBuild: "271056",
            files: [
                "InlyHub/Hub/InlyMiniTabBar.swift",
                "InlyHub/Hub/InlyNativeTabs.swift",
                "InlyHub/Hub/TabHoldMenu.swift",
                "InlyHub/Hub/HubModel.swift",
                "InlyHub/Hub/HubRootView.swift",
                "InlyHub/Hub/Theme.swift",
                "InlyHub/Hub/CompanionView.swift",
                "InlyHub/Daily/DailyViews.swift",
                "InlyHub/Hub/HomeMarkView.swift",
                "InlyHub/Hub/HomePull.swift",
                "InlyHub/Hub/Panes.swift",
                "InlyHub/Hub/InlySettingsView.swift",
                "InlyHub/Hub/MemoryNotesView.swift",
                "InlyHub/Hub/FutureSelfView.swift",
                "TESTING/RigorousUITests/P2ScreensTests.swift",
                "CHANGELOG-BIGPUSH/pub-nav-settings-refresh.md"
            ],
            state: "awaiting-confirm",
            holdReason: nil,
            architecture: graph(modules: ["Nav", "Inly SI", "H3r", "Settings"], views: ["InlyMiniTabBar", "TabHoldMenu", "CompanionView", "HomeMarkView", "InlySettingsView"], services: ["HubModel", "HomePull", "InlyNativeTabs"], changed: ["InlyMiniTabBar", "TabHoldMenu", "CompanionView", "HomeMarkView", "InlySettingsView", "HomePull", "InlyNativeTabs"]),
            testsLine: "Build 271056: NavBarBehaviorTests compact 6:48 PM: tap LUV -> LUV, tap H3r -> H3r, 18/18 edge taps, drags, minimize, hold menus pass (6:34 PM run the same); LUV to H3r miss from 6:16 PM not reproduced, cause open · ChatBarShotsTests 6:59 PM: bottom 120 px of the chat is pure black with keyboard closed and + tray open · SettingsNativeTests pass (271055) · refresh XCUITest label lookup failed, refresh visible on screen · simulator only · not installed on iPhone (one big push) · awaiting your Face ID",
            screenshots: [
                "review-bigpush-nsr271055-home.jpg",
                "review-bigpush-nsr271055-home-hold-menu.jpg",
                "review-bigpush-nsr271055-luv.jpg",
                "review-bigpush-nsr271055-luv-hold-menu.jpg",
                "review-bigpush-nsr271055-h3r-bloodbook.jpg",
                "review-bigpush-nsr271055-h3r-hold-menu.jpg",
                "review-bigpush-nsr271055-h3r-rr.jpg",
                "review-bigpush-nsr271055-chat-keyboard.jpg",
                "review-bigpush-nsr271055-chat-plus-tray.jpg",
                "review-bigpush-nsr271055-chat-swipe-back.jpg",
                "review-bigpush-nsr271055-refresh-closeup.png",
                "review-bigpush-nsr271055-settings.jpg",
                "review-bigpush-nsr271055-settings-what-i-remember.jpg",
                "review-bigpush-nsr271055-settings-future-self.jpg",
                "review-bigpush-nsr271055-settings-search.jpg"
            ]
        ),
        PublicUpdateItem(
            id: "pub-bigpush-271057",
            title: "Inly Hub 271057: RSI v2 answers, multi-line replies and the Nov 20 screens",
            summary: "Inly Hub build 271057 gathers everything simulator-checked since 271056, waiting for your Face ID. Inly SI's on-device model now answers the way RSI v2 was trained and scored: the same instructions (brief work, then a Final answer: line), up to 666 tokens instead of 160, temperature 0.7, top-p 0.9. The model weights are not changed in this build (v2r2 adoption is still your call). Long answers show as real multi-line text: the work keeps its line breaks and the Final answer line sits on its own line below it in semibold white, never cut off. Also in this build from Nov 20 (absorbs pub-nav-back-header): the nav bar rebuilt to match the iOS bar (273 x 62 pt glass, centre 52 pt above the bottom, darker selection pill, icon plus label, clear glass only while touching), History and Sessions, profile and info page, launch screen text, credits, 12-hour History times, the month label fix, and the Basic fallback fix (a memory warning pauses Inly SI for a short window and it comes back by itself on the next message). #690008 is the only red. Simulator only; the simulator can't run the model, so chat answers in the tests come from a DEBUG-only simulator stand-in. Not installed on iPhone (one big push).",
            publicBuild: "271057",
            files: [
                "InlyHub.xcodeproj/project.pbxproj",
                "InlyHub/OnDeviceModel/InlySIEngineCore.swift",
                "InlyHub/OnDeviceModel/InlySIruntimeCompanion.swift",
                "InlyHub/OnDeviceModel/InlySIEngine.swift",
                "InlyHub/Hub/CompanionView.swift",
                "InlyHub/Hub/InlyMiniTabBar.swift",
                "InlyHub/Hub/InlyNavButtons.swift",
                "InlyHub/Hub/HubModel.swift",
                "InlyHub/Hub/TabHoldMenu.swift",
                "InlyHub/Hub/Theme.swift",
                "InlyHub/Hub/Panes.swift",
                "InlyHub/Hub/InlyNativeTabs.swift",
                "InlyHub/Hub/HistoryView.swift",
                "InlyHub/Hub/InlySessionsView.swift",
                "InlyHub/Hub/InlySessionSwarm.swift",
                "InlyHub/Hub/ProfileView.swift",
                "InlyHub/Hub/InlyIntroView.swift",
                "InlyHub/Hub/CompanionRules.swift",
                "InlyHub/Hub/CompanionSession.swift",
                "TESTING/RigorousUITests/P5to7Tests.swift",
                "TESTING/run-rigorous.sh",
                "CHANGELOG-BIGPUSH/pub-bigpush-271057.md",
                "CHANGELOG-BIGPUSH/pub-nav-back-header.md"
            ],
            state: "awaiting-confirm",
            holdReason: nil,
            architecture: graph(modules: ["Inly SI", "Nav", "History"], views: ["CompanionView", "InlyMiniTabBar"], services: ["InlySIEngine", "InlySIEngineCore", "InlySIruntimeCompanion", "CompanionSession"], changed: ["CompanionView", "InlyMiniTabBar", "InlySIEngine", "InlySIEngineCore", "InlySIruntimeCompanion"]),
            testsLine: "Build 271057, simulator only: full rigorous run 20261121-082037 (8:20-10:39 AM ET, 138 min): 77 pass, 24 fail, 1 pending, 3 timed out, 2 measured · this item's 3 tests pass (nav bar 273 x 62 pt at 52 pt; long multi-line answer with the Final answer line below the work; Basic during a memory pause, then Inly SI back by itself) · rerun 20261121-104059 after fixing out-of-date tests: 16 pass, 2 fail (profile menu 4/4, profile bar, tab icon pixels, every public screen now pass) · still failing: Admin's unlock sheet blocked 9 Admin-side tests, out-of-date Bloodbook/RR switch checks (switch removed in 271056), Settings walk test, chat bar 61 pt above the keys (limit 48), Dynamic Type audit (fixed-size text incl. new 10 pt tab labels), cold start 8.0 s (limit 4 s), iCloud switch default, widget icon tile edge, registry label · chat answers came from a DEBUG simulator stand-in, not the model · 666 tokens untested on a phone · not installed on iPhone · awaiting your Face ID",
            screenshots: [
                "review-bigpush-271057-nav-Home.png",
                "review-bigpush-271057-nav-LUV.png",
                "review-bigpush-271057-nav-H3r.png",
                "review-bigpush-271057-closeup-nav-Home.png",
                "review-bigpush-271057-long-answer.png",
                "review-bigpush-271057-closeup-long-answer.png",
                "review-bigpush-271057-fallback-1-model.png",
                "review-bigpush-271057-fallback-2-basic.png",
                "review-bigpush-271057-fallback-3-model-back.png",
                "review-bigpush-271057-closeup-fallback-2-basic-header.png"
            ]
        ),
        PublicUpdateItem(
            id: "pub-v2r2-271058",
            title: "Inly Hub 271058: Inly SI runs the RSI v2r2 adapter",
            summary: "Inly Hub build 271058 sits on top of 271057, which you confirmed, and adds only one thing: Inly SI now answers with the RSI v2 round-2 (v2r2) adapter, which scored 84.06% on the dev set against 73.51% for the base (five-seed mean). The the retired on-device model 4-bit base weights are unchanged. v2r2 is a 21 MB LoRA adapter (rank 8, attention in all 40 layers) applied at runtime, exactly as it was trained and scored. It is not merged into the 4-bit weights, because re-quantizing would have rounded away about 93% of what it learned. It ships in the model bundle's lora folder in the public app only; Inly Admin does not carry it. On the Mac, the app's own Swift code was checked against runtime with v2r2: every difference was an exact or near tie between two words. Memory at 666 tokens peaks at 2.24 GB, under the app's 2.4 GB load check (phones without that much free memory answer with Basic). Each word takes about 1.6 times as long to generate as the base. Simulator only; the simulator can't run the model. Not installed on iPhone.",
            publicBuild: "271058",
            files: [
                "InlyHub.xcodeproj/project.pbxproj",
                "InlyHub/OnDeviceModel/InlySIretired-modelDense.swift",
                "InlyHub/OnDeviceModel/InlySIModel.bundle/lora/adapters.safetensors",
                "InlyHub/OnDeviceModel/InlySIModel.bundle/lora/adapter_config.json",
                "InlyHub/OnDeviceModel/InlySIModel.bundle/lora/PROVENANCE.txt",
                "InlyHub/OnDeviceModel/InlySIModel.bundle/lora/CHECKSUMS.sha256",
                "CHANGELOG-BIGPUSH/pub-v2r2-271058.md"
            ],
            state: "awaiting-confirm",
            holdReason: nil,
            architecture: graph(modules: ["Inly SI"], views: ["CompanionView"], services: ["InlySIEngineCore", "InlySIretired-model"], changed: ["InlySIretired-model"]),
            testsLine: "Build 271058, simulator plus Mac · Mac check of the app's own Swift code against runtime with v2r2: 3 of 5 fixed prompts word-for-word identical; the other 2 split at an exact or near tie between two words (margin 0.0 and 0.25), then kept following v2r2, not the base · memory at 666 tokens: 2.24 GB peak (base 2.28 GB), app loads only with 2.4 GB free · about 1.6x slower per word than the base (Mac Debug) · app bundle +20 MB, lora folder verified in the built app · rigorous run 20261121-125435 (12:54-1:33 PM ET): 29 pass, 3 fail, 1 pending · Inly SI answer tests (8) pass, shaped answers 4/4, focus on me 5/5, hold latency and relaunch pass · failed: 271057's Basic-fallback test (the chat field never got keyboard focus after a 22 s launch while the Mac was low on memory; not rerun because the Mac was low on disk), widget icon tile edge and registry label (both failing before this build) · the simulator can't run the model, so chat answers there come from a stand-in · not installed on iPhone · awaiting your Face ID",
            screenshots: [
                "review-v2r2-271058-before-after-plane.png",
                "review-v2r2-271058-before-after-walk.png",
                "review-v2r2-271058-before-after-grammar.png"
            ]
        ),
    ]
}
