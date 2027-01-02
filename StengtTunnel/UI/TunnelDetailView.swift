//
//  TunnelDetailView.swift
//  Stengt tunnel
//
//  One tunnel: the status, Statens vegvesen's messages, the planned
//  closures, detours, the history and the tunnels nearby.
//

import SwiftUI

struct TunnelDetailView: View {
    let slug: String

    @ObservedObject private var store = TunnelStore.shared
    @ObservedObject private var favorites = FavoriteStore.shared
    @ObservedObject private var plus = PlusStore.shared
    @StateObject private var live: LiveConnection
    @StateObject private var more: TunnelExtrasLoader
    @Environment(\.scenePhase) private var scenePhase

    @State private var showPlus = false
    @State private var reminderDenied = false
    @State private var reminderFailed = false
    @Environment(\.openURL) private var openURL

    init(slug: String) {
        self.slug = slug
        _live = StateObject(wrappedValue: LiveConnection(slug: slug))
        _more = StateObject(wrappedValue: TunnelExtrasLoader(slug: slug))
    }

    /// Reactions are live only for tunnels in the register, and only while the screen is in front.
    private var wantsLive: Bool {
        // Not `.active`: the question about the position makes the app inactive for a moment.
        tunnel != nil && scenePhase != .background
    }

    private var sight: QueueMarker.Sight {
        let status = store.status(for: slug)
        guard !store.failed, !status.degraded else { return .unclear }
        if status.isClosed { return .closed }
        return status.kind == .open ? .open : .unclear
    }

    private var tunnel: Tunnel? { store.tunnel(slug) }

    private var name: String {
        tunnel?.name ?? favorites.favorites.first { $0.urlFriendly == slug }?.roadName ?? slug
    }

