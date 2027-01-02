import XCTest
@testable import StengtTunnelCore

final class MapSpreadTests: XCTestCase {
    private func tunnel(_ slug: String, lat: Double?, lon: Double?, length: Double? = nil) -> Tunnel {
        Tunnel(slug: slug, name: slug, lengthM: length, lat: lat, lon: lon)
    }

    /// 400 tunnels close together in the west, and 20 along the country to the north.
    private var norway: [Tunnel] {
        let west = (0..<400).map { tunnel("west-\($0)", lat: 60 + Double($0 / 20) * 0.05, lon: 5.5 + Double($0 % 20) * 0.05) }
        let north = (0..<20).map { tunnel("north-\($0)", lat: 62 + Double($0) * 0.4, lon: 10 + Double($0) * 0.8) }
        return west + north
    }

    func testShowsAllWhenThereIsRoom() {
        let list = [tunnel("a", lat: 60, lon: 10), tunnel("b", lat: 60, lon: 10), tunnel("none", lat: nil, lon: nil)]
        XCTAssertEqual(MapSpread.pick(list, max: 2).map(\.slug), ["a", "b"])
    }

    func testCoversTheWholeMap() {
        let picked = MapSpread.pick(norway, max: 80)
        XCTAssertLessThanOrEqual(picked.count, 80)
        XCTAssertEqual(picked.filter { $0.slug.hasPrefix("north") }.count, 20)
        XCTAssertGreaterThan(picked.filter { $0.slug.hasPrefix("west") }.count, 10)
        XCTAssertEqual(Set(picked.map(\.slug)).count, picked.count)
    }

    func testDoesNotDependOnTheOrder() {
        XCTAssertEqual(MapSpread.pick(norway, max: 80), MapSpread.pick(norway.reversed(), max: 80))
    }

    func testKeepsTheFirstOnes() {
        let wanted: Set = ["west-0", "west-1", "west-2"]
        let picked = MapSpread.pick(norway, max: 30) { wanted.contains($0.slug) }
        XCTAssertLessThanOrEqual(picked.count, 30)
        XCTAssertTrue(wanted.isSubset(of: picked.map(\.slug)))
        XCTAssertEqual(MapSpread.pick(norway, max: 30) { _ in true }.count, 30)
    }

    func testShowsTheLongestInASquare() {
        let list = [tunnel("short", lat: 60.0001, lon: 10.0001, length: 100), tunnel("long", lat: 60.0001, lon: 10.0001, length: 5000), tunnel("other", lat: 69, lon: 19)]
        XCTAssertEqual(Set(MapSpread.pick(list, max: 2).map(\.slug)), ["long", "other"])
    }
}
