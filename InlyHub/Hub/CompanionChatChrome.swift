import SwiftUI

/// Public Inly SI chat chrome: one material pill, the + menu, and Inly SI's grey bubbles.
/// Admin keeps the previous composer. The logo is not drawn here.
enum CompanionChatChrome {
    static var bubbleFill: Color {
        Color(red: CompanionChatStyle.bubbleRed, green: CompanionChatStyle.bubbleGreen, blue: CompanionChatStyle.bubbleBlue)
    }

    /// Opaque #690008. The mic glyph on top of this is white.
    static var micFill: Color {
        Color(red: CompanionChatStyle.micRed, green: CompanionChatStyle.micGreen, blue: CompanionChatStyle.micBlue)
    }

    static var muted: Color { Color(white: CompanionChatStyle.mutedGrey) }
}

/// Inly SI reply. Rounded, no tail, reaction in the bottom-left inside the fill.
struct CompanionInlyBubble<Content: View>: View {
    var reaction: String?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            content
            if let reaction, !reaction.isEmpty {
                Text(reaction)
                    .font(.inly(16))
                    .accessibilityLabel("Reaction, \(reaction)")
                    .accessibilityIdentifier("chat.bubble.reaction")
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 10)
        .padding(.bottom, 8)
        .background(
            CompanionChatChrome.bubbleFill,
            in: RoundedRectangle(cornerRadius: CompanionChatStyle.bubbleCorner, style: .continuous)
        )
        .layoutPriority(1)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("chat.bubble.inly")
    }
}

/// Centered status or system line. No bubble.
struct CompanionStatusLine: View {
    var text: String
    var showsMark: Bool = false

    var body: some View {
        HStack(spacing: 8) {
            if showsMark {
                TwoStrokeLogo()
                    .frame(width: 16, height: 16)
                    .accessibilityHidden(true)
            }
            Text(text)
                .font(.inly(12))
                .foregroundStyle(CompanionChatChrome.muted)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, alignment: .center)
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("chat.statusLine")
    }
}

/// Centered time. No bubble.
struct CompanionTimestamp: View {
    var text: String

    var body: some View {
        Text(text)
            .font(.inly(12))
            .foregroundStyle(CompanionChatChrome.muted)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.vertical, 4)
            .accessibilityLabel("Time, \(text)")
            .accessibilityIdentifier("chat.timestamp")
    }
}

