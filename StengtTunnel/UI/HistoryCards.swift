//
//  HistoryCards.swift
//  Stengt tunnel
//
//  How long the tunnel usually is closed, how often it closes and why: the
//  same questions and answers as on the tunnel's page on stengttunnel.no.
//

import SwiftUI

/// "How long is Oslofjordtunnelen closed?" and "When does it open again?"
struct DurationCard: View {
    var name: String
    var history: ClosureHistory
    var now: Date

    var body: some View {
        if let durations = history.durations {
            VStack(alignment: .leading, spacing: 10) {
                Text(String(format: NSLocalizedString("How long is %@ closed?", comment: "Heading"), name))
                    .font(.title3.weight(.heavy))
                Text(lead(durations))
                    .font(.headline)
                Text(spread(durations))
                    .font(.subheadline)
                VStack(spacing: 8) {
                    ForEach(Array(durations.buckets.enumerated()), id: \.offset) { index, count in
                        CountBar(label: bucketName(index), count: count, most: durations.buckets.max() ?? 1)
                    }
                }
                .padding(.vertical, 4)
                if let planned = history.plannedMedian {
                    Text(String(format: NSLocalizedString("Planned closures, for example for maintenance, usually last %@.", comment: ""),
                                ClosureHistory.durationText(planned)))
                        .font(.subheadline)
                }
                Text(String(format: NSLocalizedString("When does %@ open again?", comment: "Heading"), name))
                    .font(.headline)
                    .padding(.top, 6)
                if durations.saysUsual {
                    Text(String(format: NSLocalizedString("After an unplanned closure it has opened again within an hour %lld of %lld times, and within 15 minutes %lld of %lld times.", comment: ""),
                                durations.within60, durations.count, durations.within15, durations.count))
                        .font(.subheadline)
                }
                Text("When Statens vegvesen says when the tunnel opens, the time is in the status at the top.")
                    .font(.subheadline)
                Text("Counted from Statens vegvesen's traffic messages, for closures that are over. It does not say how long a closure going on now will last.")
                    .font(.footnote)
                    .foregroundStyle(Theme.muted)
            }
            .fixedSize(horizontal: false, vertical: true)
            .foregroundStyle(Theme.text)
            .card()
        }
    }

    private func lead(_ durations: ClosureHistory.Durations) -> String {
        if durations.saysUsual {
            return String(format: NSLocalizedString("Usually %@ when the tunnel closes without warning.", comment: "How long a closure lasts"),
                          ClosureHistory.durationText(durations.median))
        }
        return String(format: NSLocalizedString("From %@ to %@ when the tunnel has closed without warning.", comment: "How long closures have lasted"),
                      ClosureHistory.durationText(durations.min), ClosureHistory.durationText(durations.max))
    }

    private func spread(_ durations: ClosureHistory.Durations) -> String {
        let since = StatusText.current.dateText(history.since, now: now)
        let longest = ClosureHistory.durationText(durations.max)
        if !durations.saysUsual {
            return String(format: NSLocalizedString("Counted from %lld unplanned closures since %@, which is too few to say what is usual.", comment: ""),
                          durations.count, since)
        }
        if durations.q1 == durations.q3 {
            return String(format: NSLocalizedString("Counted from %lld unplanned closures since %@. The longest lasted %@.", comment: ""),
                          durations.count, since, longest)
        }
        return String(format: NSLocalizedString("Half of the %lld unplanned closures since %@ lasted between %@ and %@. The longest lasted %@.", comment: ""),
                      durations.count, since, ClosureHistory.durationText(durations.q1), ClosureHistory.durationText(durations.q3), longest)
    }

    private func bucketName(_ index: Int) -> String {
        switch index {
        case 0: return NSLocalizedString("Under 15 min", comment: "How long closures lasted")
        case 1: return NSLocalizedString("15–30 min", comment: "How long closures lasted")
        case 2: return NSLocalizedString("30–60 min", comment: "How long closures lasted")
        case 3: return NSLocalizedString("1–3 hours", comment: "How long closures lasted")
        default: return NSLocalizedString("Over 3 hours", comment: "How long closures lasted")
        }
    }
}

/// "How often is Oslofjordtunnelen closed?", with the weeks, the causes and the latest closures.
struct FrequencyCard: View {
    var name: String
    var history: ClosureHistory
    var now: Date

