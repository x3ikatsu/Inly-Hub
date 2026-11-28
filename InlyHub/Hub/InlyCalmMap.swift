// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
//
// Calm map, under the same opt-in "Apple Maps" switch as travel times (off by default).
// Place searches send Apple only a category word ("park", "public library") and the
// approximate area around you, never what you typed. Walk times use the same MKDirections
// ETA as travel times. Results are shown, not stored. No ratings, no invented places.

import CoreLocation
import FoundationModels
import MapKit
import SwiftUI

struct CalmMapResult: Equatable, Identifiable {
    let id = UUID()
    var ask: CalmMapAsk
    var places: [CalmPlace]
    var centerLat: Double
    var centerLon: Double
}

enum CalmMapOutcome: Equatable {
    case off, noPermission, noLocation
    case found(CalmMapResult)
}

enum InlyCalmMap {
    /// Radius of the area searched, in meters.
    static let radius: CLLocationDistance = 3_500

    static func find(_ ask: CalmMapAsk) async -> CalmMapOutcome {
        guard InlyMapsPrefs.isOn else { return .off }
        guard InlyLocationAccess.allowed else { return .noPermission }
        guard let here = await InlyLocationAccess.current() else { return .noLocation }
        let center = here.coordinate
        var places: [CalmPlace] = []
        await withTaskGroup(of: [CalmPlace].self) { group in
            for kind in ask.kinds {
                group.addTask { await search(kind, near: center) }
            }
            for await found in group { places += found }
        }
        var ranked = CompanionCalmMap.rank(places, ask: ask, dismissed: CalmMapMemory.dismissedKinds())
        // Walk times for what will be shown, in parallel, each capped.
        let timed = await withTaskGroup(of: (String, Int?).self) { group -> [String: Int] in
            for p in ranked {
                group.addTask { (p.id, await walkMinutes(from: center, to: CLLocationCoordinate2D(latitude: p.latitude, longitude: p.longitude))) }
            }
            var out: [String: Int] = [:]
            for await (id, m) in group { if let m { out[id] = m } }
            return out
        }
        for i in ranked.indices { ranked[i].walkMinutes = timed[ranked[i].id] }
        ranked = CompanionCalmMap.rank(ranked, ask: ask, dismissed: CalmMapMemory.dismissedKinds())
        return .found(CalmMapResult(ask: ask, places: ranked, centerLat: center.latitude, centerLon: center.longitude))
    }

    /// Categories Apple Maps can search by type alone, with no text query at all.
    /// Categories Apple Maps can search by type alone, with no text query at all.
    private static func categories(for kind: CalmPlaceKind) -> [MKPointOfInterestCategory]? {
        switch kind {
        case .park: [.park, .nationalPark]
        case .waterfront: [.beach, .marina]
        case .library: [.library]
        case .cafe: [.cafe, .bakery]
        case .publicSpace: [.police, .fireStation]
        case .chapel, .emergencyRoom, .urgentCare: nil
        }
    }

    static func radius(for kind: CalmPlaceKind) -> CLLocationDistance { kind.isCare ? 16_000 : radius }

    @MainActor
    private static func search(_ kind: CalmPlaceKind, near center: CLLocationCoordinate2D) async -> [CalmPlace] {
        let r = radius(for: kind)
        let items: [MKMapItem]
        if let cats = categories(for: kind) {
            // Category-only search: Apple gets the place type and the area, no words at all.
            let request = MKLocalPointsOfInterestRequest(center: center, radius: r)
            request.pointOfInterestFilter = MKPointOfInterestFilter(including: cats)
            items = (try? await InlyNetwork.around(host: "maps.apple.com", feature: .calmMap, capability: "apple-maps",
                                                    purpose: "Looking up a place", optedIn: true) {
                try await MKLocalSearch(request: request).start().mapItems
            }) ?? []
        } else {
            let request = MKLocalSearch.Request()
            request.naturalLanguageQuery = kind.query   // a fixed category word, never the user's text
            request.resultTypes = .pointOfInterest
            request.region = MKCoordinateRegion(center: center, latitudinalMeters: r * 2, longitudinalMeters: r * 2)
            request.regionPriority = .required
            items = (try? await InlyNetwork.around(host: "maps.apple.com", feature: .calmMap, capability: "apple-maps",
                                                    purpose: "Looking up a place", optedIn: true) {
                try await MKLocalSearch(request: request).start().mapItems
            }) ?? []
        }
        let here = CLLocation(latitude: center.latitude, longitude: center.longitude)
        return items.compactMap { item -> CalmPlace? in
            guard let name = item.name, !name.isEmpty, CompanionCalmMap.nameFits(name, kind) else { return nil }
            let loc = item.location
            let meters = loc.distance(from: here)
            guard meters <= r * 1.3 else { return nil }
            return CalmPlace(id: "\(kind.rawValue)-\(name)-\(Int(loc.coordinate.latitude * 1e4))", name: name, kind: kind,
                             latitude: loc.coordinate.latitude, longitude: loc.coordinate.longitude, meters: meters, walkMinutes: nil)
        }
        .sorted { $0.meters < $1.meters }
        .prefix(6)
        .map { $0 }
    }

