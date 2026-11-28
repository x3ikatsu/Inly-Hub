# Inly — iOS 27

Native SwiftUI app. Open `InlyHub.xcodeproj` in **Xcode 27**. The app on the phone is Inly.

## Run
1. Open `InlyHub.xcodeproj`
2. Signing & Capabilities → your Team
3. Bundle ID is `com.inly.hub` — change it if that ID is taken
4. Run on an iPhone with iOS 27 (or the iOS 27 simulator)

## Ship
1. Product → Archive
2. Distribute App → App Store Connect
3. Version `1.0.0` (build `271081`)
4. Screenshots from an iPhone running iOS 27
5. Encryption: `ITSAppUsesNonExemptEncryption` is `false` in `InlyHub/Info.plist`. That matches Apple's export page for an app whose encryption is only what the operating system provides: CryptoKit, the Security framework, and TLS through URLSession or Network. No third-party or custom cipher is linked. Uses: public iCloud backup (CryptoKit ChaChaPoly), sealed preferences (CryptoKit AES-GCM), the Secure Enclave P-256 wrap of the vault key (CryptoKit AES-GCM), Admin sync (CryptoKit ChaChaPoly and X25519), and COMSEC v1 (CryptoKit X25519, HKDF-SHA256, ChaChaPoly, and HMAC-SHA256). Ry still enters the App Store Connect answers himself. An app that claims this exemption may still owe the U.S. a year-end self-classification report. Nothing here files that report. The public iCloud backup is off until the person turns it on.

Requires **Xcode 26** or newer and **iOS 26**. The bars are the system `NavigationStack` and `.toolbar`. Liquid Glass is drawn by the system. Do not paint a custom background behind them.

The first screen is `LaunchView`. In Xcode, open that file and run the preview named Launch, or run the app. The shader is compiled at launch, so the preview does not depend on a separate metallib step.

iPhone only, portrait.

## Repository layout

This private repo is a source-only snapshot of Inly (Nov 18, 2026). It is meant for logic work on InlySICore, the Admin network guard, teaching/scoring, and tests. iOS builds, the simulator, and phone installs still happen on the Mac with Xcode.

- `InlyHub/` — public app
- `InlyAdmin/` — Admin app (Mac-only network path)
- `InlySICore/` — shared Swift package
- `InlyHubWidgets/`, `Shared/`, `Hub/BBSI/` — widgets, shared protocol, living-art package
- `TESTING/`, `Tools/`, `CHANGELOG-BIGPUSH/` — tests, Mac relay/evals, changelog
- `teaching/` — `score.py`, `lessons.md`, and `test_score.py` for the Mac–Inly Admin Network teaching track

Public Inly SI: IBM Granite 4.0 Micro, fine-tuned by Inly, running entirely on this iPhone, with a rule-based Basic fallback. The fine-tune sources and weights are not in git. See `MODELS.md`. `DEVELOPMENT_TEAM` is left empty for Ry to set locally. Build `271081` is one above the newest build named so far (`271080`); Ry should confirm.
