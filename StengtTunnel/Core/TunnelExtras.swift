//
//  TunnelExtras.swift
//  Stengt tunnel
//
//  What stengttunnel.no knows about a tunnel besides the status: the planned
//  detours and the tunnels nearby (`/data/t/{slug}.json`). Every field may be
//  missing, since the file is the website's own and can change.
//

import Foundation

struct TunnelExtras: Decodable, Equatable {
    var countySlug: String?
    var tubes: Int?
    var nearby: [NearbyTunnel]
    var detours: [Detour]
    /// The detours are drawn on a map at stengttunnel.no/{slug}/omkjoring.
    var hasDetourMap: Bool

    private enum CodingKeys: String, CodingKey {
        case countySlug, tubes, nearby, detours, detourMap
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        countySlug = try? c.decode(String.self, forKey: .countySlug)
        tubes = try? c.decode(Int.self, forKey: .tubes)
        nearby = (try? c.decode([NearbyTunnel].self, forKey: .nearby)) ?? []
        detours = (try? c.decode([Detour].self, forKey: .detours)) ?? []
        hasDetourMap = (try? c.decode(Bool.self, forKey: .detourMap)) ?? false
    }
}

struct NearbyTunnel: Decodable, Equatable {
    var slug: String
    var km: Double
}

/// A detour Statens vegvesen has planned for the stretch of road the tunnel lies on.
struct Detour: Decodable, Equatable {
    /// The source's name of the route, as written.
    var name: String
    /// "Overordnet" or "Lokal"
    var level: String?
    /// Extra distance and time against the closed road.
    var km: Double?
    var min: Int?
    var lightOnly: Bool?
    var oneWay: Bool?
    var note: String?

    /// "Lokal omkjøring · Omtrent +12 km og +15 min · Bare for lette kjøretøy"
    var details: String {
        var parts: [String] = []
        switch level {
        case "Overordnet": parts.append(NSLocalizedString("Main detour", comment: "Kind of detour"))
        case "Lokal": parts.append(NSLocalizedString("Local detour", comment: "Kind of detour"))
        default: break
        }
        let distance = km.map { "+" + String(format: "%.0f", $0) + " km" }
        let time = min.map { "+" + ClosureHistory.durationText($0) }
        switch (distance, time) {
        case let (distance?, time?):
            parts.append(String(format: NSLocalizedString("About %@ and %@", comment: "Extra distance and time of a detour"), distance, time))
        case let (one?, nil), let (nil, one?):
            parts.append(String(format: NSLocalizedString("About %@", comment: "Extra distance or time of a detour"), one))
        default:
            break
        }
        if lightOnly == true { parts.append(NSLocalizedString("Light vehicles only", comment: "About a detour")) }
        if oneWay == true { parts.append(NSLocalizedString("Applies to one direction", comment: "About a detour")) }
        return parts.joined(separator: " · ")
    }
}
