//
//  Status.swift
//  Stengt tunnel
//
//  The current status of one tunnel, derived from `/v3/now` and the clock.
//  Same rules as stengttunnel.no.
//
//  Safety rule: data older than `staleAfter` is never shown as open or
//  closed, only as unknown. People look at this before driving into a
//  tunnel; an old green is worse than no answer. One exception: when
//  Statens vegvesen's own feed is down, the last status is shown for up to
//  `degradedMax`, marked as degraded.
//

import Foundation

enum StatusKind: Equatable {
    case open, soon, partial, closed, crowd, unknown, loading, locked
}

enum Lamp: Equatable {
    case red, yellow, green, off
}

struct TunnelStatus: Equatable {
    var kind: StatusKind
    /// One or two words, readable at a glance.
    var title: String
    /// One short line of context.
    var detail: String?
    /// When the data was derived.
    var asOf: Date?
    /// A closure that has lasted for days, or a winter closure.
    var long = false
    var startedAt: Date?
    var planned = false
    var endsAt: Date?
    /// Road users who report the tunnel closed (shown under the status when below the threshold).
    var reportCount = 0
    var reportsLastAt: Date?
    var nextPlanned: Date?
    /// Derived from old data because Statens vegvesen's feed is down.
    var degraded = false

    var lamp: Lamp {
        switch kind {
        case .closed, .partial: return .red
        case .soon, .unknown, .crowd: return .yellow
        case .open: return .green
        case .loading, .locked: return .off
        }
    }

    var isClosed: Bool { kind == .closed || kind == .partial }

    static func unknown(asOf: Date?) -> TunnelStatus {
        TunnelStatus(kind: .unknown,
                     title: NSLocalizedString("Unknown status", comment: "Status title"),
                     detail: NSLocalizedString("Try again in a moment.", comment: ""),
                     asOf: asOf)
    }

    static var loading: TunnelStatus {
        TunnelStatus(kind: .loading, title: NSLocalizedString("Loading status …", comment: "Status title"))
    }

    /// A favourite that needs Stengt tunnel+. Says nothing about the tunnel.
    static var locked: TunnelStatus {
        TunnelStatus(kind: .locked, title: "Stengt tunnel+")
    }

    /// From the old API, for a tunnel the register no longer has.
    static func legacy(_ status: String?) -> TunnelStatus {
        switch status {
        case "green":
            return TunnelStatus(kind: .open, title: NSLocalizedString("Open", comment: "Status title"))
        case "red":
            return TunnelStatus(kind: .closed, title: NSLocalizedString("Closed", comment: "Status title"))
        case "yellow":
            return TunnelStatus(kind: .soon, title: NSLocalizedString("Possibly closed", comment: "Status title"))
        default:
            return .unknown(asOf: nil)
        }
    }
}

enum StatusRules {
    static let staleAfter: TimeInterval = 15 * 60
    static let degradedMax: TimeInterval = 24 * 60 * 60
    /// Yellow («Stenger snart») only when a planned closure starts within the hour.
    static let soonWindow: TimeInterval = 60 * 60
    /// A planned closure within a day is named on an open tunnel.
    static let todayWindow: TimeInterval = 24 * 60 * 60
    static let longAfter: TimeInterval = 3 * 24 * 60 * 60

    static func isStale(asOf: Date, now: Date) -> Bool {
        !(now.timeIntervalSince(asOf) <= staleAfter)
    }

    static func isDegraded(asOf: Date, now: Date, sourceDown: Bool) -> Bool {
        sourceDown && isStale(asOf: asOf, now: now) && now.timeIntervalSince(asOf) <= degradedMax
    }

    /// - Parameters:
    ///   - input: the tunnel's entry in `/v3/now`; nil when it has nothing going on.
    ///   - asOf: when the data was derived, on this device's clock (`NowSnapshot.effectiveAsOf`).
    static func derive(_ input: TunnelNow?, asOf: Date, sourceDown: Bool = false, now: Date, text: StatusText = .current) -> TunnelStatus {
        let input = input ?? TunnelNow()
        if !isStale(asOf: asOf, now: now) {
            return deriveFresh(input, asOf: asOf, now: now, text: text)
        }
        guard isDegraded(asOf: asOf, now: now, sourceDown: sourceDown) else {
            return .unknown(asOf: asOf)
        }
        var status = deriveFresh(input, asOf: asOf, now: now, text: text)
        status.degraded = true
        return status
    }

