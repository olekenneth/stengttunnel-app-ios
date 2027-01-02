import XCTest
@testable import StengtTunnelCore

final class RouteMatchTests: XCTestCase {
    /// Metres north or east of a point on the route, as degrees.
    private let north = 1 / 111_195.0
    private var east: Double { north / cos(60 * Double.pi / 180) }

    private func tunnel(_ name: String, lat: Double?, lon: Double?, length: Double? = nil) -> Tunnel {
        Tunnel(slug: name, name: name, lengthM: length, lat: lat, lon: lon)
    }

    /// Straight east along 60° north, about 55.6 km, with a point every 0.001 degree.
    private var route: [GeoPoint] {
        (0...1000).map { GeoPoint(lat: 60, lon: 10 + Double($0) / 1000) }
    }

    func testFindsTunnelsInTheOrderTheyArePassed() {
        let list = [tunnel("B", lat: 60, lon: 10.75), tunnel("A", lat: 60, lon: 10.25), tunnel("Far", lat: 61, lon: 10.5), tunnel("No point", lat: nil, lon: nil)]
        let found = RouteMatch.tunnels(list, along: route)
        XCTAssertEqual(found.map(\.tunnel.name), ["A", "B"])
        XCTAssertEqual(found[0].along, 0.25 / east, accuracy: 20)
        XCTAssertEqual(found[1].along, 0.75 / east, accuracy: 20)

        let back = RouteMatch.tunnels(list, along: route.reversed())
        XCTAssertEqual(back.map(\.tunnel.name), ["B", "A"])
        XCTAssertEqual(back[0].along, 0.25 / east, accuracy: 20)
    }

    /// Distances and lengths measured on real routes: Oslo–Bergen, Bergen–Stavanger.
    func testToleranceFollowsTheLength() {
        func isFound(_ distance: Double, length: Double?) -> Bool {
            !RouteMatch.tunnels([tunnel("T", lat: 60 + distance * north, lon: 10.5, length: length)], along: route).isEmpty
        }
        XCTAssertTrue(isFound(370, length: 5800))   // Operatunnelen
        XCTAssertTrue(isFound(97, length: 2300))    // Bjørnegårdtunnelen
        XCTAssertTrue(isFound(87, length: 1217))    // Stussvikhovdatunnelen
        XCTAssertTrue(isFound(47, length: nil))
        XCTAssertFalse(isFound(83, length: 370))    // Vaterlandtunnelen
        XCTAssertFalse(isFound(207, length: 235))   // Strandveitunnelen
        XCTAssertFalse(isFound(96, length: 777))    // Byhaugtunnelen
        XCTAssertFalse(isFound(700, length: 24_500))
    }

    func testFindsATunnelBesideALongSegment() {
        // Inside a long tunnel the route can be one straight line with no points near the middle.
        let line = [GeoPoint(lat: 60, lon: 10), GeoPoint(lat: 60, lon: 10.2)]
        let found = RouteMatch.tunnels([tunnel("T", lat: 60, lon: 10.1)], along: line)
        XCTAssertEqual(found.first?.along ?? 0, 0.1 / east, accuracy: 20)
        // Past the end of the route.
        XCTAssertTrue(RouteMatch.tunnels([tunnel("T", lat: 60, lon: 10.2 + 200 * east)], along: line).isEmpty)
    }

    func testLeavesOutTunnelsForWalkingAndCycling() {
        for name in ["Vallaviktunnelen, GS-tunnel", "Tronvik GS", "Sørmarka sykkeltunnel", "Kletta gang- og sykkeltunnel", "Ågaflåget gangvegtunnel"] {
            XCTAssertFalse(RouteMatch.isForCars(tunnel(name, lat: nil, lon: nil)), name)
        }
        for name in ["Gangeskartunnelen", "Vallaviktunnelen", "Viltovergang Garli"] {
            XCTAssertTrue(RouteMatch.isForCars(tunnel(name, lat: nil, lon: nil)), name)
        }
    }

    func testNoRoute() {
        let list = [tunnel("A", lat: 60, lon: 10)]
        XCTAssertTrue(RouteMatch.tunnels(list, along: []).isEmpty)
        XCTAssertTrue(RouteMatch.tunnels(list, along: [GeoPoint(lat: 60, lon: 10)]).isEmpty)
        // The same point twice: no length, but no crash either.
        XCTAssertEqual(RouteMatch.tunnels(list, along: [GeoPoint(lat: 60, lon: 10), GeoPoint(lat: 60, lon: 10)]).first?.along, 0)
    }
}
