// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// "Who's asking" (Ry, 18 Nov 2026): a read-only peek at Brain B's requester checks. Every part of the app that asks
// Inly SI or its data for something carries a one-use signed token; this lists the live checks and the encrypted
// decision log: which part asked (and its id code), for what, the verdict and the time. No prompts, drafts or other
// content are ever stored or shown here. Admin-only; never in the public InlyHub UI. Admin look: black field, thin red line.

#if !INLY_ADMIN
#error("InlyAdmin/ code is admin-only: it must be built by the InlyAdmin target with INLY_ADMIN defined.")
#endif

import Combine
import SwiftUI
import InlySICore

struct WhosAskingView: View {
    var onClose: () -> Void
    @State private var live: [InlyRequestLogEntry] = []
    @State private var logged: [InlyRequestLogEntry] = []
    private let tick = Timer.publish(every: 2, on: .main, in: .common).autoconnect()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                header
                parts
                section("LIVE", live, empty: "No requests since Inly Admin opened.")
                section("DECISION LOG", logged, empty: "Nothing logged yet.")
                Text("Each part of the app signs every request with a one-use token: HMAC-SHA256 under a key only that part gets, rotated every 15 minutes, valid for 60 seconds. Brain B checks it before anything else; an unknown, forged, expired, replayed or wrong-part request is held as \u{201C}I'm unsure.\u{201D} The log is encrypted on this iPhone and keeps no content.")
                    .font(AdminTheme.text(12.5)).foregroundStyle(AdminTheme.muted).fixedSize(horizontal: false, vertical: true)
            }
            .padding(16)
            .padding(.bottom, 30)
        }
        .background(AdminTheme.bg.ignoresSafeArea())
        .background(AdminCrossField(intense: 0.1).ignoresSafeArea())
        .scrollIndicators(.hidden)
        .preferredColorScheme(.dark)
        .accessibilityIdentifier("admin.whosAsking")
        .onAppear(perform: refresh)
        .onReceive(tick) { _ in refresh() }
    }

    private func refresh() {
        let gate = InlySICoreRuntime.requests
        live = gate.liveRequests()
        logged = gate.log.recent(200)
    }

    private var header: some View {
        HStack {
            Text("WHO'S ASKING").font(AdminTheme.text(11, weight: .semibold)).tracking(1.2).foregroundStyle(AdminTheme.lineHot)
            Spacer()
            Button(action: onClose) {
                Image(systemName: "xmark").font(.system(size: 14, weight: .semibold)).foregroundStyle(AdminTheme.fg)
                    .frame(width: 32, height: 32).background(Circle().stroke(AdminTheme.line.opacity(0.7), lineWidth: 0.6))
            }
            .accessibilityLabel("Close")
            .accessibilityIdentifier("admin.whosAsking.close")
        }
    }

    /// Every part with an identity, and how many of its requests passed or were held in the log.
    private var parts: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(InlyRequester.allCases, id: \.self) { r in
                let mine = logged.filter { $0.component == r.rawValue }
                let held = mine.filter { !$0.verdict.allowed }.count
                HStack(spacing: 8) {
                    Text(r.tag).font(AdminTheme.mono(10.5, weight: .semibold)).foregroundStyle(AdminTheme.lineHot).frame(width: 24, alignment: .leading)
                    Text(r.title).font(AdminTheme.text(13)).foregroundStyle(AdminTheme.fg)
                    Spacer()
                    Text(mine.isEmpty ? "no requests" : "\(mine.count - held) ok · \(held) held")
                        .font(AdminTheme.mono(10.5)).foregroundStyle(held > 0 ? AdminTheme.lineHot : AdminTheme.dim)
                }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12).stroke(AdminTheme.line.opacity(0.7), lineWidth: 0.6))
    }

    private func section(_ title: String, _ rows: [InlyRequestLogEntry], empty: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(AdminTheme.text(11, weight: .semibold)).tracking(1.2).foregroundStyle(AdminTheme.lineHot)
            if rows.isEmpty {
                Text(empty).font(AdminTheme.text(12.5)).foregroundStyle(AdminTheme.muted)
            }
            ForEach(rows) { e in row(e) }
        }
    }

    private func row(_ e: InlyRequestLogEntry) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(e.requesterTitle).font(AdminTheme.text(13, weight: .semibold)).foregroundStyle(AdminTheme.fg)
                Spacer()
                Text(e.verdict.allowed ? "VERIFIED" : "HELD")
                    .font(AdminTheme.mono(10, weight: .semibold))
                    .foregroundStyle(e.verdict.allowed ? AdminTheme.fg : AdminTheme.lineHot)
            }
            Text("\(e.idCode) · \(InlyRequestPurpose(rawValue: e.purpose)?.title ?? e.purpose) · \(e.decision) · \(Self.time(e.at)) ET")
                .font(AdminTheme.mono(10.5)).foregroundStyle(AdminTheme.dim)
            if !e.verdict.allowed {
                Text(e.verdict.reason).font(AdminTheme.text(12)).foregroundStyle(AdminTheme.muted).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10).stroke(AdminTheme.line.opacity(0.6), lineWidth: 0.6))
        .accessibilityElement(children: .combine)
    }

    private static func time(_ d: Date) -> String {
        let f = DateFormatter()
        f.timeZone = TimeZone(identifier: "America/New_York")
        f.dateFormat = "MMM d, h:mm:ss a"
        return f.string(from: d)
    }
}
