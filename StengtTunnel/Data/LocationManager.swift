//
//  LocationManager.swift
//  Stengt tunnel
//
//  The position is used on the device only, to sort tunnels by distance and
//  to centre the map.
//

import CoreLocation
import Foundation

final class LocationManager: NSObject, ObservableObject, CLLocationManagerDelegate {
    static let shared = LocationManager()

    private let manager = CLLocationManager()

    @Published var location: CLLocation?
    @Published var denied = false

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
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        print("Failed to find user's location: \(error.localizedDescription)")
    }
}