    var body: some View {
        let status = store.status(for: slug)
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                StatusPanel(status: status, refreshing: store.isRefreshing)

                actions(status)

                LiveCard(live: live, lat: tunnel?.lat, lon: tunnel?.lon, tunnelClosed: status.isClosed)

                if status.degraded, let note = store.sourceNote {
                    Notice(text: note)
                }
                if status.kind != .crowd, status.reportCount > 0 {
                    reportNote(status)
                }

                if status.isClosed {
                    ongoing
                    detours
                }
                messages
                planned
                about

                AdSlot(size: .rectangle)

                if let history = more.history {
                    DurationCard(name: name, history: history, now: store.clock)
                    FrequencyCard(name: name, history: history, now: store.clock)
                }
                nearby

                Text("Not an official service. The status is derived from Statens vegvesen's traffic messages. Follow the signs and signals on the road.")
                    .font(.footnote)
                    .foregroundStyle(Theme.muted)
            }
            .padding(16)
        }
        .defaultScrollAnchor(DebugLaunch.scroll.map { UnitPoint(x: 0.5, y: $0) })
        .background(Theme.background)
        .navigationTitle(Text(verbatim: name))
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Theme.skyTop, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .refreshable {
            await store.refreshNow(messagesFor: slug)
            // In a task of its own, as in `refreshNow`.
            await Task { await more.load() }.value
        }
        .task(id: slug) {
            await store.loadMessages(for: slug)
        }
        .task(id: slug) {
            await more.load()
        }
        .onAppear {
            store.watchMessages(slug)
        }
        .task(id: wantsLive) {
            if wantsLive {
                live.start()
            } else {
                live.stop()
            }
        }
        // Every refresh says what the status is, also when it is the same.
        .onChange(of: store.clock) {
            live.see(sight)
        }
        .onDisappear {
            store.unwatchMessages(slug)
            live.stop()
        }
        .sheet(isPresented: $showPlus) {
            PlusSheet()
        }
        .alert("Notifications are off", isPresented: $reminderDenied) {
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openNotificationSettingsURLString) {
                    openURL(url)
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Allow notifications for Stengt tunnel in Settings to be reminded before a closure.")
        }
        .alert("Could not set the reminder", isPresented: $reminderFailed) {
            Button("OK", role: .cancel) {}
        }
    }

    // MARK: - Share and save

    private func actions(_ status: TunnelStatus) -> some View {
        HStack(spacing: 12) {
            if let url = URL(string: "https://stengttunnel.no/" + slug) {
                let line = StatusRules.shareLine(name: name, status: status)
                ShareLink(item: url, subject: Text(verbatim: name), message: Text(verbatim: line),
                          preview: SharePreview(line, image: Image("App"))) {
                    Label("Share", systemImage: "square.and.arrow.up")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(ActionButtonStyle())
            }
            FavoriteButton(slug: slug, name: name, style: .labelled) {
                showPlus = true
            }
        }
    }

    private func reportNote(_ status: TunnelStatus) -> some View {
        let text: String
        if let last = status.reportsLastAt {
            text = String(format: NSLocalizedString("%lld road users report that the tunnel is closed (last at %@). Not confirmed by Statens vegvesen.", comment: "Reports below the threshold"),
                          status.reportCount, StatusText.current.clock(last))
        } else {
            text = String(format: NSLocalizedString("%lld road users report that the tunnel is closed. Not confirmed by Statens vegvesen.", comment: "Reports below the threshold"),
                          status.reportCount)
        }
        return Text(text)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Theme.text)
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
                    .strokeBorder(Theme.crowd, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
            )
    }

    // MARK: - What is closed now

    @ViewBuilder
    private var ongoing: some View {
        let events = (store.now(for: slug)?.open ?? []).filter { $0.start <= store.clock }
        if !events.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text("Closed now")
                    .font(.title3.weight(.heavy))
                ForEach(Array(events.enumerated()), id: \.offset) { _, event in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(headline(event))
                            .font(.subheadline.weight(.bold))
                            .monospacedDigit()
                        if let comment = event.comment ?? event.causeLabel, !comment.isEmpty {
                            Text(comment)
                                .font(.subheadline)
                                .foregroundStyle(Theme.muted)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
            .foregroundStyle(Theme.text)
            .card()
        }
    }

    /// "Ett løp, i retning mot Larvik · siden 1. september"
    private func headline(_ event: OpenEvent) -> String {
        var what = event.scope == "tube"
            ? NSLocalizedString("One tube", comment: "The part of a tunnel that is closed")
            : NSLocalizedString("The whole tunnel", comment: "The part of a tunnel that is closed")
        if let direction = event.directionText, !direction.isEmpty {
            what += ", " + direction
        }
        return what + " · " + StatusText.current.sinceText(event.start, now: store.clock)
    }

    // MARK: - Detours

    private var detourMap: URL? {
        more.extras?.hasDetourMap == true ? URL(string: "https://stengttunnel.no/" + slug + "/omkjoring") : nil
    }

    @ViewBuilder
    private var detours: some View {
        if let list = more.extras?.detours, !list.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text("Planned detour when the tunnel closes")
                    .font(.title3.weight(.heavy))
                ForEach(Array(list.enumerated()), id: \.offset) { _, detour in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: detour.name)
                            .font(.subheadline.weight(.bold))
                        ForEach([detour.details, detour.note ?? ""].filter { !$0.isEmpty }, id: \.self) { line in
                            Text(verbatim: line)
                                .font(.subheadline)
                                .foregroundStyle(Theme.muted)
                        }
                    }
                }
                if let detourMap {
                    Link(destination: detourMap) {
                        Label("See the detour on a map", systemImage: "map")
                    }
                    .buttonStyle(ActionButtonStyle())
                }
                Text("From Statens vegvesen's road database (NVDB). It is not certain that this detour is in use now. Follow the signs on the road.")
                    .font(.footnote)
                    .foregroundStyle(Theme.muted)
            }
            .fixedSize(horizontal: false, vertical: true)
            .foregroundStyle(Theme.text)
            .card()
        }
    }

    // MARK: - Messages from Statens vegvesen

    @ViewBuilder
    private var messages: some View {
        if let list = store.legacy[slug]?.messages, !list.isEmpty {
            VStack(alignment: .leading, spacing: 14) {
                Text("Messages from Statens vegvesen")
                    .font(.title3.weight(.heavy))
                ForEach(list) { message in
                    HStack(alignment: .top, spacing: 12) {
                        Image("Statens Vegvesen")
                            .resizable()
                            .scaledToFit()
                            .frame(width: 34, height: 34)
                            .padding(6)
                            .background(Color.white, in: Circle())
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 3) {
                            if let when = period(message) {
                                Text(when)
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(Theme.muted)
                                    .monospacedDigit()
                            }
                            Text(message.message)
                                .font(.subheadline)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
            .foregroundStyle(Theme.text)
            .card()
        }
    }

    private func period(_ message: LegacyMessage) -> String? {
        let text = StatusText.current
        switch (message.validFrom, message.validTo) {
        case let (from?, to?):
            return text.dayAndTime(from, now: store.clock).capitalizedFirst + " – " + text.dayAndTime(to, now: store.clock)
        case let (from?, nil):
            return text.dayAndTime(from, now: store.clock).capitalizedFirst
        default:
            return nil
        }
    }

    // MARK: - Planned closures

    @ViewBuilder
    private var planned: some View {
        let windows = StatusRules.upcoming(store.now(for: slug), now: store.clock).filter { $0.start > store.clock }
        // Short stops within a period: listed, but not counted as closures.
        let short = (store.now(for: slug)?.intermittent ?? []).filter { ($0.end ?? .distantFuture) > store.clock }.prefix(3)
        if !windows.isEmpty || !short.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text("Planned closures")
                    .font(.title3.weight(.heavy))
                ForEach(Array(short.enumerated()), id: \.offset) { _, window in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(StatusText.current.windowText(start: window.start, end: window.end, now: store.clock).capitalizedFirst)
                            .font(.subheadline.weight(.bold))
                            .monospacedDigit()
                        Text([NSLocalizedString("Short closures", comment: "Status title"),
                              window.directionText, window.comment.map(ClosureHistory.causeText)]
                            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                            .font(.subheadline)
                            .foregroundStyle(Theme.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                ForEach(Array(windows.prefix(8).enumerated()), id: \.offset) { _, window in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(StatusText.current.windowText(start: window.start, end: window.end, now: store.clock).capitalizedFirst)
                                .font(.subheadline.weight(.bold))
                                .monospacedDigit()
                            if window.scope == "tube" {
                                Text("One tube")
                                    .font(.footnote.weight(.heavy))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 1)
                                    .overlay(Capsule().strokeBorder(Theme.muted, lineWidth: 1.5))
                                    .foregroundStyle(Theme.muted)
                            }
                        }
                        if let direction = window.directionText, !direction.isEmpty {
                            Text(direction.capitalizedFirst)
                                .font(.subheadline)
                                .foregroundStyle(Theme.muted)
                        }
                        if let comment = window.comment, !comment.isEmpty {
                            Text(comment)
                                .font(.subheadline)
                                .foregroundStyle(Theme.muted)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        ReminderButton(slug: slug, name: name, window: window, now: store.clock) { problem in
                            switch problem {
                            case .denied: reminderDenied = true
                            case .failed: reminderFailed = true
                            }
                        }
                        .padding(.top, 6)
                    }
                }
            }
            .foregroundStyle(Theme.text)
            .card()
        }
    }

    // MARK: - About the tunnel

    @ViewBuilder
    private var about: some View {
        if let tunnel {
            let rows = facts(tunnel)
            if !rows.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("About the tunnel")
                        .font(.title3.weight(.heavy))
                    ForEach(rows, id: \.label) { fact in
                        HStack(alignment: .firstTextBaseline) {
                            Text(fact.label)
                                .foregroundStyle(Theme.muted)
                            Spacer()
                            Text(fact.value)
                                .multilineTextAlignment(.trailing)
                        }
                        .font(.subheadline)
                    }
                    if let detourMap {
                        Link(destination: detourMap) {
                            Label("See the planned detour on a map", systemImage: "map")
                                .font(.subheadline.weight(.semibold))
                                .frame(minHeight: 44)
                        }
                        .foregroundStyle(Theme.link)
                    }
                }
                .foregroundStyle(Theme.text)
                .card()
            }
        }
    }

    // MARK: - Tunnels nearby

    /// The status of other tunnels needs Stengt tunnel+, as in the search.
    @ViewBuilder
    private var nearby: some View {
        let list = (more.extras?.nearby ?? []).prefix(6).compactMap { item in
            store.tunnel(item.slug).map { (tunnel: $0, km: item.km) }
        }
        if !list.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("Tunnels nearby")
                    .font(.title3.weight(.heavy))
                ForEach(list, id: \.tunnel.slug) { item in
                    Divider()
                    NavigationLink(value: item.tunnel.slug) {
                        TunnelRow(tunnel: item.tunnel,
                                  status: plus.isActive ? store.status(for: item.tunnel.slug) : nil,
                                  distance: item.km * 1000)
                            .frame(minHeight: 44)
                    }
                    .buttonStyle(.plain)
                }
            }
            .foregroundStyle(Theme.text)
            .card()
        }
    }

    private func facts(_ tunnel: Tunnel) -> [(label: String, value: String)] {
        var facts: [(label: String, value: String)] = []
        if let road = tunnel.road, !road.isEmpty {
            facts.append((NSLocalizedString("Road", comment: "Fact about a tunnel"), road))
        }
        let place = [tunnel.municipality, tunnel.county].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
        if !place.isEmpty {
            facts.append((NSLocalizedString("Place", comment: "Fact about a tunnel"), place))
        }
        if let length = tunnel.lengthM, length > 0 {
            facts.append((NSLocalizedString("Length", comment: "Fact about a tunnel"), Geo.distanceText(length)))
        }
        if let tubes = more.extras?.tubes, tubes > 1 {
            facts.append((NSLocalizedString("Tubes", comment: "Fact about a tunnel: how many"), String(tubes)))
        }
        if let year = tunnel.openedYear {
            facts.append((NSLocalizedString("Opened", comment: "Fact about a tunnel: the year it opened"), String(year)))
        }
        return facts
    }
}

/// The buttons under the status: white, rounded, with a border.
struct ActionButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.bold))
            .foregroundStyle(Theme.text)
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.line, lineWidth: 2))
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

#Preview {
    NavigationStack {
        TunnelDetailView(slug: "oslofjordtunnelen")
    }
}