    @MainActor
    private static func walkMinutes(from: CLLocationCoordinate2D, to: CLLocationCoordinate2D) async -> Int? {
        let request = MKDirections.Request()
        request.source = MKMapItem(location: CLLocation(latitude: from.latitude, longitude: from.longitude), address: nil)
        request.destination = MKMapItem(location: CLLocation(latitude: to.latitude, longitude: to.longitude), address: nil)
        request.transportType = .walking
        let task = Task { @MainActor () throws -> Double in try await InlyNetwork.around(host: "maps.apple.com", feature: .calmMap, capability: "apple-maps",
                        purpose: "Getting directions", optedIn: true) {
            try await MKDirections(request: request).calculateETA().expectedTravelTime
        } }
        let timer = Task { try await Task.sleep(for: .seconds(6)); task.cancel() }
        defer { timer.cancel() }
        guard let s = try? await task.value, s > 0 else { return nil }
        return max(1, Int((s / 60).rounded(.up)))
    }

    /// Apple Intelligence, when on, may pick better categories for the same ask. The rules
    /// decide whether it is a calm-map ask at all, and care places only come from the crisis flow.
    static func refine(_ ask: CalmMapAsk, text: String) async -> CalmMapAsk {
        guard !ask.crisis, case .available = SystemLanguageModel.default.availability else { return ask }
        let options = CalmPlaceKind.allCases.filter { !$0.isCare }.map(\.rawValue).joined(separator: ", ")
        let session = LanguageModelSession(instructions: "Pick up to three place categories from this list that fit what the person is looking for: \(options). Reply with only the category names, comma separated.")
        let task = Task { try await session.respond(to: text).content }
        let timer = Task { try await Task.sleep(for: .seconds(4)); task.cancel() }
        defer { timer.cancel() }
        guard let picked = try? await task.value else { return ask }
        let kinds = CompanionCalmMap.kinds(fromModel: picked, crisis: false)
        guard !kinds.isEmpty else { return ask }
        var out = ask
        out.kinds = Array(kinds.prefix(3)) + ask.kinds.filter { !kinds.contains($0) }.prefix(1)
        return out
    }
}

/// Which categories the person keeps dismissing, on this iPhone only. Never care places.
enum CalmMapMemory {
    static let key = "inlyCalmMapDismissed"
    static func dismissedKinds() -> Set<CalmPlaceKind> {
        let counts = UserDefaults.standard.dictionary(forKey: key) as? [String: Int] ?? [:]
        return Set(counts.filter { $0.value >= 3 }.compactMap { CalmPlaceKind(rawValue: $0.key) }.filter { !$0.isCare })
    }
    static func dismissed(_ kinds: [CalmPlaceKind]) {
        var counts = UserDefaults.standard.dictionary(forKey: key) as? [String: Int] ?? [:]
        for k in Set(kinds) where !k.isCare { counts[k.rawValue, default: 0] += 1 }
        UserDefaults.standard.set(counts, forKey: key)
    }
    static func clear() { UserDefaults.standard.removeObject(forKey: key) }
}

