// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Lightweight Admin-only preview host for Find on this screen. Not shipped, not installed on the iPhone.

import SwiftUI

@main
struct ScreenSearchPreviewApp: App {
    var body: some Scene {
        WindowGroup {
            PreviewScreen()
                .preferredColorScheme(.dark)
                .modifier(ScreenSearchHost())
                .onAppear {
                    let args = ProcessInfo.processInfo.arguments
                    if args.contains("-OpenFind") {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                            ScreenSearchSession.shared.open(haptic: false)
                            if let i = args.firstIndex(of: "-FindQuery"), i + 1 < args.count {
                                ScreenSearchSession.shared.setQuery(args[i + 1])
                            }
                        }
                    }
                }
        }
    }
}

struct PreviewScreen: View {
    @State private var draft = ""
    @FocusState private var composing: Bool

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(alignment: .leading, spacing: 0) {
                Text("What I remember")
                    .font(.system(size: 13, weight: .semibold))
                    .tracking(2)
                    .textCase(.uppercase)
                    .foregroundStyle(Color(red: 0.55, green: 0.55, blue: 0.55))
                    .frame(maxWidth: .infinity)
                    .padding(.top, 56)
                    .padding(.bottom, 18)
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        note("Walk to work in the rain, and keep the letter in your bag until tomorrow.")
                        note("Goals: finish the morning report before nine, then one quiet hour.")
                        note("Bloodbook, chapter three — the house remembers the rain, and the door is still open.")
                        note("Inly SI: you asked for a calmer evening, and you kept the lights low.")
                        TextField("", text: $draft, prompt: Text("Write a note").foregroundStyle(Color(red: 0.55, green: 0.55, blue: 0.55)))
                            .font(.system(size: 17))
                            .foregroundStyle(Color(red: 0.953, green: 0.953, blue: 0.953))
                            .padding(14)
                            .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .focused($composing)
                            .accessibilityIdentifier("inly.screenSearch.previewComposer")
                    }
                    .padding(.horizontal, 28)
                    .padding(.bottom, 80)
                }
            }
        }
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 16))
            .foregroundStyle(Color(red: 0.953, green: 0.953, blue: 0.953))
            .fixedSize(horizontal: false, vertical: true)
    }
}
