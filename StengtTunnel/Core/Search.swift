//
//  Search.swift
//  Stengt tunnel
//
//  Search in the tunnel register, and distances.
//

import Foundation

enum TunnelSearch {
    /// Lower case without diacritics, so "aksla" finds "Åksla" and "oslofjord" finds "Oslofjordtunnelen".
    static func key(_ text: String) -> String {
        var s = text.lowercased()
        s = s.replacingOccurrences(of: "æ", with: "ae")
            .replacingOccurrences(of: "ø", with: "o")
            .replacingOccurrences(of: "å", with: "a")
        s = s.folding(options: .diacriticInsensitive, locale: Locale(identifier: "en"))
        let kept = s.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }
        return String(String.UnicodeScalarView(kept))
    }

    /// Tunnels whose name, road or municipality matches. Order is kept, with names that start with the query first.
    static func filter(_ tunnels: [Tunnel], query: String) -> [Tunnel] {
        let q = key(query)
        guard !q.isEmpty else { return tunnels }
        var starts: [Tunnel] = []
        var contains: [Tunnel] = []
        for tunnel in tunnels {
            let name = key(tunnel.name)
            if name.hasPrefix(q) {
                starts.append(tunnel)
            } else if name.contains(q) || key(tunnel.road ?? "").hasPrefix(q) || key(tunnel.municipality ?? "").hasPrefix(q) {
                contains.append(tunnel)
            }
        }
        return starts + contains
    }

    /// Tunnels that someone says the name of. The whole name wins, then how it starts, then a part of it. Without
    /// any of those "tunnel" is left out, so "Lærdal tunnelen" finds "Lærdalstunnelen".
    static func named(_ tunnels: [Tunnel], query: String) -> [Tunnel] {
        let q = key(query)
        guard !q.isEmpty else { return [] }
        let keyed = tunnels.map { (tunnel: $0, key: key($0.name)) }
        func match(_ q: String) -> [Tunnel] {
            for test in [{ $0 == q }, { $0.hasPrefix(q) }, { $0.contains(q) }] as [(String) -> Bool] {
                let found = keyed.filter { test($0.key) }
                if !found.isEmpty { return found.map(\.tunnel) }
            }
            return []
        }
        let found = match(q)
        guard found.isEmpty else { return found }
        for ending in ["tunnelen", "tunnel"] where q.hasSuffix(ending) && q.count > ending.count {
            return match(String(q.dropLast(ending.count)))
        }
        return []
    }

    /// Alphabetical the Norwegian way (æ, ø, å last).
    static func sortedByName(_ tunnels: [Tunnel]) -> [Tunnel] {
        let locale = Locale(identifier: "nb")
        return tunnels.sorted { $0.name.compare($1.name, options: [.caseInsensitive], range: nil, locale: locale) == .orderedAscending }
    }
}

enum Geo {
    /// Great-circle distance in metres.
    static func distance(lat1: Double, lon1: Double, lat2: Double, lon2: Double) -> Double {
        let r = 6_371_000.0
        let p1 = lat1 * .pi / 180
        let p2 = lat2 * .pi / 180
        let dp = (lat2 - lat1) * .pi / 180
        let dl = (lon2 - lon1) * .pi / 180
        let a = sin(dp / 2) * sin(dp / 2) + cos(p1) * cos(p2) * sin(dl / 2) * sin(dl / 2)
        return 2 * r * atan2(sqrt(a), sqrt(1 - a))
    }

    /// "850 m", "12 km"
    static func distanceText(_ metres: Double) -> String {
        if metres < 1000 {
            return "\(Int((metres / 10).rounded()) * 10) m"
        }
        if metres < 10_000 {
            return String(format: "%.1f km", metres / 1000).replacingOccurrences(of: ".", with: Locale.current.decimalSeparator ?? ".")
        }
        return "\(Int((metres / 1000).rounded())) km"
    }
}
