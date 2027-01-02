import XCTest
@testable import StengtTunnelCore

final class LiveTests: XCTestCase {
    func testThePingIsExactlyWhatTheServiceAnswersByItself() {
        XCTAssertEqual(LiveProtocol.ping, "{\"t\":\"ping\"}")
    }

    func testReactionMessages() {
        XCTAssertEqual(LiveProtocol.react(.frustrert), "{\"t\":\"react\",\"r\":\"frustrert\"}")
        XCTAssertEqual(LiveProtocol.react(.apent), "{\"t\":\"react\",\"r\":\"apent\"}")
        XCTAssertEqual(Reaction.allCases.map(\.rawValue), ["frustrert", "venter", "lettet", "apent"])
    }

    func testReadsAState() {
        let text = #"{"t":"state","now":1798200000000,"watching":4,"here":[[1798203600000,1]],"marks":[1798203600000],"recent":[[1798199990000,"frustrert"],[1798199000000,"lettet"],[1798198000000,"noe-nytt"]]}"#
        guard case .state(let state)? = LiveProtocol.parse(text) else { return XCTFail("not a state") }
        XCTAssertEqual(state.now, 1_798_200_000_000)
        XCTAssertEqual(state.watching, 4)
        // A reaction this version does not know is left out, not an error.
        XCTAssertEqual(state.recent.map(\.reaction), [.frustrert, .lettet])
        XCTAssertEqual(state.marks, [1_798_203_600_000])
        XCTAssertEqual(state.near, [1_798_203_600_000])
    }

    func testReadsAnEmptyState() {
        guard case .state(let state)? = LiveProtocol.parse(#"{"t":"state","now":1,"watching":1,"here":[],"marks":[],"recent":[]}"#) else { return XCTFail("not a state") }
        XCTAssertEqual(state.recent, [])
        let summary = LiveSummary(state: state, serverNow: 1)
        XCTAssertEqual(summary.others, 0)
        XCTAssertFalse(summary.showsWatching)
    }

    func testReadsTheOtherMessages() {
        XCTAssertEqual(LiveProtocol.parse(#"{"t":"react","r":"lettet","n":2}"#), .react(.lettet, count: 2))
        XCTAssertEqual(LiveProtocol.parse(#"{"t":"limit","retryIn":58000}"#), .limit(retryIn: 58))
        XCTAssertEqual(LiveProtocol.parse(#"{"t":"pong"}"#), .pong)
    }

    func testIgnoresWhatItDoesNotUnderstand() {
        XCTAssertNil(LiveProtocol.parse(#"{"t":"react","r":"sint","n":1}"#))
        XCTAssertNil(LiveProtocol.parse(#"{"t":"something-new"}"#))
        XCTAssertNil(LiveProtocol.parse("not json"))
        XCTAssertNil(LiveProtocol.parse("[1,2]"))
        XCTAssertNil(LiveProtocol.parse(#"{"t":"state"}"#))
    }

    func testCountsOnlyTheLastHalfHour() {
        let now = 1_798_200_000_000.0
        let minute = 60_000.0
        let state = LiveState(now: now, watching: 12, recent: [
            .init(at: now - 1 * minute, reaction: .frustrert),
            .init(at: now - 10 * minute, reaction: .frustrert),
            .init(at: now - 29 * minute, reaction: .venter),
            .init(at: now - 31 * minute, reaction: .venter),
        ])
        let summary = LiveSummary(state: state, serverNow: now)
        XCTAssertEqual(summary.total, 3)
        XCTAssertEqual(summary.count(.frustrert), 2)
        XCTAssertEqual(summary.count(.venter), 1)
        XCTAssertNil(summary.count(.lettet))
        XCTAssertEqual(summary.others, 11)
        XCTAssertTrue(summary.showsWatching)
        // Two minutes later the oldest one no longer counts, and under three nothing is shown.
        let later = LiveSummary(state: state, serverNow: now + 2 * minute)
        XCTAssertEqual(later.total, 2)
        XCTAssertNil(later.count(.frustrert))
    }

    func testFewPeopleAreNotShown() {
        let state = LiveState(now: 0, watching: 3, recent: [])
        XCTAssertEqual(LiveSummary(state: state, serverNow: 0).others, 2)
        XCTAssertFalse(LiveSummary(state: state, serverNow: 0).showsWatching)
        XCTAssertTrue(LiveSummary(state: LiveState(now: 0, watching: 4, recent: []), serverNow: 0).showsWatching)
    }

    func testOwnEchoIsSkippedOnce() {
        var filter = EchoFilter()
        XCTAssertEqual(filter.others(.lettet, count: 2), 2)
        filter.sent(.lettet)
        XCTAssertEqual(filter.others(.frustrert, count: 1), 1)
        XCTAssertEqual(filter.others(.lettet, count: 3), 2)
        XCTAssertEqual(filter.others(.lettet, count: 1), 1)
        filter.sent(.apent)
        filter.clear()
        XCTAssertEqual(filter.others(.apent, count: 1), 1)
    }

    func testBackoff() {
        XCTAssertEqual((1...5).map { LiveProtocol.backoff(attempt: $0) }, [1, 2, 4, 8, 16])
    }
}
