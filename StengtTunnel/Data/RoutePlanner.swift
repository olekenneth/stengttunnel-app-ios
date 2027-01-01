//
//  RoutePlanner.swift
//  Stengt tunnel
//
//  Asks Apple Maps for the way between two places, and finds the tunnels
//  along it on the device. The last route is remembered on the device only.
//

import Foundation
import MapKit

struct PlannedRoute: Identifiable {
    let id = UUID()
    /// What Apple Maps calls it, usually the main road: "E16".
    let name: String
    let distance: Double
    let travelTime: TimeInterval
    let points: [GeoPoint]
    let tunnels: [RouteTunnel]
}

@MainActor
final class RoutePlanner: ObservableObject {
    enum State: Equatable {
        case idle, loading, done, failed(Failure)
    }

    enum Failure {
        /// The route starts at the user's position, and the app is not allowed to use it.
        case position
        case notFound, busy, network
    }

    /// What a route was calculated from.
    struct Request: Equatable {
        var start: Place?
        var destination: Place?
    }

    /// Nil is the user's own position.
    @Published var start: Place? {
        didSet { save() }
    }
    @Published var destination: Place? {
        didSet { save() }
    }
    @Published private(set) var state = State.idle
    /// Apple Maps' suggestions, the recommended one first.
    @Published private(set) var routes: [PlannedRoute] = []
    @Published var selected: UUID?

    private var calculated: Request?

    var request: Request { Request(start: start, destination: destination) }
    var route: PlannedRoute? { routes.first { $0.id == selected } ?? routes.first }

    init() {
        if let debug = DebugLaunch.route {
            start = debug.start
            destination = debug.destination
            return
        }
        start = Self.read("routeStart")
        destination = Self.read("routeDestination")
    }

    /// Calculates the route, unless it is there already. With `again` it is calculated anew, and the old one stays
    /// until there is a new one, so a refresh without coverage does not take it away.
    func calculate(tunnels: [Tunnel], again: Bool = false) async {
        let request = self.request
        guard let destination = request.destination, !tunnels.isEmpty else {
            clear(.idle)
            return
        }
        if calculated == request && !again { return }

        let location = LocationManager.shared
        if request.start == nil && !location.allowed {
            if location.denied {
                clear(.failed(.position))
            } else {
                // The screen calls again when the user has answered.
                clear(.loading)
                location.updateLocation()
            }
            return
        }

        if calculated != request {
            clear(.loading)
        }
        let directions = MKDirections.Request()
        // Apple Maps finds the position itself; the one in LocationManager is too coarse for a route.
        directions.source = request.start.map(Self.item) ?? MKMapItem.forCurrentLocation()
        directions.destination = Self.item(destination)
        directions.transportType = .automobile
        directions.requestsAlternateRoutes = true
        do {
            let found = try await MKDirections(request: directions).calculate().routes
            var planned: [PlannedRoute] = []
            for route in found {
                let points = Self.points(route.polyline)
                let matches = await Task.detached(priority: .userInitiated) {
                    RouteMatch.tunnels(tunnels, along: points)
                }.value
                planned.append(PlannedRoute(name: route.name, distance: route.distance, travelTime: route.expectedTravelTime,
                                            points: points, tunnels: matches))
            }
            // Another place may have been chosen in the meantime.
            guard !Task.isCancelled, request == self.request else { return }
            routes = planned
            selected = planned.first?.id
            state = planned.isEmpty ? .failed(.notFound) : .done
            calculated = planned.isEmpty ? nil : request
        } catch {
            guard !Task.isCancelled, request == self.request else { return }
            print("Could not calculate the route: \(error.localizedDescription)")
            if calculated == request { return }
            clear(.failed(Self.failure(error)))
        }
    }

    private func clear(_ state: State) {
        self.state = state
        routes = []
        selected = nil
        calculated = nil
    }

    private static func failure(_ error: Error) -> Failure {
        switch (error as? MKError)?.code {
        case .directionsNotFound, .placemarkNotFound: return .notFound
        case .loadingThrottled: return .busy
        default: return .network
        }
    }

    private nonisolated static func item(_ place: Place) -> MKMapItem {
        MKMapItem(placemark: MKPlacemark(coordinate: CLLocationCoordinate2D(latitude: place.lat, longitude: place.lon)))
    }

    private nonisolated static func points(_ line: MKPolyline) -> [GeoPoint] {
        var coordinates = [CLLocationCoordinate2D](repeating: CLLocationCoordinate2D(), count: line.pointCount)
        line.getCoordinates(&coordinates, range: NSRange(location: 0, length: line.pointCount))
        return coordinates.map { GeoPoint(lat: $0.latitude, lon: $0.longitude) }
    }

    // MARK: - The last route

    private func save() {
        Self.write(start, "routeStart")
        Self.write(destination, "routeDestination")
    }

    private static func read(_ key: String) -> Place? {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(Place.self, from: $0) }
    }

    private static func write(_ place: Place?, _ key: String) {
        UserDefaults.standard.set(place.flatMap { try? JSONEncoder().encode($0) }, forKey: key)
    }
}
