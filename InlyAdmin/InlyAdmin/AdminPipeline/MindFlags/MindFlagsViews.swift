// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Mind flags screens in Inly Admin (CONCEPT). Where they live:
//   SI · Admin dashboard  ->  "Mac flags" row  ->  flag list  ->  one opened flag.
// Never a launch screen, never the Feed, never a feed-style stream of raw logs: only the flags Mind raised.
// Quiet by design: no badge on the Home screen icon, no sound, and the Apple push is a silent wake.

#if !INLY_ADMIN
#error("InlyAdmin/ code is admin-only: it must be built by the InlyAdmin target with INLY_ADMIN defined.")
#endif

import SwiftUI

/// Inly Red #690008, the only red on these screens.
private let mindFlagRed = Color(red: 105 / 255, green: 0, blue: 8 / 255)

/// The official Inly logo as-is (Admin's own asset), centered at the top of every screen.
private struct MindFlagHeader: View {
    var leading: AnyView? = nil
    var body: some View {
        ZStack {
            InlyAppLogo()
                .frame(height: InlyHeaderLayout.markHeight)
                .frame(maxWidth: .infinity)
            HStack {
                if let leading { leading }
                Spacer()
            }
        }
        .frame(height: InlyHeaderLayout.markHeight)
        .padding(.horizontal, 16)
    }
}

private struct MindFlagBack: View {
    @Environment(\.dismiss) private var dismiss
    var label: String
    var body: some View {
        Button { dismiss() } label: {
            HStack(spacing: 4) {
                Image(systemName: "chevron.left").font(.system(size: 17, weight: .semibold))
                Text(label).font(AdminTheme.text(16))
            }
            .foregroundStyle(AdminTheme.fg)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Back to \(label)")
    }
}

private struct MindFlagLabel: View {
    var text: String
    var body: some View {
        Text(text.uppercased())
            .font(AdminTheme.mono(10, weight: .semibold))
            .tracking(1.2)
            .foregroundStyle(AdminTheme.muted)
    }
}

// MARK: dashboard row

/// One quiet row on the SI · Admin dashboard. It shows a count, never flag text, and opens the list.
struct MindFlagsEntry: View {
    @State private var store = MindFlagStore.shared
    @State private var open = MindFlagsEntry.openAtLaunch

    var body: some View {
        Button { open = true } label: {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    MindFlagLabel(text: "Mac flags")
                    Text(line)
                        .font(AdminTheme.text(15, weight: .medium))
                        .foregroundStyle(AdminTheme.fg)
                }
                Spacer()
                if store.unseenCount > 0 {
                    Circle().fill(mindFlagRed).frame(width: 8, height: 8)
                        .accessibilityLabel("\(store.unseenCount) new")
                }
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(AdminTheme.dim)
            }
            .padding(.vertical, 4)
            .overlay(alignment: .bottom) { Rectangle().fill(mindFlagRed.opacity(0.6)).frame(height: 0.6).offset(y: 10) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("mindflags.entry")
        .accessibilityHint("Opens the flags Mind raised on the Admin Macs")
        .navigationDestination(isPresented: $open) { MindFlagsListView() }
    }

    private var line: String {
        let n = store.open.count
        if n == 0 { return "Nothing needs a look" }
        return n == 1 ? "1 flag needs a look" : "\(n) flags need a look"
    }

    private static var openAtLaunch: Bool {
        #if DEBUG && targetEnvironment(simulator)
        UserDefaults.standard.bool(forKey: "inlyAdminMindFlags")
        #else
        false
        #endif
    }
}

// MARK: list

struct MindFlagsListView: View {
    @State private var store = MindFlagStore.shared

    var body: some View {
        VStack(spacing: 0) {
            MindFlagHeader(leading: AnyView(MindFlagBack(label: "Admin")))
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Mac flags")
                            .font(AdminTheme.text(28, weight: .semibold))
                            .foregroundStyle(AdminTheme.fg)
                        Text(summary)
                            .font(AdminTheme.text(14))
                            .foregroundStyle(AdminTheme.muted)
                    }
                    .padding(.top, 18)
                    .padding(.bottom, 22)

                    let flags = MindFlagRules.visible(store.flags)
                    if flags.isEmpty {
                        quiet
                    } else {
                        ForEach(flags) { f in
                            NavigationLink(value: f) { MindFlagRow(flag: f) }
                                .buttonStyle(.plain)
                        }
                    }

                    footer
                        .padding(.top, 28)
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 32)
            }
        }
        .background(Color.black.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(for: MindFlag.self) { f in MindFlagDetailView(flagID: f.id) }
        .accessibilityIdentifier("mindflags.list")
    }

    private var summary: String {
        let n = store.open.count
        if n == 0 { return "Nothing needs a look." }
        return n == 1 ? "1 needs a look" : "\(n) need a look"
    }

    private var quiet: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("All quiet.")
                .font(AdminTheme.text(17, weight: .medium))
                .foregroundStyle(AdminTheme.fg)
            Text("Mind flags only real security events on the Admin Macs.")
                .font(AdminTheme.text(14))
                .foregroundStyle(AdminTheme.muted)
        }
        .padding(.vertical, 20)
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "lock.fill").font(.system(size: 10, weight: .semibold))
                Text("Sealed end to end · opened only in Admin")
            }
            .font(AdminTheme.text(12))
            .foregroundStyle(AdminTheme.dim)
            if let t = store.lastChecked {
                Text("Last checked \(MindFlagTime.short(t))")
                    .font(AdminTheme.text(12))
                    .foregroundStyle(AdminTheme.dim)
            }
            Text("Flags are kept for 7 days.")
                .font(AdminTheme.text(12))
                .foregroundStyle(AdminTheme.dim)
        }
    }
}