struct CalmMapCard: View {
    var result: CalmMapResult
    var onDismiss: () -> Void
    @State private var position: MapCameraPosition = .automatic
    @State private var selected: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(result.ask.crisis ? "Care nearby" : "Nearby")
                    .font(.inly(13, weight: .semibold))
                    .tracking(1.4)
                    .textCase(.uppercase)
                    .foregroundStyle(HubTheme.muted)
                Spacer()
                Button(action: onDismiss) {
                    Image(systemName: "xmark").font(.system(size: 12, weight: .semibold)).foregroundStyle(HubTheme.muted)
                        .frame(width: 30, height: 30)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close map")
            }
            #if INLY_ADMIN
            SourceTag(info: SourceTags.calmMap(found: result.places.count, crisis: result.ask.crisis))
            #endif
            if !result.places.isEmpty {
            Map(position: $position, selection: $selected) {
                UserAnnotation()
                ForEach(result.places) { p in
                    Marker(p.name, systemImage: p.kind.symbol, coordinate: CLLocationCoordinate2D(latitude: p.latitude, longitude: p.longitude))
                        .tint(p.kind.isCare ? CalmMapLook.care : Color(white: 0.55))
                        .tag(p.id)
                }
            }
            .mapStyle(.standard(pointsOfInterest: .excludingAll))
            .frame(height: 150)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .accessibilityLabel("Map of \(result.places.count) nearby places")
            }
            ScrollView {
                VStack(spacing: 0) {
                    if result.ask.crisis { crisisRow }
                    ForEach(result.places) { p in row(p) }
                }
            }
            .frame(maxHeight: 176)
            Text("Places from Apple Maps. Only a place type and your rough location went to Apple.")
                .font(.inly(11))
                .foregroundStyle(HubTheme.dim)
        }
        .padding(14)
        .hubGlass(.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityIdentifier("calmMap.card")
    }

    private var crisisRow: some View {
        HStack(spacing: 10) {
            Image(systemName: "phone.fill").foregroundStyle(CalmMapLook.care).frame(width: 26)
            VStack(alignment: .leading, spacing: 2) {
                Text("988 Suicide & Crisis Lifeline").font(.inly(14, weight: .semibold)).foregroundStyle(.white)
                Text("Call or text 988, any time. In danger now, call 911.").font(.inly(12)).foregroundStyle(HubTheme.muted)
            }
            Spacer()
            Link("Call", destination: URL(string: "tel:988")!).font(.inly(14, weight: .semibold)).tint(HubTheme.caret)
            Link("Text", destination: URL(string: "sms:988")!).font(.inly(14, weight: .semibold)).tint(HubTheme.caret)
        }
        .padding(.vertical, 8)
    }

    private func row(_ p: CalmPlace) -> some View {
        Button {
            selected = p.id
            let item = MKMapItem(location: CLLocation(latitude: p.latitude, longitude: p.longitude), address: nil)
            item.name = p.name
            item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeWalking])
        } label: {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: p.kind.symbol)
                    .font(.system(size: 14))
                    .foregroundStyle(p.kind.isCare ? CalmMapLook.care : HubTheme.muted)
                    .frame(width: 26, height: 22)
                VStack(alignment: .leading, spacing: 2) {
                    Text(p.name).font(.inly(14, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                    Text("\(p.kind.label) · \(CompanionCalmMap.walkLine(p))").font(.inly(12)).foregroundStyle(Color.white.opacity(0.7))
                    Text(p.kind.reason).font(.inly(12)).foregroundStyle(HubTheme.muted).lineLimit(2)
                }
                Spacer(minLength: 0)
                Image(systemName: "arrow.up.right").font(.system(size: 11)).foregroundStyle(HubTheme.dim).padding(.top, 4)
            }
            .padding(.vertical, 7)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(p.name), \(p.kind.label), \(CompanionCalmMap.walkLine(p)). \(p.kind.reason). Opens Apple Maps.")
    }
}


/// Care-place red. Public: Inly crimson text tint (it colours a row's icon and label on dark); Admin unchanged.
enum CalmMapLook {
    #if INLY_ADMIN
    static let care = Color(red: 0.91, green: 0.35, blue: 0.35)
    #else
    static let care = InlyCrimson.brand
    #endif
}
