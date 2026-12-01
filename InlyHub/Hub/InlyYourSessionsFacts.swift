// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// On-device facts for Your Sessions. Nothing here is sent to a server. No IP address is collected or stored.

import Foundation
#if canImport(UIKit)
import UIKit
#endif

enum InlyPlaceSource: String, Equatable, Sendable {
    /// A soft map circle is allowed only when the user already granted location.
    case location
    /// City, region and country inferred from the phone's time zone and locale. No location prompt.
    case timeZone
}

struct InlySessionPlace: Equatable, Sendable {
    var city: String?
    var region: String?
    var country: String?
    var timezone: String
    var source: InlyPlaceSource
    /// True only when an on-device location is already authorized. The sessions screen never asks.
    var showsMap: Bool

    /// Approximate area radius, in meters, for the MapKit soft circle (city-scale, not a pin).
    static let approximateRadius: Double = 8_000

    static func fromTimeZone(_ timeZone: TimeZone = .current, locale: Locale = .current) -> InlySessionPlace {
        let tz = timeZone.identifier
        let city = cityName(fromTimeZone: tz)
        let region = localeRegionName(locale)
        let country = localeCountry(locale)
        return InlySessionPlace(
            city: city,
            region: region,
            country: country,
            timezone: tz,
            source: .timeZone,
            showsMap: false
        )
    }

    /// Last path component of a tz identifier, as words: "America/New_York" -> "New York".
    static func cityName(fromTimeZone identifier: String) -> String? {
        guard let last = identifier.split(separator: "/").last else { return nil }
        let name = last.replacingOccurrences(of: "_", with: " ")
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    static func localeRegionName(_ locale: Locale) -> String? {
        if let region = locale.region {
            return locale.localizedString(forRegionCode: region.identifier)
        }
        return nil
    }

    static func localeCountry(_ locale: Locale) -> String? {
        locale.region?.identifier
    }

    /// Keys this screen may show. "ip", "ipAddress" and "IP Address" are never included.
    var detailRows: [(String, String)] {
        var rows: [(String, String)] = []
        if let city, !city.isEmpty { rows.append(("City", city)) }
        if let region, !region.isEmpty { rows.append(("Region", region)) }
        if let country, !country.isEmpty { rows.append(("Country", country)) }
        rows.append(("Timezone", timezone))
        return rows
    }

    static func containsIP(_ rows: [(String, String)]) -> Bool {
        rows.contains { pair in
            let key = pair.0.lowercased().replacingOccurrences(of: " ", with: "")
            return key == "ip" || key == "ipaddress" || pair.1.contains(":") && pair.1.range(of: #"^\d"#, options: .regularExpression) != nil && pair.0.lowercased().contains("ip")
        }
    }
}

/// The current Hub session on this phone, started when the app becomes active. Local only.
enum InlyAppSessionClock {
    static let startedKey = "inly.appSession.startedAt"

    /// Records a start once per process (or returns the existing start). Never sent anywhere.
    @discardableResult
    static func startIfNeeded(now: Date = Date(), defaults: UserDefaults = .standard) -> Date {
        if let existing = defaults.object(forKey: startedKey) as? Date, existing <= now {
            return existing
        }
        defaults.set(now, forKey: startedKey)
        return now
    }

    static func startedAt(defaults: UserDefaults = .standard) -> Date? {
        defaults.object(forKey: startedKey) as? Date
    }
}

enum InlySessionDeviceFacts {
    static var iOSVersion: String {
        #if canImport(UIKit)
        "iOS \(UIDevice.current.systemVersion)"
        #else
        "iOS"
        #endif
    }

    static var deviceModel: String {
        #if canImport(UIKit)
        var info = utsname()
        uname(&info)
        let machine = withUnsafePointer(to: &info.machine) {
            $0.withMemoryRebound(to: CChar.self, capacity: Int(_SYS_NAMELEN)) { String(cString: $0) }
        }
        return machine.isEmpty ? UIDevice.current.model : machine
        #else
        "unknown"
        #endif
    }

    static var appBuild: String {
        let short = (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? ""
        let build = (Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String) ?? ""
        if short.isEmpty { return build }
        if build.isEmpty { return short }
        return "\(short) (\(build))"
    }
}

/// How long a past session lasted, for the list (never chat text).
enum InlySessionDurationFormat {
    static func string(_ duration: TimeInterval) -> String {
        let t = max(0, duration)
        if t < 60 { return "\(Int(t.rounded()))s" }
        let minutes = Int((t / 60).rounded())
        if minutes < 60 { return "\(minutes) min" }
        let hours = minutes / 60
        let rem = minutes % 60
        if rem == 0 { return "\(hours)h" }
        return "\(hours)h \(rem)m"
    }
}
