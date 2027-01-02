//
//  Pulse.swift
//  Stengt tunnel
//
//  What people say at all the tunnels right now, for the saved tunnels' cards.
//  The service never sends a number under three.
//

import Foundation

struct Pulse: Decodable {
    var tunnels: [String: TunnelPulse]
}

struct TunnelPulse: Decodable, Equatable {
    /// How many say they stand in the queue.
    var here: Int?
    /// Reactions in the last half hour. Kinds this version does not know are left out.
    var r: [String: Int]?

    var counts: [(reaction: Reaction, count: Int)] {
        Reaction.allCases.compactMap { reaction in
            guard let count = r?[reaction.rawValue], count > 0 else { return nil }
            return (reaction, min(count, 999))
        }
        .sorted { $0.count > $1.count }
    }

    var queueing: Int { min(max(here ?? 0, 0), 999) }
    var isEmpty: Bool { counts.isEmpty && queueing == 0 }
}
