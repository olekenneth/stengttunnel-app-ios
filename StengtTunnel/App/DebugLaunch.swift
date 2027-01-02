//
//  DebugLaunch.swift
//  Stengt tunnel
//
//  Launch arguments for development and screenshots, in debug builds only:
//
//      -startTab 1                 open on the map (0 tunnels, 1 map, 2 Stengt tunnel+, 3 route)
//      -startMapSpan <degrees>     the map zoomed out to this many degrees around Oslofjordtunnelen (with -startTab 1)
//      -startTunnel <slug>         open on a tunnel's own screen
//      -startSearch <text>         open with a search
//      -startSort distance         sort the search by distance
//      -startRoute <from>/<to>     a route, where each end is name,latitude,longitude, or only "here" for the start
//      -startPlaceSearch <text>    open the search for a destination (with -startTab 3)
//      -debugClosed <slug>         a made-up accident has closed this tunnel
//      -debugPlus YES              behave as with Stengt tunnel+
//      -debugNoAds YES             no consent form and no ads
//      -debugLive YES              made-up reactions on the tunnel screen, and no connection
//      -debugQueue YES             with -debugLive: five say they stand in the queue, and so do you
//      -debugPulse <slug>          made-up reactions and a queue on this saved tunnel's card
//      -debugAsk <name>            what Siri answers about a tunnel, or about the saved ones with "mine"
//      -debugReminder <slug>       made-up planned closures for a tunnel, a reminder before the first, and the
//                                  tunnel opened as from the notification
//      -startScroll <0–1>          the tunnel's screen scrolled this far down, with the history's details open
//

import Foundation

enum DebugLaunch {
#if DEBUG
    static var tab: Int { UserDefaults.standard.integer(forKey: "startTab") }
    static var mapSpan: Double? { Double(UserDefaults.standard.string(forKey: "startMapSpan") ?? "") }
    static var tunnel: String? { UserDefaults.standard.string(forKey: "startTunnel") }
    static var search: String? { UserDefaults.standard.string(forKey: "startSearch") }
    static var sortByDistance: Bool { UserDefaults.standard.string(forKey: "startSort") == "distance" }
    static var placeSearch: String? { UserDefaults.standard.string(forKey: "startPlaceSearch") }
    static var route: (start: Place?, destination: Place)? {
        let ends = (UserDefaults.standard.string(forKey: "startRoute") ?? "").components(separatedBy: "/").map { end -> Place? in
            let parts = end.components(separatedBy: ",")
            guard parts.count == 3, let lat = Double(parts[1]), let lon = Double(parts[2]) else { return nil }
            return Place(name: parts[0], lat: lat, lon: lon)
        }
        guard ends.count == 2, let destination = ends[1] else { return nil }
        return (ends[0], destination)
    }
    static var closed: String? { UserDefaults.standard.string(forKey: "debugClosed") }
    static var plus: Bool { UserDefaults.standard.bool(forKey: "debugPlus") }
    static var noAds: Bool { UserDefaults.standard.bool(forKey: "debugNoAds") }
    static var live: Bool { UserDefaults.standard.bool(forKey: "debugLive") }
    static var queue: Bool { UserDefaults.standard.bool(forKey: "debugQueue") }
    static var pulse: String? { UserDefaults.standard.string(forKey: "debugPulse") }
    static var ask: String? { UserDefaults.standard.string(forKey: "debugAsk") }
    static var reminder: String? { UserDefaults.standard.string(forKey: "debugReminder") }
    static var scroll: Double? { Double(UserDefaults.standard.string(forKey: "startScroll") ?? "") }

    /// Two nights in a row at 22:00, three days ahead.
    static func madeUpClosures(now: Date = Date()) -> [ClosureWindow] {
        let calendar = StatusText.current.calendar
        func night(_ days: Int, scope: String, direction: String?) -> ClosureWindow? {
            guard let day = calendar.date(byAdding: .day, value: days, to: now),
                  let start = calendar.date(bySettingHour: 22, minute: 0, second: 0, of: day) else { return nil }
            return ClosureWindow(scope: scope, directionText: direction, comment: "Vegarbeid, vegen er stengt.",
                                 start: start, end: start.addingTimeInterval(7.5 * 3600))
        }
        return [night(3, scope: "whole", direction: nil), night(4, scope: "tube", direction: "i retning mot Lærdal")].compactMap { $0 }
    }
#else
    static let tab = 0
    static let mapSpan: Double? = nil
    static let tunnel: String? = nil
    static let search: String? = nil
    static let sortByDistance = false
    static let placeSearch: String? = nil
    static let route: (start: Place?, destination: Place)? = nil
    static let closed: String? = nil
    static let plus = false
    static let noAds = false
    static let live = false
    static let queue = false
    static let pulse: String? = nil
    static let reminder: String? = nil
    static let scroll: Double? = nil
#endif
}
