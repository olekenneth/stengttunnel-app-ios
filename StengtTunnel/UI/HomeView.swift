//
//  HomeView.swift
//  Stengt tunnel
//
//  The first screen: search, your tunnels, and what is closed now.
//

import AppIntents
import SwiftUI

enum SortOption: Hashable {
    case name, distance
}

struct HomeView: View {
    @ObservedObject private var store = TunnelStore.shared
    @ObservedObject private var favorites = FavoriteStore.shared
    @ObservedObject private var plus = PlusStore.shared
    @ObservedObject private var location = LocationManager.shared
    @ObservedObject private var router = AppRouter.shared
    @ObservedObject private var pulse = PulseStore.shared
    @Environment(\.scenePhase) private var scenePhase

    @State private var path: [String] = DebugLaunch.tunnel.map { [$0] } ?? []
    @State private var searchText = DebugLaunch.search ?? ""
    @State private var isSearching = false
    @State private var sort: SortOption = DebugLaunch.sortByDistance ? .distance : .name
    @State private var showPlus = false
    @State private var showLong = false
    /// Until the tip about Siri is closed.
    @AppStorage("showsSiriTip") private var showsSiriTip = true

    var body: some View {
        NavigationStack(path: $path) {
            List {
                if showsSearch {
                    searchResults
                } else {
                    home
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle(Text("Stengt tunnel"))
            .toolbarTitleDisplayMode(.inlineLarge)
            .toolbarBackground(Theme.skyTop, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .searchable(text: $searchText, isPresented: $isSearching,
                        placement: .navigationBarDrawer(displayMode: .always),
                        prompt: Text("Search for a tunnel"))
            .autocorrectionDisabled()
            .refreshable {
                await store.refresh()
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                LaneDivider()
            }
            .toolbar {
                if favorites.favorites.count > 1 && !showsSearch {
                    ToolbarItem(placement: .topBarTrailing) {
                        EditButton()
                    }
                }
            }
            .navigationDestination(for: String.self) { slug in
                TunnelDetailView(slug: slug)
            }
            .sheet(isPresented: $showPlus) {
                PlusSheet()
            }
        }
        .tint(Theme.onSky)
        .task(id: followsPulse) {
            if followsPulse { await pulse.follow() }
        }
        .onChange(of: router.tunnel, initial: true) { _, slug in
            guard let slug else { return }
            path = [slug]
            router.tunnel = nil
        }
        .onAppear {
            if sort == .distance {
                location.updateLocation()
            }
        }
    }

    private var followsPulse: Bool {
        scenePhase == .active && path.isEmpty && !favorites.favorites.isEmpty
    }

    private var showsSearch: Bool {
        isSearching || !searchText.isEmpty
    }

    // MARK: - Home

    @ViewBuilder
    private var home: some View {
        Section {
            if !store.tunnels.isEmpty {
                Text(String(format: NSLocalizedString("Status for %lld tunnels in Norway, from Statens vegvesen's messages.", comment: "Introduction"), store.tunnels.count))
                    .font(.subheadline)
                    .foregroundStyle(Theme.muted)
                    .plainRow()
            }
            if let note = store.sourceNote {
                Notice(text: note)
                    .plainRow()
            }
        }

        Section {
            if favorites.favorites.isEmpty {
                emptyFavorites
                    .plainRow()
            } else {
                ForEach(Array(favorites.favorites.enumerated()), id: \.element.urlFriendly) { index, favorite in
                    favoriteCard(favorite, index: index)
                        .plainRow()
                }
                .onDelete { favorites.remove(atOffsets: $0) }
                .onMove { favorites.move(fromOffsets: $0, toOffset: $1) }

                let locked = FavoriteRules.lockedCount(count: favorites.favorites.count, hasPlus: plus.isActive)
                if locked > 0 {
                    PlusGate(text: String(format: NSLocalizedString("You see the first tunnel in the list. See all %lld at once with **Stengt tunnel+**", comment: "Gate under the saved tunnels"), favorites.favorites.count)) {
                        showPlus = true
                    }
                    .plainRow()
                }
                if showsSiriTip {
                    // Empty in a build without a signing team, as in CI: iOS does not register its shortcuts.
                    SiriTipView(intent: CheckMyTunnelsIntent(), isVisible: $showsSiriTip)
                        .plainRow()
                }
            }
        } header: {
            SectionTitle("Your tunnels")
        }

        if !plus.isActive {
            Section {
                PlusTeaser { showPlus = true }
                    .plainRow()
                AdSlot(size: .rectangle)
                    .plainRow()
            }
        }

        closedSections
    }

    @ViewBuilder
    private func favoriteCard(_ favorite: Favorite, index: Int) -> some View {
        let tunnel = store.tunnel(favorite.urlFriendly)
        let name = tunnel?.name ?? favorite.roadName
        if FavoriteRules.isUnlocked(index: index, hasPlus: plus.isActive) {
            StatusCard(name: name, status: store.status(for: favorite.urlFriendly),
                       pulse: pulse.tunnels[favorite.urlFriendly])
                .background(
                    // A link without the list's own disclosure arrow.
                    NavigationLink(value: favorite.urlFriendly) { EmptyView() }.opacity(0)
                )
        } else {
            Button {
                showPlus = true
            } label: {
                StatusCard(name: name, status: .locked)
            }
            .buttonStyle(.plain)
        }
    }

    private var emptyFavorites: some View {
        Button {
            isSearching = true
        } label: {
            VStack(spacing: 6) {
                Image(systemName: "star")
                    .font(.title)
                    .foregroundStyle(Theme.star)
                Text("No saved tunnels")
                    .font(.headline)
                    .foregroundStyle(Theme.text)
                Text("Search for a tunnel and tap the star to see its status here.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.muted)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .card()
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var closedSections: some View {
        let closed = store.closedNow()
        if store.snapshot != nil {
            Section {
                if closed.fresh.isEmpty {
                    Text("No new closures right now.")
                        .font(.subheadline)
                        .foregroundStyle(Theme.muted)
                        .plainRow()
                } else if plus.isActive {
                    ForEach(closed.fresh) { item in
                        closedRow(item)
                    }
                } else {
                    PlusGate(text: NSLocalizedString("See which tunnels are closed with **Stengt tunnel+**", comment: "Gate on the list of closed tunnels")) {
                        showPlus = true
                    }
                    .plainRow()
                }
            } header: {
                SectionTitle("Closed now", count: closed.fresh.count)
            }

            if !closed.long.isEmpty && plus.isActive {
                Section {
                    DisclosureGroup(isExpanded: $showLong) {
                        ForEach(closed.long) { item in
                            closedRow(item)
                        }
                    } label: {
                        Text(String(format: NSLocalizedString("Long-term closures, winter closures and roadworks (%lld)", comment: "Section title"), closed.long.count))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.text)
                    }
                    .listRowBackground(Theme.surface)
                }
            }
        }
    }

    private func closedRow(_ item: ClosedTunnel) -> some View {
        NavigationLink(value: item.tunnel.slug) {
            TunnelRow(tunnel: item.tunnel, status: item.status, detail: item.status.detail)
        }
        .listRowBackground(Theme.surface)
    }

    // MARK: - Search

    private var results: [(tunnel: Tunnel, distance: Double?)] {
        let matches = TunnelSearch.filter(store.tunnels, query: searchText)
        let withDistance = matches.map { (tunnel: $0, distance: location.distance(to: $0)) }
        guard sort == .distance, location.location != nil else { return withDistance }
        return withDistance.sorted { ($0.distance ?? .greatestFiniteMagnitude) < ($1.distance ?? .greatestFiniteMagnitude) }
    }

    @ViewBuilder
    private var searchResults: some View {
        Section {
            Picker("Sort by", selection: $sort) {
                Text("Name").tag(SortOption.name)
                Text("Distance").tag(SortOption.distance)
            }
            .pickerStyle(.segmented)
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
            .onChange(of: sort) { _, newValue in
                if newValue == .distance {
                    location.updateLocation()
                }
            }
            if sort == .distance && location.denied {
                Text("Allow access to your location in Settings to sort by distance.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.muted)
                    .listRowBackground(Color.clear)
            }
        }

        Section {
            let rows = results
            if store.tunnels.isEmpty {
                Group {
                    if store.failed {
                        Text("Could not load the tunnels. Pull down to try again.")
                    } else {
                        Text("Loading tunnels. Please wait...")
                    }
                }
                .font(.headline)
                .listRowBackground(Color.clear)
            } else if rows.isEmpty {
                Text("No result")
                    .font(.headline)
                    .listRowBackground(Color.clear)
            }
            ForEach(rows, id: \.tunnel.slug) { row in
                HStack(spacing: 4) {
                    TunnelRow(tunnel: row.tunnel,
                              status: plus.isActive ? store.status(for: row.tunnel.slug) : nil,
                              distance: sort == .distance ? row.distance : nil)
                        .background(
                            NavigationLink(value: row.tunnel.slug) { EmptyView() }.opacity(0)
                        )
                    FavoriteButton(slug: row.tunnel.slug, name: row.tunnel.name, style: .icon) {
                        showPlus = true
                    }
                }
                .listRowBackground(Theme.surface)
            }
        }
    }
}

// MARK: - Pieces

/// Saves or removes a tunnel. Asks for Stengt tunnel+ when the free tunnel is used.
struct FavoriteButton: View {
    enum Style {
        case icon, labelled
    }

    var slug: String
    var name: String
    var style: Style
    var needsPlus: () -> Void

    @ObservedObject private var favorites = FavoriteStore.shared
    @ObservedObject private var plus = PlusStore.shared

    var body: some View {
        switch style {
        case .icon:
            Button(action: toggle) {
                Image(systemName: saved ? "star.fill" : "star")
                    .font(.title3)
                    .foregroundStyle(saved ? Theme.star : Theme.muted)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(saved ? Text("Remove from your tunnels") : Text("Save to your tunnels"))
        case .labelled:
            Button(action: toggle) {
                Label {
                    if saved {
                        Text("Saved")
                    } else {
                        Text("Save")
                    }
                } icon: {
                    Image(systemName: saved ? "star.fill" : "star")
                        .foregroundStyle(saved ? Theme.star : Theme.text)
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(ActionButtonStyle())
        }
    }

    private var saved: Bool {
        favorites.contains(slug)
    }

    private func toggle() {
        if saved {
            favorites.remove(slug: slug)
        } else if !favorites.add(slug: slug, name: name, hasPlus: plus.isActive) {
            needsPlus()
        }
    }
}

struct SectionTitle: View {
    var title: LocalizedStringKey
    var count: Int?

    init(_ title: LocalizedStringKey, count: Int? = nil) {
        self.title = title
        self.count = count
    }

    var body: some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.title3.weight(.heavy))
                .foregroundStyle(Theme.text)
            if let count, count > 0 {
                Text(verbatim: "\(count)")
                    .font(.footnote.weight(.heavy))
                    .monospacedDigit()
                    .padding(.horizontal, 9)
                    .padding(.vertical, 2)
                    .foregroundStyle(.white)
                    .background(Theme.badgeRed, in: Capsule())
            }
        }
        .textCase(nil)
        .padding(.top, 6)
    }
}

/// A caveat on a green field: the source is down, or reports that are not confirmed.
struct Notice: View {
    var text: String

    var body: some View {
        Text(text)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Theme.noticeText)
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.noticeBackground, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
    }
}

struct PlusTeaser: View {
    var action: () -> Void

    private static let texts = [
        "Want to get rid of ads? Get Stengt tunnel+",
        "Stengt tunnel+ has no ads and shows all your tunnels",
        "See what is closed now with Stengt tunnel+",
    ]
    @State private var text = PlusTeaser.texts.randomElement() ?? PlusTeaser.texts[0]

    var body: some View {
        Button(action: action) {
            Text(LocalizedStringKey(text))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.link)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
    }
}

extension View {
    /// A list row without the list's own background, separators and wide insets.
    func plainRow() -> some View {
        self
            .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
    }
}

#Preview {
    HomeView()
}
