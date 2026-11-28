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
                Text("Effective November 27, 2026")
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
                "If you have questions about this policy or the app, email privacy@inly-si.com."
            ]
        ),
        Section(
            title: "Our approach",
            paragraphs: [
                "Inly SI is IBM Granite 4.0 Micro, fine-tuned by Inly, running entirely on this iPhone, with a rule-based Basic fallback. Apple's on-device language model is not Inly SI's engine. What you say is not sold, shared, or used for ads. Inly does not run a cloud AI for those replies.",
                "Journal, chats, and profile are stored on this iPhone with SwiftData. That store has CloudKit turned off. Those files use complete file protection and are excluded from backup. Preferences and session metadata that the app seals use AES-256-GCM with a key kept in the iPhone Keychain for this device only, available after the first unlock, and not synced. There is no Secure Enclave key for that data, and this app does not offer a Recovery Key. The public app has no iCloud entitlement. Do not read this as a claim that every file on the phone is end-to-end encrypted.",
                "Before the hub is shown, Inly asks for Face ID or the device passcode. That check is Apple's. Inly does not receive your face, fingerprint, or passcode. After the app has been in the background for a short time, it asks again.",
                "The app does not include advertising or a crash reporter that sends data to Inly. You can choose Always, Ask each time, or Off for tools such as Apple Health, Photos, Camera, and the microphone. Those choices stay on this iPhone. Some features do send a limited request to Apple when you turn them on. Those are described below. A privacy-relay path exists for outbound requests, but this copy does not ship a relay list, so those requests go directly unless a list is installed later."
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
                "Chats and journal entries are not uploaded to Inly. This public app does not store them in iCloud."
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
                "Location is off until you turn on Apple Maps travel times. While the app is open, a trip's start and destination go to Apple so it can return a travel time. A nearby-place search sends a place type, such as a park, and a rough location. Inly does not sell that location or use it for ads."
            ]
        ),
        Section(
            title: "What can leave this iPhone",
            paragraphs: [
                "Calendar and Reminders are read only if you turn them on for For you. Event names, times, and reminder titles stay on this iPhone.",
                "Apple Music is read only if you allow it, so Bloodbook and Calm can follow what is playing and so Inly SI can play, pause, skip, or queue when you ask. Inly does not change your library unless you say yes.",
                "The microphone is used for dictation, and, if you turn it on, so Bloodbook and Calm can react to music in the room. Speech is turned into text on this iPhone. If you also turn on song recognition, a fingerprint of the audio is made on this iPhone and only that fingerprint is sent to Apple to name the song. The recording itself is not sent.",
                "Focus status is read only to tell when Work Focus has ended. It stays on this iPhone.",
                "Apple Health samples you allow are used on this iPhone. They are not sold and are not sent to Inly.",
                "A path exists to send some outbound requests through relays Inly would run. No relay list ships in this copy, so those requests go directly. This policy will be updated when that path is actually in use."
            ]
        ),
        Section(
            title: "What we do not collect",
            paragraphs: [
                "The app does not use advertising identifiers. It does not read your contacts. Photos and the camera are used only when you attach or take a picture for the companion; that media stays on this iPhone. Sign in with Apple, if you use it, is handled by Apple and can share your name, not your email. That name is saved on this iPhone and is not sent to Inly.",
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
                "The app is not directed at children under 13, and we do not knowingly collect personal information from children under 13. If you believe a child under 13 has used the app, email us at privacy@inly-si.com and we will help you remove the app’s data on the device."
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
                "Inly, Inc.\nEmail: privacy@inly-si.com",
                "Rylan O'Neal Smith personally founded, created, and solely owns Inly, LUV, H3r and BLOODBOOK."
            ]
        ),
    ]
}

