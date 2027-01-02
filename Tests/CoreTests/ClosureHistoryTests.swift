import XCTest
@testable import StengtTunnelCore

final class ClosureHistoryTests: XCTestCase {
    private let header = "tunnel,navn,nvdb_id,vei,fylke,kommune,type,omfang,retning,arsak,start,slutt,minutter,kvalitet"
    private let since = ClosureHistory.day("2026-11-01")!
    private let now = CoreJSON.date(from: "2027-01-02T12:00:00+01:00")!

    private func sudden(_ minutes: Int?, _ start: String = "2026-12-10T07:10:00+01:00", cause: String? = "Ulykke") -> PastClosure {
        PastClosure(planned: false, scope: "whole", cause: cause, start: CoreJSON.date(from: start)!, minutes: minutes)
    }

    func testReadsTheWebsitesFile() throws {
        let csv = [
            header + ",ny_kolonne",
            "a,A,1,E6,Vestland,Bergen,unplanned,tube,\"i retning mot Bergen lufthavn, Flesland\",Ulykke,2026-12-01T10:00:00+01:00,2026-12-01T10:30:00+01:00,30,full,x",
            "b,B,2,E6,Vestland,Bergen,unplanned,whole,,Ulykke,2026-12-01T10:00:00+01:00,2026-12-01T10:30:00+01:00,30,full,x",
            "a,\"A \"\"gamle\"\"\",1,E6,Vestland,Bergen,planned,whole,,,2026-12-20T22:00:00+01:00,,,last-version,",
            "",
        ].joined(separator: "\r\n")
        let list = try XCTUnwrap(PastClosure.read(csv: Data(csv.utf8), slug: "a"))
        XCTAssertEqual(list.count, 2)
        XCTAssertEqual(list[0].planned, true)
        XCTAssertNil(list[0].minutes)
        XCTAssertNil(list[0].cause)
        XCTAssertEqual(list[1].minutes, 30)
        XCTAssertEqual(list[1].scope, "tube")
        XCTAssertEqual(list[1].cause, "Ulykke")
    }

    func testAnotherFileIsNotAnEmptyHistory() {
        XCTAssertNil(PastClosure.read(csv: Data("<!doctype html>\n<html>".utf8), slug: "a"))
        XCTAssertNil(PastClosure.read(csv: Data(), slug: "a"))
        XCTAssertEqual(PastClosure.read(csv: Data(header.utf8), slug: "a"), [])
    }

    func testDurations() throws {
        let history = ClosureHistory([10, 14, 15, 20, 45, 60, 179, 180].map { sudden($0) } + [sudden(nil)], since: since, now: now)
        let durations = try XCTUnwrap(history.durations)
        XCTAssertEqual(history.unplanned, 9)
        XCTAssertEqual(durations.count, 8)
        XCTAssertTrue(durations.saysUsual)
        XCTAssertEqual(durations.median, 33)
        XCTAssertEqual(durations.q1, 15)
        XCTAssertEqual(durations.q3, 90)
        XCTAssertEqual(durations.buckets, [2, 2, 1, 2, 1])
        XCTAssertEqual(durations.within60, 5)
        XCTAssertEqual(durations.max, 180)
    }

    func testTooFewSayNothing() {
        XCTAssertNil(ClosureHistory([sudden(5), sudden(6)], since: since, now: now).durations)
        XCTAssertEqual(ClosureHistory([sudden(5), sudden(6), sudden(7)], since: since, now: now).durations?.saysUsual, false)
        XCTAssertNil(ClosureHistory((0..<9).map { _ in sudden(5) }, since: since, now: now).peak)
    }

    func testSeriesStartsOnItsFirstDayInNorway() {
        let history = ClosureHistory([sudden(5, "2026-10-31T23:59:00+01:00"), sudden(5, "2026-11-01T00:00:00+01:00")], since: since, now: now)
        XCTAssertEqual(history.unplanned, 1)
    }

    func testWeeksStartOnMonday() {
        // Sunday 6 and Monday 7 December.
        let history = ClosureHistory([sudden(5, "2026-12-06T23:30:00+01:00"), sudden(5, "2026-12-07T00:30:00+01:00")], since: since, now: now)
        XCTAssertEqual(history.weeks.count, 10)
        XCTAssertEqual(history.weeks.first?.from, CoreJSON.date(from: "2026-10-26T00:00:00+01:00"))
        XCTAssertEqual(history.weeks.last?.from, CoreJSON.date(from: "2026-12-28T00:00:00+01:00"))
        XCTAssertEqual(history.weeks.map(\.count), [0, 0, 0, 0, 0, 1, 1, 0, 0, 0])
    }

    func testPeakOverMidnight() {
        let night = (0..<6).map { _ in sudden(5, "2026-12-10T23:10:00+01:00") } + (0..<6).map { _ in sudden(5, "2026-12-11T01:10:00+01:00") }
        XCTAssertEqual(ClosureHistory(night, since: since, now: now).peak, .init(from: 23, to: 2, count: 12))
    }

    func testCauses() {
        let history = ClosureHistory([sudden(5, cause: "Gjenstander i vegbanen"), sudden(5, cause: "Gjenstander i veibanen"),
                                      sudden(5, cause: "Vegarbeid, vegen er stengt."), sudden(5, cause: nil)], since: since, now: now)
        XCTAssertEqual(history.causes.first, .init(name: "Gjenstander i veibanen", count: 2))
        XCTAssertTrue(history.causes.contains(.init(name: "Veiarbeid", count: 1)))
        XCTAssertEqual(ClosureHistory.causeText("Statens vegvesen"), "Statens vegvesen")
    }

    func testExtrasSurviveMissingAndChangedFields() throws {
        let full = """
        {"slug":"helltunnelen","countySlug":"trondelag","tubes":1,"nearby":[{"slug":"stavsjofjelltunnelen","name":"Stavsjøfjelltunnelen","km":3.5}],
         "detours":[{"id":1,"name":"Reitan - Hommelvik","level":"Lokal","km":null,"min":5,"lightOnly":false,"oneWay":true,"note":null}],"detourMap":true}
        """
        let extras = try CoreJSON.decoder().decode(TunnelExtras.self, from: Data(full.utf8))
        XCTAssertEqual(extras.nearby, [NearbyTunnel(slug: "stavsjofjelltunnelen", km: 3.5)])
        XCTAssertEqual(extras.detours.first?.details, "Local detour · About +5 min · Applies to one direction")
        XCTAssertTrue(extras.hasDetourMap)

        let changed = try CoreJSON.decoder().decode(TunnelExtras.self, from: Data(#"{"tubes":"two","nearby":{"a":1}}"#.utf8))
        XCTAssertNil(changed.tubes)
        XCTAssertEqual(changed.nearby, [])
        XCTAssertFalse(changed.hasDetourMap)
    }
}
