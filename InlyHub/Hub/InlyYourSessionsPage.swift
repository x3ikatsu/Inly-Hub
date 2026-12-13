// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Kept on disk, but no longer the "Your sessions" screen. The hold bubble opens InlySessionsView.
// MFA (Face ID unlock, passkeys behind inly.mfaPasskeys) moved to Settings > Security.
// Map / current-session / past-sessions below are unreferenced from the bubble path. Do not delete this file.

#if !INLY_ADMIN
import CoreLocation
import MapKit
import SwiftData
import SwiftUI

struct InlyYourSessionsPage: View {
    var onClose: () -> Void

    @Environment(\.modelContext) private var context
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var events: [InlySessionEvent] = []
    @State private var hidden: Set<UUID> = []
    @State private var place = InlySessionPlace.fromTimeZone()
    @State private var mapCenter: CLLocationCoordinate2D?
    @State private var unlockOn = DeviceLock.isEnabled
    @State private var startedAt = InlyAppSessionClock.startIfNeeded()

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    mfaSection
                    currentSection
                    pastSection
                }
                .padding(.horizontal, 16)
                .padding(.top, 16)
                .padding(.bottom, 40)
            }
        }
        .background(Inly.Color.pfpBlack.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .inlyDefaultFont()
        .onAppear { reload() }
        .accessibilityIdentifier("sessions.page")
    }

    private var header: some View {
        ZStack {
            Text("Your Sessions")
                .font(.inly(17, weight: .semibold))
                .foregroundStyle(.white)
                .accessibilityAddTraits(.isHeader)
            HStack {
                InlyBackButton(label: String(localized: "Back"), placement: .floating, action: onClose)
                Spacer()
            }
        }
         .frame(height: 56)
        .padding(.horizontal, 8)
    }

    // MARK: MFA

    private var mfaSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("MFA devices")
                .font(.inly(20, weight: .semibold))
                .foregroundStyle(.white)
                .accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) {
                HStack(alignment: .center, spacing: 12) {
                    Image(systemName: "lock.fill")
                        .font(.inly(17))
                        .foregroundStyle(Color.white)
                        .frame(width: 28, height: 28)
                        .accessibilityHidden(true)
                    Toggle(isOn: $unlockOn) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("App unlock with Face ID")
                                .font(.inly(16))
                                .foregroundStyle(.white)
                            Text(unlockOn ? "On" : "Off")
                                .font(.inly(13))
                                .foregroundStyle(Color.white.opacity(0.55))
                        }
                    }
                    .tint(InlyCrimson.brand)
                    .onChange(of: unlockOn) { _, on in
                        DeviceLock.isEnabled = on
                    }
                    .accessibilityIdentifier("sessions.mfa.appUnlock")
                    .accessibilityLabel("App unlock with Face ID")
                    .accessibilityValue(unlockOn ? "On" : "Off")
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)

                if InlyPasskeyConfig.isEnabled() {
                    Rectangle().fill(Inly.Color.hairline).frame(height: Inly.Color.hairlineWidth)
                    passkeyList
                }
            }
            .background(InlySettingsView.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(Inly.Color.hairline, lineWidth: Inly.Color.hairlineWidth)
            }
        }
    }

    @ViewBuilder
    private var passkeyList: some View {
        let keys = InlyPasskeyStore.load()
        ForEach(keys) { key in
            HStack(spacing: 12) {
                Image(systemName: "key.fill")
                    .font(.inly(17))
                    .foregroundStyle(Color.white)
                    .frame(width: 28)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(key.label)
                        .font(.inly(16))
                        .foregroundStyle(.white)
                    Text("Registered on \(key.registered, style: .date)")
                        .font(.inly(13))
                        .foregroundStyle(Color.white.opacity(0.55))
                }
                Spacer(minLength: 8)
                Button("Disable") {
                    InlyUndo.shared.run("Security key removed") {
                        InlyPasskeyStore.remove(id: key.id)
                    }
                }
                .font(.inly(15, weight: .medium))
                .foregroundStyle(InlyCrimson.brand)
                .accessibilityLabel("Disable \(key.label)")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            Rectangle().fill(Inly.Color.hairline).frame(height: Inly.Color.hairlineWidth)
        }
        Button {
            // Flag is on, but the shared DeviceCheck endpoint is still nil until Security finishes
            // the server check. Do not claim a key was added.
        } label: {
            HStack {
                Image(systemName: "plus")
                    .font(.inly(17, weight: .semibold))
                Text("Add")
                    .font(.inly(16, weight: .medium))
                Spacer()
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(InlyPasskeyConfig.endpoint == nil)
        .accessibilityLabel("Add a security key")
        .accessibilityHint(InlyPasskeyConfig.endpoint == nil ? "Unavailable until Inly's server check is ready." : "Adds a passkey or security key.")
        .accessibilityIdentifier("sessions.mfa.add")
    }

    // MARK: Current session

    private var currentSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Current session")
                .font(.inly(20, weight: .semibold))
                .foregroundStyle(.white)
                .accessibilityAddTraits(.isHeader)

            if place.showsMap, let center = mapCenter {
                InlySessionMap(center: center)
                    .frame(height: 180)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .accessibilityLabel("Approximate area of this session")
            } else {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color.white.opacity(0.06))
                    .overlay {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .stroke(Inly.Color.hairline, lineWidth: Inly.Color.hairlineWidth)
                    }
                    .overlay {
                        VStack(spacing: 6) {
                            if let city = place.city {
                                Text(city)
                                    .font(.inly(17, weight: .semibold))
                                    .foregroundStyle(.white)
                            }
                            Text(place.source == .timeZone ? "From this iPhone's time zone" : "")
                                .font(.inly(13))
                                .foregroundStyle(Color.white.opacity(0.55))
                        }
                    }
                    .frame(height: 140)
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel(place.city.map { "Current session area, \($0), from this iPhone's time zone" } ?? "Current session area, from this iPhone's time zone")
            }

            VStack(spacing: 0) {
                ForEach(Array(detailRows.enumerated()), id: \.offset) { i, row in
                    if i > 0 { Rectangle().fill(Inly.Color.hairline).frame(height: Inly.Color.hairlineWidth) }
                    HStack {
                        Text(row.0)
                            .font(.inly(15))
                            .foregroundStyle(Color.white.opacity(0.55))
                        Spacer(minLength: 12)
                        Text(row.1)
                            .font(.inly(15))
                            .foregroundStyle(.white)
                            .multilineTextAlignment(.trailing)
                    }
                    .padding(.vertical, 11)
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private var detailRows: [(String, String)] {
        var rows = place.detailRows
        rows.append(("Operating system", InlySessionDeviceFacts.iOSVersion))
        rows.append(("Device", InlySessionDeviceFacts.deviceModel))
        rows.append(("Build", InlySessionDeviceFacts.appBuild))
        rows.append(("Session started", startedAt.formatted(date: .abbreviated, time: .shortened)))
        let zoey = events.filter { $0.kind == .chat }.count
        let bloodbook = events.filter { $0.kind == .bloodbook }.count
        rows.append(("Bloodbook sessions", "\(bloodbook)"))
        rows.append(("Zoey sessions", "\(zoey)"))
        return rows.filter { !$0.0.lowercased().contains("ip") }
    }

    // MARK: Past sessions

    private var pastSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("On this iPhone")
                .font(.inly(20, weight: .semibold))
                .foregroundStyle(.white)
                .accessibilityAddTraits(.isHeader)
            if visibleEvents.isEmpty {
                Text("No past sessions on this iPhone yet.")
                    .font(.inly(16))
                    .foregroundStyle(Color.white.opacity(0.55))
                    .padding(.top, 8)
                    .accessibilityIdentifier("sessions.empty")
            } else {
                List {
                    ForEach(visibleEvents) { event in
                        pastRow(event)
                            .listRowBackground(InlySettingsView.card)
                            .listRowSeparatorTint(Inly.Color.hairline)
                            .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .scrollDisabled(true)
                .frame(minHeight: CGFloat(visibleEvents.count) * 64)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(Inly.Color.hairline, lineWidth: Inly.Color.hairlineWidth)
                }
            }
        }
    }

    private var visibleEvents: [InlySessionEvent] {
        events.filter { !hidden.contains($0.id) }.sorted { $0.start > $1.start }
    }

    private func pastRow(_ event: InlySessionEvent) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(event.kind.title)
                    .font(.inly(16))
                    .foregroundStyle(.white)
                Text(event.start.formatted(date: .abbreviated, time: .shortened))
                    .font(.inly(13))
                    .foregroundStyle(Color.white.opacity(0.55))
            }
            Spacer(minLength: 8)
            Text(InlySessionDurationFormat.string(event.duration))
                .font(.inly(15))
                .foregroundStyle(Color.white.opacity(0.7))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(event.kind.title), \(event.start.formatted(date: .abbreviated, time: .shortened)), \(InlySessionDurationFormat.string(event.duration))")
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button(role: .destructive) { remove(event) } label: { Text("Remove") }
                .tint(InlyCrimson.brand)
        }
        .contextMenu {
            Button("Remove", role: .destructive) { remove(event) }
        }
    }

    private func remove(_ event: InlySessionEvent) {
        hidden.insert(event.id)
        InlyUndo.shared.run("Session removed") {
            InlySessionLog.hide(event.id)
            hidden.remove(event.id)
            reload()
        }
    }

    private func reload() {
        startedAt = InlyAppSessionClock.startIfNeeded()
        unlockOn = DeviceLock.isEnabled
        events = InlySessionLog.collect(in: context)
        hidden = InlySessionLog.hiddenIDs()
        // Never request location from this screen. Use a map only when access is already on.
        if InlyLocationAccess.allowed {
            Task {
                if let here = await InlyLocationAccess.current(timeout: 4) {
                    let resolved = await reverse(here)
                    await MainActor.run {
                        mapCenter = here.coordinate
                        var next = resolved ?? InlySessionPlace.fromTimeZone()
                        next.showsMap = true
                        next.source = .location
                        place = next
                    }
                } else {
                    await MainActor.run { place = InlySessionPlace.fromTimeZone() }
                }
            }
        } else {
            place = InlySessionPlace.fromTimeZone()
        }
    }

    private func reverse(_ location: CLLocation) async -> InlySessionPlace? {
        await withCheckedContinuation { cont in
            CLGeocoder().reverseGeocodeLocation(location) { marks, _ in
                let mark = marks?.first
                let tz = TimeZone.current.identifier
                let place = InlySessionPlace(
                    city: mark?.locality ?? InlySessionPlace.cityName(fromTimeZone: tz),
                    region: mark?.administrativeArea ?? InlySessionPlace.localeRegionName(.current),
                    country: mark?.isoCountryCode ?? InlySessionPlace.localeCountry(.current),
                    timezone: tz,
                    source: .location,
                    showsMap: true
                )
                cont.resume(returning: place)
            }
        }
    }
}

