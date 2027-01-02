//
//  ClosureHistory.swift
//  Stengt tunnel
//
//  How often a tunnel closes, why, and for how long. Counted from the
//  website's published list of closures, with the same rules and the same
//  thresholds as the tunnel pages of stengttunnel.no.
//

import Foundation

/// A closure that has been, from `/nedlasting/fylke/{county}/stenginger.csv`.
struct PastClosure: Equatable {
    var planned: Bool
    /// "whole", "tube" or "unknown"
    var scope: String?
    var cause: String?
    var start: Date
    /// Nil while it is still going on, or when the length is not known.
    var minutes: Int?

    /// The closures of one tunnel, newest first. Nil when the file is not what it used to be. Columns are
    /// found by name, so new ones do no harm.
    static func read(csv: Data, slug: String) -> [PastClosure]? {
        let rows = CSV.rows(csv)
        guard let header = rows.first,
              let tunnel = header.firstIndex(of: "tunnel"),
              let type = header.firstIndex(of: "type"),
              let start = header.firstIndex(of: "start"),
              let minutes = header.firstIndex(of: "minutter") else { return nil }
        let scope = header.firstIndex(of: "omfang")
        let cause = header.firstIndex(of: "arsak")
        return rows.dropFirst().compactMap { row -> PastClosure? in
            func cell(_ index: Int?) -> String? {
                guard let index, index < row.count, !row[index].isEmpty else { return nil }
                return row[index]
            }
            guard cell(tunnel) == slug, let kind = cell(type),
                  let started = cell(start).flatMap(CoreJSON.date(from:)) else { return nil }
            return PastClosure(planned: kind != "unplanned", scope: cell(scope), cause: cell(cause),
                               start: started, minutes: cell(minutes).flatMap { Int($0) })
        }
        .sorted { $0.start > $1.start }
    }
}

/// Comma-separated values with RFC 4180 quoting. Works on bytes: to Swift, "\r\n" is one character.
enum CSV {
    static func rows(_ data: Data) -> [[String]] {
        let comma = UInt8(ascii: ","), quote = UInt8(ascii: "\""), cr = UInt8(ascii: "\r"), lf = UInt8(ascii: "\n")
        var bytes = [UInt8](data)
        if bytes.starts(with: [0xEF, 0xBB, 0xBF]) { bytes.removeFirst(3) }

        var rows: [[String]] = []
        var row: [String] = []
        var cell: [UInt8] = []
        var quoted = false
        func endCell() {
            row.append(String(decoding: cell, as: UTF8.self))
            cell.removeAll(keepingCapacity: true)
        }
        func endRow() {
            endCell()
            rows.append(row)
            row = []
        }
        var i = 0
        while i < bytes.count {
            let byte = bytes[i]
            let next = i + 1 < bytes.count ? bytes[i + 1] : nil
            if quoted {
                if byte != quote {
                    cell.append(byte)
                } else if next == quote {
                    cell.append(quote)
                    i += 1
                } else {
                    quoted = false
                }
            } else if byte == quote {
                quoted = true
            } else if byte == comma {
                endCell()
            } else if byte == lf || byte == cr {
                if byte == cr, next == lf { i += 1 }
                endRow()
            } else {
                cell.append(byte)
            }
            i += 1
        }
        if !cell.isEmpty || !row.isEmpty { endRow() }
        return rows
    }
}

struct ClosureHistory: Equatable {
    /// How long the unplanned closures that are over have lasted.
    struct Durations: Equatable {
        var count: Int
        var median: Int
        /// The middle half lasted from `q1` to `q3` minutes.
        var q1: Int
        var q3: Int
        var min: Int
        var max: Int
        /// Under 15 min, 15–30, 30–60, 1–3 hours, over 3 hours.
        var buckets: [Int]

        /// With fewer than eight, nothing is called usual.
        var saysUsual: Bool { count >= 8 }
        var within15: Int { buckets[0] }
        var within60: Int { buckets[0] + buckets[1] + buckets[2] }
    }

    struct Week: Equatable {
        /// The Monday.
        var from: Date
        var count: Int
    }

    struct Cause: Equatable {
        var name: String
        var count: Int
    }

    struct Peak: Equatable {
        /// Hours of the day; `to` is at most 24 h later, as 0–23.
        var from: Int
        var to: Int
        var count: Int
    }

    /// When the counting started.
    var since: Date
    var unplanned: Int
    var planned: Int
    /// Nil with fewer than three closures of known length.
    var durations: Durations?
    /// The usual length of a planned closure, from eight of them.
    var plannedMedian: Int?
    /// Unplanned closures per week, oldest first, at most 26 weeks.
    var weeks: [Week]
    /// Most common first.
    var causes: [Cause]
    /// The three hours in which most unplanned closures started.
    var peak: Peak?
    /// The latest unplanned closures, newest first.
    var recent: [PastClosure]

    static let bucketLimits = [15, 30, 60, 180]

