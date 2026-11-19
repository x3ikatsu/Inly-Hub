import SwiftUI

struct PostTitle: View {
    var title: String
    var author: String
    var large = false
    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            Text(title)
                .font(.system(size: large ? 22 : 22, weight: .medium))
                .tracking(-0.4)
                .foregroundStyle(HubTheme.fg)
            Text("·")
                .font(.system(size: 18, weight: .regular))
                .foregroundStyle(HubTheme.dim)
            Text(author)
                .font(.system(size: 13, weight: .medium))
                .tracking(0.4)
                .foregroundStyle(Color(white: 0.71))
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.bottom, 4)
    }
}

struct FeedDate: View {
    var text: String
    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .medium))
            .tracking(2)
            .textCase(.uppercase)
            .foregroundStyle(HubTheme.muted)
            .padding(.bottom, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct FeedBody: View {
    var text: String
    var body: some View {
        Text(text)
            .font(.system(size: 16, weight: .regular))
            .foregroundStyle(HubTheme.muted)
            .lineSpacing(4)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct HomeFeed: View {
    var onOpen: (FigureID) -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 52) {
            VStack(alignment: .leading, spacing: 0) {
                FeedDate(text: "13 Sep 26")
                PostTitle(title: "Night paint", author: "Inly", large: true)
                FeedBody(text: "The field is the road after rain. Two strokes hold. The rest is weather.")
                FeedFigure(id: .road, onOpen: onOpen)
            }
            VStack(alignment: .leading, spacing: 0) {
                FeedDate(text: "2 Sep 26")
                PostTitle(title: "Scarce", author: "Ry")
                FeedBody(text: "We do not refresh. We return. The date is the only metric.")
            }
            VStack(alignment: .leading, spacing: 0) {
                rule
                FeedDate(text: "18 Aug 26")
                PostTitle(title: "Black field", author: "Inly")
                FeedBody(text: "Chrome is weather. Content is the field. Nothing else is allowed to speak.")
                FeedFigure(id: .wet, onOpen: onOpen)
            }
            VStack(alignment: .leading, spacing: 0) {
                rule
                FeedDate(text: "3 Aug 26")
                PostTitle(title: "Mark", author: "Ry")
                FeedBody(text: "A mark is a decision that survived the night.")
            }
            VStack(alignment: .leading, spacing: 0) {
                rule
                FeedDate(text: "22 Jul 26")
                PostTitle(title: "Return", author: "Inly")
                FeedBody(text: "Scroll is not appetite. It is a way back to the mark.")
            }
        }
        .padding(.horizontal, 28)
        .padding(.bottom, 28)
    }

    private var rule: some View {
        Rectangle()
            .fill(HubTheme.mark.opacity(0.7))
            .frame(width: 28, height: 1)
            .padding(.bottom, 28)
    }
}

struct LuvView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 40) {
            luvRow(date: "11 Sep 26", body: "Kept. The first mark is the only one that has to be said.")
            luvRow(date: "29 Aug 26", body: "The second is quieter. It does not compete with the first.")
            luvRow(date: "14 Aug 26", body: "Three is the whole count. After that it is a crowd.")
        }
        .padding(.horizontal, 28)
    }

    private func luvRow(date: String, body: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            SingleU()
                .foregroundStyle(HubTheme.fg.opacity(0.4))
                .padding(.top, 3)
            VStack(alignment: .leading, spacing: 0) {
                FeedDate(text: date)
                FeedBody(text: body)
            }
        }
    }
}

struct LuvSlotView: View {
    var kind: LuvPick
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            FeedDate(text: "13 Sep 26")
            LuvGlyph(kind: kind, heavy: true)
                .foregroundStyle(HubTheme.fg)
                .padding(.top, 16)
            FeedBody(text: copy)
        }
        .padding(.horizontal, 28)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var copy: String {
        switch kind {
        case .a: "Held. A circle is the first placeholder."
        case .b: "Two rails. Nothing else yet."
        case .c: "A diamond for the third seat."
        }
    }
}

