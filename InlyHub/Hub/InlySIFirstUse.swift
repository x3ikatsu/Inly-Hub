// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).

import SwiftUI

/// Inly SI's first-use page: shown once, the first time someone swipes to Inly SI
/// (see `InlySIIntroMemory`). Big leading title, one short paragraph, an About sheet,
/// fine print, and one Get Started button. Shared by Inly and Inly Admin.
struct InlySIFirstUseView: View {
    var onStart: () -> Void

    @State private var showAbout = false
    @State private var showPrivacy = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            InlyAppLogo()
                .frame(width: 44, height: 44)
                .padding(.bottom, 22)
                .accessibilityHidden(true)

            Text("Inly SI")
                .font(.inly(40, weight: .bold, relativeTo: .largeTitle))
                .foregroundStyle(HubTheme.fg)
                .accessibilityAddTraits(.isHeader)
            Text("Private. On your iPhone.")
                .font(.inly(17, weight: .medium, relativeTo: .headline))
                .foregroundStyle(HubTheme.muted)
                .padding(.top, 4)

            Group {
                #if INLY_ADMIN
                Text("A calm place to think out loud. Inly SI runs on-device, so what you share stays private. It's here to help you slow down, put words to what you feel, and make sense of your mind, one conversation at a time.")
                #else
                Text("Basic mode gives set replies. Zoey\u{2019}s model isn\u{2019}t loaded yet.")
                #endif
            }
                .font(.inly(17))
                .foregroundStyle(HubTheme.fg.opacity(0.86))
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 22)

            Button {
                showAbout = true
            } label: {
                Label("About Inly SI", systemImage: "info.circle")
                    .font(.inly(15, weight: .medium))
                    .foregroundStyle(HubTheme.caret)
            }
            .buttonStyle(.plain)
            .padding(.top, 18)
            .accessibilityIdentifier("inlysi.about")

            Spacer(minLength: 24)

            VStack(alignment: .leading, spacing: 4) {
                Text("Built by Inly. Runs entirely on your iPhone.")
                Button("Privacy Policy") { showPrivacy = true }
                    .buttonStyle(.plain)
                    .foregroundStyle(HubTheme.caret)
                    .accessibilityIdentifier("inlysi.privacy")
            }
            .font(.inly(12))
            .foregroundStyle(HubTheme.muted)
            .padding(.bottom, 18)

            Button(action: onStart) {
                Text("Get Started")
                    .font(.inly(17, weight: .semibold))
                    .frame(maxWidth: .infinity)
                    .frame(height: 30)
            }
            .buttonStyle(.glassProminent)
            .buttonBorderShape(.capsule)
            .controlSize(.large)
            .tint(HubTheme.caret)
            .accessibilityIdentifier("inlysi.getStarted")
        }
        .padding(.horizontal, 24)
        .padding(.top, 72)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color.black.ignoresSafeArea())
        .sheet(isPresented: $showAbout) { InlySIAboutSheet() }
        #if DEBUG && !INLY_ADMIN
        .onAppear {
            // 271074 screenshot hook: `-inlySIFirstUse YES -inlyAboutSI YES` opens About Inly SI.
            if UserDefaults.standard.bool(forKey: InlySettingsKey.aboutSI.rawValue) {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { showAbout = true }
            }
        }
        #endif
        .sheet(isPresented: $showPrivacy) {
            NavigationStack {
                PrivacyPolicyView(onClose: { showPrivacy = false })
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { showPrivacy = false }
                        }
                    }
            }
            .hubSheetChrome()
        }
    }
}

/// What Inly SI is and isn't, in plain words.
struct InlySIAboutSheet: View {
    @Environment(\.dismiss) private var dismiss
    #if !INLY_ADMIN
    @Environment(\.openURL) private var openURL
    @State private var showNotCrisis = false
    #endif

    var body: some View {
        #if INLY_ADMIN
        legacyBody
        #else
        calmBody
        #endif
    }

