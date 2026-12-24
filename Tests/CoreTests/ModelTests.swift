import XCTest
@testable import StengtTunnelCore

final class ModelTests: XCTestCase {
    func testDecodesNow() throws {
        let json = """
        {"asOf":"2026-12-24T11:02:10.653Z","servedAt":"2026-12-24T11:02:36.740Z","ageSeconds":26,
         "source":{"state":"ok","lastAttemptAt":"2026-12-24T11:02:10.741Z","downSince":null},
         "tunnels":{
          "bambletunnelen":{"open":[{"id":"129712","kind":"planned","scope":"tube","directionText":"i retning mot Larvik",
            "causeLabel":"Vegarbeid","comment":"Vegarbeid, vegen er stengt.","start":"2026-09-01T00:00:00+02:00","end":null,
            "minutes":null,"fidelity":"last-version","gap":null,"expectedEnd":"2027-01-31T23:59:00+01:00",
            "then":{"scope":"whole","directionText":null,"until":null}}],
           "planned":[{"scope":"tube","directionText":"i retning mot Larvik","comment":"Vegarbeid","start":"2026-09-01T00:00:00+02:00","end":"2027-01-31T23:59:00+01:00","type":"closure"}],
           "intermittent":[],
           "reports":{"count":2,"lastAt":"2026-12-24T10:58:00Z","state":"below"}},
          "sparse":{"open":[],"planned":[]},
          "future":{"open":[],"planned":[],"intermittent":[],"somethingNew":{"a":1}}
         }}
        """
        let now = try CoreJSON.decoder().decode(NowResponse.self, from: Data(json.utf8))
        XCTAssertEqual(now.ageSeconds, 26)
        XCTAssertEqual(now.source?.isDown, false)
        let bamble = try XCTUnwrap(now.tunnels["bambletunnelen"])
        XCTAssertEqual(bamble.open.first?.scope, "tube")
        XCTAssertEqual(bamble.open.first?.isPlanned, true)
        XCTAssertEqual(bamble.open.first?.expectedEnd, CoreJSON.date(from: "2027-01-31T23:59:00+01:00"))
        XCTAssertEqual(bamble.planned.count, 1)
        XCTAssertEqual(bamble.reports?.count, 2)
        XCTAssertEqual(now.tunnels["sparse"]?.intermittent, [])
        XCTAssertNotNil(now.tunnels["future"])
    }

    func testDecodesRegister() throws {
        let json = """
        {"count":2,"tunnels":[
         {"slug":"oslofjordtunnelen","name":"Oslofjordtunnelen","nvdbId":83646549,"road":"E134","county":"Akershus","countySlug":"akershus",
          "municipality":"Frogn","lengthM":7300,"tubes":1,"openedYear":2000,"lat":59.66902,"lon":10.62224,"source":"archive","mainTubes":[{"id":1,"lengthM":7273.0}]},
         {"slug":"ny","name":"Ny tunnel","nvdbId":9000000001,"road":null,"county":null,"countySlug":null,"municipality":null,"lengthM":null,
          "tubes":null,"openedYear":null,"lat":null,"lon":null,"source":"discovered","mainTubes":[]}
        ]}
        """
        let list = try CoreJSON.decoder().decode(TunnelList.self, from: Data(json.utf8))
        XCTAssertEqual(list.tunnels.count, 2)
        XCTAssertEqual(list.tunnels[0].subtitle, "E134 · Frogn")
        XCTAssertEqual(list.tunnels[1].subtitle, "")
        XCTAssertNil(list.tunnels[1].lat)
        // The register is cached on disk in the same shape.
        let again = try CoreJSON.decoder().decode(TunnelList.self, from: JSONEncoder().encode(list))
        XCTAssertEqual(again.tunnels, list.tunnels)
    }

    func testDecodesTheOldApi() throws {
        let json = """
        {"roadName":"Oslofjordtunnelen","messages":[{"source":"Statens Vegvesen","type":"","validFrom":"2026-08-17T22:00:00.000Z",
         "validTo":null,"message":"E134 Oslofjordtunnelen: Vegarbeid."}],"urlFriendly":"oslofjordtunnelen",
         "gps":{"lat":59.6918,"lon":10.656054},"status":"green","statusMessage":"Oslofjordtunnelen ser ut til å være åpen.","statusCode":10}
        """
        let status = try CoreJSON.decoder().decode(LegacyStatus.self, from: Data(json.utf8))
        XCTAssertEqual(status.status, "green")
        XCTAssertEqual(status.messages?.count, 1)
        XCTAssertNil(status.messages?.first?.validTo)
        XCTAssertNotNil(status.messages?.first?.validFrom)
    }

    func testServerAgeBeatsTheDeviceClock() throws {
        let json = #"{"asOf":"2020-01-01T00:00:00Z","ageSeconds":30,"tunnels":{}}"#
        let response = try CoreJSON.decoder().decode(NowResponse.self, from: Data(json.utf8))
        let fetched = Date()
        let snapshot = NowSnapshot(response: response, fetchedAt: fetched)
        XCTAssertEqual(snapshot.effectiveAsOf, fetched.addingTimeInterval(-30))
    }
}

