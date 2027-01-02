//
//  TunnelIntents.swift
//  Stengt tunnel
//
//  What Siri, Spotlight and the Shortcuts app can ask: the status of one
//  tunnel, and of the saved ones. Both answer without opening the app.
//

import AppIntents

struct TunnelEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Tunnel"
    static var defaultQuery = TunnelQuery()

    /// The address in the register. Shortcuts that people make keep it.
    var id: String
    var name: String
    /// "E134 · Frogn", which tells tunnels with the same name apart.
    var place: String

    var displayRepresentation: DisplayRepresentation {
        place.isEmpty
            ? DisplayRepresentation(title: "\(name)")
            : DisplayRepresentation(title: "\(name)", subtitle: "\(place)")
    }

    init(_ tunnel: Tunnel) {
        id = tunnel.slug
        name = tunnel.name
        place = tunnel.subtitle
    }

    init(_ favorite: Favorite) {
        id = favorite.urlFriendly
        name = favorite.roadName
        place = ""
    }
}

struct TunnelQuery: EntityStringQuery {
    /// An app can have 1000 phrases in all, and each of these counts once for every phrase with a tunnel in it.
    private static let maxSuggested = 50
    private static let maxMatches = 20

    @MainActor
    func entities(for identifiers: [String]) async throws -> [TunnelEntity] {
        await TunnelStore.shared.loadRegisterIfMissing()
        return identifiers.compactMap { entity($0) }
    }

    /// The saved tunnels: the ones Siri knows by name, and the first choices in the Shortcuts app.
    @MainActor
    func suggestedEntities() async throws -> [TunnelEntity] {
        FavoriteStore.shared.favorites.prefix(Self.maxSuggested).compactMap { entity($0.urlFriendly) }
    }

    /// Any tunnel, when Siri has asked which one. Saved tunnels first.
    @MainActor
    func entities(matching string: String) async throws -> [TunnelEntity] {
        await TunnelStore.shared.loadRegisterIfMissing()
        let found = TunnelSearch.named(TunnelStore.shared.tunnels, query: string)
        let favorites = FavoriteStore.shared
        let sorted = found.filter { favorites.contains($0.slug) } + found.filter { !favorites.contains($0.slug) }
        return sorted.prefix(Self.maxMatches).map { TunnelEntity($0) }
    }

    @MainActor
    private func entity(_ slug: String) -> TunnelEntity? {
        if let tunnel = TunnelStore.shared.tunnel(slug) {
            return TunnelEntity(tunnel)
        }
        return FavoriteStore.shared.favorites.first { $0.urlFriendly == slug }.map { TunnelEntity($0) }
    }
}

struct CheckMyTunnelsIntent: AppIntent {
    static var title: LocalizedStringResource = "Check my tunnels"
    static var description = IntentDescription("Says which of your saved tunnels are open and closed right now.")

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog & ShowsSnippetView {
        let answer = await SiriAnswer.mine()
        return .result(value: answer.full, dialog: answer.dialog, view: SiriAnswerView(answer: answer))
    }
}

/// Free for every tunnel, as on the tunnel's own screen.
struct CheckTunnelIntent: AppIntent {
    static var title: LocalizedStringResource = "Check a tunnel"
    static var description = IntentDescription("Says whether a tunnel is open or closed right now.")

    @Parameter(title: "Tunnel", requestValueDialog: "Which tunnel?")
    var tunnel: TunnelEntity

    static var parameterSummary: some ParameterSummary {
        Summary("Check \(\.$tunnel)")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog & ShowsSnippetView {
        let answer = await SiriAnswer.one(slug: tunnel.id, name: tunnel.name)
        return .result(value: answer.full, dialog: answer.dialog, view: SiriAnswerView(answer: answer))
    }
}

/// The phrases, translated in `AppShortcuts.xcstrings`. Each must have the name of the app in it.
struct TunnelShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: CheckMyTunnelsIntent(),
                    phrases: [
                        "Ask \(.applicationName) about my tunnels",
                        "Check my tunnels in \(.applicationName)",
                        "Are my tunnels open in \(.applicationName)",
                    ],
                    shortTitle: "My tunnels",
                    systemImageName: "star")
        AppShortcut(intent: CheckTunnelIntent(),
                    phrases: [
                        "Ask \(.applicationName) about \(\.$tunnel)",
                        "Check \(\.$tunnel) in \(.applicationName)",
                        "Is \(\.$tunnel) closed in \(.applicationName)",
                        "Check a tunnel in \(.applicationName)",
                    ],
                    shortTitle: "Check a tunnel",
                    systemImageName: "road.lanes")
    }
}
