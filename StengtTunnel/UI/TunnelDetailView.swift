//
//  TunnelDetailView.swift
//  Stengt tunnel
//
//  One tunnel: the status, Statens vegvesen's messages and the planned
//  closures.
//

import SwiftUI

struct TunnelDetailView: View {
    let slug: String

    @ObservedObject private var store = TunnelStore.shared
    @ObservedObject private var favorites = FavoriteStore.shared
    @StateObject private var live: LiveConnection
    @Environment(\.scenePhase) private var scenePhase

    @State private var showPlus = false
    @State private var reminderDenied = false
    @State private var reminderFailed = false
    @Environment(\.openURL) private var openURL

    init(slug: String) {
        self.slug = slug
        _live = StateObject(wrappedValue: LiveConnection(slug: slug))
    }

    /// Reactions are live only for tunnels in the register, and only while the screen is in front.
    private var wantsLive: Bool {
        tunnel != nil && scenePhase == .active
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

                LiveCard(live: live)

                if status.degraded, let note = store.sourceNote {
                    Notice(text: note)
                }
                if status.kind != .crowd, status.reportCount > 0 {
                    reportNote(status)
                }

                if status.isClosed {
                    ongoing
                }
                messages
                planned
                about

                AdSlot(size: .rectangle)

                Text("Not an official service. The status is derived from Statens vegvesen's traffic messages. Follow the signs and signals on the road.")
                    .font(.footnote)
                    .foregroundStyle(Theme.muted)
            }
            .padding(16)
        }
        .defaultScrollAnchor(DebugLaunch.reminder == nil ? nil : .bottom)
        .background(Theme.background)
        .navigationTitle(Text(verbatim: name))
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Theme.skyTop, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .refreshable {
            await store.refreshNow(messagesFor: slug)
        }
        .task(id: slug) {
            await store.loadMessages(for: slug)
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
        if !windows.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text("Planned closures")
                    .font(.title3.weight(.heavy))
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
                }
                .foregroundStyle(Theme.text)
                .card()
            }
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
