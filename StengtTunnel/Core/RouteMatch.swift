//
//  RouteMatch.swift
//  Stengt tunnel
//
//  Finds the tunnels along a route. The register has one point per tunnel,
//  near its middle, so a tunnel counts as on the route when the route passes
//  close to that point.
//

import Foundation

struct GeoPoint: Hashable {
    var lat: Double
    var lon: Double
}

/// A place the user has chosen as the start or the end of a route.
struct Place: Codable, Hashable {
    var name: String
    var lat: Double
    var lon: Double
}

struct RouteTunnel: Identifiable, Equatable {
    let tunnel: Tunnel
    /// Metres from the start of the route.
    let along: Double

    var id: String { tunnel.slug }
}

enum RouteMatch {
    /// How far from the route the tunnel's point can be, in metres. A road beside the route is often no more
    /// than 80 m away. In a long tunnel the point can be far off, since the tunnel bends or has several arms.
    static func tolerance(lengthM: Double?) -> Double {
        min(max(60, 0.1 * (lengthM ?? 0)), 600)
    }

    /// The register also has tunnels for walking and cycling, often right beside the road.
    static func isForCars(_ tunnel: Tunnel) -> Bool {
        let name = tunnel.name.lowercased()
        return !name.contains("gs-tunnel") && !name.hasSuffix(" gs")
            && !name.contains("gang-") && !name.contains("gangveg") && !name.contains("sykkel")
    }

    /// The tunnels along the route, in the order they are passed.
    static func tunnels(_ tunnels: [Tunnel], along points: [GeoPoint]) -> [RouteTunnel] {
        guard points.count > 1 else { return [] }
        var travelled = [0.0]
        travelled.reserveCapacity(points.count)
        for i in 1..<points.count {
            let a = points[i - 1], b = points[i]
            travelled.append(travelled[i - 1] + Geo.distance(lat1: a.lat, lon1: a.lon, lat2: b.lat, lon2: b.lon))
        }
        let pieces = stride(from: 0, to: points.count - 1, by: 64).map { Piece(points, from: $0, to: min($0 + 64, points.count - 1)) }

        var found: [RouteTunnel] = []
        for tunnel in tunnels where isForCars(tunnel) {
            guard let lat = tunnel.lat, let lon = tunnel.lon else { continue }
            let limit = tolerance(lengthM: tunnel.lengthM)
            // Metres per degree around the tunnel; flat is accurate enough this close.
            let perLat = 111_195.0
            let perLon = perLat * cos(lat * .pi / 180)
            var nearest = Double.infinity
            var along = 0.0
            for piece in pieces where piece.isNear(lat: lat, lon: lon, marginLat: limit / perLat, marginLon: limit / perLon) {
                for i in piece.from..<piece.to {
                    let ax = (points[i].lon - lon) * perLon, ay = (points[i].lat - lat) * perLat
                    let dx = (points[i + 1].lon - points[i].lon) * perLon, dy = (points[i + 1].lat - points[i].lat) * perLat
                    let square = dx * dx + dy * dy
                    let part = square > 0 ? min(max(-(ax * dx + ay * dy) / square, 0), 1) : 0
                    let x = ax + part * dx, y = ay + part * dy
                    let distance = (x * x + y * y).squareRoot()
                    if distance < nearest {
                        nearest = distance
                        along = travelled[i] + part * (travelled[i + 1] - travelled[i])
                    }
                }
            }
            if nearest <= limit {
                found.append(RouteTunnel(tunnel: tunnel, along: along))
            }
        }
        return found.sorted { $0.along < $1.along }
    }

    /// A stretch of the route with its bounds, so most of a long route is skipped for each tunnel.
    private struct Piece {
        let from: Int
        let to: Int
        var minLat = Double.infinity, maxLat = -Double.infinity
        var minLon = Double.infinity, maxLon = -Double.infinity

        init(_ points: [GeoPoint], from: Int, to: Int) {
            self.from = from
            self.to = to
            for point in points[from...to] {
                minLat = min(minLat, point.lat)
                maxLat = max(maxLat, point.lat)
                minLon = min(minLon, point.lon)
                maxLon = max(maxLon, point.lon)
            }
        }

        func isNear(lat: Double, lon: Double, marginLat: Double, marginLon: Double) -> Bool {
            lat >= minLat - marginLat && lat <= maxLat + marginLat && lon >= minLon - marginLon && lon <= maxLon + marginLon
        }
    }
}
