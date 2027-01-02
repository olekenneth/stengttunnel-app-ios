//
//  TunnelExtrasLoader.swift
//  Stengt tunnel
//
//  Fetches what the tunnel's screen shows under the status: detours, tunnels
//  nearby and the history. They come from files on stengttunnel.no that are
//  built once an hour. Whatever cannot be fetched is left out, and the
//  status never waits for it.
//

import Foundation

@MainActor
final class TunnelExtrasLoader: ObservableObject {
    @Published private(set) var extras: TunnelExtras?
    @Published private(set) var history: ClosureHistory?

    private let slug: String

    init(slug: String) {
        self.slug = slug
    }

    /// What is already on the screen stays when a new fetch fails.
    func load() async {
        guard let extras = await WebsiteFiles.extras(slug: slug) else { return }
        self.extras = extras
        guard let county = extras.countySlug,
              let history = await WebsiteFiles.history(slug: slug, county: county) else { return }
        self.history = history
    }
}

private enum WebsiteFiles {
    private struct Home: Decodable {
        var seriesStart: String
    }

    /// Follows the files' own Cache-Control and ETag, so a list that has not changed is not fetched again.
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 15
        configuration.urlCache = URLCache(memoryCapacity: 2_000_000, diskCapacity: 20_000_000)
        return URLSession(configuration: configuration)
    }()

    private static func get(_ path: String) async -> Data? {
        guard let url = URL(string: "https://stengttunnel.no" + path) else { return nil }
        do {
            let (data, response) = try await session.data(from: url)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
            return data
        } catch {
            print("Could not fetch \(path): \(error.localizedDescription)")
            return nil
        }
    }

    private static func escaped(_ part: String) -> String {
        part.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? part
    }

    static func extras(slug: String) async -> TunnelExtras? {
        guard let data = await get("/data/t/" + escaped(slug) + ".json") else { return nil }
        return try? CoreJSON.decoder().decode(TunnelExtras.self, from: data)
    }

    static func history(slug: String, county: String) async -> ClosureHistory? {
        async let home = get("/data/home.json")
        async let list = get("/nedlasting/fylke/" + escaped(county) + "/stenginger.csv")
        guard let homeData = await home, let csv = await list,
              let start = try? JSONDecoder().decode(Home.self, from: homeData).seriesStart,
              let since = ClosureHistory.day(start),
              let closures = PastClosure.read(csv: csv, slug: slug) else { return nil }
        return ClosureHistory(closures, since: since, now: Date())
    }
}
