//
//  ReminderStore.swift
//  Stengt tunnel
//
//  Reminders before planned closures, as local notifications. They are made
//  on the device; nothing is sent anywhere. The scheduled notifications are
//  the only storage, so a reminder is gone once it has been shown.
//

import Foundation
import UserNotifications

@MainActor
final class ReminderStore: ObservableObject {
    static let shared = ReminderStore()

    enum Problem {
        /// Notifications are off for the app.
        case denied
        case failed
    }

    /// The reminders that have not come yet, by id.
    @Published private(set) var reminders: [String: ClosureReminder] = [:]

    private nonisolated static let infoKey = "reminder"

    private let center = UNUserNotificationCenter.current()
    /// Moves on every change, so a slow `load` never overwrites something newer.
    private var generation = 0

    private init() {}

    /// The reminder for one closure, if it is still to come.
    func reminder(slug: String, start: Date, now: Date) -> ClosureReminder? {
        reminders[ClosureReminder.id(slug: slug, start: start)].flatMap { $0.fireDate > now ? $0 : nil }
    }

    /// Reads the scheduled notifications.
    func load() async {
        generation += 1
        let mine = generation
        let allowed = await center.notificationSettings().authorizationStatus != .denied
        let pending = allowed ? await center.pendingNotificationRequests() : []
        guard mine == generation else { return }
        let list = pending.compactMap { Self.reminder(from: $0.content) }
        let found = Dictionary(list.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        if found != reminders {
            reminders = found
        }
    }

    /// Sets a reminder, or changes the one the closure has. Asks for permission the first time.
    func set(_ reminder: ClosureReminder) async -> Problem? {
        guard await allowed() else { return .denied }
        do {
            try await schedule(reminder)
            return nil
        } catch {
            print("Could not set the reminder: \(error.localizedDescription)")
            return .failed
        }
    }

    func remove(_ reminder: ClosureReminder) {
        generation += 1
        center.removePendingNotificationRequests(withIdentifiers: [reminder.id])
        reminders[reminder.id] = nil
    }

    /// Follows the plan: a closure that has moved takes its reminder with it, and one that is called off loses it.
    func reconcile(with snapshot: NowSnapshot) async {
        await load()
        let asOf = snapshot.effectiveAsOf
        guard snapshot.response.source?.isDown != true, !StatusRules.isStale(asOf: asOf, now: Date()) else { return }
        for reminder in reminders.values {
            let planned = snapshot.response.tunnels[reminder.slug]?.planned ?? []
            switch ReminderRules.check(reminder, planned: planned, asOf: asOf) {
            case .keep:
                break
            case .cancelled:
                remove(reminder)
            case .changed(let current):
                do {
                    try await schedule(current)
                    if current.id != reminder.id {
                        remove(reminder)
                    }
                } catch {
                    print("Could not move the reminder: \(error.localizedDescription)")
                }
            }
        }
    }

    // MARK: - Notifications

    private func allowed() async -> Bool {
        switch await center.notificationSettings().authorizationStatus {
        case .denied:
            return false
        case .notDetermined:
            return (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
        default:
            return true
        }
    }

    private func schedule(_ reminder: ClosureReminder) async throws {
        // A closure that is moved closer can have passed its time already: then the reminder comes at once.
        let fire = max(reminder.fireDate, Date().addingTimeInterval(5))
        let content = UNMutableNotificationContent()
        content.title = reminder.title(now: fire)
        content.body = reminder.body(now: fire)
        content.sound = .default
        content.threadIdentifier = reminder.slug
        content.userInfo = [Self.infoKey: String(decoding: try JSONEncoder().encode(reminder), as: UTF8.self)]

        // Norwegian time, also when the phone is in another time zone.
        let calendar = StatusText.current.calendar
        var when = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: fire)
        when.calendar = calendar
        when.timeZone = calendar.timeZone
        let trigger = UNCalendarNotificationTrigger(dateMatching: when, repeats: false)

        // A request with the same id replaces the one that is there.
        try await center.add(UNNotificationRequest(identifier: reminder.id, content: content, trigger: trigger))
        generation += 1
        reminders[reminder.id] = reminder
    }

    nonisolated static func reminder(from content: UNNotificationContent) -> ClosureReminder? {
        guard let json = content.userInfo[infoKey] as? String else { return nil }
        return try? JSONDecoder().decode(ClosureReminder.self, from: Data(json.utf8))
    }

#if DEBUG
    /// Sets a reminder for the first made-up closure of `slug` (see `DebugLaunch.reminder`) and opens the tunnel
    /// the way a tap on the notification does. Provisional permission is given without asking.
    func startDemo(slug: String) async {
        _ = try? await center.requestAuthorization(options: [.alert, .sound, .provisional])
        if let window = DebugLaunch.madeUpClosures().first {
            let name = TunnelStore.shared.tunnel(slug)?.name ?? slug
            _ = await set(ClosureReminder(slug: slug, name: name, window: window, lead: .hour))
        }
        reminders = [:]
        await load()
        AppRouter.shared.open(slug)
    }
#endif
}

/// Shows reminders also while the app is open, and opens the tunnel when one is tapped.
final class ReminderDelegate: NSObject, UNUserNotificationCenterDelegate {
    static let shared = ReminderDelegate()

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list, .sound])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let slug = ReminderStore.reminder(from: response.notification.request.content)?.slug
        let tapped = response.actionIdentifier == UNNotificationDefaultActionIdentifier
        DispatchQueue.main.async {
            if tapped, let slug {
                MainActor.assumeIsolated {
                    AppRouter.shared.open(slug)
                }
            }
            completionHandler()
        }
    }
}
