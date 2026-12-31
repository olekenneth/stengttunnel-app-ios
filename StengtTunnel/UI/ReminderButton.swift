//
//  ReminderButton.swift
//  Stengt tunnel
//
//  "Remind me" on a planned closure: a menu with how long before.
//

import SwiftUI

struct ReminderButton: View {
    var slug: String
    var name: String
    var window: ClosureWindow
    var now: Date
    var failed: (ReminderStore.Problem) -> Void

    @ObservedObject private var store = ReminderStore.shared

    var body: some View {
        let current = store.reminder(slug: slug, start: window.start, now: now)
        let leads = ReminderRules.leads(start: window.start, now: now)
        if current != nil || !leads.isEmpty {
            Menu {
                ForEach(leads) { lead in
                    Button {
                        set(lead)
                    } label: {
                        if current?.lead == lead {
                            Label(lead.title, systemImage: "checkmark")
                        } else {
                            Text(verbatim: lead.title)
                        }
                    }
                }
                if let current {
                    Button(role: .destructive) {
                        store.remove(current)
                    } label: {
                        Label("Remove reminder", systemImage: "bell.slash")
                    }
                }
            } label: {
                label(current)
            }
            .accessibilityLabel(Text(verbatim: title(current) + ", " + StatusText.current.windowText(start: window.start, end: window.end, now: now)))
        }
    }

    private func label(_ current: ClosureReminder?) -> some View {
        HStack(spacing: 8) {
            Image(systemName: current == nil ? "bell" : "bell.fill")
                .foregroundStyle(current == nil ? Theme.text : Theme.star)
            Text(verbatim: title(current))
                .monospacedDigit()
                .multilineTextAlignment(.leading)
        }
        .font(.subheadline.weight(.bold))
        .foregroundStyle(Theme.text)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .frame(minHeight: 44)
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.line, lineWidth: 2))
        .contentShape(Rectangle())
    }

    private func title(_ current: ClosureReminder?) -> String {
        guard let current else {
            return NSLocalizedString("Remind me", comment: "Button on a planned closure")
        }
        return String(format: NSLocalizedString("Reminder %@", comment: "When the reminder comes, e.g. Reminder tonight at 21:00"),
                      StatusText.current.relativeWhen(current.fireDate, now: now))
    }

    private func set(_ lead: ReminderLead) {
        let reminder = ClosureReminder(slug: slug, name: name, window: window, lead: lead)
        Task {
            if let problem = await store.set(reminder) {
                failed(problem)
            }
        }
    }
}
