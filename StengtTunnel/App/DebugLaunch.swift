//
//  DebugLaunch.swift
//  Stengt tunnel
//
//  Launch arguments for development and screenshots, in debug builds only:
//
//      -startTab 1                 open on the map (0 tunnels, 1 map, 2 Stengt tunnel+)
//      -startTunnel <slug>         open on a tunnel's own screen
//      -startSearch <text>         open with a search
//      -debugPlus YES              behave as with Stengt tunnel+
//      -debugNoAds YES             no consent form and no ads
//

import Foundation

enum DebugLaunch {
#if DEBUG
    static var tab: Int { UserDefaults.standard.integer(forKey: "startTab") }
    static var tunnel: String? { UserDefaults.standard.string(forKey: "startTunnel") }
    static var search: String? { UserDefaults.standard.string(forKey: "startSearch") }
    static var plus: Bool { UserDefaults.standard.bool(forKey: "debugPlus") }
    static var noAds: Bool { UserDefaults.standard.bool(forKey: "debugNoAds") }
#else
    static let tab = 0
    static let tunnel: String? = nil
    static let search: String? = nil
    static let plus = false
    static let noAds = false
#endif
}
