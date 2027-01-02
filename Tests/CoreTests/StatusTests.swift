import XCTest
@testable import StengtTunnelCore

final class StatusTests: XCTestCase {
    let text = StatusText(locale: Locale(identifier: "en_GB"))

    func date(_ iso: String) -> Date {
        CoreJSON.date(from: iso)!
    }

    /// 14 December 2026 at 14:00 in Norway.
    var now: Date { date("2026-12-14T14:00:00+01:00") }

    func derive(_ input: TunnelNow?, ageMinutes: Double = 1, sourceDown: Bool = false) -> TunnelStatus {
        StatusRules.derive(input, asOf: now.addingTimeInterval(-ageMinutes * 60), sourceDown: sourceDown, now: now, text: text)
    }

    func event(kind: String = "unplanned", scope: String = "whole", direction: String? = nil, cause: String? = "Ulykke",
               start: String, expectedEnd: String? = nil, then: OpenEvent.Then? = nil) -> OpenEvent {
        OpenEvent(id: "1", kind: kind, scope: scope, directionText: direction, causeLabel: cause, comment: nil,
                  start: date(start), expectedEnd: expectedEnd.map(date), then: then)
    }

    func window(scope: String = "whole", start: String, end: String?, comment: String? = "Vegarbeid, vegen er stengt.") -> ClosureWindow {
        ClosureWindow(scope: scope, directionText: nil, comment: comment, start: date(start), end: end.map(date))
    }

    func testNothingGoingOnIsOpen() {
        let status = derive(nil)
        XCTAssertEqual(status.kind, .open)
        XCTAssertEqual(status.lamp, .green)
        XCTAssertEqual(status.title, "Open")
        XCTAssertEqual(status.detail, "No reported closures")
    }

    func testOldDataIsUnknownNeverOpen() {
        let status = derive(nil, ageMinutes: 16)
        XCTAssertEqual(status.kind, .unknown)
        XCTAssertEqual(status.lamp, .yellow)
    }

    func testOldDataIsUnknownEvenWithAClosure() {
        let input = TunnelNow(open: [event(start: "2026-12-14T13:00:00+01:00")])
        XCTAssertEqual(derive(input, ageMinutes: 30).kind, .unknown)
    }

    func testSourceDownShowsLastStatusAsDegraded() {
        let input = TunnelNow(open: [event(start: "2026-12-14T13:00:00+01:00")])
        let status = derive(input, ageMinutes: 120, sourceDown: true)
        XCTAssertEqual(status.kind, .closed)
        XCTAssertTrue(status.degraded)
        XCTAssertEqual(derive(input, ageMinutes: 25 * 60, sourceDown: true).kind, .unknown)
    }

    func testUnplannedClosureOfTheWholeTunnel() {
        let status = derive(TunnelNow(open: [event(start: "2026-12-14T13:05:00+01:00")]))
        XCTAssertEqual(status.kind, .closed)
        XCTAssertEqual(status.lamp, .red)
        XCTAssertEqual(status.title, "Closed")
        XCTAssertEqual(status.detail, "Since 13:05 · Ulykke · end time not given")
        XCTAssertFalse(status.planned)
        XCTAssertFalse(status.long)
        XCTAssertNil(status.endsAt)
    }

    func testOneTubeIsPartlyClosed() {
        let status = derive(TunnelNow(open: [event(scope: "tube", direction: "i retning mot Drammen", start: "2026-12-14T13:05:00+01:00")]))
        XCTAssertEqual(status.kind, .partial)
        XCTAssertEqual(status.lamp, .red)
        XCTAssertEqual(status.title, "Partly closed")
        XCTAssertEqual(status.detail, "One tube closed, i retning mot Drammen · since 13:05 · Ulykke · end time not given")
    }

    func testWholeWinsOverTube() {
        let status = derive(TunnelNow(open: [
            event(scope: "tube", start: "2026-12-14T12:00:00+01:00"),
            event(scope: "whole", start: "2026-12-14T13:00:00+01:00"),
        ]))
        XCTAssertEqual(status.kind, .closed)
        XCTAssertEqual(status.startedAt, date("2026-12-14T13:00:00+01:00"))
    }