final class FavoriteTests: XCTestCase {
    func testOneTunnelIsFree() {
        XCTAssertEqual(FavoriteRules.freeLimit, 1)
        XCTAssertTrue(FavoriteRules.canAdd(count: 0, hasPlus: false))
        XCTAssertFalse(FavoriteRules.canAdd(count: 1, hasPlus: false))
        XCTAssertTrue(FavoriteRules.canAdd(count: 1, hasPlus: true))
        XCTAssertTrue(FavoriteRules.canAdd(count: 50, hasPlus: true))
    }

    func testOnlyTheFirstFavouriteIsUnlockedWithoutPlus() {
        XCTAssertTrue(FavoriteRules.isUnlocked(index: 0, hasPlus: false))
        XCTAssertFalse(FavoriteRules.isUnlocked(index: 1, hasPlus: false))
        XCTAssertTrue(FavoriteRules.isUnlocked(index: 7, hasPlus: true))
        XCTAssertEqual(FavoriteRules.lockedCount(count: 3, hasPlus: false), 2)
        XCTAssertEqual(FavoriteRules.lockedCount(count: 3, hasPlus: true), 0)
        XCTAssertEqual(FavoriteRules.lockedCount(count: 0, hasPlus: false), 0)
    }

    func testAddingRespectsTheLimit() {
        var list: [Favorite] = []
        XCTAssertTrue(list.add(slug: "a", name: "A", hasPlus: false))
        XCTAssertFalse(list.add(slug: "b", name: "B", hasPlus: false))
        XCTAssertEqual(list.map(\.urlFriendly), ["a"])
        // Saving one that is already saved is not an error.
        XCTAssertTrue(list.add(slug: "a", name: "A", hasPlus: false))
        XCTAssertTrue(list.add(slug: "b", name: "B", hasPlus: true))
        XCTAssertEqual(list.map(\.urlFriendly), ["a", "b"])
        list.remove(slug: "a")
        XCTAssertEqual(list.map(\.urlFriendly), ["b"])
    }

    func testReadsTheFileOfTheOldApp() throws {
        let old = #"[{"id":"6F1B2C5E-93B6-4C3B-8F6B-3B0B6D0E2A11","roadName":"Oslofjordtunnelen","urlFriendly":"oslofjordtunnelen"}]"#
        let list = try JSONDecoder().decode([Favorite].self, from: Data(old.utf8))
        XCTAssertEqual(list.first?.urlFriendly, "oslofjordtunnelen")
        let written = try JSONDecoder().decode([Favorite].self, from: JSONEncoder().encode(list))
        XCTAssertEqual(written.first?.id, list.first?.id)
    }

    func testMovedTunnelKeepsItsPlace() {
        var list = [Favorite(roadName: "Old", urlFriendly: "old"), Favorite(roadName: "B", urlFriendly: "b")]
        list.rename(slug: "old", to: "new", name: "New")
        XCTAssertEqual(list.map(\.urlFriendly), ["new", "b"])
        XCTAssertEqual(list[0].roadName, "New")
        list.rename(slug: "new", to: "b", name: "B")
        XCTAssertEqual(list.map(\.urlFriendly), ["b"])
    }
}

final class SearchTests: XCTestCase {
    let tunnels = [
        Tunnel(slug: "aksla", name: "Åksla", road: "Fv. 60", municipality: "Ålesund"),
        Tunnel(slug: "oslofjordtunnelen", name: "Oslofjordtunnelen", road: "E134", municipality: "Frogn"),
        Tunnel(slug: "nordre-oslofjord", name: "Nordre Oslofjord", road: "E6", municipality: "Oslo"),
        Tunnel(slug: "boemlafjordtunnelen", name: "Bømlafjordtunnelen", road: "E39", municipality: "Stord"),
    ]

    func testFoldsNorwegianLetters() {
        XCTAssertEqual(TunnelSearch.key("Bømlafjord-tunnelen"), "bomlafjordtunnelen")
        XCTAssertEqual(TunnelSearch.filter(tunnels, query: "aksla").map(\.slug), ["aksla"])
        XCTAssertEqual(TunnelSearch.filter(tunnels, query: "BØMLA").map(\.slug), ["boemlafjordtunnelen"])
    }

    func testNamesThatStartWithTheQueryComeFirst() {
        XCTAssertEqual(TunnelSearch.filter(tunnels, query: "oslo").map(\.slug), ["oslofjordtunnelen", "nordre-oslofjord"])
    }

    func testFindsByRoadAndMunicipality() {
        XCTAssertEqual(TunnelSearch.filter(tunnels, query: "e39").map(\.slug), ["boemlafjordtunnelen"])
        XCTAssertEqual(TunnelSearch.filter(tunnels, query: "frogn").map(\.slug), ["oslofjordtunnelen"])
        XCTAssertEqual(TunnelSearch.filter(tunnels, query: "  ").count, 4)
    }

    func testNorwegianAlphabet() {
        XCTAssertEqual(TunnelSearch.sortedByName(tunnels).map(\.name), ["Bømlafjordtunnelen", "Nordre Oslofjord", "Oslofjordtunnelen", "Åksla"])
    }

    func testDistance() {
        let metres = Geo.distance(lat1: 59.9139, lon1: 10.7522, lat2: 60.3913, lon2: 5.3221)
        XCTAssertEqual(metres, 305_000, accuracy: 3_000)
        XCTAssertEqual(Geo.distanceText(854), "850 m")
        XCTAssertEqual(Geo.distanceText(123_400), "123 km")
    }
}
