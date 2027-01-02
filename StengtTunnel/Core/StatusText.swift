//
//  StatusText.swift
//  Stengt tunnel
//
//  Date and time phrases for the status lines. Always Norwegian time: the
//  tunnels are in Norway, wherever the phone is.
//

import Foundation

struct StatusText {
    var locale: Locale
    var calendar: Calendar

    /// The language the app runs in (not the region of the device).
    static var current = StatusText(locale: Locale(identifier: Bundle.main.preferredLocalizations.first ?? "en"))

    init(locale: Locale) {
        self.locale = locale
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Oslo") ?? .current
        calendar.locale = locale
        self.calendar = calendar
    }

    private func formatter(_ configure: (DateFormatter) -> Void) -> DateFormatter {
        let f = DateFormatter()
        f.locale = locale
        f.calendar = calendar
        f.timeZone = calendar.timeZone
        configure(f)
        return f
    }

    /// "14:05"
    func clock(_ date: Date) -> String {
        let c = calendar.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }

    func hour(_ date: Date) -> Int {
        calendar.component(.hour, from: date)
    }

    func isSameDay(_ a: Date, _ b: Date) -> Bool {
        calendar.isDate(a, inSameDayAs: b)
    }

    /// Whole calendar days from `now` to `date` (1 = tomorrow, -1 = yesterday).
    func dayOffset(_ date: Date, from now: Date) -> Int {
        let from = calendar.startOfDay(for: now)
        let to = calendar.startOfDay(for: date)
        return calendar.dateComponents([.day], from: from, to: to).day ?? 0
    }

    /// "mandag"
    func weekday(_ date: Date) -> String {
        formatter { $0.dateFormat = "EEEE" }.string(from: date)
    }

    /// "13. desember", with the year when it is not the current one.
    func dateText(_ date: Date, now: Date) -> String {
        let sameYear = calendar.component(.year, from: date) == calendar.component(.year, from: now)
        return formatter { $0.setLocalizedDateFormatFromTemplate(sameYear ? "dMMMM" : "dMMMMy") }.string(from: date)
    }

    /// "des."
    func shortMonth(_ date: Date) -> String {
        formatter { $0.dateFormat = "LLL" }.string(from: date)
    }

    /// "i kveld kl. 22:00", "i morgen kl. 01:00", "torsdag kl. 22:00", else "18. desember kl. 22:00".
    func relativeWhen(_ date: Date, now: Date) -> String {
        let time = clock(date)
        let offset = dayOffset(date, from: now)
        if offset == 0 {
            return String(format: NSLocalizedString(hour(date) >= 18 ? "tonight at %@" : "today at %@", comment: "Time of day, e.g. tonight at 22:00"), time)
        }
        if offset == 1 {
            return String(format: NSLocalizedString(hour(date) < 6 ? "overnight at %@" : "tomorrow at %@", comment: "Time of day, e.g. tomorrow at 06:00"), time)
        }
        let day = offset > 1 && offset < 7 ? weekday(date) : dateText(date, now: now)
        return String(format: NSLocalizedString("%@ at %@", comment: "A day and a time, e.g. Thursday at 22:00"), day, time)
    }

    /// For something further ahead: "i morgen kl. 22:00", "fredag 18. desember kl. 22:00".
    func dayAndTime(_ date: Date, now: Date) -> String {
        let offset = dayOffset(date, from: now)
        if offset == 0 || offset == 1 {
            return relativeWhen(date, now: now)
        }
        let day = offset > 1 && offset < 7 ? "\(weekday(date)) \(dateText(date, now: now))" : dateText(date, now: now)
        return String(format: NSLocalizedString("%@ at %@", comment: "A day and a time, e.g. Thursday at 22:00"), day, clock(date))
    }

    /// "13:00" today, else "i morgen kl. 06:00".
    func untilText(_ end: Date, now: Date) -> String {
        isSameDay(end, now) ? clock(end) : dayAndTime(end, now: now)
    }

    /// "siden kl. 14:05", "siden i går kl. 22:10", else "siden 3. november".
    func sinceText(_ start: Date, now: Date) -> String {
        let time = clock(start)
        switch dayOffset(start, from: now) {
        case 0:
            return String(format: NSLocalizedString(hour(start) < 6 ? "since last night %@" : "since %@", comment: "Since a time today, e.g. since 14:05"), time)
        case -1:
            return String(format: NSLocalizedString("since yesterday %@", comment: "Since a time yesterday"), time)
        default:
            return String(format: NSLocalizedString("since date %@", comment: "Since a date, e.g. since 3 November"), dateText(start, now: now))
        }
    }

    /// A closure window for a list: "i kveld kl. 22:00–06:00", or a date span when it lasts more than a day.
    func windowText(start: Date, end: Date?, now: Date) -> String {
        guard let end else { return relativeWhen(start, now: now) }
        if end.timeIntervalSince(start) > 86_400 {
            return "\(dateText(start, now: now)) – \(dateText(end, now: now))"
        }
        return "\(relativeWhen(start, now: now))–\(clock(end))"
    }

    /// "Status per 14:05"
    func asOfText(_ asOf: Date) -> String {
        String(format: NSLocalizedString("Status as of %@", comment: "When the status was last derived"), clock(asOf))
    }

    /// The caveat when Statens vegvesen's feed is down and the last known status is shown.
    func sourceNote(asOf: Date, now: Date) -> String {
        let when = isSameDay(asOf, now)
            ? String(format: NSLocalizedString("clock %@", comment: "A time of day on its own, e.g. 20:27"), clock(asOf))
            : dayAndTime(asOf, now: now)
        return String(format: NSLocalizedString("Statens vegvesen has problems. No new traffic messages since %@.", comment: ""), when)
    }
}

extension String {
    var capitalizedFirst: String {
        guard let first else { return self }
        return first.uppercased() + dropFirst()
    }
}
