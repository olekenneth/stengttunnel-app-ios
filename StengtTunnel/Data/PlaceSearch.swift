//
//  PlaceSearch.swift
//  Stengt tunnel
//
//  Suggestions for places while the user types, from Apple Maps.
//

import Foundation
import MapKit

final class PlaceSearch: NSObject, ObservableObject, MKLocalSearchCompleterDelegate {
    @Published private(set) var suggestions: [MKLocalSearchCompletion] = []
    @Published private(set) var failed = false
    /// An answer has come for what is typed now.
    @Published private(set) var answered = false

    private let completer = MKLocalSearchCompleter()

    /// Norway, and some of its neighbours.
    private static let norway = MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 64.5, longitude: 16),
        span: MKCoordinateSpan(latitudeDelta: 15, longitudeDelta: 26))

    override init() {
        super.init()
        completer.delegate = self
        completer.region = Self.norway
        completer.resultTypes = [.address, .pointOfInterest]
    }

    func search(_ text: String) {
        let text = text.trimmingCharacters(in: .whitespaces)
        failed = false
        answered = false
        if text.isEmpty {
            completer.cancel()
            suggestions = []
        } else {
            completer.queryFragment = text
        }
    }

    /// Where a suggestion is.
    func place(_ suggestion: MKLocalSearchCompletion) async -> Place? {
        do {
            let response = try await MKLocalSearch(request: MKLocalSearch.Request(completion: suggestion)).start()
            guard let coordinate = response.mapItems.first?.placemark.coordinate else { return nil }
            return Place(name: suggestion.title, lat: coordinate.latitude, lon: coordinate.longitude)
        } catch {
            print("Could not find the place: \(error.localizedDescription)")
            return nil
        }
    }

    func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        suggestions = completer.results
        failed = false
        answered = true
    }

    func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {
        print("Could not search for places: \(error.localizedDescription)")
        suggestions = []
        failed = true
        answered = true
    }
}