    func testPlannedEventTakesTheEndOfItsWindow() {
        let input = TunnelNow(
            open: [event(kind: "planned", cause: "Vegarbeid", start: "2026-12-14T09:00:00+01:00")],
            planned: [window(start: "2026-12-14T09:00:00+01:00", end: "2026-12-14T19:00:00+01:00")])
        let status = derive(input)
        XCTAssertEqual(status.kind, .closed)
        XCTAssertTrue(status.planned)
        XCTAssertEqual(status.endsAt, date("2026-12-14T19:00:00+01:00"))
        XCTAssertEqual(status.detail, "Since 09:00 · Vegarbeid · until about 19:00")
    }

    func testTheEarlierOfExpectedEndAndWindowEndWins() {
        let input = TunnelNow(
            open: [event(kind: "planned", start: "2026-12-14T09:00:00+01:00", expectedEnd: "2026-12-14T17:00:00+01:00")],
            planned: [window(start: "2026-12-14T09:00:00+01:00", end: "2026-12-14T19:00:00+01:00")])
        XCTAssertEqual(derive(input).endsAt, date("2026-12-14T17:00:00+01:00"))
    }

    func testClosureInStages() {
        let then = OpenEvent.Then(scope: "tube", directionText: nil, until: date("2026-12-15T06:00:00+01:00"))
        let input = TunnelNow(open: [event(kind: "planned", cause: nil, start: "2026-12-14T09:00:00+01:00", expectedEnd: "2026-12-14T21:00:00+01:00", then: then)])
        XCTAssertEqual(derive(input).detail, "Since 09:00 · until about 21:00 · then one tube closed until tomorrow at 06:00")
    }

    func testPlannedWindowThatHasStartedCountsWithoutAnEvent() {
        let input = TunnelNow(planned: [window(start: "2026-12-14T13:59:00+01:00", end: "2026-12-14T15:00:00+01:00")])
        let status = derive(input)
        XCTAssertEqual(status.kind, .closed)
        XCTAssertEqual(status.detail, "Since 13:59 · Vegarbeid · until about 15:00")
    }

    func testFinishedWindowIsOpen() {
        let input = TunnelNow(planned: [window(start: "2026-12-14T09:00:00+01:00", end: "2026-12-14T13:00:00+01:00")])
        XCTAssertEqual(derive(input).kind, .open)
    }

    func testLongClosure() {
        XCTAssertTrue(derive(TunnelNow(open: [event(start: "2026-09-01T00:00:00+02:00")])).long)
        XCTAssertTrue(derive(TunnelNow(open: [event(cause: "Vinterstengt", start: "2026-12-14T10:00:00+01:00")])).long)
        XCTAssertEqual(derive(TunnelNow(open: [event(start: "2026-09-01T00:00:00+02:00")])).detail, "Since date 1 September · Ulykke · end time not given")
    }

    func testClosingWithinTheHourIsYellow() {
        let input = TunnelNow(planned: [window(start: "2026-12-14T14:30:00+01:00", end: "2026-12-14T16:00:00+01:00")])
        let status = derive(input)
        XCTAssertEqual(status.kind, .soon)
        XCTAssertEqual(status.lamp, .yellow)
        XCTAssertEqual(status.title, "Closing soon")
        XCTAssertEqual(status.detail, "Closes today at 14:30–16:00 (planned)")
    }

    func testClosingTonightIsOpenButSaid() {
        let input = TunnelNow(planned: [window(scope: "tube", start: "2026-12-14T22:00:00+01:00", end: "2026-12-15T06:00:00+01:00")])
        let status = derive(input)
        XCTAssertEqual(status.kind, .open)
        XCTAssertEqual(status.detail, "One tube closes tonight at 22:00–06:00 (planned)")
        XCTAssertEqual(status.nextPlanned, date("2026-12-14T22:00:00+01:00"))
    }

    func testLaterClosureIsOpenWithTheDate() {
        let input = TunnelNow(planned: [window(start: "2026-12-17T22:00:00+01:00", end: "2026-12-18T06:00:00+01:00")])
        let status = derive(input)
        XCTAssertEqual(status.kind, .open)
        XCTAssertEqual(status.detail, "Next planned closure Thursday 17 December at 22:00")
    }

    func testReportsAboveTheThresholdGiveProbablyClosed() {
        let input = TunnelNow(reports: UserReports(count: 3, lastAt: now, state: "above"))
        let status = derive(input)
        XCTAssertEqual(status.kind, .crowd)
        XCTAssertEqual(status.lamp, .yellow)
        XCTAssertEqual(status.detail, "Reported by 3 road users · not confirmed by Statens vegvesen")
    }

