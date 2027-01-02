//
//  TunnelStore.swift
//  Stengt tunnel
//
//  The register of tunnels and their live status. Polls while the app (or
//  CarPlay) is in use.
//

import Foundation
import SwiftUI

struct ClosedTunnel: Identifiable {
    let tunnel: Tunnel
    let status: TunnelStatus

    var id: String { tunnel.slug }
}

@MainActor
final class TunnelStore: ObservableObject {
    static let shared = TunnelStore()

    /// Every tunnel, by name.
    @Published private(set) var tunnels: [Tunnel] = []
    @Published private(set) var snapshot: NowSnapshot?
    /// Moves on every refresh, so the status is derived again as time passes.
    @Published private(set) var clock = Date()
    /// The last fetch of the live status failed.
    @Published private(set) var failed = false
    @Published private(set) var isRefreshing = false
    /// Message texts (and the old status) per tunnel, loaded when needed.
    @Published private(set) var legacy: [String: LegacyStatus] = [:]

    private(set) var bySlug: [String: Tunnel] = [:]

    private let api = APIClient.shared
    private let refreshInterval: TimeInterval = 60
    private let siriTimeout: TimeInterval = 8
    private let registerMaxAge: TimeInterval = 6 * 60 * 60
    private var registerCheckedAt: Date?
    private var users = Set<String>()
    private var polling: Task<Void, Never>?
    private var resolving = Set<String>()
    /// Favourites that the register does not have; their status comes from the old API.
    private var orphans = Set<String>()
    /// Tunnels whose screen is open, and how many screens: their messages follow every refresh.
    private var watched: [String: Int] = [:]

    private init() {
        if let cached = Self.readCache() {
            setRegister(cached.tunnels)
        }
    }

    // MARK: - Polling

