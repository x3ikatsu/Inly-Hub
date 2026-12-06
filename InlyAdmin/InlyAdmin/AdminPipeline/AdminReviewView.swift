// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Consistent review screen for overnight items, goal steps, and finished public-app updates.
// Layout: headline first, details collapsed underneath, then Reject or Approve.
// Approve is Face ID. Held items cannot be merged. Confirmed public updates still never upload themselves.

import LocalAuthentication
import SwiftUI

struct AdminReviewView: View {
    var title: String
    var headline: String = ""
    var needsRy: Bool = false
    var summary: String
    var state: String
    var holdReason: String? = nil
    var architecture: ArchGraph? = nil
    var beforeImages: [UIImage] = []
    var afterImages: [UIImage] = []
    var screenshotPairs: [(name: String, image: UIImage)] = []
    var buildPassed: Bool? = nil
    var evalPassed: Bool? = nil
    var smokePassed: Bool? = nil
    var launchEvalPassed: Bool? = nil
    var uiTestsPassed: Bool? = nil
    var testsLine: String = ""
    var buildNumber: String? = nil
    var canApprove: Bool
    var approveLabel: String = "Approve"
    var onReject: () -> Void
    var onApprove: () -> Void
    /// Optional wording under the buttons, and an optional panel under them (push to the public app).
    var approveNote: String? = nil
    var footer: AnyView? = nil

    private var resolvedHeadline: String {
        if !headline.isEmpty { return headline }
        return title
    }

    private var resolvedNeedsRy: Bool {
        if needsRy { return true }
        return state == "preview-ready" || state == "awaiting-confirm" || state == "needs-ry" || state == "needs-confirm"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                header
                AdminHeadlineCard(headline: resolvedHeadline, needsAttention: resolvedNeedsRy, detailsTitle: "Details", startsExpanded: canApprove) {
                    VStack(alignment: .leading, spacing: 18) {
                        summaryBlock
                        if let g = architecture {
                            ArchitectureCanvas(graph: g)
                        }
                        beforeAfter
                        tests
                    }
                }
                actions
                if let footer { footer }
            }
            .padding(16)
            .padding(.bottom, 24)
        }
        .background(AdminTheme.bg.ignoresSafeArea().overlay(AdminCrossField(intense: 0.07)))
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(AdminTheme.bg, for: .navigationBar)
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            AdminChip(kind: AdminStateChip.kind(state))
            if let b = buildNumber {
                Text(b)
                    .font(AdminTheme.mono(12, weight: .semibold))
                    .foregroundStyle(AdminTheme.fg)
                    .accessibilityLabel("Build \(b)")
            }
            Spacer()
        }
    }

    private var summaryBlock: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionLabel("Summary")
            Text(summary)
                .font(AdminTheme.text(15))
                .foregroundStyle(AdminTheme.fg)
                .fixedSize(horizontal: false, vertical: true)
            if let holdReason, !holdReason.isEmpty {
                Text(holdReason)
                    .font(AdminTheme.text(13))
                    .foregroundStyle(AdminTheme.lineHot)
            }
        }
    }

    @ViewBuilder private var beforeAfter: some View {
        let befores = beforeImages.isEmpty ? screenshotPairs.prefix(screenshotPairs.count / 2).map(\.image) : beforeImages
        let afters: [UIImage] = {
            if !afterImages.isEmpty { return afterImages }
            if screenshotPairs.count >= 2 {
                return Array(screenshotPairs.suffix(from: screenshotPairs.count / 2).map(\.image))
            }
            return screenshotPairs.map(\.image)
        }()
        if !befores.isEmpty || !afters.isEmpty || !screenshotPairs.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                sectionLabel("Before and after")
                if !screenshotPairs.isEmpty && beforeImages.isEmpty && afterImages.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(alignment: .top, spacing: 10) {
                            ForEach(Array(screenshotPairs.enumerated()), id: \.offset) { _, pair in
                                VStack(spacing: 4) {
                                    Image(uiImage: pair.image)
                                        .resizable().scaledToFit().frame(height: 220)
                                        .clipShape(RoundedRectangle(cornerRadius: 6))
                                    Text(pair.name)
                                        .font(AdminTheme.mono(10))
                                        .foregroundStyle(AdminTheme.muted)
                                }
                            }
                        }
                    }
                } else {
                    HStack(alignment: .top, spacing: 10) {
                        col("Before", befores)
                        Rectangle().fill(AdminTheme.line.opacity(0.4)).frame(width: 0.6)
                        col("After", afters)
                    }
                }
            }
        }
    }

    private func col(_ title: String, _ images: [UIImage]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(AdminTheme.mono(10, weight: .semibold)).foregroundStyle(AdminTheme.muted)
            if images.isEmpty {
                Text("No still yet")
                    .font(AdminTheme.text(12))
                    .foregroundStyle(AdminTheme.dim)
                    .frame(maxWidth: .infinity, minHeight: 80, alignment: .leading)
            } else {
                ForEach(Array(images.enumerated()), id: \.offset) { _, img in
                    Image(uiImage: img)
                        .resizable().scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var tests: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionLabel("Tests")
            HStack(spacing: 6) {
                if let buildPassed { AdminChip(kind: buildPassed ? .passed : .failed, text: "Build") }
                if let evalPassed { AdminChip(kind: evalPassed ? .passed : .failed, text: "Evals") }
                if let smokePassed { AdminChip(kind: smokePassed ? .passed : .failed, text: "Smoke") }
                if let launchEvalPassed { AdminChip(kind: launchEvalPassed ? .passed : .failed, text: "Launch") }
                if let uiTestsPassed { AdminChip(kind: uiTestsPassed ? .passed : .failed, text: "UI") }
            }
            if !testsLine.isEmpty {
                Text(testsLine)
                    .font(AdminTheme.mono(11))
                    .foregroundStyle(AdminTheme.muted)
            }
        }
    }

    @ViewBuilder private var actions: some View {
        let held = state == "held" || state == "needs-ry" || state == "blocked" || state == "needs-confirm"
        VStack(alignment: .leading, spacing: 8) {
            if held && !canApprove {
                Text("Held. This cannot be merged or sent to the public app. You can reject it, or come back after you review the gate.")
                    .font(AdminTheme.text(12))
                    .foregroundStyle(AdminTheme.lineHot)
            }
            HStack(spacing: 10) {
                Button(role: .destructive, action: onReject) {
                    Text("Reject")
                        .font(AdminTheme.text(15, weight: .medium))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                }
                .buttonStyle(.bordered)
                .tint(.white)
                if canApprove && !held {
                    Button(action: faceApprove) {
                        Label(approveLabel, systemImage: "faceid")
                            .font(AdminTheme.text(15, weight: .semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 11)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(AdminTheme.line)
                }
            }
            Text(canApprove && !held
                 ? (approveNote ?? "Face ID confirms this item only. Nothing is uploaded to TestFlight or the App Store.")
                 : "Nothing ships from here.")
                .font(AdminTheme.text(11))
                .foregroundStyle(AdminTheme.dim)
        }
    }

    private func faceApprove() {
        let ctx = LAContext()
        ctx.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Confirm this item. Nothing is uploaded.") { ok, _ in
            if ok {
                Task { @MainActor in onApprove() }
            }
        }
    }

    private func sectionLabel(_ s: String) -> some View {
        Text(s.uppercased())
            .font(AdminTheme.text(11, weight: .semibold))
            .tracking(1.2)
            .foregroundStyle(AdminTheme.lineHot)
    }
}