/// Apple MapKit only, already-authorized location, soft city-scale circle, no pin, no interaction.
private struct InlySessionMap: View {
    var center: CLLocationCoordinate2D

    var body: some View {
        Map(position: .constant(.region(MKCoordinateRegion(
            center: center,
            latitudinalMeters: InlySessionPlace.approximateRadius * 3.2,
            longitudinalMeters: InlySessionPlace.approximateRadius * 3.2
        ))), interactionModes: []) {
            MapCircle(center: center, radius: InlySessionPlace.approximateRadius)
                .foregroundStyle(InlyCrimson.brand.opacity(0.28))
                .stroke(InlyCrimson.brand.opacity(0.7), lineWidth: 1.5)
        }
        .mapStyle(.standard(pointsOfInterest: .excludingAll))
        .colorScheme(.dark)
        .allowsHitTesting(false)
    }
}

/// Local list of passkeys for the flagged MFA section. IDs and labels only; the private key never leaves the Enclave.
enum InlyPasskeyStore {
    struct Key: Identifiable, Equatable, Codable, Sendable {
        var id: UUID
        var credentialID: String
        var label: String
        var registered: Date
    }

    private static let defaultsKey = "inly.mfaPasskeys.list"

    static func load(defaults: UserDefaults = .standard) -> [Key] {
        guard let data = defaults.data(forKey: defaultsKey),
              let keys = try? JSONDecoder().decode([Key].self, from: data) else { return [] }
        return keys
    }

    static func remove(id: UUID, defaults: UserDefaults = .standard) {
        var keys = load(defaults: defaults)
        keys.removeAll { $0.id == id }
        defaults.set(try? JSONEncoder().encode(keys), forKey: defaultsKey)
    }
}
#endif
