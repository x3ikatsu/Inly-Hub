// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
//
// Apple Maps travel times for Inly SI, opt-in and off by default (the same kind of
// exception as the Shazam fingerprint). When on, only the route's start and
// destination go to Apple to get a travel time. Saved places and learned trips stay
// on this iPhone, with no account. Location is asked for only when the toggle is
// turned on, When In Use only.

import CoreLocation
import MapKit
#if !INLY_ADMIN
import Security
#endif
import SwiftUI

enum InlyMapsPrefs {
    static let optInKey = InlySettingsKey.mapsTravelTimes.rawValue
    static let disclosure = String(localized: "Route start and destination, and the address of a place you save, go to Apple. Nearby place searches send what you type, like \"park\", and your rough location. Nothing else leaves this iPhone.")

    static var isOn: Bool {
        get { UserDefaults.standard.bool(forKey: optInKey) }
        set { UserDefaults.standard.set(newValue, forKey: optInKey) }
    }
}

/// A place saved on this iPhone ("Work", "Home"). No account, no sync.
struct SavedPlace: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var detail: String
    var latitude: Double
    var longitude: Double
}

/// hub-si-header-fix (Security, PR 21): public Hub keeps saved places in the Keychain on this iPhone only, the same
/// way WorkFocusVault does (one JSON item in InlyVault.service, AfterFirstUnlockThisDeviceOnly: encrypted, and
/// removed by Erase's Keychain wipe). A ThisDeviceOnly item can be in an encrypted backup of this same iPhone, but it
/// never restores to another device. The old UserDefaults value is moved in once and removed only after the Keychain
/// copy reads back. Admin keeps UserDefaults, unchanged.
enum SavedPlaces {
    /// The old UserDefaults key (public: read only to migrate).
    static let key = InlySettingsKey.savedPlaces.rawValue
    #if !INLY_ADMIN
    static let account = "inly.savedPlaces.v1"
    private static var backend: InlyVault.KeychainBackend { InlyVault.KeychainBackend(service: InlyVault.service) }
    #endif

    static func all() -> [SavedPlace] {
        #if INLY_ADMIN
        guard let data = UserDefaults.standard.data(forKey: key) else { return [] }
        return (try? JSONDecoder().decode([SavedPlace].self, from: data)) ?? []
        #else
        let r = backend.read(account: account)
        let legacy: [SavedPlace]? = UserDefaults.standard.data(forKey: key)
            .map { (try? JSONDecoder().decode([SavedPlace].self, from: $0)) ?? [] }
        if r.status == InlyVaultKeyResolver.errSuccess, let d = r.data,
           let stored = try? JSONDecoder().decode([SavedPlace].self, from: d) {
            guard let legacy else { return stored }
            // Security, PR 21: an old key next to a Keychain copy can only come from an older build run after the
            // move (the move removes the key), so its places are the newer ones. Merge by name, newer wins, so
            // neither copy overwrites the other. The old key goes only once the merged list reads back.
            let merged = merge(stored, newer: legacy)
            if write(merged) { clearLegacy() }
            return merged
        }
        guard let legacy else { return [] }
        // Move in only when there is no Keychain item at all; an item that exists but can't be read right now is
        // left alone, so an old copy never replaces it.
        if r.status == InlyVaultKeyResolver.errNotFound, write(legacy) {
            clearLegacy()   // only after the Keychain copy read back identical (write checks)
        }
        return legacy
        #endif
    }

    /// False when the list could not be stored (public: the Keychain write didn't read back), so the UI can tell.
    @discardableResult
    static func save(_ places: [SavedPlace]) -> Bool {
        #if INLY_ADMIN
        UserDefaults.standard.set(try? JSONEncoder().encode(places), forKey: key)
        return true
        #else
        guard write(places) else { return false }
        clearLegacy()
        return true
        #endif
    }