/// Floating pill: + on the left, the field, and a red mic (or send) on the right.
struct CompanionPublicComposer: View {
    @Binding var draft: String
    var focused: FocusState<Bool>.Binding
    @Binding var menuOpen: Bool
    var canAttach: Bool
    var canSend: Bool
    var listening: Bool
    var cameraAvailable: Bool
    var onSend: () -> Void
    var onDictate: () -> Void
    var onCamera: () -> Void
    var onPhotos: () -> Void
    var onFiles: () -> Void
    var onPrepareMenu: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .body) private var control: CGFloat = 32

    private var hit: CGFloat { max(44, control + 12) }

    private var menuAnimation: Animation {
        reduceMotion ? .easeOut(duration: 0.2) : .spring(response: 0.32, dampingFraction: 0.86)
    }

    private var menuTransition: AnyTransition {
        if reduceMotion {
            return .opacity
        }
        return .scale(scale: 0.86, anchor: .bottomLeading).combined(with: .opacity)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if menuOpen {
                popover
                    .padding(.horizontal, CompanionChatStyle.sideMargin)
                    .compositingGroup()
                    .transition(menuTransition)
            }
            pill
                .padding(.horizontal, CompanionChatStyle.sideMargin)
        }
        .padding(.bottom, CompanionChatStyle.bottomGap)
        .animation(menuAnimation, value: menuOpen)
    }

    private var pill: some View {
        HStack(alignment: .bottom, spacing: 2) {
            plusButton
            TextField(
                "",
                text: $draft,
                prompt: Text(CompanionChatStyle.placeholder).foregroundStyle(CompanionChatChrome.muted),
                axis: .vertical
            )
            .font(.inly(17))
            .foregroundStyle(.white)
            .tint(HubTheme.caret)
            .focused(focused)
            .lineLimit(1...5)
            .submitLabel(.send)
            .onSubmit(onSend)
            .accessibilityIdentifier("chat.composer")
            .padding(.leading, 4)
            .padding(.vertical, (hit - 22) / 2)
            .onTapGesture {
                if menuOpen {
                    withAnimation(menuAnimation) { menuOpen = false }
                }
            }

            if canSend {
                roundControl(system: "arrow.up", label: String(localized: "Send"), id: "chat.send", action: onSend)
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale))
            } else {
                roundControl(
                    system: listening ? "mic.fill" : "mic",
                    label: listening ? "Stop dictation" : "Dictate",
                    id: "chat.mic",
                    action: onDictate
                )
            }
        }
        .padding(.leading, 2)
        .padding(.trailing, 2)
        .padding(.vertical, 2)
        .background {
            // whole-hub: #000000 + hairline (was ultraThinMaterial). Admin unchanged.
            Capsule()
                .fill(Inly.Color.surface(admin: .clear))
                #if INLY_ADMIN
                .background(.ultraThinMaterial, in: Capsule())
                .environment(\.colorScheme, .dark)
                #endif
                .overlay {
                    Capsule().strokeBorder(Color.white.opacity(0.12), lineWidth: 0.5)
                }
        }
        .animation(menuAnimation, value: canSend)
    }

    private var plusButton: some View {
        Button {
            HubHaptics.select()
            if menuOpen {
                withAnimation(menuAnimation) { menuOpen = false }
            } else {
                onPrepareMenu()
                withAnimation(menuAnimation) { menuOpen = true }
            }
        } label: {
            Image(systemName: "plus")
                .font(.inlyText(18, weight: .semibold, admin: .system(size: 18, weight: .semibold)))
                .foregroundStyle(.white)
                .rotationEffect(.degrees(!reduceMotion && menuOpen ? 45 : 0))
                .frame(width: control, height: control)
                .background {
                    #if INLY_ADMIN
                    Circle()
                        .fill(.thinMaterial)
                        .environment(\.colorScheme, .dark)
                    #else
                    // whole-hub: #000000 + hairline (was thinMaterial).
                    Circle()
                        .fill(Inly.Color.pfpBlack)
                        .overlay { Circle().strokeBorder(Inly.Color.hairline, lineWidth: Inly.Color.hairlineWidth) }
                    #endif
                }
                .frame(width: hit, height: hit)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(!canAttach && !menuOpen)
        .accessibilityLabel(menuOpen ? "Close attachments" : "Attach")
        .accessibilityIdentifier("chat.attach")
    }

    private func roundControl(system: String, label: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: system)
                .font(.inlyText(16, weight: .semibold, admin: .system(size: 16, weight: .semibold)))
                .foregroundStyle(.white)
                .frame(width: control, height: control)
                .background(Circle().fill(CompanionChatChrome.micFill))
                .frame(width: hit, height: hit)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityIdentifier(id)
    }

    private var popover: some View {
        VStack(alignment: .leading, spacing: 0) {
            if cameraAvailable {
                menuRow(String(localized: "Camera"), system: "camera", id: "chat.attach.camera", action: onCamera)
            }
            menuRow(String(localized: "Photos"), system: "photo.on.rectangle", id: "chat.attach.photos", action: onPhotos)
            menuRow(String(localized: "Files"), system: "folder", id: "chat.attach.files", action: onFiles)
        }
        .padding(.vertical, 4)
        .frame(minWidth: 196, alignment: .leading)
        .fixedSize(horizontal: true, vertical: true)
        .background {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Inly.Color.surface(admin: .clear))
                #if INLY_ADMIN
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .environment(\.colorScheme, .dark)
                #endif
                .overlay {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.12), lineWidth: 0.5)
                }
        }
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("chat.attachPopover")
        .accessibilityLabel("Attachments")
    }

    private func menuRow(_ title: String, system: String, id: String, action: @escaping () -> Void) -> some View {
        Button {
            withAnimation(menuAnimation) { menuOpen = false }
            action()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: system)
                    .font(.inlyText(16, weight: .medium, admin: .system(size: 16, weight: .medium)))
                    .foregroundStyle(.white)
                    .frame(width: 22)
                    .accessibilityHidden(true)
                Text(title)
                    .font(.inly(17))
                    .foregroundStyle(.white)
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!canAttach)
        .accessibilityLabel(title)
        .accessibilityIdentifier(id)
    }
}
