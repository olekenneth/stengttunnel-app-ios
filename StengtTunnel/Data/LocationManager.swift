//
//  LocationManager.swift
//  Stengt tunnel
//
//  The position is used on the device only, to sort tunnels by distance and
//  to centre the map. A route from the user's position is the exception:
//  there Apple Maps finds the position itself (see RoutePlanner).
//

import CoreLocation
import Foundation

final class LocationManager: NSObject, ObservableObject, CLLocationManagerDelegate {
    static let shared = LocationManager()

    private let manager = CLLocationManager()

    @Published var location: CLLocation?
    @Published var denied = false
    @Published private(set) var allowed = false
    /// The user has turned off the precise position for the app.
    @Published private(set) var approximate = false

    private override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyReduced
    }

    /// Asks for permission the first time, then for one position.
    func updateLocation() {
        manager.requestWhenInUseAuthorization()
        manager.startUpdatingLocation()
    }

    /// Distance in metres from the last known position.
    func distance(to tunnel: Tunnel) -> Double? {
        guard let location, let lat = tunnel.lat, let lon = tunnel.lon else { return nil }
        return Geo.distance(lat1: location.coordinate.latitude, lon1: location.coordinate.longitude, lat2: lat, lon2: lon)
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let newLocation = locations.last else { return }
        location = newLocation
        manager.stopUpdatingLocation()
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        denied = manager.authorizationStatus == .denied || manager.authorizationStatus == .restricted
        allowed = manager.authorizationStatus == .authorizedWhenInUse || manager.authorizationStatus == .authorizedAlways
        approximate = manager.accuracyAuthorization == .reducedAccuracy
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        print("Failed to find user's location: \(error.localizedDescription)")
    }
}
