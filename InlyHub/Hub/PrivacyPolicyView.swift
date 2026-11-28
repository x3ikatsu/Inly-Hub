// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Drop-in view for Hub/: present from About. Policy text only; attorney notes are not included.

import SwiftUI

struct PrivacyPolicyView: View {
    var onClose: (() -> Void)? = nil
    var onScroll: ((CGFloat, CGFloat) -> Void)? = nil

    #if !INLY_ADMIN
    /// 271074 calm pass: a short summary first; the full policy below it, word for word, after one tap.
    @State private var showFull = false
    #endif

    var body: some View {
        ScrollView {
            #if INLY_ADMIN
            fullPolicy
            #else
            VStack(alignment: .leading, spacing: 0) {
                CalmPolicySummary(showFull: $showFull)
                    .padding(.bottom, showFull ? 30 : 0)
                if showFull {
                    fullPolicy
                        .padding(.horizontal, -24)
                        .padding(.top, -8)
                        .transition(.opacity)
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 8)
            .padding(.bottom, showFull ? 0 : HubTheme.dockClearance + 28)
            #endif
        }
        .background(HubTheme.bg)
        .navigationTitle("Privacy Policy")
        .navigationBarTitleDisplayMode(.large)
        // Default system bar + scroll-edge effect (no opaque fill).
        .toolbarColorScheme(.dark, for: .navigationBar)
        .onScrollGeometryChange(for: CGFloat.self) { geo in
            geo.contentOffset.y
        } action: { old, new in
            onScroll?(new, new - old)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            // Extra clearance so the last paragraph sits above the dock.
            Color.clear.frame(height: 8)
        }
    }

    /// The policy text, unchanged. (Admin's body is exactly this, as before.)
    private var fullPolicy: some View {
            VStack(alignment: .leading, spacing: 0) {
                Text("Inly Hub")
                    .font(.inly(22, weight: .medium))
                    .tracking(-0.4)
                    .foregroundStyle(HubTheme.fg)
                    .padding(.bottom, 6)
                Text("Effective November 16, 2026")
                    .font(.inly(13, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.55))
                    .padding(.bottom, 28)
                ForEach(Self.sections, id: \.title) { section in
                    Text(section.title)
                        .font(.inly(17, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.96))
                        .padding(.bottom, 10)
                        .padding(.top, 14)
                    ForEach(Array(section.paragraphs.enumerated()), id: \.offset) { _, paragraph in
                        Text(paragraph)
                            .font(.inly(16, weight: .regular))
                            .foregroundStyle(Color.white.opacity(0.82))
                            .lineSpacing(5)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.bottom, 16)
                    }
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 8)
            .padding(.bottom, HubTheme.dockClearance + 28)
    }

    private struct Section: Sendable {
        var title: String
        var paragraphs: [String]
    }

    private static let sections: [Section] = [
        Section(
            title: "Who we are",
            paragraphs: [
                "This policy describes how the Inly Hub iOS app (bundle identifier com.inly.hub) handles information. The app is offered by Inly, Inc., a Virginia stock corporation (formation pending). In this policy, “Inly,” “we,” and “us” mean Inly, Inc. and the Inly Hub app.",
                "Rylan O'Neal Smith personally founded, created, and solely owns Inly, LUV, H3r and BLOODBOOK.",
                "If you have questions about this policy or the app, email ryluvh3r@icloud.com."
            ]
        ),
        Section(
            title: "Our approach",
            paragraphs: [
                "Inly Hub is built so your words and health information stay on your iPhone. The companion talks with you using Apple’s on-device Foundation Models. Your journal, chat history, and profile are stored in a private database on the device (SwiftData), with Apple’s iCloud and CloudKit turned off for that store.",
                "The app does not use a cloud language model as a fallback. The iOS app does not send your chats, journal, Bloodbook state, or Apple Health information over the internet, and it does not include analytics, advertising, or crash-reporting software that would transmit your information to Inly or to a third party. The only time the app uses the network is if you choose Sign in with Apple, which is handled by Apple and shares only your name (not your email). That name is saved on this iPhone and is not sent to Inly. You can choose Always, Ask each time, or Off for what Inly SI can access (Apple Health, Photos, Camera, Microphone, and journal tools); those choices stay on this iPhone. When you choose Ask each time, Inly SI confirms in the chat before a tool runs, and a small indicator appears while a tool or Health read is in progress. An access log of those actions is stored only on this iPhone and can be cleared in Settings. Inly SI can also keep compact, non-sensitive lessons on this iPhone about which tools and prompts worked, so later answers can be faster and use less energy. Those lessons do not include your chat text or Health values, are never used for crisis help, and never reuse a poem. You can turn this off with Learn from chats, and you can clear what it has learned in Settings. The app still works if you decline a permission, with that feature unavailable. Inly SI can watch for hangs, failed saves, and stuck screens on this iPhone and try a safe, reversible fix, such as resetting a stuck view or retrying a save. A fix is only marked as fixed when several separate checks agree; if they disagree, it is left unresolved and a report can be saved on this iPhone. You can read caught issues and saved reports in Settings › Privacy › Diagnostics, and you can share a report only if you turn on Share diagnostics and tap Share. Nothing is sent automatically. Inly SI also chooses a local engine for each message (Apple Intelligence when it is available, otherwise Basic), and if one engine fails it can wait and retry or switch to the other on this iPhone. That choice and any fallback stay in the on-device diagnostics log and can be cleared with the same Clear control. No model is downloaded, and no cloud engine is used."
            ]
        ),
        Section(
            title: "Information on your iPhone",
            paragraphs: [
                "The kinds of information below are kept on your device so the app can work. Inly does not operate a cloud account or server that receives this information."
            ]
        ),
        Section(
            title: "Companion, journal, history, and profile",
            paragraphs: [
                "When you use the companion, the app stores on your iPhone: the messages you and Inly exchange; a short rolling summary of older turns in that chat; your chat history, so you can reopen a past conversation; journal entries you write or choose to keep from a chat; the name and handle shown on your profile in the app; and a record of which chat is currently open.",
                "The companion may also keep a small number of short, on-device notes so it can help you better over time — for example, how you like answers, subjects that come up often, and approaches that helped. These notes stay on your iPhone. They are limited in length, and they are written so they avoid names, places, and sensitive details. You can pause new notes, or clear the notes Inly already has, in Settings or in What Inly remembers.",
                "None of this is uploaded to Inly, and the app does not store it in iCloud."
            ]
        ),
        Section(
            title: "Bloodbook",
            paragraphs: [
                "Bloodbook is the app’s calm-down mode. A small on-device model may keep session state on your iPhone so Bloodbook can work better over time. That state stays on the device."
            ]
        ),
        Section(
            title: "Apple Health",
            paragraphs: [
                "If you choose Connect Apple Health, the app may ask for permission to read and write certain data in the Health app through Apple’s HealthKit framework. You can decline, and the rest of Inly Hub will still work.",
                "With your permission, the app may read: heart rate; heart-rate variability (HRV); resting heart rate; respiratory (breathing) rate; steps; sleep analysis; mindful minutes (mindful sessions); workouts; and, on iOS 18 and later, State of Mind.",
                "With your permission, the app may write: mindful minutes for a Bloodbook session you finish, so that session can appear in Apple Health; and a State of Mind entry only if you choose to save a journal feeling to Apple Health. The app does not guess your mood from chat, and it does not write a State of Mind entry unless you ask.",
                "A short summary of recent health information — for example, how long you slept, or a recent HRV reading — may be used on the device so the companion can answer more thoughtfully and can offer Bloodbook when it may help. That summary stays on your iPhone. It is not sent to Inly, is not stored in iCloud, and is not used to diagnose or treat any condition.",
                "HealthKit data is never used for advertising or marketing, never sold, never stored by Inly in iCloud or any other cloud service, and never shared with third parties.",
                "You can turn off Inly’s access at any time in the iPhone Settings app, under Privacy & Security > Health. Turning off access stops new reads and writes. Samples the app already saved to Apple Health remain in Health until you delete them there.",
                "If you have Health in iCloud enabled on your Apple ID, Apple may sync your Health data across your devices. That is Apple’s feature. It is not Inly storing your health information in iCloud."
            ]
        ),
        Section(
            title: "Face ID and passcode",
            paragraphs: [
                "The app does not collect or store your face, fingerprint, or passcode. If you unlock your iPhone — or an in-app lock — with Face ID or your device passcode, iOS performs that check. Your biometric data stays in Apple’s Secure Enclave. Inly never receives it."
            ]
        ),
        Section(
            title: "Location",
            paragraphs: [
                "The current iOS app does not collect or use your location. If a later version uses location on the device to support Bloodbook, that information would stay on your iPhone, would not be sent to Inly or anyone else, and we would update this policy before that feature is offered."
            ]
        ),
        Section(
            title: "What we do not collect",
            paragraphs: [
                "The app does not use advertising identifiers, and it does not access your contacts or photo library. It does not ask you to create an Inly account or to sign in.",
                "Some switches in Settings, such as Notifications and Sounds, are on-screen controls only in the current app. The app does not request permission to send you push notifications."
            ]
        ),
        Section(
            title: "How we use information",
            paragraphs: [
                "We use what stays on your iPhone only to provide the companion, journal, history, profile, and Bloodbook; to personalize on-device replies and Bloodbook suggestions, including with Apple Health data you allow; to save Bloodbook sessions, and a State of Mind entry if you ask, to Apple Health; and to help the companion support you better through on-device notes.",
                "We do not use this information for advertising, marketing, or building a profile of you for anyone else."
            ]
        ),
        Section(
            title: "Sharing",
            paragraphs: [
                "We do not sell your information. We do not share your chats, journal, profile, Bloodbook state, or HealthKit data with third parties. We do not send that information to Inly’s servers, because the app does not operate a cloud backend for these features.",
                "We may disclose information if required by law. Because this data lives on your iPhone, Inly generally does not have a copy to hand over."
            ]
        ),
        Section(
            title: "Deleting your data",
            paragraphs: [
                "Clear chat in Settings archives the current conversation to History and starts a new one. It does not erase History. You can delete individual chats from History and journal entries from your profile.",
                "Delete all my data in Settings permanently erases your chats, History, journal, profile, learning notes, and the app preferences Inly Hub stores on this iPhone, after you confirm. It does not delete information you saved to Apple Health. To remove or change that Health data, use the Health app.",
                "You can also revoke Inly’s Health access in the iPhone Settings app, under Privacy & Security > Health.",
                "Deleting the Inly Hub app from your iPhone removes the app’s local database and settings on that device. It does not automatically delete information you saved to Apple Health."
            ]
        ),
        Section(
            title: "Children",
            paragraphs: [
                "The app is not directed at children under 13, and we do not knowingly collect personal information from children under 13. If you believe a child under 13 has used the app, email us at ryluvh3r@icloud.com and we will help you remove the app’s data on the device."
            ]
        ),
        Section(
            title: "Not medical advice",
            paragraphs: [
                "Inly Hub, the companion, Bloodbook, and any use of Apple Health data are not medical advice, diagnosis, or treatment, and the app is not a medical device. If you have a health concern, talk to a qualified clinician, or contact emergency services if you may be in danger."
            ]
        ),
        Section(
            title: "Changes",
            paragraphs: [
                "If we change this policy, we will update the effective date and the copy in the app. For material changes, we will also describe the change in the app when we can. The current policy will always be available from About in the app."
            ]
        ),
        Section(
            title: "Contact",
            paragraphs: [
                "Inly, Inc.\nEmail: ryluvh3r@icloud.com",
                "Rylan O'Neal Smith personally founded, created, and solely owns Inly, LUV, H3r and BLOODBOOK."
            ]
        ),
    ]
}

