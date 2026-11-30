import AuthenticationServices
import SwiftUI

/// Sign in with Apple, requesting only the person's name (never email).
/// The name and Apple user identifier stay on this iPhone.
enum AppleSignIn {
    /// Assemble a display name from the first authorization's fullName.
    /// Subsequent authorizations often omit the name; callers should keep what they already have.
    static func displayName(from credential: ASAuthorizationAppleIDCredential) -> String? {
        guard let name = credential.fullName else { return nil }
        let given = name.givenName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let family = name.familyName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let parts = [given, family].filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }

    /// Save the Apple user identifier and, when Apple provides a name, the local display name.
    /// Existing local names are left alone unless a name arrived with this authorization.
    static func apply(_ credential: ASAuthorizationAppleIDCredential) -> String? {
        InlyVault.setAppleUserID(credential.user)
        UserDefaults.standard.removeObject(forKey: IntroMemory.appleUserKey)
        if let name = displayName(from: credential) {
            IntroMemory.saveName(name)
            return name
        }
        return nil
    }

    /// If the credential was revoked, keep the local name and forget only the Apple user id.
    static func refreshCredentialState() {
        guard let id = IntroMemory.appleUserID else { return }
        let lid = InlyNetwork.begin(host: "appleid.apple.com", feature: .account, capability: "sign-in-with-apple",
                                    purpose: "Checking Sign in with Apple", optedIn: true)
        ASAuthorizationAppleIDProvider().getCredentialState(forUserID: id) { state, _ in
            InlyNetwork.end(lid, status: state == .notFound ? .failed : .succeeded)
            if state == .revoked {
                InlyVault.setAppleUserID(nil)
                UserDefaults.standard.removeObject(forKey: IntroMemory.appleUserKey)
            }
        }
    }
}

struct InlySignInWithAppleButton: View {
    var onName: (String) -> Void
    /// Called after any successful authorization (with or without a name).
    var onSignedIn: () -> Void = {}

    @State private var problem: InlyAppleSignInOutcome?
    @State private var leaveId: UUID?

    var body: some View {
        VStack(spacing: 12) {
            SignInWithAppleButton(.signIn) { request in
                request.requestedScopes = [.fullName]
                withAnimation(HubTheme.ease) { problem = nil }
                leaveId = InlyNetwork.begin(host: "appleid.apple.com", feature: .account,
                                            capability: "sign-in-with-apple",
                                            purpose: "Signing in with Apple", optedIn: true)
            } onCompletion: { result in
                if let id = leaveId { InlyNetwork.end(id, status: { switch result { case .success: return .succeeded; case .failure: return .cancelled } }()) }
                leaveId = nil
                switch result {
                case .success(let auth):
                    guard let credential = auth.credential as? ASAuthorizationAppleIDCredential else {
                        show(.failed)
                        return
                    }
                    let name = AppleSignIn.apply(credential)
                    if let name {
                        HubHaptics.enter()
                        onName(name)
                    } else {
                        HubHaptics.select()
                    }
                    onSignedIn()
                case .failure(let error):
                    // Cancel is the person's choice: no message. Anything else gets a clear note.
                    show(InlyAppleSignInOutcome.classify(error))
                }
            }
            .signInWithAppleButtonStyle(.white)
            .frame(height: 48)
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .accessibilityLabel("Sign in with Apple")

            if let problem, problem != .canceled {
                InlyAppleSignInNotice(outcome: problem)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        #if DEBUG
        .onAppear {
            // Screenshot hook: `-inlyAppleError 1000` shows the note without a real attempt.
            let code = UserDefaults.standard.integer(forKey: InlySettingsKey.appleError.rawValue)
            if code != 0 { show(InlyAppleSignInOutcome.classify(domain: InlyAppleSignInOutcome.authorizationDomain, code: code)) }
        }
        #endif
    }

    private func show(_ outcome: InlyAppleSignInOutcome) {
        guard outcome != .canceled else { return }
        HubHaptics.select()
        withAnimation(HubTheme.ease) { problem = outcome }
        NotificationCenter.default.post(name: .inlyAppleSignInProblem, object: nil)
    }
}

extension Notification.Name {
    /// Posted when Sign in with Apple failed for a real reason (never for a cancel).
    static let inlyAppleSignInProblem = Notification.Name("inly.appleSignInProblem")
}

/// Short, calm note under the Sign in with Apple button.
struct InlyAppleSignInNotice: View {
    var outcome: InlyAppleSignInOutcome

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: outcome == .unavailable ? "apple.logo" : "exclamationmark.circle")
                .font(.inlyText(13, weight: .semibold, admin: .system(size: 13, weight: .semibold)))
                .foregroundStyle(Color.white.opacity(0.8))
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 3) {
                if let title = outcome.title {
                    Text(title)
                        .font(.inly(13, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.92))
                }
                if let detail = outcome.detail {
                    Text(detail)
                        .font(.inly(12, weight: .regular))
                        .foregroundStyle(Color.white.opacity(0.6))
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .inlyBlackSurface(in: RoundedRectangle(cornerRadius: 16, style: .continuous)) { $0.glassEffect(.regular, in: RoundedRectangle(cornerRadius: 16, style: .continuous)) }
        .accessibilityElement(children: .combine)
    }
}
