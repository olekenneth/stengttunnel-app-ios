//
//  MapSpread.swift
//  Stengt tunnel
//
//  Picks which tunnels to show when the map has too many of them: one per
//  square of a grid, so the markers cover the whole map.
//

import Foundation

enum MapSpread {
    /// At most `max` of the tunnels, spread over the map. The ones in `first` are taken before the others.
    ///
    /// The grid is fixed to the world and its squares are only ever halved, so markers stay put when the map
    /// is moved, and zooming in mostly adds markers. The longest tunnel in a square is the one shown.
    static func pick(_ tunnels: [Tunnel], max: Int, first: (Tunnel) -> Bool = { _ in false }) -> [Tunnel] {
        let tunnels = tunnels.filter { $0.lat != nil && $0.lon != nil }
        guard tunnels.count > max else { return tunnels }

        let ordered = tunnels.sorted { ($0.lengthM ?? 0, $1.slug) > ($1.lengthM ?? 0, $0.slug) }
        let must = Array(ordered.filter(first).prefix(max))
        let others = ordered.filter { !first($0) }
        let room = max - must.count

        var best: [Tunnel] = []
        var size = 64.0
        // The last squares are about 10 m wide.
        while size > 0.0001 {
            var taken = Set(must.map { Square($0, size: size) })
            let picked = others.filter { taken.insert(Square($0, size: size)).inserted }
            if picked.count > room { break }
            best = picked
            size /= 2
        }
        return must + best
    }

    private struct Square: Hashable {
        let x: Int
        let y: Int

        /// `size` is in degrees of longitude. The latitude is projected as on the map, so the squares are square there.
        init(_ tunnel: Tunnel, size: Double) {
            let lat = min(Swift.max(tunnel.lat ?? 0, -85), 85) * .pi / 180
            let north = log(tan(.pi / 4 + lat / 2)) * 180 / .pi
            x = Int(((tunnel.lon ?? 0) / size).rounded(.down))
            y = Int((north / size).rounded(.down))
        }
    }
}