    /// - Parameter since: the day the series starts; closures that started before it are left out.
    init(_ all: [PastClosure], since: Date, now: Date, calendar base: Calendar = StatusText.current.calendar) {
        let closures = all.filter { $0.start >= since }.sorted { $0.start > $1.start }
        let sudden = closures.filter { !$0.planned }
        self.since = since
        unplanned = sudden.count
        planned = closures.count - sudden.count
        recent = Array(sudden.prefix(8))

        let lengths = sudden.compactMap(\.minutes).sorted()
        durations = lengths.count >= 3 ? Self.durations(lengths) : nil
        let plannedLengths = closures.filter(\.planned).compactMap(\.minutes).sorted()
        plannedMedian = plannedLengths.count >= 8 ? Self.median(plannedLengths) : nil

        var perCause: [String: Int] = [:]
        for closure in sudden { perCause[Self.causeText(closure.cause), default: 0] += 1 }
        causes = perCause.map { Cause(name: $0.key, count: $0.value) }
            .sorted { $0.count != $1.count ? $0.count > $1.count : $0.name < $1.name }

        // Weeks start on Monday whatever the language of the app.
        var calendar = base
        calendar.firstWeekday = 2
        func monday(_ date: Date) -> Date { calendar.dateInterval(of: .weekOfYear, for: date)?.start ?? date }
        var perWeek: [Date: Int] = [:]
        for closure in sudden { perWeek[monday(closure.start), default: 0] += 1 }
        var weeks: [Week] = []
        var week = monday(now)
        let first = monday(since)
        while weeks.count < 26, week >= first {
            weeks.append(Week(from: week, count: perWeek[week] ?? 0))
            guard let previous = calendar.date(byAdding: .day, value: -7, to: week) else { break }
            week = previous
        }
        self.weeks = weeks.reversed()

        var perHour = [Int](repeating: 0, count: 24)
        for closure in sudden { perHour[calendar.component(.hour, from: closure.start)] += 1 }
        peak = Self.peak(perHour, total: sudden.count)
    }

    private static func median(_ sorted: [Int]) -> Int {
        let middle = sorted.count / 2
        if sorted.count % 2 == 1 { return sorted[middle] }
        return Int((Double(sorted[middle - 1] + sorted[middle]) / 2).rounded())
    }

    private static func durations(_ sorted: [Int]) -> Durations {
        func at(_ part: Double) -> Int {
            let place = Double(sorted.count - 1) * part
            let low = Int(place)
            let high = Swift.min(low + 1, sorted.count - 1)
            return Int((Double(sorted[low]) + Double(sorted[high] - sorted[low]) * (place - Double(low))).rounded())
        }
        var buckets = [Int](repeating: 0, count: bucketLimits.count + 1)
        for minutes in sorted {
            buckets[bucketLimits.firstIndex { minutes < $0 } ?? bucketLimits.count] += 1
        }
        return Durations(count: sorted.count, median: median(sorted), q1: at(0.25), q3: at(0.75),
                         min: sorted[0], max: sorted[sorted.count - 1], buckets: buckets)
    }

    /// Only with ten closures or more, and when the three hours hold a quarter of them: fewer says nothing.
    private static func peak(_ perHour: [Int], total: Int) -> Peak? {
        guard total >= 10 else { return nil }
        var best = Peak(from: 0, to: 3, count: -1)
        for hour in 0..<24 {
            let count = perHour[hour] + perHour[(hour + 1) % 24] + perHour[(hour + 2) % 24]
            if count > best.count { best = Peak(from: hour, to: (hour + 3) % 24, count: count) }
        }
        return best.count * 4 >= total ? best : nil
    }

    // MARK: - Text

    /// "Vegarbeid, vegen er stengt." becomes "Veiarbeid", as on the website.
    static func causeText(_ cause: String?) -> String {
        guard let cause, !cause.isEmpty else { return NSLocalizedString("Unknown cause", comment: "Why a tunnel closed") }
        return StatusRules.wording(cause)
            .replacingOccurrences(of: "\\bVeg(?!vesen)", with: "Vei", options: .regularExpression)
            .replacingOccurrences(of: "\\bveg(?!vesen)", with: "vei", options: .regularExpression)
    }

    /// "18 min", "1 t 50 min", "2 t"
    static func durationText(_ minutes: Int) -> String {
        let hours = minutes / 60, rest = minutes % 60
        if hours == 0 { return String(format: NSLocalizedString("%lld min", comment: "A length of time"), minutes) }
        if rest == 0 { return String(format: NSLocalizedString("%lld h", comment: "A length of time"), hours) }
        return String(format: NSLocalizedString("%lld h %lld min", comment: "A length of time"), hours, rest)
    }

    /// The first day of the series, "2026-11-01", as midnight in Norway.
    static func day(_ text: String, calendar: Calendar = StatusText.current.calendar) -> Date? {
        let parts = text.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }
}
