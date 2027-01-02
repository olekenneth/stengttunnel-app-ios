import XCTest
@testable import StengtTunnelCore

final class PulseTests: XCTestCase {
    func testReadsThePulse() throws {
        let json = #"{"now":1,"tunnels":{"a":{"here":5,"r":{"venter":3,"frustrert":12,"noe-nytt":9},"last":1},"b":{"here":4,"last":0},"c":{}}}"#
        let pulse = try CoreJSON.decoder().decode(Pulse.self, from: Data(json.utf8))
        XCTAssertEqual(pulse.tunnels["a"]?.counts.map(\.reaction), [.frustrert, .venter])
        XCTAssertEqual(pulse.tunnels["a"]?.queueing, 5)
        XCTAssertEqual(pulse.tunnels["b"]?.counts.count, 0)
        XCTAssertEqual(pulse.tunnels["c"]?.isEmpty, true)
    }
}
