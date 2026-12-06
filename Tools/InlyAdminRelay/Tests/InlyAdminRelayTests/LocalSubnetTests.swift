// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).

import Darwin
import Foundation
import Network
import XCTest
@testable import InlyAdminRelay

final class LocalSubnetTests: XCTestCase {
    private func v4(_ ip: String) -> NWEndpoint {
        .hostPort(host: .ipv4(IPv4Address(ip)!), port: 1)
    }

    private func v6(_ ip: String) -> NWEndpoint {
        .hostPort(host: .ipv6(IPv6Address(ip)!), port: 1)
    }

    private let en0v4 = RelayServer.LocalSubnet(
        name: "en0",
        family: AF_INET,
        address: Data([100, 103, 210, 193]),
        netmask: Data([255, 255, 0, 0])
    )

    private let en0v6 = RelayServer.LocalSubnet(
        name: "en0",
        family: AF_INET6,
        address: Data([0xfe, 0x80, 0, 0, 0, 0, 0, 0, 0x08, 0xc4, 0x61, 0xa2, 0xc3, 0xa9, 0xe6, 0x51]),
        netmask: Data([0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0, 0, 0, 0, 0, 0, 0, 0])
    )

    func testSameSubnet100x16Accepted() {
        let v = RelayServer.peerVerdict(for: v4("100.103.50.10"), interfaces: [en0v4])
        XCTAssertTrue(v.allowed)
        XCTAssertTrue(v.reason.contains("en0"), v.reason)
        XCTAssertTrue(v.reason.contains("100.103.210.193/16"), v.reason)
        XCTAssertTrue(RelayServer.isAllowedEndpoint(v4("100.103.210.50"), interfaces: [en0v4]))
    }

    func testDifferent100xSubnetRejected() {
        let v = RelayServer.peerVerdict(for: v4("100.200.1.1"), interfaces: [en0v4])
        XCTAssertFalse(v.allowed, v.reason)
        XCTAssertFalse(RelayServer.isAllowedEndpoint(v4("100.64.0.1"), interfaces: [en0v4]))
    }

    func testPublicIPRejected() {
        let v = RelayServer.peerVerdict(for: v4("8.8.8.8"), interfaces: [en0v4])
        XCTAssertFalse(v.allowed, v.reason)
        XCTAssertFalse(RelayServer.isAllowedEndpoint(v4("1.1.1.1"), interfaces: [en0v4]))
    }

    func testLinkLocalV6SameInterfaceAccepted() {
        let v = RelayServer.peerVerdict(for: v6("fe80::1"), interfaces: [en0v6])
        XCTAssertTrue(v.allowed, v.reason)
        XCTAssertTrue(v.reason.contains("en0"), v.reason)
        let zoned = RelayServer.peerVerdict(for: v6("fe80::abcd%en0"), interfaces: [en0v6])
        XCTAssertTrue(zoned.allowed, zoned.reason)
        XCTAssertTrue(zoned.reason.contains("en0"), zoned.reason)
    }

    func testRFC1918AndLoopbackStillAcceptedWithoutMatchingInterface() {
        XCTAssertTrue(RelayServer.isAllowedEndpoint(v4("127.0.0.1"), interfaces: [en0v4]))
        XCTAssertTrue(RelayServer.isAllowedEndpoint(v4("192.168.1.20"), interfaces: [en0v4]))
        XCTAssertTrue(RelayServer.isAllowedEndpoint(v4("10.0.0.4"), interfaces: [en0v4]))
        XCTAssertTrue(RelayServer.isAllowedEndpoint(v4("172.16.0.2"), interfaces: [en0v4]))
        XCTAssertTrue(RelayServer.isAllowedEndpoint(v4("169.254.1.1"), interfaces: [en0v4]))
        XCTAssertTrue(RelayServer.isAllowedEndpoint(v6("::1"), interfaces: [en0v4]))
    }
}
