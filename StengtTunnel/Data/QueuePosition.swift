//
//  QueuePosition.swift
//  Stengt tunnel
//
//  The position for "In the queue here": once when the button is pressed, and
//  then while the mark is on and the screen is open, to see whether the phone
//  drives off. Kept in memory only, and never sent.
//

import CoreLocation
import Foundation

@MainActor
final class QueuePosition: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var permission: CheckedContinuation<Void, Never>?
    private var waiting: CheckedContinuation<CLLocation?, Never>?
    private var timeout: Task<Void, Never>?
    private var onFix: ((CLLocation) -> Void)?

    override init() {
        super.init()
        manager.delegate = self
    }

    var isAllowed: Bool {
        manager.authorizationStatus == .authorizedWhenInUse || manager.authorizationStatus == .authorizedAlways
    }

    /// One position, or nil without permission or when none is found in eight seconds. Asks for permission the first time.
    func once() async -> CLLocation? {
        if manager.authorizationStatus == .notDetermined {
            await withCheckedContinuation { continuation in
                permission = continuation
                manager.requestWhenInUseAuthorization()
            }
        }
        guard isAllowed, waiting == nil else { return nil }
        if let last = manager.location, Date().timeIntervalSince(last.timestamp) < 120 {
            return last
        }
        return await withCheckedContinuation { continuation in
            waiting = continuation
            manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
            manager.requestLocation()
            timeout = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 8_000_000_000)
                if !Task.isCancelled { self?.answer(nil) }
            }
        }
    }

    func follow(_ onFix: @escaping (CLLocation) -> Void) {
        guard self.onFix == nil, isAllowed else { return }
        self.onFix = onFix
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.startUpdatingLocation()
    }

    func unfollow() {
        guard onFix != nil else { return }
        onFix = nil
        manager.stopUpdatingLocation()
    }

    private func answer(_ location: CLLocation?) {
        timeout?.cancel()
        timeout = nil
        waiting?.resume(returning: location)
        waiting = nil
    }

    // The manager was made on the main thread, so these are called there.

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        MainActor.assumeIsolated {
            guard self.manager.authorizationStatus != .notDetermined else { return }
            permission?.resume()
            permission = nil
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        MainActor.assumeIsolated {
            guard let location = locations.last else { return }
            answer(location)
            onFix?(location)
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        MainActor.assumeIsolated {
            // No position in a tunnel is not a sign of anything.
            answer(nil)
        }
    }
}