    /// Removes every saved place (Erase / reset), wherever it is stored.
    static func clear() {
        UserDefaults.standard.removeObject(forKey: key)
        #if !INLY_ADMIN
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                    kSecAttrService as String: InlyVault.service,
                                    kSecAttrAccount as String: account]
        SecItemDelete(query as CFDictionary)
        #endif
    }

    #if !INLY_ADMIN
    /// True only when the Keychain holds exactly this list afterwards (same pattern as WorkFocusVault.save).
    private static func write(_ places: [SavedPlace]) -> Bool {
        guard let data = try? JSONEncoder().encode(places) else { return false }
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                    kSecAttrService as String: InlyVault.service,
                                    kSecAttrAccount as String: account]
        let update: [String: Any] = [kSecValueData as String: data,
                                     kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        var status = SecItemUpdate(query as CFDictionary, update as CFDictionary)
        if status == errSecItemNotFound { status = backend.add(data, account: account) }
        guard status == errSecSuccess else { return false }
        let back = backend.read(account: account)
        return back.status == InlyVaultKeyResolver.errSuccess && back.data == data
    }

    /// Places from `stored`, except names that `newer` also has, then everything in `newer`.
    private static func merge(_ stored: [SavedPlace], newer: [SavedPlace]) -> [SavedPlace] {
        let newerNames = Set(newer.map { CompanionTravel.key($0.name) })
        return stored.filter { !newerNames.contains(CompanionTravel.key($0.name)) } + newer
    }

    private static func clearLegacy() {
        let d = UserDefaults.standard
        if d.object(forKey: key) != nil { d.removeObject(forKey: key) }
    }
    #endif

    /// False when the place could not be stored (see `save`).
    @discardableResult
    static func upsert(_ place: SavedPlace) -> Bool {
        var list = all().filter { CompanionTravel.key($0.name) != CompanionTravel.key(place.name) }
        list.append(place)
        return save(list)
    }

    static func named(_ name: String) -> SavedPlace? {
        all().first { CompanionTravel.key($0.name) == CompanionTravel.key(name) }
    }
}

/// Typical routes and buffers, on this iPhone only.
enum RouteMemoryStore {
    static let key = InlySettingsKey.routeMemory.rawValue

    static func load() -> RouteMemory {
        guard let data = UserDefaults.standard.data(forKey: key) else { return RouteMemory() }
        return (try? JSONDecoder().decode(RouteMemory.self, from: data)) ?? RouteMemory()
    }

    static func save(_ m: RouteMemory) {
        UserDefaults.standard.set(try? JSONEncoder().encode(m), forKey: key)
    }

    static func clear() { UserDefaults.standard.removeObject(forKey: key) }

    /// Learning follows "Learn from chats".
    static var learningOn: Bool { !NoteKeeper.isPaused }
}

/// Location for Apple Maps travel times. When In Use only, asked only from the toggle.
enum InlyLocationAccess {
    static var status: CLAuthorizationStatus { CLLocationManager().authorizationStatus }
    static var allowed: Bool { status == .authorizedWhenInUse || status == .authorizedAlways }

    /// Shows the When In Use prompt if it hasn't been answered. Returns whether access is on.
    static func request() async -> Bool {
        if allowed { return true }
        guard status == .notDetermined else { return false }
        let session = CLServiceSession(authorization: .whenInUse)
        defer { session.invalidate() }
        let deadline = Date().addingTimeInterval(60)
        do {
            for try await d in session.diagnostics {
                if !d.authorizationRequestInProgress, status != .notDetermined { break }
                if Date() > deadline { break }
            }
        } catch {}
        return allowed
    }

    /// One fresh location, used only on this iPhone (for saving "where I am now").
    static func current(timeout: Double = 8) async -> CLLocation? {
        guard allowed else { return nil }
        let task = Task { () -> CLLocationCoordinate2D? in
            for try await u in CLLocationUpdate.liveUpdates() {
                if let l = u.location { return l.coordinate }
            }
            return nil
        }
        let timer = Task { try await Task.sleep(for: .seconds(timeout)); task.cancel() }
        defer { timer.cancel() }
        guard let c = try? await task.value else { return nil }
        return CLLocation(latitude: c.latitude, longitude: c.longitude)
    }
}

