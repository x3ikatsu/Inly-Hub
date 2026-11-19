// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Inly Admin: Ry's private build. Not for the App Store, TestFlight or any public download.

#if !INLY_ADMIN
#error("InlyAdmin/ code is admin-only: it must be built by the InlyAdmin target with INLY_ADMIN defined.")
#endif

import SwiftUI

/// Inly Admin's whole onboarding, after the 6 s intro: the logo, the motto and Sign in with Apple.
/// No walkthrough. If Sign in with Apple can't run on this build (no entitlement yet, error 1000),
/// the note says so and Continue lets Ry in, since Face ID / the passcode already unlocked the app.
struct AdminSignInView: View {
    var onDone: () -> Void

    @State private var showContinue = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: 0) {
                Spacer()
                InlyIntroMark()
                    .frame(width: 56, height: 56)
                Text(InlyMotto.text)
                    .font(.system(size: 11, weight: .medium))
                    .tracking(1.76)
                    .foregroundStyle(Color.white.opacity(0.9))
                    .padding(.top, 16)
                Spacer()
                VStack(spacing: 14) {
                    InlySignInWithAppleButton(onName: { _ in }, onSignedIn: onDone)
                    if showContinue {
                        Button("Continue", action: onDone)
                            .font(.inly(14, weight: .medium))
                            .foregroundStyle(Color.white.opacity(0.7))
                            .padding(.vertical, 6)
                            .transition(.opacity)
                    }
                }
                .padding(.horizontal, 32)
                .padding(.bottom, 44)
            }
        }
        .preferredColorScheme(.dark)
        .onAppear {
            // Continue appears with the note when sign-in can't run, so Ry is never locked out.
            #if DEBUG
            if UserDefaults.standard.integer(forKey: "inlyAppleError") != 0 { showContinue = true }
            #endif
        }
        .onReceive(NotificationCenter.default.publisher(for: .inlyAppleSignInProblem)) { _ in
            withAnimation(HubTheme.ease) { showContinue = true }
        }
    }
}
