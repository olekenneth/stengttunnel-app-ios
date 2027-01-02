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
//      -debugAsk <name>            what Siri answers about a tunnel, or about the saved ones with "mine"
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
    static var ask: String? { UserDefaults.standard.string(forKey: "debugAsk") }
#else
    static let tab = 0
    static let tunnel: String? = nil
    static let search: String? = nil
    static let sortByDistance = false
    static let plus = false
    static let noAds = false
    static let live = false
#endif
}
