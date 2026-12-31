//
//  DebugLaunch.swift
//  Stengt tunnel
//
//  Launch arguments for development and screenshots, in debug builds only:
//
//      -startTab 1                 open on the map (0 tunnels, 1 map, 2 Stengt tunnel+)
//      -startTunnel <slug>         open on a tunnel's own screen
//      -startSearch <text>         open with a search
//      -startSort distance         sort the search by distance
//      -debugPlus YES              behave as with Stengt tunnel+
//      -debugNoAds YES             no consent form and no ads
//      -debugLive YES              made-up reactions on the tunnel screen, and no connection
//      -debugReminder <slug>       made-up planned closures for a tunnel, a reminder before the first, and the
//                                  tunnel opened as from the notification, scrolled to the end
//

import Foundation

enum DebugLaunch {
#if DEBUG
    static var tab: Int { UserDefaults.standard.integer(forKey: "startTab") }
    static var tunnel: String? { UserDefaults.standard.string(forKey: "startTunnel") }
    static var search: String? { UserDefaults.standard.string(forKey: "startSearch") }
    static var sortByDistance: Bool { UserDefaults.standard.string(forKey: "startSort") == "distance" }
    static var plus: Bool { UserDefaults.standard.bool(forKey: "debugPlus") }
    static var noAds: Bool { UserDefaults.standard.bool(forKey: "debugNoAds") }
    static var live: Bool { UserDefaults.standard.bool(forKey: "debugLive") }
    static var reminder: String? { UserDefaults.standard.string(forKey: "debugReminder") }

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
    static let tunnel: String? = nil
    static let search: String? = nil
    static let sortByDistance = false
    static let plus = false
    static let noAds = false
    static let live = false
    static let reminder: String? = nil
#endif
}
