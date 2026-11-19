// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Inly Doctor in Inly SI · Admin: health checks with a plain-language fix for anything that needs a look
// or a fix, before it breaks a build. Apple-like, Inly red, no neon glow.

#if !INLY_ADMIN
#error("InlyAdmin/ code is admin-only: it must be built by the InlyAdmin target with INLY_ADMIN defined.")
#endif

import SwiftUI
import InlySICore

/// Dashboard card. One sentence, then the Doctor screen.
struct InlyDoctorSection: View {
    @State private var store = InlyDoctorStore.shared
    @State private var open = InlyDoctorSection.openAtLaunch

    var body: some View {
        Button { open = true } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("INLY DOCTOR")
                        .font(AdminTheme.mono(10, weight: .semibold))
                        .tracking(1.2)
                        .foregroundStyle(AdminTheme.muted)
                    Spacer()
                    if let r = store.report {
                        AdminChip(kind: chip(r.overall), text: chipText(r.overall))
                    }
                }
                Text(store.report?.headline ?? "Health checks for this Mac and this iPhone, so problems show up before they break a build.")
                    .font(AdminTheme.text(15, weight: .medium))
                    .foregroundStyle(AdminTheme.fg)
                    .multilineTextAlignment(.leading)
                if let r = store.report {
                    Text(r.tallyLine)
                        .font(AdminTheme.mono(11))
                        .foregroundStyle(r.failed > 0 ? AdminTheme.line : AdminTheme.muted)
                }
                Rectangle().fill(AdminTheme.line).frame(height: 0.6)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("doctor.entry")
        .accessibilityHint("Opens Inly Doctor health checks")
        .accessibilityLabel(store.report?.headline ?? "Inly Doctor")
        .fullScreenCover(isPresented: $open) { InlyDoctorView() }
    }

    private static var openAtLaunch: Bool {
        #if DEBUG && targetEnvironment(simulator)
        UserDefaults.standard.bool(forKey: "inlyAdminDoctor")
        #else
        false
        #endif
    }
}

struct InlyDoctorView: View {
    @State private var store = InlyDoctorStore.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    header
                    if !store.note.isEmpty {
                        Text(store.note)
                            .font(AdminTheme.text(13))
                            .foregroundStyle(AdminTheme.muted)
                    }
                    if let r = store.report {
                        checks(r)
                    } else {
                        Text("Inly Doctor hasn't checked anything yet. Tap Run checks.")
                            .font(AdminTheme.text(14))
                            .foregroundStyle(AdminTheme.muted)
                    }
                    footer
                }
                .padding(16)
            }
            .background(AdminTheme.bg.ignoresSafeArea())
            .navigationTitle("Inly Doctor")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(AdminTheme.bg, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Done") { dismiss() }
                        .font(AdminTheme.text(15, weight: .medium))
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(store.running ? "Checking…" : "Run checks") { store.refresh() }
                        .font(AdminTheme.text(15, weight: .semibold))
                        .disabled(store.running)
                        .accessibilityIdentifier("doctor.run")
                }
            }
        }
        .preferredColorScheme(.dark)
        .accessibilityElement(children: .contain) // keep the ids inside reachable
        .accessibilityIdentifier("doctor.screen")
        .onAppear { if store.report == nil { store.refresh(reason: "open") } }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(store.report?.headline ?? "Run checks to see how this Mac and this iPhone look.")
                .font(AdminTheme.text(22, weight: .semibold))
                .foregroundStyle(AdminTheme.fg)
                .accessibilityIdentifier("doctor.headline")
            if let r = store.report {
                HStack(spacing: 8) {
                    AdminChip(kind: chip(r.overall), text: chipText(r.overall))
                    Text(r.tallyLine)
                        .font(AdminTheme.mono(11))
                        .foregroundStyle(AdminTheme.muted)
                }
                Text(when(r))
                    .font(AdminTheme.text(12))
                    .foregroundStyle(AdminTheme.dim)
            }
        }
    }

    private func checks(_ r: DoctorReport) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(r.checks) { c in
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(c.title)
                            .font(AdminTheme.text(16, weight: .semibold))
                            .foregroundStyle(AdminTheme.fg)
                        Spacer()
                        AdminChip(kind: chip(c.status), text: chipText(c.status))
                    }
                    Text(c.detail)
                        .font(AdminTheme.text(14))
                        .foregroundStyle(AdminTheme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                    if !c.fix.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("WHAT TO DO")
                                .font(AdminTheme.mono(9, weight: .semibold))
                                .tracking(0.8)
                                .foregroundStyle(AdminTheme.lineHot)
                            Text(c.fix)
                                .font(AdminTheme.text(14, weight: .medium))
                                .foregroundStyle(AdminTheme.fg)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    HStack {
                        Text(c.side == .mac ? "This Mac" : "This iPhone")
                            .font(AdminTheme.mono(10))
                            .foregroundStyle(AdminTheme.dim)
                        Spacer()
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay(Rectangle().stroke(stroke(c.status), lineWidth: 0.6))
                .accessibilityIdentifier("doctor.check.\(c.id)")
                .accessibilityElement(children: .combine)
            }
        }
    }

    private var footer: some View {
        Text("Inly Doctor flags problems before they break a build. Mac checks run on your Mac (through the relay once it ships in the one big push, or from Tools/InlyDoctor/collect.py until then). Phone checks run on this iPhone. Nothing is installed from this screen.")
            .font(AdminTheme.text(12))
            .foregroundStyle(AdminTheme.dim)
            .padding(.top, 8)
    }

    private func when(_ r: DoctorReport) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US")
        f.timeZone = TimeZone(identifier: "America/New_York")
        f.dateFormat = "h:mm a 'ET,' d MMM yyyy"
        return "Checked \(f.string(from: r.at)) · \(r.source)"
    }
}

private func chip(_ s: DoctorStatus) -> AdminChipKind {
    switch s {
    case .pass: return .passed
    case .warn: return .held
    case .fail: return .failed
    }
}

private func chipText(_ s: DoctorStatus) -> String {
    switch s {
    case .pass: return "Clear"
    case .warn: return "Look"
    case .fail: return "Fix"
    }
}

private func stroke(_ s: DoctorStatus) -> Color {
    switch s {
    case .pass: return AdminTheme.line.opacity(0.25)
    case .warn: return AdminTheme.lineHot.opacity(0.7)
    case .fail: return AdminTheme.line
    }
}