/// Apple Maps travel time for a leave-by question.
enum InlyTravelTimes {
    static func outcome(for ask: TravelAsk, mode: TravelMode) async -> TravelOutcome {
        guard InlyMapsPrefs.isOn else { return .off }
        #if DEBUG
        // Simulator and UI tests: `-inlyMockETA 18` stands in for Apple Maps.
        let mock = UserDefaults.standard.integer(forKey: InlySettingsKey.mockETA.rawValue)
        if mock > 0 { return .minutes(mock) }
        #endif
        guard InlyLocationAccess.allowed else { return .noPermission }
        let destination: MKMapItem
        if let saved = SavedPlaces.named(ask.place) {
            destination = MKMapItem(location: CLLocation(latitude: saved.latitude, longitude: saved.longitude), address: nil)
        } else if let found = await search(ask.place) {
            destination = MKMapItem(location: CLLocation(latitude: found.latitude, longitude: found.longitude), address: nil)
        } else {
            return .noPlace
        }
        let request = MKDirections.Request()
        request.source = MKMapItem.forCurrentLocation()
        request.destination = destination
        request.departureDate = Date()
        switch mode {
        case .walking: request.transportType = .walking
        case .driving: request.transportType = .automobile
        case .transit: request.transportType = .transit
        }
        let task = Task { @MainActor () throws -> Double in
            try await InlyNetwork.around(host: "maps.apple.com", feature: .maps, capability: "apple-maps",
                                                            purpose: "Getting directions", optedIn: InlyMapsPrefs.isOn) {
                try await MKDirections(request: request).calculateETA().expectedTravelTime
            }
        }
        let timer = Task { try await Task.sleep(for: .seconds(6)); task.cancel() }
        defer { timer.cancel() }
        guard let seconds = try? await task.value, seconds > 0 else { return .noRoute }
        return .minutes(max(1, Int((seconds / 60).rounded(.up))))
    }

    /// Named place lookup ("union market"), biased to where the person is.
    private static func search(_ place: String) async -> CLLocationCoordinate2D? {
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = place
        request.resultTypes = [.pointOfInterest, .address]
        if let here = CLLocationManager().location {
            request.region = MKCoordinateRegion(center: here.coordinate, latitudinalMeters: 60_000, longitudinalMeters: 60_000)
        }
        let task = Task { @MainActor () throws -> CLLocationCoordinate2D? in
            try await InlyNetwork.around(host: "maps.apple.com", feature: .maps, capability: "apple-maps",
                                                purpose: "Looking up a place", optedIn: InlyMapsPrefs.isOn) {
            try await MKLocalSearch(request: request).start().mapItems.first?.location.coordinate
        }
        }
        let timer = Task { try await Task.sleep(for: .seconds(5)); task.cancel() }
        defer { timer.cancel() }
        return (try? await task.value) ?? nil
    }

    /// Address to coordinates when saving a place. Only with Apple Maps travel times on.
    static func locate(_ address: String) async -> SavedPlace? {
        guard InlyMapsPrefs.isOn, let request = MKGeocodingRequest(addressString: address) else { return nil }
        // hub-si-header-fix (Security, PR 21): the typed address goes to Apple, so it goes through InlyNetwork and is
        // listed in What left your phone like the other Maps sends (same host, feature and purpose as `search`).
        let task = Task { @MainActor () throws -> CLLocationCoordinate2D? in
            try await InlyNetwork.around(host: "maps.apple.com", feature: .maps, capability: "apple-maps",
                                         purpose: "Looking up a place", optedIn: InlyMapsPrefs.isOn) {
                try await request.mapItems.first?.location.coordinate
            }
        }
        guard let c = try? await task.value else { return nil }
        return SavedPlace(name: "", detail: address, latitude: c.latitude, longitude: c.longitude)
    }
}