    private struct Active {
        var scope: String?
        var directionText: String?
        var label: String?
        var start: Date
        var end: Date?
        var planned: Bool
        var then: OpenEvent.Then?

        var isTube: Bool { scope == "tube" }
    }

    private static func deriveFresh(_ input: TunnelNow, asOf: Date, now: Date, text: StatusText) -> TunnelStatus {
        // Ongoing: open events, plus planned closures whose window has started since the data was derived.
        var active: [Active] = []
        var used = Set<ClosureWindow>()

        // A planned window that matches an open planned event gives it its planned end.
        func window(of start: Date) -> ClosureWindow? {
            input.planned.first { p in
                let end = p.end ?? .distantFuture
                return p.start <= start.addingTimeInterval(60) && start < end && end > now
            }
        }

        for event in input.open where event.start <= now {
            let match = event.isPlanned ? window(of: event.start) : nil
            if let match { used.insert(match) }
            // Both end the present scope; the earlier one wins.
            let end = [event.expectedEnd, match?.end].compactMap { $0 }.min()
            active.append(Active(scope: event.scope, directionText: event.directionText,
                                 label: event.causeLabel ?? event.comment, start: event.start, end: end,
                                 planned: event.isPlanned, then: event.then))
        }
        for p in input.planned where !used.contains(p) {
            if p.start <= now && now < (p.end ?? .distantFuture) {
                active.append(Active(scope: p.scope, directionText: p.directionText, label: p.comment,
                                     start: p.start, end: p.end, planned: true, then: nil))
            }
        }

        if let first = active.first {
            let whole = active.first { !$0.isTube }
            let main = whole ?? first
            var parts: [String] = []
            if whole == nil {
                if let direction = main.directionText, !direction.isEmpty {
                    parts.append(String(format: NSLocalizedString("One tube closed, %@", comment: "The direction follows"), direction))
                } else {
                    parts.append(NSLocalizedString("One tube or one direction closed", comment: ""))
                }
            }
            parts.append(text.sinceText(main.start, now: now))
            if let label = main.label.map(wording), !label.isEmpty {
                parts.append(label)
            }
            // The end only when the source gives one; never guessed.
            if let end = main.end {
                parts.append(String(format: NSLocalizedString("until about %@", comment: "When a closure ends"), text.untilText(end, now: now)))
            } else {
                parts.append(NSLocalizedString("end time not given", comment: ""))
            }
            // In stages: the whole tunnel until 21:00, then one tube until 06:00.
            var then: (tube: Bool, end: Date)?
            if let until = main.then?.until {
                then = (main.then?.scope == "tube", until)
            } else if let end = main.end,
                      let next = input.planned.first(where: { abs($0.start.timeIntervalSince(end)) <= 60 && $0.scope != main.scope && $0.end != nil }),
                      let nextEnd = next.end {
                then = (next.scope == "tube", nextEnd)
            }
            if let then {
                let key = then.tube ? "then one tube closed until %@" : "then the whole tunnel closed until %@"
                parts.append(String(format: NSLocalizedString(key, comment: "A closure in stages"), text.untilText(then.end, now: now)))
            }
            let long = now.timeIntervalSince(main.start) > longAfter || (main.label ?? "").lowercased().contains("vinter")
            return TunnelStatus(kind: whole != nil ? .closed : .partial,
                                title: NSLocalizedString(main.isTube ? "Partly closed" : "Closed", comment: "Status title"),
                                detail: parts.joined(separator: " · ").capitalizedFirst,
                                asOf: asOf, long: long, startedAt: main.start, planned: main.planned, endsAt: main.end)
        }

        // Official closures win (above). Without one, enough reports from road users give «Trolig stengt».
        let reports = input.reports.flatMap { $0.count > 0 ? $0 : nil }
        if let reports, reports.state == "above" {
            return TunnelStatus(kind: .crowd,
                                title: NSLocalizedString("Probably closed", comment: "Status title"),
                                detail: String(format: NSLocalizedString("Reported by %lld road users · not confirmed by Statens vegvesen", comment: ""), reports.count),
                                asOf: asOf, reportCount: reports.count, reportsLastAt: reports.lastAt)
        }
        func withReports(_ status: TunnelStatus) -> TunnelStatus {
            var status = status
            status.reportCount = reports?.count ?? 0
            status.reportsLastAt = reports?.lastAt
            return status
        }

        // Short closures: yellow while they apply or within the hour.
        if let short = input.intermittent.first(where: { $0.start.timeIntervalSince(now) <= soonWindow && now < ($0.end ?? .distantFuture) }) {
            let detail: String
            if short.start <= now {
                if let end = short.end {
                    detail = String(format: NSLocalizedString("Closed for short periods until %@", comment: ""), text.untilText(end, now: now))
                } else {
                    detail = NSLocalizedString("Closed for short periods", comment: "")
                }
            } else {
                let from = text.relativeWhen(short.start, now: now) + (short.end.map { "–" + text.clock($0) } ?? "")
                detail = String(format: NSLocalizedString("Closed for short periods from %@", comment: ""), from)
            }
            return withReports(TunnelStatus(kind: .soon, title: NSLocalizedString("Short closures", comment: "Status title"), detail: detail, asOf: asOf))
        }

        let next = input.planned.filter { $0.start > now }.min { $0.start < $1.start }
        if let next {
            let wait = next.start.timeIntervalSince(now)
            let when = text.relativeWhen(next.start, now: now) + (next.end.map { "–" + text.clock($0) } ?? "")
            let closes = String(format: NSLocalizedString(next.scope == "tube" ? "One tube closes %@ (planned)" : "Closes %@ (planned)", comment: "When a planned closure starts"), when)
            // Within the hour: yellow. Within a day: green, but said. Later: green, with the date of the next one.
            if wait <= soonWindow {
                return withReports(TunnelStatus(kind: .soon, title: NSLocalizedString("Closing soon", comment: "Status title"), detail: closes, asOf: asOf, nextPlanned: next.start))
            }
            if wait <= todayWindow {
                return withReports(TunnelStatus(kind: .open, title: NSLocalizedString("Open", comment: "Status title"), detail: closes, asOf: asOf, nextPlanned: next.start))
            }
            let detail = String(format: NSLocalizedString("Next planned closure %@", comment: ""), text.dayAndTime(next.start, now: now))
            return withReports(TunnelStatus(kind: .open, title: NSLocalizedString("Open", comment: "Status title"), detail: detail, asOf: asOf, nextPlanned: next.start))
        }
        return withReports(TunnelStatus(kind: .open, title: NSLocalizedString("Open", comment: "Status title"),
                                        detail: NSLocalizedString("No reported closures", comment: ""), asOf: asOf))
    }

