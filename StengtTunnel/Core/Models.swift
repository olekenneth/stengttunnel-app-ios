//
//  Models.swift
//  Stengt tunnel
//
//  The answers of api.stengttunnel.no/v3. Enum-like fields are kept as
//  strings so a new value from the API never breaks decoding.
//

import Foundation

/// One tunnel in the register (`/v3/tunnels`).
struct Tunnel: Codable, Identifiable, Hashable {
    let slug: String
    let name: String
    var road: String?
    var county: String?
    var municipality: String?
    var lengthM: Double?
    var openedYear: Int?
    var lat: Double?
    var lon: Double?

    var id: String { slug }

    /// "E134 · Frogn"
    var subtitle: String {
        [road, municipality].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

struct TunnelList: Codable {
    let tunnels: [Tunnel]
}

/// The live status of every tunnel that has something going on (`/v3/now`).
struct NowResponse: Decodable {
    let asOf: Date
    var ageSeconds: Int?
    var source: SourceInfo?
    let tunnels: [String: TunnelNow]
}

struct SourceInfo: Decodable, Equatable {
    var state: String?
    var downSince: Date?

    var isDown: Bool { state == "down" }
}

struct TunnelNow: Decodable, Equatable {
    /// Ongoing closures ("open" as in not finished).
    var open: [OpenEvent]
    var planned: [ClosureWindow]
    var intermittent: [ClosureWindow]
    var reports: UserReports?

    init(open: [OpenEvent] = [], planned: [ClosureWindow] = [], intermittent: [ClosureWindow] = [], reports: UserReports? = nil) {
        self.open = open
        self.planned = planned
        self.intermittent = intermittent
        self.reports = reports
    }

    private enum CodingKeys: String, CodingKey {
        case open, planned, intermittent, reports
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        open = try c.decodeIfPresent([OpenEvent].self, forKey: .open) ?? []
        planned = try c.decodeIfPresent([ClosureWindow].self, forKey: .planned) ?? []
        intermittent = try c.decodeIfPresent([ClosureWindow].self, forKey: .intermittent) ?? []
        reports = try c.decodeIfPresent(UserReports.self, forKey: .reports)
    }
}

struct OpenEvent: Decodable, Equatable {
    var id: String?
    /// "planned" or "unplanned"
    var kind: String?
    /// "whole", "tube" or "unknown"
    var scope: String?
    var directionText: String?
    var causeLabel: String?
    var comment: String?
    var start: Date
    var expectedEnd: Date?
    var then: Then?

    struct Then: Decodable, Equatable {
        var scope: String?
        var directionText: String?
        var until: Date?
    }

    var isPlanned: Bool { kind == "planned" }
}

/// A planned closure, or a period with short stops (`intermittent`).
struct ClosureWindow: Decodable, Equatable, Hashable {
    var scope: String?
    var directionText: String?
    var comment: String?
    var start: Date
    var end: Date?
}

struct UserReports: Decodable, Equatable {
    var count: Int
    var lastAt: Date?
    /// "below" or "above" the threshold for «Trolig stengt».
    var state: String?
}

/// A `/v3/now` answer with the time it was fetched.
struct NowSnapshot {
    let response: NowResponse
    let fetchedAt: Date

    /// When the data was derived, on this device's clock. The server's
    /// `ageSeconds` is used when present, so a wrong device clock cannot
    /// make fresh data look old or old data look fresh.
    var effectiveAsOf: Date {
        if let age = response.ageSeconds {
            return fetchedAt.addingTimeInterval(-Double(max(0, age)))
        }
        return response.asOf
    }
}

// MARK: - The old API (`/{slug}/v2`): message texts, and status for tunnels the register no longer has

struct LegacyStatus: Decodable {
    var roadName: String?
    var messages: [LegacyMessage]?
    /// "green", "yellow" or "red"
    var status: String?
    var statusMessage: String?
}

struct LegacyMessage: Decodable, Identifiable, Hashable {
    var source: String?
    var message: String
    var validFrom: Date?
    var validTo: Date?

    var id: String { "\(validFrom?.timeIntervalSince1970 ?? 0)|\(message)" }
}

// MARK: - Decoding

enum CoreJSON {
    private static let withFraction: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    private static let plain: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    static func date(from string: String) -> Date? {
        withFraction.date(from: string) ?? plain.date(from: string)
    }

    static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let string = try container.decode(String.self)
            guard let date = date(from: string) else {
                throw DecodingError.dataCorruptedError(in: container, debugDescription: "Not an ISO 8601 date: \(string)")
            }
            return date
        }
        return decoder
    }
}
