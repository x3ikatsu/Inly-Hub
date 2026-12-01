// Your Sessions facts and passkey payloads. Run: TESTING/unit/run-your-sessions-tests.sh
#if INLY_XCTEST_HOST
@testable import InlyHub
#endif
import Foundation

nonisolated enum InlyYourSessionsChecks {
    static func run() -> Int {
        var failed = 0
        func check(_ name: String, _ ok: Bool) {
            if ok { print("PASS \(name)") } else { failed += 1; print("FAIL \(name)") }
        }

        let ny = TimeZone(identifier: "America/New_York")!
        let place = InlySessionPlace.fromTimeZone(ny, locale: Locale(identifier: "en_US"))
        check("city from time zone is New York", place.city == "New York")
        check("timezone identifier is kept", place.timezone == "America/New_York")
        check("time-zone source has no map", place.source == .timeZone && place.showsMap == false)
        check("detail rows have no IP", !InlySessionPlace.containsIP(place.detailRows))
        check("no IP label in rows", place.detailRows.allSatisfy { !$0.0.localizedCaseInsensitiveContains("ip") })

        check("la city", InlySessionPlace.cityName(fromTimeZone: "America/Los_Angeles") == "Los Angeles")
        check("blank tz has no city", InlySessionPlace.cityName(fromTimeZone: "") == nil || InlySessionPlace.cityName(fromTimeZone: "") == "")

        let defaults = UserDefaults(suiteName: "inly.appsession.clock")!
        defaults.removePersistentDomain(forName: "inly.appsession.clock")
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)
        let first = InlyAppSessionClock.startIfNeeded(now: t0, defaults: defaults)
        let later = InlyAppSessionClock.startIfNeeded(now: t0.addingTimeInterval(3600), defaults: defaults)
        check("session start is recorded once", first == t0 && later == t0)
        check("startedAt reads the same value", InlyAppSessionClock.startedAt(defaults: defaults) == t0)

        check("duration seconds", InlySessionDurationFormat.string(12) == "12s")
        check("duration minutes", InlySessionDurationFormat.string(180) == "3 min")
        check("duration hours", InlySessionDurationFormat.string(7200) == "2h")

        do {
            let challenge = try InlyPasskeyPayload.encodeChallengeRequest()
            check("challenge only sends action", InlyPasskeyPayload.keys(in: challenge) == ["action"])
            let reg = try InlyPasskeyPayload.encodeRegister(challenge: "c1", credentialID: "id1", publicKey: "pk1")
            check("register keys are action, challenge, credentialID, publicKey", InlyPasskeyPayload.keys(in: reg) == InlyPasskeyPayload.registerKeys)
            check("register has no IP", !InlyPasskeyPayload.keys(in: reg).contains { $0.lowercased().contains("ip") })
            let assertion = try InlyPasskeyPayload.encodeAssert(challenge: "c1", credentialID: "id1", publicKey: "pk1", signature: "sig")
            check("assert keys stay in the allow-list", InlyPasskeyPayload.keys(in: assertion).isSubset(of: InlyPasskeyPayload.assertKeys))
            check("assert has no IP", !InlyPasskeyPayload.keys(in: assertion).contains { $0.lowercased().contains("ip") })
        } catch {
            check("payloads encode", false)
        }

        let off = UserDefaults(suiteName: "inly.mfa.off")!
        off.removePersistentDomain(forName: "inly.mfa.off")
        check("MFA passkeys flag is off by default", InlyPasskeyConfig.isEnabled(off) == false)
        check("passkey endpoint is unset until Security's server is live", InlyPasskeyConfig.endpoint == nil)

        if failed == 0 { print("ALL PASS") } else { print("\(failed) FAILED") }
        return failed
    }
}

#if !INLY_XCTEST_HOST
@main
struct InlyYourSessionsTests {
    static func main() {
        exit(InlyYourSessionsChecks.run() == 0 ? 0 : 1)
    }
}
#endif
