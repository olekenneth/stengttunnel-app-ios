//
//  RouteScreen.swift
//  Stengt tunnel
//
//  The tunnels on the way from one place to another, in the order they are
//  passed.
//

import MapKit
import SwiftUI

struct RouteScreen: View {
    private enum End: String, Identifiable {
        case start, destination

        var id: String { rawValue }
    }

    /// What decides whether a route can be calculated. A change runs the calculation again.
    private struct Trigger: Equatable {
        var request: RoutePlanner.Request
        var allowed: Bool
        var denied: Bool
        var hasRegister: Bool
    }

    @ObservedObject private var store = TunnelStore.shared
    @ObservedObject private var plus = PlusStore.shared
    @ObservedObject private var location = LocationManager.shared
    @StateObject private var planner = RoutePlanner()

    @State private var editing: End? = DebugLaunch.placeSearch == nil ? nil : .destination
    @State private var showPlus = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    places
                        .plainRow()
                    if planner.start == nil && planner.destination != nil && location.allowed && location.approximate {
                        Text("The app only has your approximate position, so the first part of the route may be wrong.")
                            .font(.subheadline)
                            .foregroundStyle(Theme.muted)
                            .plainRow()
                    }
                    if let note = store.sourceNote {
                        Notice(text: note)
                            .plainRow()
                    }
                }
                content
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle(Text("Route"))
            .toolbarTitleDisplayMode(.inlineLarge)
            .toolbarBackground(Theme.skyTop, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .safeAreaInset(edge: .top, spacing: 0) {
                LaneDivider()
            }
            .refreshable {
                // In a task of its own: SwiftUI cancels this one when the view is drawn again.
                await Task { @MainActor in
                    await store.refresh()
                    await planner.calculate(tunnels: store.tunnels, again: true)
                }.value
            }
            .navigationDestination(for: String.self) { slug in
                TunnelDetailView(slug: slug)
            }
            .sheet(item: $editing) { end in
                switch end {
                case .start:
                    PlaceSheet(title: "From", prompt: "Where do you start?", allowsPosition: true) { planner.start = $0 }
                case .destination:
                    PlaceSheet(title: "To", prompt: "Where are you going?", allowsPosition: false) { planner.destination = $0 }
                }
            }
            .sheet(isPresented: $showPlus) {
                PlusSheet()
            }
        }
        .tint(Theme.onSky)
        .task(id: Trigger(request: planner.request, allowed: location.allowed, denied: location.denied, hasRegister: !store.tunnels.isEmpty)) {
            await planner.calculate(tunnels: store.tunnels)
        }
    }

    // MARK: - From and to

    private var places: some View {
        HStack(spacing: 8) {
            VStack(spacing: 0) {
                placeButton(.start, label: "From", icon: planner.start == nil ? "location.fill" : "circle.circle",
                            value: planner.start?.name ?? NSLocalizedString("My position", comment: "Where a route starts"))
                Divider()
                placeButton(.destination, label: "To", icon: "mappin.circle.fill",
                            value: planner.destination?.name ?? NSLocalizedString("Where are you going?", comment: "No destination is chosen"))
            }
            if let start = planner.start, let destination = planner.destination {
                Button {
                    planner.start = destination
                    planner.destination = start
                } label: {
                    Image(systemName: "arrow.up.arrow.down")
                        .font(.body.weight(.bold))
                        .foregroundStyle(Theme.link)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(Text("Swap from and to"))
            }
        }
        .card()
    }

    private func placeButton(_ end: End, label: LocalizedStringKey, icon: String, value: String) -> some View {
        Button {
            editing = end
        } label: {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.title3)
                    .foregroundStyle(Theme.link)
                    .frame(width: 28)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(label)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.muted)
                    Text(verbatim: value)
                        .font(.headline)
                        .foregroundStyle(Theme.text)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 8)
            .contentShape(Rectangle())
            .accessibilityElement(children: .combine)
        }
        .buttonStyle(.borderless)
    }

    // MARK: - The answer

    @ViewBuilder
    private var content: some View {
        if planner.destination == nil {
            message("Choose where you are going, and see the tunnels on the way.")
        } else if store.tunnels.isEmpty {
            if store.failed {
                message("Could not load the tunnels. Pull down to try again.")
            } else {
                message("Loading tunnels. Please wait...")
            }
        } else {
            switch planner.state {
            case .idle, .loading:
                ProgressView()
                    .frame(maxWidth: .infinity, minHeight: 120)
                    .plainRow()
            case .failed(.position):
                message("Allow access to your location in Settings, or choose where you start.")
            case .failed(.notFound):
                message("Found no road between these places.")
            case .failed(.busy):
                message("Too many routes in a short time. Wait a minute, then pull down to try again.")
            case .failed(.network):
                message("Could not calculate the route. Pull down to try again.")
            case .done:
                if let route = planner.route {
                    result(route)
                }
            }
        }
        about
    }

    private func message(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .font(.headline)
            .foregroundStyle(Theme.text)
            .plainRow()
    }

    private var about: some View {
        Text("Routes and places come from Apple Maps, which is sent where you start and where you are going. Stengt tunnel does not receive it.")
            .font(.footnote)
            .foregroundStyle(Theme.muted)
            .plainRow()
    }

    @ViewBuilder
    private func result(_ route: PlannedRoute) -> some View {
        Section {
            RouteMap(route: route)
                .frame(height: 160)
                .clipShape(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
                .plainRow()
            VStack(alignment: .leading, spacing: 12) {
                ForEach(planner.routes) { option in
                    routeRow(option, isSelected: option.id == route.id)
                }
            }
            .card()
            .plainRow()
        }

        let warnings = noted(route)
        if !warnings.isEmpty {
            Section {
                ForEach(warnings) { item in
                    tunnelRow(item)
                }
            } header: {
                SectionTitle("Look out for")
            }
        }

        Section {
            if route.tunnels.isEmpty {
                message("We found no tunnels along the route.")
            } else if !plus.isActive {
                PlusGate(text: NSLocalizedString("Tap a tunnel to see its status. See all of them at once with **Stengt tunnel+**", comment: "Gate on the tunnels along a route")) {
                    showPlus = true
                }
                .plainRow()
            }
            ForEach(route.tunnels) { item in
                tunnelRow(item)
            }
            Text("The list may be incomplete, and Apple Maps may already avoid closed roads. Follow the signs and signals on the road.")
                .font(.footnote)
                .foregroundStyle(Theme.muted)
                .plainRow()
        } header: {
            SectionTitle("Tunnels along the route")
        }
    }

    private func tunnelRow(_ item: RouteTunnel) -> some View {
        let status = plus.isActive ? store.status(for: item.tunnel.slug) : nil
        return NavigationLink(value: item.tunnel.slug) {
            TunnelRow(tunnel: item.tunnel, status: status, detail: status.flatMap(detail), distance: item.along)
        }
        .listRowBackground(Theme.surface)
    }

    /// With Stengt tunnel+: the tunnels where something is going on, which are easy to miss in a long list.
    private func noted(_ route: PlannedRoute) -> [RouteTunnel] {
        guard plus.isActive else { return [] }
        return route.tunnels.filter { item in
            let status = store.status(for: item.tunnel.slug)
            return status.kind != .unknown && status.kind != .loading && detail(status) != nil
        }
    }

    /// What is going on in the tunnel. Nil when it is open and nothing is planned for the next day.
    private func detail(_ status: TunnelStatus) -> String? {
        if status.kind == .open {
            guard let next = status.nextPlanned, next.timeIntervalSince(store.clock) <= StatusRules.todayWindow else { return nil }
        }
        return status.detail
    }

    /// One of the routes Apple Maps suggests: a button when there are several to choose from.
    @ViewBuilder
    private func routeRow(_ route: PlannedRoute, isSelected: Bool) -> some View {
        if planner.routes.count > 1 {
            Button {
                planner.selected = route.id
            } label: {
                routeLabel(route, isSelected: isSelected)
            }
            .buttonStyle(.borderless)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
        } else {
            routeLabel(route, isSelected: nil)
        }
    }

    private func routeLabel(_ route: PlannedRoute, isSelected: Bool?) -> some View {
        let time = Duration.seconds(route.travelTime).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
        var facts = [String(format: NSLocalizedString("Tunnels: %lld", comment: "How many tunnels a route has"), route.tunnels.count)]
        if plus.isActive {
            let closed = route.tunnels.filter { store.status(for: $0.tunnel.slug).isClosed }.count
            if closed > 0 {
                facts.append(String(format: NSLocalizedString("closed or partly closed: %lld", comment: "How many tunnels on a route are closed"), closed))
            }
        }
        return HStack(spacing: 12) {
            if let isSelected {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isSelected ? Theme.link : Theme.muted)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: [route.name, time, Geo.distanceText(route.distance)].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.headline)
                    .foregroundStyle(Theme.text)
                Text(verbatim: facts.joined(separator: " · "))
                    .font(.subheadline)
                    .foregroundStyle(Theme.muted)
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// The route and its tunnels on a small map, to look at only.
private struct RouteMap: View {
    var route: PlannedRoute

    @ObservedObject private var store = TunnelStore.shared
    @ObservedObject private var plus = PlusStore.shared

    var body: some View {
        let line = route.points.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) }
        Map(initialPosition: .rect(bounds), interactionModes: []) {
            MapPolyline(coordinates: line)
                .stroke(Theme.link, lineWidth: 5)
            ForEach(route.tunnels) { item in
                Annotation(coordinate: CLLocationCoordinate2D(latitude: item.tunnel.lat ?? 0, longitude: item.tunnel.lon ?? 0), anchor: .center) {
                    Circle()
                        .fill(tint(item.tunnel))
                        .frame(width: 11, height: 11)
                        .overlay(Circle().strokeBorder(.white, lineWidth: 2))
                } label: {
                    EmptyView()
                }
            }
        }
        // A new map for another route, so the camera follows.
        .id(route.id)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var bounds: MKMapRect {
        let rect = route.points.reduce(MKMapRect.null) { rect, point in
            rect.union(MKMapRect(origin: MKMapPoint(CLLocationCoordinate2D(latitude: point.lat, longitude: point.lon)), size: MKMapSize(width: 0, height: 0)))
        }
        return rect.insetBy(dx: -max(rect.width, 2000) * 0.1, dy: -max(rect.height, 2000) * 0.1)
    }

    /// As on the map: colours with Stengt tunnel+, all alike without.
    private func tint(_ tunnel: Tunnel) -> Color {
        guard plus.isActive else { return Theme.asphalt }
        let status = store.status(for: tunnel.slug)
        switch status.kind {
        case .closed, .partial, .soon, .crowd:
            return Theme.tint(status.kind)
        default:
            return Theme.asphalt
        }
    }
}

#Preview {
    RouteScreen()
}