/// Runs a leave-by question through Apple Maps (when on) or the person's usual trips.
enum CompanionTravelRuntime {
    /// Learns from trips the person types ("work at 9, 20 min walk"), on this iPhone only.
    static func learn(from text: String) {
        guard RouteMemoryStore.learningOn,
              let trip = CompanionTravel.typedTrip(text, saved: SavedPlaces.all().map(\.name)) else { return }
        var m = RouteMemoryStore.load()
        m.record(place: trip.place, mode: trip.mode, minutes: trip.minutes, buffer: trip.buffer)
        RouteMemoryStore.save(m)
    }

    /// A leave-by answer when the question has no trip length, or nil if it isn't one.
    static func answer(_ text: String) async -> String? {
        guard let ask = CompanionTravel.ask(text, saved: SavedPlaces.all().map(\.name)) else { return nil }
        var memory = RouteMemoryStore.load()
        let mode = ask.mode ?? memory.stat(for: ask.place)?.mode ?? .driving
        let outcome = await outcome(for: ask, mode: mode)
        let result = CompanionTravel.resolve(TravelAsk(arrive: ask.arrive, place: ask.place, mode: mode, buffer: ask.buffer), outcome: outcome, memory: memory)
        if RouteMemoryStore.learningOn, let (m, minutes) = result.learned {
            memory.record(place: ask.place, mode: m, minutes: minutes, buffer: ask.buffer)
            RouteMemoryStore.save(memory)
        }
        return result.text
    }

    private static func outcome(for ask: TravelAsk, mode: TravelMode) async -> TravelOutcome {
        await InlyTravelTimes.outcome(for: ask, mode: mode)
    }
}

// MARK: - Views

/// The opt-in row, used in Inly SI settings and on the Inly SI profile.
struct InlyMapsToggle: View {
    var compact = false
    @State private var on = InlyMapsPrefs.isOn
    @State private var locationOff = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle("Apple Maps travel times and places", isOn: $on)
                .tint(HubTheme.mark)
                .foregroundStyle(HubTheme.fg)
                .accessibilityIdentifier("inlysi.mapsToggle")
                .onChange(of: on) { _, value in
                    InlyMapsPrefs.isOn = value
                    guard value else { locationOff = false; return }
                    #if DEBUG
                    if UserDefaults.standard.integer(forKey: InlySettingsKey.mockETA.rawValue) > 0 { locationOff = false; return }
                    #endif
                    Task { locationOff = !(await InlyLocationAccess.request()) }
                }
            Text(InlyMapsPrefs.disclosure)
                .font(.inly(13))
                .foregroundStyle(HubTheme.muted)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("inlysi.mapsDisclosure")
            if on && locationOff {
                Text("Location is off for Inly. Turn on While Using the App in iPhone Settings to use travel times.")
                    .font(.inly(13))
                    .foregroundStyle(HubTheme.muted)
            }
        }
        .onAppear { on = InlyMapsPrefs.isOn }
    }
}

/// Saved places and learned trips, all on this iPhone.
struct InlyPlacesView: View {
    @State private var places = SavedPlaces.all()
    @State private var memory = RouteMemoryStore.load()
    @State private var adding = false
    @State private var confirmClear = false

