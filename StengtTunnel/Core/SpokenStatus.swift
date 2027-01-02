//
//  SpokenStatus.swift
//  Stengt tunnel
//
//  The status as sentences, for Siri to read aloud. The listener may not see
//  a screen, so the answer stands on its own.
//

import Foundation

enum SpokenStatus {
    struct Item {
        var name: String
        var status: TunnelStatus
    }

    /// "Oslofjordtunnelen is closed."
    static func headline(_ item: Item) -> String {
        let key: String
        switch item.status.kind {
        case .closed: key = "%@ is closed."
        case .partial: key = "%@ is partly closed."
        case .open: key = "%@ is open."
        case .crowd: key = "%@ is probably closed."
        case .soon:
            // Yellow is also short closures, and "possibly closed" from the old API.
            guard item.status.nextPlanned != nil else { return "\(item.name): \(item.status.title)." }
            key = "%@ is closing soon."
        case .unknown, .loading, .locked: key = "The status of %@ is unknown right now."
        }
        return String(format: NSLocalizedString(key, comment: "Spoken status: the name of a tunnel"), item.name)
    }

    /// Everything about one tunnel: "Oslofjordtunnelen is closed. Since 14:05, Ulykke, end time not given."
    static func sentence(_ item: Item) -> String {
        var parts = [headline(item)]
        if let detail = item.status.detail, !detail.isEmpty {
            parts.append(spoken(detail))
        }
        // On an open tunnel the reports are not part of the detail.
        if item.status.kind != .crowd, item.status.reportCount > 0 {
            parts.append(String(format: NSLocalizedString("%lld road users report that the tunnel is closed. Not confirmed by Statens vegvesen.", comment: "Reports below the threshold"),
                                item.status.reportCount))
        }
        return parts.joined(separator: " ")
    }

    /// Whether there is something to say about the tunnel beyond that it is open.
    static func needsAttention(_ status: TunnelStatus, now: Date) -> Bool {
        guard status.kind == .open, status.reportCount == 0 else { return true }
        guard let next = status.nextPlanned else { return false }
        return next.timeIntervalSince(now) <= StatusRules.todayWindow
    }

    /// The saved tunnels: the ones that are not simply open by name, the others counted.
    static func summary(_ items: [Item], locked: Int = 0, now: Date) -> String {
        var parts: [String] = []
        if items.isEmpty {
            parts.append(NSLocalizedString("You have no saved tunnels. Save a tunnel in the app first.", comment: "Spoken"))
        } else if items.count == 1 {
            parts.append(sentence(items[0]))
        } else if items.allSatisfy({ $0.status.kind == .unknown }) {
            parts.append(NSLocalizedString("The status of your tunnels is unknown right now. Try again in a moment.", comment: "Spoken"))
        } else {
            let attention = items.filter { needsAttention($0.status, now: now) }
            let open = items.filter { !needsAttention($0.status, now: now) }
            for item in attention {
                switch item.status.kind {
                case .closed, .partial, .unknown: parts.append(headline(item))
                default: parts.append(sentence(item))
                }
            }
            if attention.isEmpty {
                parts.append(items.count == 2
                    ? NSLocalizedString("Both of your tunnels are open.", comment: "Spoken")
                    : String(format: NSLocalizedString("All your %lld tunnels are open.", comment: "Spoken"), items.count))
            } else if open.count == 1 {
                parts.append(headline(open[0]))
            } else if open.count > 1 {
                parts.append(String(format: NSLocalizedString("The other %lld are open.", comment: "Spoken, after the tunnels that are not open"), open.count))
            }
        }
        if locked > 0 {
            parts.append(NSLocalizedString("The status of your other tunnels is shown with Stengt tunnel+.", comment: "Spoken"))
        }
        return parts.joined(separator: " ")
    }

    /// A line made for the screen, for the ear: no dots between the parts, and "22:00 to 06:00".
    static func spoken(_ line: String) -> String {
        var s = line.replacingOccurrences(of: " · ", with: ", ")
        let range = String(format: NSLocalizedString("%@ to %@", comment: "Spoken: from one time to another, e.g. 22:00 to 06:00"), "$1", "$2")
        s = s.replacingOccurrences(of: "([0-9])–([0-9])", with: range, options: .regularExpression)
        s = s.capitalizedFirst
        return s.hasSuffix(".") ? s : s + "."
    }
}