struct HerView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            FeedDate(text: "7 Sep 26")
            HerFenceField()
            FeedBody(text: "The fence is not a wall. It is a count. Four uprights. Two rails. That is the whole architecture.")
                .padding(.top, 8)
        }
        .padding(.horizontal, 28)
    }
}

struct SplitView: View {
    var pick: HerPick
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            FeedDate(text: "13 Sep 26")
            TwinMark(letter: pick == .rr ? "R" : "B", heavy: true)
                .foregroundStyle(HubTheme.fg)
                .frame(width: 72, height: 50)
                .padding(.top, 48)
        }
        .padding(.horizontal, 28)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct AboutView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            FeedDate(text: "About")
            Text("Inly")
                .font(.system(size: 22, weight: .medium))
                .tracking(-0.4)
                .foregroundStyle(HubTheme.fg)
                .padding(.bottom, 10)
            FeedBody(text: "Inly — exploring human desire, the mind and the divine.")
            FeedBody(text: "aut viam inveniam aut faciam.")
                .italic()
                .padding(.top, 22)
            FeedBody(text: "Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).")
                .padding(.top, 22)
            FeedBody(text: "© 2026 Rylan O'Neal Smith. All rights reserved.")
                .padding(.top, 10)
        }
        .padding(.horizontal, 28)
    }
}

struct SettingsView: View {
    var onClearChat: () -> Void = {}
    var onNotes: () -> Void = {}
    @State private var cleared = false
    @State private var notifications = true
    @State private var sounds = false
    @State private var ledger = false
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            FeedDate(text: "Settings")
            Button {
                onClearChat()
                withAnimation(HubTheme.snappy) { cleared = true }
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(1600))
                    withAnimation(HubTheme.ease) { cleared = false }
                }
            } label: {
                HStack {
                    Text("Clear chat").foregroundStyle(HubTheme.mark)
                    Spacer()
                    Text(cleared ? "Saved to History" : "Starts a new chat")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(HubTheme.muted)
                        .contentTransition(.opacity)
                }
                .font(.system(size: 16))
                .padding(.vertical, 14)
                .overlay(alignment: .bottom) {
                    Rectangle().fill(.white.opacity(0.08)).frame(height: 1)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            row("What Inly remembers", "Notes on this iPhone") { onNotes() }
            staticRow("Inly", "On device")
            row("Notifications", notifications ? "On" : "Off") { notifications.toggle() }
            staticRow("Appearance", "Black")
            row("Sounds", sounds ? "On" : "Off") { sounds.toggle() }
            row("Privacy", ledger ? "Open" : "Strict") { ledger.toggle() }
            staticRow("Storage", "12 MB")
            staticRow("Build", Self.build)
            if ledger {
                FeedBody(text: "This iOS project does not call the network, the Keychain, or location. It does not keep a private admin log.")
                    .padding(.top, 18)
                FeedBody(text: "The web build keeps posts, drafts, saved posts, profile, the account list, the shelf, and reading position on the device. It loads two launch sounds from the app itself. A screen can use the share sheet, the clipboard, and vibration.")
                    .padding(.top, 14)
                FeedBody(text: "Code that is in the project but not used by a screen: a session token, and calls to /api/rtc and a connector tool. Not found: location, contacts, camera roll, advertising ID. Settings shows the list taken from the code.")
                    .padding(.top, 14)
            }
        }
        .padding(.horizontal, 28)
    }

    private static var build: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "1.0.0"
        let number = info?["CFBundleVersion"] as? String ?? "?"
        return "\(version) (\(number))"
    }

    private func row(_ label: String, _ value: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            staticRow(label, value)
        }
        .buttonStyle(.plain)
    }

    private func staticRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).foregroundStyle(HubTheme.fg)
            Spacer()
            Text(value)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(HubTheme.muted)
        }
        .font(.system(size: 16))
        .padding(.vertical, 14)
        .overlay(alignment: .bottom) {
            Rectangle().fill(.white.opacity(0.08)).frame(height: 1)
        }
    }
}
