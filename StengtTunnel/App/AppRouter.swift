//
//  AppRouter.swift
//  Stengt tunnel
//
//  Opens a tunnel's own screen from outside the screens, such as from a
//  notification.
//

import Foundation

@MainActor
final class AppRouter: ObservableObject {
    static let shared = AppRouter()

    /// The tab in front: 0 tunnels, 1 map, 2 Stengt tunnel+, 3 route.
    @Published var tab = DebugLaunch.tab
    /// A tunnel to open. The first screen takes it and sets it back to nil.
    @Published var tunnel: String?

    private init() {}

    func open(_ slug: String) {
        tab = 0
        tunnel = slug
    }
}
