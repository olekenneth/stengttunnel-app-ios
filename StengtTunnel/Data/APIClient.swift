//
//  APIClient.swift
//  Stengt tunnel
//
//  api.stengttunnel.no: the register and the live status (/v3), and the
//  message texts from the old API.
//

import Foundation

struct APIClient {
    static let shared = APIClient()

    static let host = "https://api.stengttunnel.no"

    enum APIError: Error {
        case badStatus(Int)
        case badURL
    }

    /// What `/v3/tunnels/{slug}` says about an address the register in the app does not have.
    enum Resolution {
        /// The tunnel exists; old addresses are redirected to the current one.
        case found(Tunnel)
        /// A tunnel from the old API that the register does not have.
        case gone
    }

    private let session: URLSession
    private let decoder = CoreJSON.decoder()

    init() {
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 15
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.waitsForConnectivity = false
        session = URLSession(configuration: configuration)
    }

    private func url(_ path: String) throws -> URL {
        guard let url = URL(string: Self.host + path) else { throw APIError.badURL }
        return url
    }

    private func slugPath(_ slug: String) -> String {
        slug.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? slug
    }

    private func get(_ path: String, etag: String? = nil, timeout: TimeInterval? = nil) async throws -> (Data, HTTPURLResponse) {
        var request = URLRequest(url: try url(path))
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let etag {
            request.setValue(etag, forHTTPHeaderField: "If-None-Match")
        }
        if let timeout {
            request.timeoutInterval = timeout
        }
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw APIError.badStatus(0) }
        return (data, http)
    }

    /// The live status of every tunnel that has something going on.
    func now(timeout: TimeInterval? = nil) async throws -> NowSnapshot {
        let (data, http) = try await get("/v3/now", timeout: timeout)
        guard http.statusCode == 200 else { throw APIError.badStatus(http.statusCode) }
        return NowSnapshot(response: try decoder.decode(NowResponse.self, from: data), fetchedAt: Date())
    }

    /// The register. Returns nil when it has not changed since `etag`.
    func tunnels(etag: String?) async throws -> (list: TunnelList, etag: String?)? {
        let (data, http) = try await get("/v3/tunnels", etag: etag)
        if http.statusCode == 304 { return nil }
        guard http.statusCode == 200 else { throw APIError.badStatus(http.statusCode) }
        return (try decoder.decode(TunnelList.self, from: data), http.value(forHTTPHeaderField: "ETag"))
    }

    /// Looks up one address. URLSession follows the redirect from an old address to the current one.
    func resolve(slug: String) async throws -> Resolution {
        let (data, http) = try await get("/v3/tunnels/" + slugPath(slug))
        switch http.statusCode {
        case 200:
            return .found(try decoder.decode(Tunnel.self, from: data))
        case 404, 410:
            return .gone
        default:
            throw APIError.badStatus(http.statusCode)
        }
    }

    /// Reactions and queues at every tunnel, from the live service.
    func pulse() async throws -> Pulse {
        guard let url = URL(string: "https://live.stengttunnel.no/pulse") else { throw APIError.badURL }
        let (data, response) = try await session.data(from: url)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw APIError.badStatus(status) }
        return try decoder.decode(Pulse.self, from: data)
    }

    /// How many have looked at the tunnel in the apps in the last two minutes. Only used for the cars in the live card.
    func activity(slug: String) async throws -> Int {
        struct Activity: Decodable { var users: Int }
        let (data, http) = try await get("/v3/activity/" + slugPath(slug))
        guard http.statusCode == 200 else { throw APIError.badStatus(http.statusCode) }
        return try decoder.decode(Activity.self, from: data).users
    }

    /// Statens vegvesen's messages for one tunnel, and the old API's own status.
    func legacy(slug: String, timeout: TimeInterval? = nil) async throws -> LegacyStatus {
        let (data, http) = try await get("/" + slugPath(slug) + "/v2", timeout: timeout)
        guard http.statusCode == 200 else { throw APIError.badStatus(http.statusCode) }
        return try decoder.decode(LegacyStatus.self, from: data)
    }
}
