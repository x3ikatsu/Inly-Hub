// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Settings › What left your phone. A complete, on-device list of every outbound connection, with no payloads.

import SwiftUI
#if INLY_ADMIN
import InlySICore
#endif

struct WhatLeftYourPhoneView: View {
    #if INLY_ADMIN
    @State private var entries: [NetworkLedgerEntry] = []
    @State private var confirmClear = false
    #endif
    @State private var alertsOn = InlyNetworkAlertPrefs.isEnabled
    #if !INLY_ADMIN
    @State private var outbound: [InlyOutboundLog.Feature] = []
    #endif

    var body: some View {
        Form {
            Section {
                Toggle("Live connection alerts", isOn: $alertsOn)
                    .tint(HubTheme.mark)
                    .accessibilityIdentifier("network-live-alerts-toggle")
                    .onChange(of: alertsOn) { _, on in
                        InlyNetworkAlertPrefs.isEnabled = on
                    }
            } footer: {
                Text("When something leaves this iPhone, a small banner names the feature, like “Syncing to iCloud.” It fades when the request is done. Tap it to open this list. On by default.")
            }

            #if INLY_ADMIN
            if entries.isEmpty {
                Section {
                    VStack(spacing: 10) {
                        Image(systemName: "lock.iphone")
                            .font(.inlyText(28, weight: .light, admin: .system(size: 28, weight: .light)))
                            .foregroundStyle(HubTheme.mark)
                            .accessibilityHidden(true)
                        Text("Nothing has left your phone.")
                            .font(.inly(17, weight: .semibold))
                            .foregroundStyle(HubTheme.fg)
                            .multilineTextAlignment(.center)
                            .accessibilityIdentifier("what-left-empty")
                        Text("Inly SI runs on this iPhone. When something does leave, it will show up here with the time, where it went, why, and whether you allowed it.")
                            .font(.inly(14))
                            .foregroundStyle(HubTheme.muted)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 28)
                    .listRowBackground(Color.clear)
                }
            } else {
                ForEach(grouped, id: \.day) { group in
                    Section(group.label) {
                        ForEach(group.rows) { row in
                            ledgerRow(row)
                        }
                    }
                }
                .accessibilityIdentifier("what-left-list")

                Section {
                    Button("Clear this list", role: .destructive) { confirmClear = true }
                        .foregroundStyle(HubTheme.mark)
                } footer: {
                    Text("This list stays on this iPhone. Clearing it does not undo a connection that already happened.")
                }
            }
            #else
            if outbound.isEmpty {
                Section {
                    VStack(spacing: 10) {
                        Image(systemName: "lock.iphone")
                            .font(.inlyText(28, weight: .light, admin: .system(size: 28, weight: .light)))
                            .foregroundStyle(HubTheme.mark)
                            .accessibilityHidden(true)
                        Text(InlyOutboundLog.nothing)
                            .font(.inly(17, weight: .semibold))
                            .foregroundStyle(HubTheme.fg)
                            .multilineTextAlignment(.center)
                            .accessibilityIdentifier("what-left-empty")
                        Text("Inly SI runs on this iPhone. When something does leave, it will show up here with the time, where it went, why, and whether you allowed it.")
                            .font(.inly(14))
                            .foregroundStyle(HubTheme.muted)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 28)
                    .listRowBackground(Color.clear)
                }
            } else {
                Section {
                    ForEach(outbound) { feature in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(feature.sentence)
                                .font(.inly(16, weight: .medium))
                                .foregroundStyle(HubTheme.fg)
                            Text(outboundDetail(feature))
                                .font(.inly(13))
                                .foregroundStyle(HubTheme.muted)
                        }
                        .accessibilityElement(children: .combine)
                    }
                } footer: {
                    Text("This list stays on this iPhone. It names the feature, not what was sent.")
                }
                .accessibilityIdentifier("what-left-list")
            }
            #endif
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .background(HubTheme.bg)
        .navigationTitle("What left your phone")
        .navigationBarTitleDisplayMode(.inline)
        #if INLY_ADMIN
        .onAppear(perform: reload)
        .onReceive(NotificationCenter.default.publisher(for: NetworkLedger.didChange)) { _ in reload() }
        .alert("Clear this list?", isPresented: $confirmClear) {
            Button("Clear", role: .destructive) {
                HubHaptics.warning()
                InlySICoreRuntime.shared.network.eraseAll()
                reload()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The connections already happened. This only removes the record from this iPhone.")
        }
        #endif
        .onAppear {
            alertsOn = InlyNetworkAlertPrefs.isEnabled
            #if !INLY_ADMIN
            outbound = InlyOutboundLog.features()
            #endif
        }
        #if !INLY_ADMIN
        .onReceive(NotificationCenter.default.publisher(for: .inlyOutboundChanged)) { _ in
            outbound = InlyOutboundLog.features()
        }
        #endif
    }

    #if !INLY_ADMIN
    private func outboundDetail(_ feature: InlyOutboundLog.Feature) -> String {
        let when = feature.at.formatted(date: .abbreviated, time: .shortened)
        let facts = InlyOutboundLog.facts(for: feature)
        return "\(when) · \(facts.where) · \(facts.why) · \(facts.whether)"
    }
    #endif

    #if INLY_ADMIN
    private func reload() {
        entries = InlySICoreRuntime.shared.network.inFlight() + InlySICoreRuntime.shared.network.entries().filter { $0.status != .inFlight }
    }

    private var grouped: [(day: Date, label: String, rows: [NetworkLedgerEntry])] {
        let cal = Calendar.current
        let fmt = DateFormatter()
        fmt.dateStyle = .medium
        fmt.timeStyle = .none
        var buckets: [(Date, [NetworkLedgerEntry])] = []
        var index: [Date: Int] = [:]
        for e in entries {
            let day = cal.startOfDay(for: e.startedAt)
            if let i = index[day] {
                buckets[i].1.append(e)
            } else {
                index[day] = buckets.count
                buckets.append((day, [e]))
            }
        }
        return buckets.map { day, rows in
            let label: String
            if cal.isDateInToday(day) { label = "Today" }
            else if cal.isDateInYesterday(day) { label = "Yesterday" }
            else { label = fmt.string(from: day) }
            return (day, label, rows)
        }
    }

    private func ledgerRow(_ e: NetworkLedgerEntry) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(e.purpose)
                    .font(.inly(16, weight: .medium))
                    .foregroundStyle(HubTheme.fg)
                Spacer()
                Text(timeLabel(e.startedAt))
                    .font(.inly(13))
                    .foregroundStyle(HubTheme.muted)
                    .monospacedDigit()
            }
            Text(e.host)
                .font(.inly(13))
                .foregroundStyle(HubTheme.muted)
            HStack(spacing: 8) {
                Text(statusLabel(e))
                Text("·")
                Text(byteLabel(e.bytesTotal))
                Text("·")
                Text(e.optedIn ? "You allowed this" : "Not turned on")
            }
            .font(.inly(12))
            .foregroundStyle(HubTheme.muted)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(voiceOver(e))
    }

    private func timeLabel(_ d: Date) -> String {
        let f = DateFormatter()
        f.dateStyle = .none
        f.timeStyle = .short
        return f.string(from: d)
    }

    private func statusLabel(_ e: NetworkLedgerEntry) -> String {
        switch e.status {
        case .inFlight: return "In progress"
        case .succeeded: return "Finished"
        case .failed: return "Didn’t finish"
        case .cancelled: return "Stopped"
        }
    }

    private func byteLabel(_ n: Int) -> String {
        if n <= 0 { return "Size unknown" }
        if n < 1024 { return "\(n) B" }
        if n < 1024 * 1024 { return String(format: "%.0f KB", Double(n) / 1024) }
        return String(format: "%.1f MB", Double(n) / (1024 * 1024))
    }

    private func voiceOver(_ e: NetworkLedgerEntry) -> String {
        "\(e.purpose), \(e.host), \(statusLabel(e)), \(byteLabel(e.bytesTotal)), \(e.optedIn ? "you allowed this" : "not turned on"), \(timeLabel(e.startedAt))"
    }
    #endif
}
