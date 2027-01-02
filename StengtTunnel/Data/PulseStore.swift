//
//  PulseStore.swift
//  Stengt tunnel
//
//  Reads the pulse every other minute while the first screen shows saved
//  tunnels. One answer covers every tunnel, so it does not say which are
//  saved. Asking like this does not use the service's daily limit for
//  connections, which the tunnels' own screens need.
//

import Foundation

@MainActor
final class PulseStore: ObservableObject {
    static let shared = PulseStore()

    @Published private(set) var tunnels: [String: TunnelPulse] = [:]

    private let interval: TimeInterval = 120
    private var askedAt = Date.distantPast

    private init() {}

    /// Runs until the task is cancelled.
    func follow() async {
        if let slug = DebugLaunch.pulse {
            tunnels = [slug: TunnelPulse(here: 5, r: ["frustrert": 12, "venter": 4])]
            return
        }
        while !Task.isCancelled {
            let wait = interval - Date().timeIntervalSince(askedAt)
            if wait > 0 {
                try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
                continue
            }
            askedAt = Date()
            // Without an answer the cards show the status alone.
            tunnels = (try? await APIClient.shared.pulse())?.tunnels ?? [:]
        }
    }
}
