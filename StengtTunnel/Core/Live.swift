//
//  Live.swift
//  Stengt tunnel
//
//  Reactions and "watching" on a tunnel, live: the messages to and from the
//  live service, and the counting. Anonymous, no account, no free text.
//

import Foundation

/// The four reactions. The raw values are the names on the wire.
enum Reaction: String, CaseIterable, Identifiable {
    case frustrert, venter, lettet, apent

    var id: String { rawValue }

    var emoji: String {
        switch self {
        case .frustrert: return "😤"
        case .venter: return "😴"
        case .lettet: return "😮‍💨"
        case .apent: return "🎉"
        }
    }

    var title: String {
        switch self {
        case .frustrert: return NSLocalizedString("Frustrated", comment: "Reaction")
        case .venter: return NSLocalizedString("Waiting", comment: "Reaction")
        case .lettet: return NSLocalizedString("Relieved", comment: "Reaction")
        case .apent: return NSLocalizedString("Open again", comment: "Reaction")
        }
    }
}

/// What the service knows about one tunnel right now.
struct LiveState: Equatable {
    /// The server's clock when the state was made, in milliseconds.
    var now: Double
    /// Connections to the tunnel, this one included.
    var watching: Int
    /// Reactions from the last half hour: the server's time in milliseconds, and which.
    var recent: [Entry]

    struct Entry: Equatable {
        var at: Double
        var reaction: Reaction
    }
}

enum LiveMessage: Equatable {
    case state(LiveState)
    /// Reactions since the last message, to animate (our own included).
    case react(Reaction, count: Int)
    /// Our reaction was not counted; nothing more is to be sent for this long.
    case limit(retryIn: TimeInterval)
    case pong
}

enum LiveProtocol {
    /// Answered by the service without waking anything up, so it must be exactly this text.
    static let ping = #"{"t":"ping"}"#

    /// Numbers under this are not shown: they would point at single people.
    static let minShown = 3
    /// A reaction counts for half an hour.
    static let window: TimeInterval = 30 * 60
    /// At most one reaction a minute is sent; taps in between only show on this device.
    static let sendGap: TimeInterval = 60
    static let pingInterval: TimeInterval = 90
    static let maxAttempts = 5
    /// The service's close code for "not now": do not try again on this screen.
    static let closedForNow = 4010

    static func react(_ reaction: Reaction) -> String {
        #"{"t":"react","r":""# + reaction.rawValue + #""}"#
    }

    /// Reads a message from the service. Unknown messages and unknown reactions are ignored.
    static func parse(_ text: String) -> LiveMessage? {
        guard let data = text.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = object["t"] as? String else { return nil }
        switch type {
        case "state":
            guard let now = number(object["now"]) else { return nil }
            let rows = object["recent"] as? [[Any]] ?? []
            let recent: [LiveState.Entry] = rows.compactMap { row in
                guard row.count >= 2, let at = number(row[0]),
                      let name = row[1] as? String, let reaction = Reaction(rawValue: name) else { return nil }
                return LiveState.Entry(at: at, reaction: reaction)
            }
            return .state(LiveState(now: now, watching: Int(number(object["watching"]) ?? 0), recent: recent))
        case "react":
            guard let name = object["r"] as? String, let reaction = Reaction(rawValue: name) else { return nil }
            return .react(reaction, count: max(1, Int(number(object["n"]) ?? 1)))
        case "limit":
            return .limit(retryIn: max(0, (number(object["retryIn"]) ?? 60_000) / 1000))
        case "pong":
            return .pong
        default:
            return nil
        }
    }

    private static func number(_ value: Any?) -> Double? {
        (value as? NSNumber)?.doubleValue
    }

    /// How long to wait before attempt number `attempt` (1 is the first retry): 1, 2, 4, 8, 16 seconds.
    static func backoff(attempt: Int) -> TimeInterval {
        pow(2, Double(max(0, min(attempt, 5) - 1)))
    }
}

/// The numbers shown on the screen, from a state and the server's clock.
struct LiveSummary: Equatable {
    var counts: [Reaction: Int]
    var total: Int
    /// The others who have the tunnel open.
    var others: Int

    init(state: LiveState, serverNow: Double) {
        var counts: [Reaction: Int] = [:]
        for entry in state.recent where entry.at > serverNow - LiveProtocol.window * 1000 {
            counts[entry.reaction, default: 0] += 1
        }
        self.counts = counts
        total = counts.values.reduce(0, +)
        others = max(0, state.watching - 1)
    }

    /// The count on a reaction's button, or nil when it is not to be shown.
    func count(_ reaction: Reaction) -> Int? {
        guard total >= LiveProtocol.minShown, let count = counts[reaction], count > 0 else { return nil }
        return count
    }

    var showsWatching: Bool { others >= LiveProtocol.minShown }
}

/// Our own reaction flies when the button is tapped, so its echo from the service is skipped once.
struct EchoFilter {
    private var own: [Reaction: Int] = [:]

    mutating func sent(_ reaction: Reaction) {
        own[reaction, default: 0] += 1
    }

    /// How many of `count` incoming reactions are from others.
    mutating func others(_ reaction: Reaction, count: Int) -> Int {
        let mine = own[reaction] ?? 0
        own[reaction] = max(0, mine - count)
        return count - min(mine, count)
    }

    mutating func clear() {
        own.removeAll()
    }
}
