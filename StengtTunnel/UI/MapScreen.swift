//
//  MapScreen.swift
//  Stengt tunnel
//
//  The tunnels on a map. Tap one to see its status.
//

import MapKit
import SwiftUI

struct MapScreen: View {
    @ObservedObject private var store = TunnelStore.shared
    @ObservedObject private var plus = PlusStore.shared

    /// Oslofjordtunnelen, when the position is not known.
    private static let fallback = MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 59.66902, longitude: 10.62224),
        span: MKCoordinateSpan(latitudeDelta: 0.9, longitudeDelta: 0.9))

    /// More markers than this at once makes the map slow and unreadable.
    private static let maxMarkers = 80

    @State private var position = MapCameraPosition.userLocation(fallback: .region(MapScreen.fallback))
    @State private var region = MapScreen.fallback
    @State private var selected: String?

    var body: some View {
        NavigationStack {
            Map(position: $position, selection: $selected) {
                ForEach(visible) { tunnel in
                    Marker(tunnel.name, systemImage: "road.lanes", coordinate: CLLocationCoordinate2D(latitude: tunnel.lat ?? 0, longitude: tunnel.lon ?? 0))
                        .tint(tint(tunnel))
                        .tag(tunnel.slug)
                }
                UserAnnotation()
            }
            .mapControls {
                MapCompass()
                MapUserLocationButton()
            }
            .onMapCameraChange(frequency: .onEnd) { context in
                region = context.region
            }
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 8) {
                    AdSlot(size: .banner)
                    if let slug = selected, let tunnel = store.tunnel(slug) {
                        NavigationLink(value: slug) {
                            StatusCard(name: tunnel.name, status: store.status(for: slug))
                        }
                        .buttonStyle(.plain)
                        .padding(.horizontal, 12)
                    }
                }
                .padding(.bottom, 8)
            }
            .navigationDestination(for: String.self) { slug in
                TunnelDetailView(slug: slug)
            }
            .toolbar(.hidden, for: .navigationBar)
        }
        .tint(Theme.onSky)
        .onAppear {
            LocationManager.shared.updateLocation()
        }
    }

    /// The tunnels inside the visible part of the map, the ones nearest the centre first.
    private var visible: [Tunnel] {
        let latRange = (region.center.latitude - region.span.latitudeDelta / 2)...(region.center.latitude + region.span.latitudeDelta / 2)
        let lonRange = (region.center.longitude - region.span.longitudeDelta / 2)...(region.center.longitude + region.span.longitudeDelta / 2)
        var inside = store.tunnels.filter { tunnel in
            guard let lat = tunnel.lat, let lon = tunnel.lon else { return false }
            return latRange.contains(lat) && lonRange.contains(lon)
        }
        if inside.count > Self.maxMarkers {
            let center = region.center
            // With Stengt tunnel+ the ones that are not open are never left out.
            func rank(_ tunnel: Tunnel) -> Double {
                let distance = Geo.distance(lat1: center.latitude, lon1: center.longitude, lat2: tunnel.lat ?? 0, lon2: tunnel.lon ?? 0)
                return plus.isActive && store.now(for: tunnel.slug) != nil && store.status(for: tunnel.slug).kind != .open ? -1 / (1 + distance) : distance
            }
            inside = Array(inside.map { (tunnel: $0, rank: rank($0)) }.sorted { $0.rank < $1.rank }.prefix(Self.maxMarkers).map(\.tunnel))
        }
        // The selected one stays on the map also when it is among those left out.
        if let slug = selected, !inside.contains(where: { $0.slug == slug }), let tunnel = store.tunnel(slug), tunnel.lat != nil {
            inside.append(tunnel)
        }
        return inside
    }

    /// With Stengt tunnel+ the markers of tunnels that are closed, or about to close, stand out. Without, they are all alike.
    private func tint(_ tunnel: Tunnel) -> Color {
        guard plus.isActive else { return Theme.skyTop }
        let status = store.status(for: tunnel.slug)
        switch status.kind {
        case .closed, .partial, .soon, .crowd:
            return Theme.tint(status.kind)
        default:
            return Theme.skyTop
        }
    }
}

#Preview {
    MapScreen()
}