    /// Starts polling for `user` ("phone", "carplay"). Stops when nobody is left.
    func retain(_ user: String) {
        users.insert(user)
        guard polling == nil else {
            Task { await refresh() }
            return
        }
        polling = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refresh()
                try? await Task.sleep(nanoseconds: UInt64((self?.refreshInterval ?? 60) * 1_000_000_000))
            }
        }
    }

    func release(_ user: String) {
        users.remove(user)
        if users.isEmpty {
            polling?.cancel()
            polling = nil
        }
    }

    func refresh() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }

        async let register: Void = refreshRegisterIfNeeded()
        do {
            snapshot = try await api.now()
#if DEBUG
            if let slug = DebugLaunch.reminder {
                snapshot?.response.tunnels[slug, default: TunnelNow()].planned = DebugLaunch.madeUpClosures()
            }
#endif
            failed = false
        } catch {
            failed = true
            print("Could not fetch the status: \(error.localizedDescription)")
        }
        await register
        clock = Date()
        if !failed, let snapshot {
            await ReminderStore.shared.reconcile(with: snapshot)
        }
        // The messages come from another route than the status; without this they stay as they were when
        // the screen was opened, also after the closure is over.
        for slug in watched.keys where !orphans.contains(slug) {
            await loadMessages(for: slug)
        }
        await reconcileFavorites()
    }

    // MARK: - Register

    private func setRegister(_ list: [Tunnel]) {
        tunnels = TunnelSearch.sortedByName(list)
        bySlug = Dictionary(list.map { ($0.slug, $0) }, uniquingKeysWith: { first, _ in first })
    }

    private func refreshRegisterIfNeeded() async {
        if let checked = registerCheckedAt, Date().timeIntervalSince(checked) < registerMaxAge, !tunnels.isEmpty {
            return
        }
        let etag = tunnels.isEmpty ? nil : UserDefaults.standard.string(forKey: "tunnelsETag")
        do {
            if let result = try await api.tunnels(etag: etag), !result.list.tunnels.isEmpty {
                setRegister(result.list.tunnels)
                Self.writeCache(result.list)
                UserDefaults.standard.set(result.etag, forKey: "tunnelsETag")
            }
            registerCheckedAt = Date()
        } catch {
            print("Could not fetch the tunnels: \(error.localizedDescription)")
        }
    }

    private static var cacheURL: URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent("tunnels.json")
    }

    private static func readCache() -> TunnelList? {
        guard let url = cacheURL, let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(TunnelList.self, from: data)
    }

    private static func writeCache(_ list: TunnelList) {
        guard let url = cacheURL, let data = try? JSONEncoder().encode(list) else { return }
        try? data.write(to: url, options: .atomic)
    }

    // MARK: - Status

    func tunnel(_ slug: String) -> Tunnel? {
        bySlug[slug]
    }

    func now(for slug: String) -> TunnelNow? {
        snapshot?.response.tunnels[slug]
    }

    func status(for slug: String) -> TunnelStatus {
#if DEBUG
        if slug == DebugLaunch.closed {
            let accident = OpenEvent(kind: "unplanned", scope: "whole", causeLabel: "Ulykke", start: clock.addingTimeInterval(-1800))
            return StatusRules.derive(TunnelNow(open: [accident]), asOf: clock, now: clock)
        }
#endif
        // A favourite from the old API that the register does not have.
        if bySlug[slug] == nil, !tunnels.isEmpty, snapshot?.response.tunnels[slug] == nil {
            if let old = legacy[slug] {
                return .legacy(old.status)
            }
            return orphans.contains(slug) || failed ? .unknown(asOf: nil) : .loading
        }
        guard let snapshot else {
            return failed ? .unknown(asOf: nil) : .loading
        }
        var status = StatusRules.derive(snapshot.response.tunnels[slug],
                                        asOf: snapshot.effectiveAsOf,
                                        sourceDown: snapshot.response.source?.isDown ?? false,
                                        now: clock)
        // Shown as "Status per 14:05": the server's own time.
        status.asOf = snapshot.response.asOf
        return status
    }

    // MARK: - For Siri

    /// Loads the register when there is none on the device, as when Siri is used before the app is opened.
    func loadRegisterIfMissing() async {
        if tunnels.isEmpty {
            await refreshRegisterIfNeeded()
        }
    }

    /// The status right now, fetched if the last answer is more than a minute old. Gives up sooner than
    /// `refresh`, since someone is waiting for Siri. What is not known is unknown, never open.
    func statusForSiri(_ slugs: [String]) async -> [String: TunnelStatus] {
        await loadRegisterIfMissing()
        let isRecent = snapshot.map { Date().timeIntervalSince($0.fetchedAt) < refreshInterval } ?? false
        if !isRecent {
            do {
                snapshot = try await api.now(timeout: siriTimeout)
                failed = false
            } catch {
                failed = true
                print("Could not fetch the status: \(error.localizedDescription)")
            }
        }
        clock = Date()

        var result: [String: TunnelStatus] = [:]
        for slug in slugs {
            if bySlug[slug] != nil || snapshot?.response.tunnels[slug] != nil {
                let current = status(for: slug)
                result[slug] = current.kind == .loading ? .unknown(asOf: nil) : current
            } else if !failed, let old = try? await api.legacy(slug: slug, timeout: siriTimeout) {
                // A favourite the register does not have.
                result[slug] = .legacy(old.status)
            } else {
                result[slug] = .unknown(asOf: nil)
            }
        }
        return result
    }

    /// Tunnels that are closed or partly closed now: fresh closures (newest first), and the long-running ones.
    func closedNow() -> (fresh: [ClosedTunnel], long: [ClosedTunnel]) {
        guard let snapshot else { return ([], []) }
        var fresh: [ClosedTunnel] = []
        var long: [ClosedTunnel] = []
        for slug in snapshot.response.tunnels.keys {
            guard let tunnel = bySlug[slug] else { continue }
            let current = status(for: slug)
            guard current.isClosed else { continue }
            if current.long {
                long.append(ClosedTunnel(tunnel: tunnel, status: current))
            } else {
                fresh.append(ClosedTunnel(tunnel: tunnel, status: current))
            }
        }
        fresh.sort { ($0.status.startedAt ?? .distantPast) > ($1.status.startedAt ?? .distantPast) }
        long.sort { $0.tunnel.name < $1.tunnel.name }
        return (fresh, long)
    }

    /// The caveat when Statens vegvesen's feed is down, or nil.
    var sourceNote: String? {
        guard let snapshot, snapshot.response.source?.isDown == true,
              StatusRules.isDegraded(asOf: snapshot.effectiveAsOf, now: clock, sourceDown: true) else { return nil }
        return StatusText.current.sourceNote(asOf: snapshot.response.asOf, now: clock)
    }

    // MARK: - Messages and tunnels from the old API

    /// Keeps the messages of `slug` fresh for as long as its screen is open.
    func watchMessages(_ slug: String) {
        watched[slug, default: 0] += 1
    }

    func unwatchMessages(_ slug: String) {
        guard let count = watched[slug] else { return }
        watched[slug] = count > 1 ? count - 1 : nil
    }

    /// A refresh the user asked for: the status and the messages of `slug`. Runs in a task of its own, since
    /// SwiftUI cancels the task of `.refreshable` when the view is drawn again, and the status arriving does that.
    func refreshNow(messagesFor slug: String) async {
        await Task { @MainActor in
            let alreadyRunning = isRefreshing
            await refresh()
            // `refresh` loads the messages of the open screens itself, unless one was already running.
            if alreadyRunning || watched[slug] == nil || orphans.contains(slug) {
                await loadMessages(for: slug)
            }
        }.value
    }

    /// Statens vegvesen's messages for one tunnel.
    func loadMessages(for slug: String) async {
        do {
            legacy[slug] = try await api.legacy(slug: slug)
        } catch {
            print("Could not fetch the messages: \(error.localizedDescription)")
        }
    }

    /// Favourites saved by earlier versions can have an address the register does not have. Tunnels that
    /// have moved follow to the new address; the others keep their status from the old API.
    private func reconcileFavorites() async {
        guard !tunnels.isEmpty else { return }
        let favorites = FavoriteStore.shared
        for favorite in favorites.favorites {
            let slug = favorite.urlFriendly
            guard bySlug[slug] == nil else { continue }
            if orphans.contains(slug) {
                await loadMessages(for: slug)
                continue
            }
            guard !resolving.contains(slug) else { continue }
            resolving.insert(slug)
            defer { resolving.remove(slug) }
            do {
                switch try await api.resolve(slug: slug) {
                case .found(let tunnel):
                    if bySlug[tunnel.slug] == nil {
                        bySlug[tunnel.slug] = tunnel
                    }
                    if tunnel.slug != slug {
                        favorites.rename(slug: slug, to: tunnel.slug, name: tunnel.name)
                    }
                case .gone:
                    orphans.insert(slug)
                    await loadMessages(for: slug)
                }
            } catch {
                print("Could not look up \(slug): \(error.localizedDescription)")
            }
        }
    }
}