private struct MindFlagRow: View {
    var flag: MindFlag
    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: flag.kind.symbol)
                .font(.system(size: 16, weight: .regular))
                .foregroundStyle(flag.reviewed ? AdminTheme.dim : AdminTheme.fg)
                .frame(width: 24, height: 24)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 8) {
                    Text(flag.kind.label)
                        .font(AdminTheme.text(16, weight: flag.seen || flag.reviewed ? .regular : .semibold))
                        .foregroundStyle(flag.reviewed ? AdminTheme.muted : AdminTheme.fg)
                    if !flag.seen && !flag.reviewed {
                        Circle().fill(mindFlagRed).frame(width: 7, height: 7)
                            .accessibilityLabel("New")
                    }
                }
                Text(flag.what)
                    .font(AdminTheme.text(14))
                    .foregroundStyle(flag.reviewed ? AdminTheme.dim : AdminTheme.muted)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Text("\(MindFlagTime.short(flag.when)) · \(flag.mac)" + (flag.reviewed ? " · Reviewed" : ""))
                    .font(AdminTheme.text(12))
                    .foregroundStyle(AdminTheme.dim)
            }
            Spacer(minLength: 6)
            Image(systemName: "chevron.right")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(AdminTheme.dim)
                .padding(.top, 6)
        }
        .padding(.vertical, 16)
        .overlay(alignment: .bottom) { Rectangle().fill(Color.white.opacity(0.08)).frame(height: 0.5) }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

// MARK: one flag

struct MindFlagDetailView: View {
    var flagID: String
    @State private var store = MindFlagStore.shared

    private var flag: MindFlag? { store.flags.first { $0.id == flagID } }

    var body: some View {
        VStack(spacing: 0) {
            MindFlagHeader(leading: AnyView(MindFlagBack(label: "Mac flags")))
            if let f = flag {
                ScrollView {
                    VStack(alignment: .leading, spacing: 26) {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 8) {
                                Image(systemName: f.kind.symbol).font(.system(size: 13, weight: .semibold))
                                MindFlagLabel(text: f.kind.label)
                            }
                            .foregroundStyle(AdminTheme.muted)
                            Text(f.what)
                                .font(AdminTheme.text(24, weight: .semibold))
                                .foregroundStyle(AdminTheme.fg)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.top, 18)

                        VStack(spacing: 0) {
                            field("When", MindFlagTime.full(f.when))
                            field("Mac", f.mac)
                            field("File or app", f.subject, mono: true)
                            field("Confidence", f.confidence.label)
                        }

                        VStack(alignment: .leading, spacing: 8) {
                            MindFlagLabel(text: "What Mind did")
                            Text("Mind only flagged this. Nothing on the Mac was changed, stopped or deleted.")
                                .font(AdminTheme.text(14))
                                .foregroundStyle(AdminTheme.muted)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        Button { store.markReviewed(f.id) } label: {
                            Text(f.reviewed ? "Reviewed" : "Mark reviewed")
                                .font(AdminTheme.text(16, weight: .semibold))
                                .foregroundStyle(f.reviewed ? AdminTheme.muted : AdminTheme.fg)
                                .frame(maxWidth: .infinity, minHeight: 50)
                                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .stroke(f.reviewed ? Color.white.opacity(0.12) : mindFlagRed, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .disabled(f.reviewed)
                        .accessibilityIdentifier("mindflags.reviewed")

                        HStack(spacing: 6) {
                            Image(systemName: "lock.fill").font(.system(size: 10, weight: .semibold))
                            Text("Sealed end to end on Inly's post-quantum channel")
                        }
                        .font(AdminTheme.text(12))
                        .foregroundStyle(AdminTheme.dim)
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 32)
                }
            }
        }
        .background(Color.black.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .accessibilityIdentifier("mindflags.detail")
        .onAppear { store.markSeen(flagID) }
    }

    private func field(_ name: String, _ value: String, mono: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            MindFlagLabel(text: name)
            Text(value)
                .font(mono ? AdminTheme.mono(13) : AdminTheme.text(16))
                .foregroundStyle(AdminTheme.fg)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 14)
        .overlay(alignment: .bottom) { Rectangle().fill(Color.white.opacity(0.08)).frame(height: 0.5) }
    }
}