    /// A cause label as a short phrase: "Vegarbeid, vegen er stengt." becomes "Vegarbeid".
    static func wording(_ label: String) -> String {
        var s = label.trimmingCharacters(in: .whitespacesAndNewlines)
        for suffix in [".", ",", " "] where s.hasSuffix(suffix) {
            s.removeLast()
        }
        let closed = "vegen er stengt"
        if s.lowercased().hasSuffix(closed) {
            s.removeLast(closed.count)
            s = s.trimmingCharacters(in: CharacterSet(charactersIn: " .,"))
        }
        return s
    }

    /// Planned closures that have not ended, soonest first.
    static func upcoming(_ input: TunnelNow?, now: Date) -> [ClosureWindow] {
        (input?.planned ?? [])
            .filter { ($0.end ?? .distantFuture) > now }
            .sorted { $0.start < $1.start }
    }

    /// Short text for sharing: "Oslofjordtunnelen er stengt (kl. 14:05)".
    static func shareLine(name: String, status: TunnelStatus, text: StatusText = .current) -> String {
        guard let asOf = status.asOf else {
            return String(format: NSLocalizedString("Is %@ closed?", comment: "Share text"), name)
        }
        let key: String
        switch status.kind {
        case .closed: key = "%@ is closed (%@)"
        case .partial: key = "%@ is partly closed (%@)"
        case .open, .soon: key = "%@ is open (%@)"
        default: return String(format: NSLocalizedString("Is %@ closed?", comment: "Share text"), name)
        }
        return String(format: NSLocalizedString(key, comment: "Share text: tunnel name and time"), name, text.clock(asOf))
    }
}
