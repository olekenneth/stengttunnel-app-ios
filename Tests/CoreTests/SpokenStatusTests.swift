import XCTest
@testable import StengtTunnelCore

final class SpokenStatusTests: XCTestCase {
    /// 14 December 2026 at 14:00 in Norway.
    let now = CoreJSON.date(from: "2026-12-14T14:00:00+01:00")!

    func item(_ name: String, _ kind: StatusKind, title: String = "", detail: String? = nil, reports: Int = 0, next: TimeInterval? = nil) -> SpokenStatus.Item {
        SpokenStatus.Item(name: name, status: TunnelStatus(kind: kind, title: title, detail: detail, reportCount: reports,
                                                           nextPlanned: next.map(now.addingTimeInterval)))
    }

    func testOneClosedTunnel() {
        let closed = item("Oslofjordtunnelen", .closed, detail: "Since 14:05 · Ulykke · end time not given")
        XCTAssertEqual(SpokenStatus.sentence(closed), "Oslofjordtunnelen is closed. Since 14:05, Ulykke, end time not given.")
    }

    func testTheStatusIsDerivedAndSpoken() {
        let text = StatusText(locale: Locale(identifier: "en_GB"))
        let planned = ClosureWindow(scope: "whole", start: now.addingTimeInterval(30 * 60), end: now.addingTimeInterval(120 * 60))
        let status = StatusRules.derive(TunnelNow(planned: [planned]), asOf: now, now: now, text: text)
        XCTAssertEqual(SpokenStatus.sentence(.init(name: "A", status: status)), "A is closing soon. Closes today at 14:30 to 16:00 (planned).")
        let old = StatusRules.derive(nil, asOf: now.addingTimeInterval(-3600), now: now, text: text)
        XCTAssertEqual(SpokenStatus.headline(.init(name: "A", status: old)), "The status of A is unknown right now.")
    }

    func testShortClosuresAreNotCalledClosingSoon() {
        XCTAssertEqual(SpokenStatus.headline(item("A", .soon, title: "Short closures")), "A: Short closures.")
    }

    func testReportsAreSaidOnAnOpenTunnel() {
        let text = SpokenStatus.sentence(item("A", .open, detail: "No reported closures", reports: 2))
        XCTAssertTrue(text.hasSuffix("2 road users report that the tunnel is closed. Not confirmed by Statens vegvesen."), text)
    }

    func testAllOpen() {
        let open = item("A", .open)
        XCTAssertEqual(SpokenStatus.summary([open, open], now: now), "Both of your tunnels are open.")
        XCTAssertEqual(SpokenStatus.summary([open, open, open], now: now), "All your 3 tunnels are open.")
    }

    func testTheOnesThatAreNotOpenAreNamed() {
        let list = [item("A", .open), item("B", .closed, detail: "Since 14:05"), item("C", .open, next: 48 * 3600), item("D", .unknown)]
        XCTAssertEqual(SpokenStatus.summary(list, now: now), "B is closed. The status of D is unknown right now. The other 2 are open.")
        XCTAssertEqual(SpokenStatus.summary(Array(list.prefix(2)), now: now), "B is closed. A is open.")
    }

    func testAClosureWithinADayIsSaid() {
        let soon = item("B", .open, detail: "Closes tonight at 22:00–06:00 (planned)", next: 8 * 3600)
        XCTAssertEqual(SpokenStatus.summary([item("A", .open), soon], now: now), "B is open. Closes tonight at 22:00 to 06:00 (planned). A is open.")
    }

    func testUnknownIsNeverOpen() {
        let text = SpokenStatus.summary([item("A", .unknown), item("B", .unknown)], now: now)
        XCTAssertEqual(text, "The status of your tunnels is unknown right now. Try again in a moment.")
    }

    func testNoneSavedAndLockedOnes() {
        XCTAssertEqual(SpokenStatus.summary([], now: now), "You have no saved tunnels. Save a tunnel in the app first.")
        XCTAssertEqual(SpokenStatus.summary([item("A", .open)], locked: 2, now: now),
                       "A is open. The status of your other tunnels is shown with Stengt tunnel+.")
    }

    func testTunnelsBySpokenName() {
        let tunnels = ["Vikatunnelen", "Lærdalstunnelen", "Vikatunnelen", "Ny Vikatunnelen", "Oslofjordtunnelen", "Å"].enumerated()
            .map { Tunnel(slug: "t\($0.offset)", name: $0.element) }
        func slugs(_ query: String) -> [String] {
            TunnelSearch.named(tunnels, query: query).map(\.slug)
        }
        XCTAssertEqual(slugs("vika tunnelen"), ["t0", "t2"])
        XCTAssertEqual(slugs("Oslofjord"), ["t4"])
        XCTAssertEqual(slugs("Oslofjord tunnel"), ["t4"])
        XCTAssertEqual(slugs("Lærdal tunnelen"), ["t1"])
        XCTAssertEqual(slugs("Ryfylke"), [])
        XCTAssertEqual(slugs("tunnelen").count, 5)
        XCTAssertEqual(slugs(" "), [])
    }
}