    func testReportsBelowTheThresholdOnlyAddANote() {
        let input = TunnelNow(reports: UserReports(count: 1, lastAt: now, state: "below"))
        let status = derive(input)
        XCTAssertEqual(status.kind, .open)
        XCTAssertEqual(status.reportCount, 1)
    }

    func testOfficialClosureWinsOverReports() {
        let input = TunnelNow(open: [event(start: "2026-12-14T13:05:00+01:00")], reports: UserReports(count: 5, lastAt: now, state: "above"))
        XCTAssertEqual(derive(input).kind, .closed)
    }

    func testShortClosuresAreYellow() {
        let input = TunnelNow(intermittent: [window(start: "2026-10-05T00:00:00+02:00", end: "2027-06-30T23:59:00+02:00")])
        let status = derive(input)
        XCTAssertEqual(status.kind, .soon)
        XCTAssertEqual(status.title, "Short closures")
        XCTAssertNotEqual(derive(TunnelNow(intermittent: [window(start: "2026-12-14T16:00:00+01:00", end: nil)])).kind, .soon)
    }

    func testLegacyStatus() {
        XCTAssertEqual(TunnelStatus.legacy("green").lamp, .green)
        XCTAssertEqual(TunnelStatus.legacy("red").lamp, .red)
        XCTAssertEqual(TunnelStatus.legacy("yellow").lamp, .yellow)
        XCTAssertEqual(TunnelStatus.legacy(nil).kind, .unknown)
    }

    func testWording() {
        XCTAssertEqual(StatusRules.wording("Vegarbeid, vegen er stengt."), "Vegarbeid")
        XCTAssertEqual(StatusRules.wording("Vegarbeid, vegen er stengt. Omkjøring er skiltet."), "Vegarbeid, vegen er stengt. Omkjøring er skiltet")
        XCTAssertEqual(StatusRules.wording("Ulykke"), "Ulykke")
    }

    func testUpcomingLeavesOutFinishedWindows() {
        let input = TunnelNow(planned: [
            window(start: "2026-12-16T22:00:00+01:00", end: "2026-12-17T06:00:00+01:00"),
            window(start: "2026-12-13T22:00:00+01:00", end: "2026-12-14T06:00:00+01:00"),
            window(start: "2026-12-15T22:00:00+01:00", end: nil),
        ])
        XCTAssertEqual(StatusRules.upcoming(input, now: now).map(\.start), [date("2026-12-15T22:00:00+01:00"), date("2026-12-16T22:00:00+01:00")])
    }

    func testShareLine() {
        let closed = derive(TunnelNow(open: [event(start: "2026-12-14T13:05:00+01:00")]))
        XCTAssertEqual(StatusRules.shareLine(name: "Oslofjordtunnelen", status: closed, text: text), "Oslofjordtunnelen is closed (13:59)")
        XCTAssertEqual(StatusRules.shareLine(name: "Oslofjordtunnelen", status: .loading, text: text), "Is Oslofjordtunnelen closed?")
    }

    func testTimesAreNorwegianWhereverThePhoneIs() {
        XCTAssertEqual(text.clock(date("2026-07-01T10:00:00Z")), "12:00")
        XCTAssertEqual(text.clock(date("2026-12-01T10:00:00Z")), "11:00")
        XCTAssertEqual(text.sinceText(date("2026-12-13T22:10:00+01:00"), now: now), "since yesterday 22:10")
        XCTAssertEqual(text.sinceText(date("2026-12-14T03:10:00+01:00"), now: now), "since last night 03:10")
        XCTAssertEqual(text.relativeWhen(date("2026-12-15T01:00:00+01:00"), now: now), "overnight at 01:00")
        XCTAssertEqual(text.windowText(start: date("2026-09-01T00:00:00+02:00"), end: date("2027-01-31T23:59:00+01:00"), now: now), "1 September – 31 January 2027")
    }

    func testNorwegianDates() {
        let nb = StatusText(locale: Locale(identifier: "nb"))
        XCTAssertEqual(nb.dateText(date("2026-11-03T12:00:00+01:00"), now: now), "3. november")
        XCTAssertEqual(nb.weekday(date("2026-12-17T12:00:00+01:00")), "torsdag")
    }
}