    var body: some View {
        Form {
            Section {
                InlyMapsToggle()
            } footer: {
                Text("Off by default. When on, Inly asks for location While Using the App, only to time your trips.")
            }
            Section {
                if places.isEmpty {
                    Text("No saved places yet. Add Work or Home so \"when should I leave for work?\" just works.")
                        .font(.inly(14))
                        .foregroundStyle(HubTheme.muted)
                }
                ForEach(places) { p in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(p.name).foregroundStyle(HubTheme.fg)
                        Text(p.detail).font(.inly(13)).foregroundStyle(HubTheme.muted)
                    }
                }
                .onDelete { idx in
                    places.remove(atOffsets: idx)
                    // A failed save is not silent: a warning haptic, and the list goes back to what is stored.
                    if !SavedPlaces.save(places) {
                        HubHaptics.warning()
                        places = SavedPlaces.all()
                    }
                }
                Button("Add a place") { adding = true }
            } header: {
                Text("Saved places")
            } footer: {
                Text("Saved on this iPhone only. No account.")
            }
            Section {
                if memory.routes.isEmpty {
                    Text("Nothing learned yet.")
                        .font(.inly(14))
                        .foregroundStyle(HubTheme.muted)
                }
                ForEach(memory.routes.keys.sorted(), id: \.self) { k in
                    if let s = memory.routes[k] {
                        LabeledContent(CompanionTravel.display(k).capitalized,
                                       value: "\(s.minutes) min \(s.mode.noun)" + (s.buffer.map { ", \($0) min cushion" } ?? ""))
                            .foregroundStyle(HubTheme.fg)
                    }
                }
                Button("Clear learned trips", role: .destructive) { confirmClear = true }
                    .disabled(memory.routes.isEmpty)
            } header: {
                Text("Usual trips")
            } footer: {
                Text("Inly SI remembers your usual trip times and cushions on this iPhone, while Learn from chats is on.")
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .background(HubTheme.bg)
        .navigationTitle("Places and travel")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $adding, onDismiss: { places = SavedPlaces.all() }) {
            InlyAddPlaceView()
                .hubSheetChrome()
        }
        .confirmationDialog("Clear learned trips?", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("Clear", role: .destructive) {
                HubHaptics.warning()
                RouteMemoryStore.clear()
                memory = RouteMemoryStore.load()
            }
        }
    }
}

struct InlyAddPlaceView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var name = String(localized: "Work")
    @State private var address = ""
    @State private var working = false
    @State private var note = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("Name") {
                    TextField("Work, Home, Gym…", text: $name)
                    HStack {
                        ForEach(["Work", "Home", "School", "Gym"], id: \.self) { n in
                            Button(n) { name = n }.buttonStyle(.bordered)
                        }
                    }
                }
                Section {
                    TextField("Address", text: $address)
                        .textContentType(.fullStreetAddress)
                    Button("Save address") { Task { await saveAddress() } }
                        .disabled(address.trimmingCharacters(in: .whitespaces).isEmpty || name.isEmpty || working || !InlyMapsPrefs.isOn)
                    Button("Use where I am now") { Task { await saveHere() } }
                        .disabled(name.isEmpty || working)
                } footer: {
                    Text(InlyMapsPrefs.isOn
                         ? "Saving an address asks Apple Maps where it is. Where I am now stays on this iPhone."
                         : "Turn on Apple Maps travel times to save by address. Where I am now stays on this iPhone.")
                }
                if !note.isEmpty {
                    Text(note).font(.inly(13)).foregroundStyle(HubTheme.muted)
                }
            }
            .navigationTitle("Add a place")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
    }

    private func saveAddress() async {
        working = true
        defer { working = false }
        guard var place = await InlyTravelTimes.locate(address) else {
            note = "Apple Maps couldn't find that address."
            return
        }
        place.name = name.trimmingCharacters(in: .whitespaces)
        // If it couldn't be stored, the sheet stays open with a warning haptic instead of closing as if it saved.
        guard SavedPlaces.upsert(place) else { HubHaptics.warning(); return }
        dismiss()
    }

    private func saveHere() async {
        working = true
        defer { working = false }
        guard await InlyLocationAccess.request(), let here = await InlyLocationAccess.current() else {
            note = "Location is off for Inly, so I can't save where you are."
            return
        }
        guard SavedPlaces.upsert(SavedPlace(name: name.trimmingCharacters(in: .whitespaces), detail: String(localized: "Saved from where you were"),
                                            latitude: here.coordinate.latitude, longitude: here.coordinate.longitude)) else {
            HubHaptics.warning()
            return
        }
        dismiss()
    }
}