    @State private var showsDetails = DebugLaunch.scroll != nil

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(String(format: NSLocalizedString("How often is %@ closed?", comment: "Heading"), name))
                .font(.title3.weight(.heavy))
            Text(summary)
                .font(.headline)
            if history.unplanned > 0 {
                WeekBars(weeks: history.weeks)
                if let peak = history.peak {
                    Text(String(format: NSLocalizedString("%lld of the %lld started between %@ and %@.", comment: "How many closures started between two times of day"),
                                peak.count, history.unplanned, clock(peak.from), clock(peak.to)))
                        .font(.subheadline)
                }
                DisclosureGroup(isExpanded: $showsDetails) {
                    details
                        .padding(.top, 10)
                } label: {
                    Text("Causes and latest closures")
                        .font(.subheadline.weight(.bold))
                        .frame(minHeight: 44)
                }
                .tint(Theme.link)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .foregroundStyle(Theme.text)
        .card()
    }

    private var summary: String {
        let since = StatusText.current.dateText(history.since, now: now)
        if history.unplanned == 0, history.planned == 0 {
            return String(format: NSLocalizedString("No recorded closures since %@", comment: "A date follows"), since)
        }
        var text: String
        switch history.unplanned {
        case 0: text = String(format: NSLocalizedString("No unplanned closures since %@", comment: "A date follows"), since)
        case 1: text = String(format: NSLocalizedString("One unplanned closure since %@", comment: "A date follows"), since)
        default: text = String(format: NSLocalizedString("%lld unplanned closures since %@", comment: "A number and a date"), history.unplanned, since)
        }
        if history.planned == 1 {
            text += " · " + NSLocalizedString("one planned", comment: "After the number of unplanned closures")
        } else if history.planned > 1 {
            text += " · " + String(format: NSLocalizedString("%lld planned", comment: "After the number of unplanned closures"), history.planned)
        }
        return text
    }

    private func clock(_ hour: Int) -> String {
        String(format: "%02d:00", hour)
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(String(format: NSLocalizedString("Why does %@ close?", comment: "Heading"), name))
                .font(.headline)
            ForEach(history.causes.prefix(6), id: \.name) { cause in
                CountBar(label: cause.name, count: cause.count, most: history.causes.first?.count ?? 1)
            }
            Text("Latest unplanned closures")
                .font(.headline)
                .padding(.top, 6)
            ForEach(Array(history.recent.enumerated()), id: \.offset) { _, closure in
                VStack(alignment: .leading, spacing: 2) {
                    Text(StatusText.current.dayAndTime(closure.start, now: now).capitalizedFirst)
                        .font(.subheadline.weight(.bold))
                        .monospacedDigit()
                    Text(line(closure))
                        .font(.subheadline)
                        .foregroundStyle(Theme.muted)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// "Stanset kjøretøy · 18 min · ett løp"
    private func line(_ closure: PastClosure) -> String {
        var parts = [ClosureHistory.causeText(closure.cause)]
        parts.append(closure.minutes.map(ClosureHistory.durationText) ?? NSLocalizedString("length not known", comment: "A closure"))
        if closure.scope == "tube" {
            parts.append(NSLocalizedString("one tube", comment: "The part of a tunnel that was closed"))
        }
        return parts.joined(separator: " · ")
    }
}

/// A label and a number over a bar.
private struct CountBar: View {
    var label: String
    var count: Int
    var most: Int

    var body: some View {
        VStack(spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(label)
                Spacer()
                Text(verbatim: String(count))
                    .fontWeight(.bold)
                    .monospacedDigit()
            }
            .font(.subheadline)
            GeometryReader { space in
                Capsule()
                    .fill(Theme.line)
                    .overlay(alignment: .leading) {
                        Capsule()
                            .fill(Theme.skyTop)
                            .frame(width: space.size.width * CGFloat(count) / CGFloat(max(1, most)))
                    }
            }
            .frame(height: 6)
            .accessibilityHidden(true)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Unplanned closures per week, oldest first.
private struct WeekBars: View {
    var weeks: [ClosureHistory.Week]

    private let height: CGFloat = 48

    var body: some View {
        let most = max(1, weeks.map(\.count).max() ?? 1)
        VStack(spacing: 4) {
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(weeks, id: \.from) { week in
                    RoundedRectangle(cornerRadius: 2)
                        .fill(week.count > 0 ? Theme.link : Theme.line)
                        .frame(height: week.count > 0 ? max(5, height * CGFloat(week.count) / CGFloat(most)) : 2)
                }
            }
            .frame(height: height, alignment: .bottom)
            HStack {
                Text(month(weeks.first))
                Spacer()
                Text("per week")
                Spacer()
                Text(month(weeks.last))
            }
            .font(.footnote)
            .foregroundStyle(Theme.muted)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(String(format: NSLocalizedString("Unplanned closures per week for the last %lld weeks, at most %lld in one week", comment: "Chart, for VoiceOver"),
                                        weeks.count, weeks.map(\.count).max() ?? 0)))
    }

    private func month(_ week: ClosureHistory.Week?) -> String {
        week.map { StatusText.current.shortMonth($0.from) } ?? ""
    }
}
