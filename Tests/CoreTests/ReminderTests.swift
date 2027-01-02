import XCTest
@testable import StengtTunnelCore

final class ReminderTests: XCTestCase {
    let text = StatusText(locale: Locale(identifier: "en_GB"))

    func date(_ iso: String) -> Date {
        CoreJSON.date(from: iso)!
    }

    /// Monday 14 December 2026 at 14:00 in Norway.
    var now: Date { date("2026-12-14T14:00:00+01:00") }

    func window(scope: String = "whole", direction: String? = nil, start: String, end: String?) -> ClosureWindow {
        ClosureWindow(scope: scope, directionText: direction, comment: "Vegarbeid, vegen er stengt.", start: date(start), end: end.map(date))
    }

    func reminder(_ window: ClosureWindow, lead: ReminderLead = .hour) -> ClosureReminder {
        ClosureReminder(slug: "oslofjordtunnelen", name: "Oslofjordtunnelen", window: window, lead: lead)
    }

    func check(_ reminder: ClosureReminder, _ planned: [ClosureWindow]) -> ReminderRules.Outcome {
        ReminderRules.check(reminder, planned: planned, asOf: now)
    }

    var tonight: ClosureWindow { window(start: "2026-12-14T22:00:00+01:00", end: "2026-12-15T05:30:00+01:00") }
    var nextWeek: ClosureWindow { window(start: "2026-12-21T22:00:00+01:00", end: "2026-12-22T05:30:00+01:00") }

    // MARK: - Choices

    func testOnlyChoicesThatAreStillAhead() {
        XCTAssertEqual(ReminderRules.leads(start: nextWeek.start, now: now), [.hour, .threeHours, .day])
        XCTAssertEqual(ReminderRules.leads(start: tonight.start, now: now), [.hour, .threeHours])
        XCTAssertEqual(ReminderRules.leads(start: now.addingTimeInterval(3601), now: now), [.hour])
        XCTAssertEqual(ReminderRules.leads(start: now.addingTimeInterval(3600), now: now), [])
        XCTAssertEqual(ReminderRules.leads(start: now.addingTimeInterval(-60), now: now), [])
    }

    // MARK: - Texts

    func testTextsAreReadWhenTheReminderComes() {
        let hour = reminder(nextWeek)
        XCTAssertEqual(hour.fireDate, date("2026-12-21T21:00:00+01:00"))
        XCTAssertEqual(hour.title(now: hour.fireDate, text: text), "Oslofjordtunnelen closes tonight at 22:00")
        XCTAssertEqual(hour.body(now: hour.fireDate, text: text),
                       "Planned closure until overnight at 05:30. The plan can change. Check the status before you drive.")

        let day = reminder(nextWeek, lead: .day)
        XCTAssertEqual(day.title(now: day.fireDate, text: text), "Oslofjordtunnelen closes tomorrow at 22:00")
    }

    func testClosureJustAfterMidnight() {
        let r = reminder(window(start: "2026-12-16T00:30:00+01:00", end: "2026-12-16T05:00:00+01:00"))
        XCTAssertEqual(r.title(now: r.fireDate, text: text), "Oslofjordtunnelen closes overnight at 00:30")
    }

    func testOneTubeSaysWhichDirection() {
        let r = reminder(window(scope: "tube", direction: "i retning mot Drammen", start: "2026-12-21T22:00:00+01:00", end: nil))
        XCTAssertEqual(r.title(now: r.fireDate, text: text), "Oslofjordtunnelen: one tube closes tonight at 22:00")
        XCTAssertEqual(r.body(now: r.fireDate, text: text),
                       "I retning mot Drammen. Planned closure, end time not given. The plan can change. Check the status before you drive.")
    }

    // MARK: - When the plan changes

    func testSamePlanIsKept() {
        XCTAssertEqual(check(reminder(tonight), [tonight]), .keep)
        XCTAssertEqual(check(reminder(nextWeek), [tonight, nextWeek]), .keep)
    }

    func testMovedClosureTakesTheReminderWithIt() {
        let later = window(start: "2026-12-14T23:30:00+01:00", end: "2026-12-15T05:30:00+01:00")
        XCTAssertEqual(check(reminder(tonight, lead: .threeHours), [later]), .changed(reminder(later, lead: .threeHours)))
    }

    func testNewEndOrScopeChangesTheReminder() {
        let longer = window(start: "2026-12-14T22:00:00+01:00", end: "2026-12-15T06:00:00+01:00")
        XCTAssertEqual(check(reminder(tonight), [longer]), .changed(reminder(longer)))
        let tube = window(scope: "tube", direction: "i retning mot Drammen", start: "2026-12-14T22:00:00+01:00", end: "2026-12-15T05:30:00+01:00")
        XCTAssertEqual(check(reminder(tonight), [tube]), .changed(reminder(tube)))
        XCTAssertEqual(reminder(longer).id, reminder(tonight).id)
    }

    func testCalledOffClosureLosesTheReminder() {
        XCTAssertEqual(check(reminder(tonight), []), .cancelled)
        XCTAssertEqual(check(reminder(nextWeek), []), .cancelled)
    }

    func testTheNextNightIsAnotherClosure() {
        let tomorrow = window(start: "2026-12-15T22:00:00+01:00", end: "2026-12-16T05:30:00+01:00")
        XCTAssertEqual(check(reminder(tonight), [tomorrow]), .cancelled)
    }

    /// The API lists what starts within 36 hours, and only the first closure after that.
    func testAClosureThatIsNotListedYetIsKept() {
        let thursday = window(start: "2026-12-17T22:00:00+01:00", end: "2026-12-18T05:30:00+01:00")
        XCTAssertEqual(check(reminder(nextWeek), [thursday]), .keep)
        XCTAssertEqual(check(reminder(nextWeek), [tonight, thursday]), .keep)
        // Only tonight is listed: nothing stands in its way, so the one next week is off.
        XCTAssertEqual(check(reminder(nextWeek), [tonight]), .cancelled)
        // The first one after 36 hours is later than ours: ours would have been listed.
        let later = window(start: "2026-12-28T22:00:00+01:00", end: "2026-12-29T05:30:00+01:00")
        XCTAssertEqual(check(reminder(nextWeek), [later]), .cancelled)
    }

    func testAClosureThatHasStartedIsLeftAlone() {
        let started = window(start: "2026-12-14T13:00:00+01:00", end: "2026-12-14T19:00:00+01:00")
        XCTAssertEqual(check(reminder(started), []), .keep)
        XCTAssertEqual(check(reminder(tonight), [started]), .cancelled)
    }

    func testSurvivesBeingStored() throws {
        let r = reminder(nextWeek, lead: .day)
        XCTAssertEqual(try JSONDecoder().decode(ClosureReminder.self, from: JSONEncoder().encode(r)), r)
    }
}
