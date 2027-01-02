//
//  Reminders.swift
//  Stengt tunnel
//
//  A reminder before a planned closure: when it comes, what it says, and what
//  happens to it when Statens vegvesen changes the plan.
//

import Foundation

/// How long before the closure the reminder comes. The raw values are seconds.
enum ReminderLead: Int, Codable, CaseIterable, Identifiable {
    case hour = 3600
    case threeHours = 10_800
    case day = 86_400

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .hour: return NSLocalizedString("1 hour before", comment: "When a reminder comes")
        case .threeHours: return NSLocalizedString("3 hours before", comment: "When a reminder comes")
        case .day: return NSLocalizedString("1 day before", comment: "When a reminder comes")
        }
    }
}

/// Kept inside the scheduled notification itself, so there is no other list to keep in step with it.
struct ClosureReminder: Codable, Equatable, Identifiable {
    var slug: String
    var name: String
    var scope: String?
    var directionText: String?
    var start: Date
    var end: Date?
    var lead: ReminderLead

    init(slug: String, name: String, window: ClosureWindow, lead: ReminderLead) {
        self.slug = slug
        self.name = name
        self.lead = lead
        scope = window.scope
        directionText = window.directionText
        start = window.start
        end = window.end
    }

    var id: String { Self.id(slug: slug, start: start) }

    /// The API gives one timeline per tunnel, so the start is enough to tell its closures apart.
    static func id(slug: String, start: Date) -> String {
        "closure|\(slug)|\(Int(start.timeIntervalSince1970))"
    }

    var fireDate: Date { start.addingTimeInterval(-TimeInterval(lead.rawValue)) }

    /// "Lærdalstunnelen stenger i kveld kl. 18:00", as read when the reminder comes at `now`.
    func title(now: Date, text: StatusText = .current) -> String {
        let key = scope == "tube" ? "%@: one tube closes %@" : "%@ closes %@"
        return String(format: NSLocalizedString(key, comment: "Reminder: the tunnel's name and when it closes"), name, text.relativeWhen(start, now: now))
    }

    /// The reminder is made ahead of time and the plan can have changed since, so it always asks people to check.
    func body(now: Date, text: StatusText = .current) -> String {
        var parts: [String] = []
        if scope == "tube", let direction = directionText, !direction.isEmpty {
            parts.append(direction.capitalizedFirst + ".")
        }
        if let end {
            parts.append(String(format: NSLocalizedString("Planned closure until %@.", comment: "Reminder"), text.untilText(end, now: now)))
        } else {
            parts.append(NSLocalizedString("Planned closure, end time not given.", comment: "Reminder"))
        }
        parts.append(NSLocalizedString("The plan can change. Check the status before you drive.", comment: "Reminder"))
        return parts.joined(separator: " ")
    }
}

enum ReminderRules {
    /// `/v3/now` lists every planned closure that starts within this time, and after that only the first one.
    static let listedWindow: TimeInterval = 36 * 60 * 60
    /// A closure that starts this close to the old time is the same one, moved. Closures on
    /// consecutive nights are a day apart and are never taken for each other.
    static let movedWindow: TimeInterval = 6 * 60 * 60

    enum Outcome: Equatable {
        case keep
        case changed(ClosureReminder)
        case cancelled
    }

    /// The choices that are still ahead. None when the closure starts within the hour, or has started.
    static func leads(start: Date, now: Date) -> [ReminderLead] {
        ReminderLead.allCases.filter { start.addingTimeInterval(-TimeInterval($0.rawValue)) > now }
    }

    /// Holds a reminder up against the closures planned now.
    /// - Parameters:
    ///   - planned: the tunnel's planned closures; empty when the tunnel has nothing going on.
    ///   - asOf: when the list was made. The caller makes sure it is fresh.
    static func check(_ reminder: ClosureReminder, planned: [ClosureWindow], asOf: Date) -> Outcome {
        guard reminder.start > asOf else { return .keep }

        func distance(_ window: ClosureWindow) -> TimeInterval {
            abs(window.start.timeIntervalSince(reminder.start))
        }
        let match = planned
            .filter { $0.start > asOf && distance($0) <= movedWindow }
            .min { distance($0) < distance($1) }
        if let match {
            let current = ClosureReminder(slug: reminder.slug, name: reminder.name, window: match, lead: reminder.lead)
            return current == reminder ? .keep : .changed(current)
        }

        // Not in the list. When an earlier closure has taken the place as "the first one after", the list
        // says nothing about this one.
        let horizon = asOf.addingTimeInterval(listedWindow)
        if reminder.start > horizon, planned.contains(where: { $0.start >= horizon && $0.start < reminder.start }) {
            return .keep
        }
        return .cancelled
    }
}