    #if !INLY_ADMIN
    /// 271074 calm About (mockup 04): logo, two plain rows, the clinician line in words, and the crisis lines as
    /// buttons. The full crisis text (CrisisResource.body) stays one tap away under the info button.
    private var calmBody: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    VStack(spacing: 14) {
                        CalmBreathingHalo(size: 64)
                        Text("Inly SI")
                            .font(.inly(26, weight: .semibold))
                            .foregroundStyle(HubTheme.fg)
                            .accessibilityAddTraits(.isHeader)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 18)
                    .padding(.bottom, 6)
                    CalmRow(symbol: "iphone", text: String(localized: "Runs on your iPhone."))
                    CalmRow(symbol: "hand.raised", text: String(localized: "You choose what it can see."))
                    CalmRow(symbol: "stethoscope", text: String(localized: "Not a doctor or therapist. It can be wrong. For medical questions, ask a professional."))
                    crisisCard
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 28)
            }
            .scrollContentBackground(.hidden)
            .background(Color.black)
            .navigationTitle("About Inly SI")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .onAppear { CalmHaptics.swell() }
        }
        .presentationDetents([.medium, .large])
        .hubSheetChrome()
    }

    private var crisisCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Label("In danger? Call 911.", systemImage: "phone.fill")
                    .font(.inly(17, weight: .semibold))
                    .foregroundStyle(HubTheme.fg)
                Spacer(minLength: 8)
                Button { withAnimation(HubTheme.ease) { showNotCrisis.toggle() } } label: {
                    Image(systemName: "info.circle")
                        .font(.inlyText(17, weight: .regular, admin: .system(size: 17)))
                        .foregroundStyle(HubTheme.fg.opacity(0.75))
                        .frame(width: 44, height: 32)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("About crisis help")
                .accessibilityIdentifier("about.crisisInfo")
            }
            HStack(spacing: 10) {
                crisisButton(String(localized: "Call 988"), "phone", "tel:988", id: "about.call988")
                crisisButton(String(localized: "Text 988"), "message", "sms:988", id: "about.text988")
            }
            Text("Free and confidential, any time.")
                .font(.inly(14))
                .foregroundStyle(HubTheme.muted)
            Button { call("tel:988") } label: {
                Label("Veterans: dial 988, then press 1", systemImage: "star")
                    .font(.inly(14, weight: .medium))
                    .foregroundStyle(HubTheme.fg.opacity(0.85))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("about.veterans")
            if showNotCrisis {
                Text(CrisisResource.body)
                    .font(.inly(14))
                    .foregroundStyle(HubTheme.fg.opacity(0.8))
                    .fixedSize(horizontal: false, vertical: true)
                    .transition(.opacity)
            }
        }
        .padding(18)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(InlyCrimson.brand, lineWidth: 1.4))
        .accessibilityElement(children: .contain)
    }

    private func crisisButton(_ title: String, _ symbol: String, _ url: String, id: String) -> some View {
        Button { call(url) } label: {
            Label(title, systemImage: symbol)
                .font(.inly(16, weight: .semibold))
                .foregroundStyle(Color.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(InlyCrimson.brand, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }

    private func call(_ string: String) {
        HubHaptics.press()
        // WebPipe everywhere: Firewall-gated link check (crisis lines 911/988 only on tel:/sms:).
        if let url = URL(string: string) { openURL.callFirewallChecked(url) }
    }
    #endif

    private var legacyBody: some View {
        NavigationStack {
            List {
                section(String(localized: "On-device"), "lock.iphone",
                        String(localized: "Inly SI runs on your iPhone. Your conversations aren't sent to a server, and nothing you say leaves your phone."))
                section(String(localized: "Private by design"), "hand.raised",
                        String(localized: "Health and journal access are yours to turn on or off in Settings. Inly SI asks before saving anything."))
                section(String(localized: "What it can't do"), "exclamationmark.bubble",
                        String(localized: "Inly SI isn't a doctor, therapist or emergency service. It can't diagnose anything and it can be wrong. For medical questions, talk to a professional."))
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(CrisisResource.title)
                            .font(.inly(15, weight: .semibold))
                            .foregroundStyle(HubTheme.fg)
                        Text(CrisisResource.body)
                            .font(.inly(14))
                            .foregroundStyle(HubTheme.fg.opacity(0.8))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.vertical, 4)
                } header: {
                    Label("If you're in crisis", systemImage: "phone")
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.black)
            .navigationTitle("About Inly SI")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .hubSheetChrome()
    }

    private func section(_ title: String, _ symbol: String, _ text: String) -> some View {
        Section {
            Text(text)
                .font(.inly(15))
                .foregroundStyle(HubTheme.fg.opacity(0.86))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, 2)
        } header: {
            Label(title, systemImage: symbol)
        }
    }
}

/// "Conversation Suggestions" on the empty state of every new chat, plus the on-device caption.
struct InlySISuggestionList: View {
    var chips: [InlySISuggestions.Chip]
    var onPick: (InlySISuggestions.Chip) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Conversation Suggestions")
                .font(.inly(13, weight: .semibold))
                .foregroundStyle(HubTheme.muted)
                .padding(.leading, 4)
                .accessibilityAddTraits(.isHeader)
            GlassEffectContainer(spacing: 8) {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(chips.enumerated()), id: \.element.id) { index, chip in
                        Button {
                            onPick(chip)
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: chip.symbol)
                                    .font(.inlyText(14, weight: .medium, admin: .system(size: 14, weight: .medium)))
                                    .foregroundStyle(HubTheme.caret)
                                Text(chip.title)
                                    .font(.inly(15, weight: .medium))
                                    .foregroundStyle(HubTheme.fg)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .inlyBlackSurface(in: Capsule()) { $0.glassEffect(.regular.interactive(), in: .capsule) }
                        .accessibilityIdentifier("inlysi.chip.\(index)")
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct InlySIOnDeviceCaption: View {
    var body: some View {
        Text("Basic mode: set replies on this iPhone.")
            .font(.inly(11))
            .foregroundStyle(HubTheme.muted)
            .frame(maxWidth: .infinity)
            .accessibilityIdentifier("inlysi.caption")
    }
}
