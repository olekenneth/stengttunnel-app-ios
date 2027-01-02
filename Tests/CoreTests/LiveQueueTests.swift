import XCTest
@testable import StengtTunnelCore

final class LiveQueueTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_798_200_000)
    private func after(_ minutes: Double) -> Date { now.addingTimeInterval(minutes * 60) }

    func testMessages() {
        let marker = QueueMarker(pressed: now, near: true, closed: false)
        XCTAssertEqual(LiveProtocol.here(marker, now: now), #"{"t":"here","on":true,"near":true,"left":3600000,"since":0}"#)
        XCTAssertEqual(LiveProtocol.here(marker, now: after(20)), #"{"t":"here","on":true,"near":true,"left":2400000,"since":1200000}"#)
        XCTAssertEqual(LiveProtocol.notHere(), #"{"t":"here","on":false,"near":false}"#)
        XCTAssertEqual(LiveProtocol.notHere(.drive), #"{"t":"here","on":false,"near":false,"why":"drive"}"#)
    }

    func testOnlyMarksAreAQueue() {
        let text = #"{"t":"state","now":1000,"watching":9,"here":[[9000,1],[9000,1],[9000,1],[9000,0],[500,1]],"marks":[9000,9000,9000,500],"recent":[]}"#
        guard case .state(let state)? = LiveProtocol.parse(text) else { return XCTFail("not a state") }
        let summary = LiveSummary(state: state, serverNow: 1000)
        XCTAssertEqual(summary.queueing, 3)
        XCTAssertEqual(summary.near, 3)
        XCTAssertTrue(summary.showsNear)
        XCTAssertFalse(LiveSummary(state: state, serverNow: 10_000).showsQueueing)
    }

    func testRenewedWhileClosedButNotForever() {
        let marker = QueueMarker(pressed: now, near: false, closed: true)
        XCTAssertEqual(marker.check(.closed, lastSeenClosed: after(10), now: after(10)), .unchanged)
        guard case .changed(let renewed, send: true) = marker.check(.closed, lastSeenClosed: after(40), now: after(40)) else { return XCTFail("not renewed") }
        XCTAssertEqual(renewed.until, after(100))
        XCTAssertEqual(renewed.since, now)
        var old = marker
        old.until = after(360)
        XCTAssertEqual(old.check(.closed, lastSeenClosed: after(350), now: after(350)), .unchanged)
    }

    func testEndsWhenTheTunnelOpens() {
        let open = QueueMarker(pressed: now, near: false, closed: false)
        // Pressed while the tunnel was open on paper: stays.
        XCTAssertEqual(open.check(.open, lastSeenClosed: nil, now: after(1)), .unchanged)
        guard case .changed(let closed, send: false) = open.check(.closed, lastSeenClosed: after(2), now: after(2)) else { return XCTFail("not noted") }
        XCTAssertEqual(closed.check(.unclear, lastSeenClosed: after(2), now: after(3)), .unchanged)
        XCTAssertEqual(closed.check(.open, lastSeenClosed: after(2), now: after(4)), .ended(.open))
        XCTAssertEqual(closed.check(.open, lastSeenClosed: after(2), now: after(30)), .ended(.late))
    }

    func testDriving() {
        func fix(_ seconds: Double, lat: Double = 59.6, accuracy: Double = 10, speed: Double? = nil) -> DriveWatch.Fix {
            .init(lat: lat, lon: 10.6, at: now.addingTimeInterval(seconds), accuracy: accuracy, speed: speed)
        }
        var still = DriveWatch()
        XCTAssertFalse((0..<20).contains { still.drives(fix(Double($0) * 5, speed: 1)) })
        var fast = DriveWatch()
        XCTAssertFalse(fast.drives(fix(0, speed: 15)))
        XCTAssertTrue(fast.drives(fix(5, speed: 15)))
        // One jump is not driving, and a poor position says nothing.
        var jump = DriveWatch()
        XCTAssertFalse(jump.drives(fix(0)))
        XCTAssertFalse(jump.drives(fix(5, lat: 59.605)))
        XCTAssertFalse(jump.drives(fix(10, lat: 59.605)))
        XCTAssertFalse(jump.drives(fix(15, accuracy: 900, speed: 30)))
        // Without a speed: far from where it stood.
        var far = DriveWatch()
        XCTAssertFalse(far.drives(fix(0)))
        XCTAssertFalse(far.drives(fix(900, lat: 59.62)))
        XCTAssertTrue(far.drives(fix(1000, lat: 59.62)))
    }

    func testCars() {
        XCTAssertEqual([0, 2, 3, 4, 8, 16, 21, 500].map(QueuePicture.cars), [0, 0, 3, 4, 7, 9, 10, 10])
    }

    func testArrival() {
        XCTAssertEqual(LiveProtocol.arrival([.venter: 2]), [])
        let order = LiveProtocol.arrival([.frustrert: 90, .venter: 9, .apent: 1])
        XCTAssertEqual(order.first, .frustrert)
        XCTAssertLessThanOrEqual(order.count, 12)
        XCTAssertTrue(order.contains(.apent))
    }

    /// Changes the picture at random and looks at every frame: no car jumps, and none comes too close.
    func testCarsNeverTouch() {
        for seed in 1...UInt64(ProcessInfo.processInfo.environment["SEEDS"] ?? "4")! {
            var random = Seeded(state: seed)
            let width = [320.0, 358, 600][Int(seed % 3)]
            var log: [String] = []
            var road = QueueRoad()
            road.set(width: width, count: 7, flows: true, own: false)
            for frame in 0..<30_000 {
                if frame % 97 == 0, Int.random(in: 0..<3, using: &random) == 0 {
                    let own = Int.random(in: 0..<3, using: &random) == 0
                    let count = Int.random(in: 0...10, using: &random), flows = !own && Bool.random(using: &random)
                    road.set(width: width, count: count, flows: flows, own: own)
                    log.append("\(frame): \(count) \(flows ? "flows" : "queue") \(own ? "own" : "")")
                }
                road.step(1.0 / 30)
                let seen = (road.cars + (road.ownCar.map { [$0] } ?? [])).sorted { $0.x > $1.x }
                for (a, b) in zip(seen, seen.dropFirst()) {
                    guard a.x - b.x < road.spacing - 3.5 else { continue }
                    XCTFail("seed \(seed) frame \(frame) after \(log.suffix(4)): \(a) \(b)")
                    return
                }
                XCTAssertLessThanOrEqual(road.cars.count, 24)
            }
        }
    }

    /// The same numbers every time, so a failure can be found again.
    private struct Seeded: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }

    func testAQueueFillsUp() {
        var road = QueueRoad()
        road.set(width: 358, count: 0, flows: true, own: false)
        road.set(width: 358, count: 5, flows: false, own: true)
        for _ in 0..<900 { road.step(1.0 / 30) }
        XCTAssertEqual(road.cars.count, 4)
        XCTAssertNotNil(road.ownCar)
        road.set(width: 358, count: 0, flows: true, own: false)
        for _ in 0..<900 { road.step(1.0 / 30) }
        XCTAssertTrue(road.isEmpty)
    }
}
