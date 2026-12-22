import Foundation
import UserNotifications

struct PlannedReminder: Equatable {
    let id: String
    let date: Date
    let title: String
    let body: String
}

enum Reminders {
    /// macOS keeps at most 64 waiting notifications per app, so the soonest 60 are planned.
    static let limit = 60

    static func plan(_ subs: [Subscription], renewals: Bool, trials: Bool, daysBefore: Int, hideNames: Bool,
                     now: Date = .now, calendar: Calendar = .current) -> [PlannedReminder] {
        Billing.events(subs, days: 366, from: now, calendar: calendar)
            .filter { $0.kind == .renewal ? renewals : trials }
            .compactMap { event -> PlannedReminder? in
                guard let day = calendar.date(byAdding: .day, value: -daysBefore, to: event.date),
                      let time = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: day), time > now else { return nil }
                let sub = event.subscription, date = event.date.formatted(.dateTime.day().month(.wide))
                let title: String, body: String
                switch (event.kind, hideNames) {
                case (.renewal, false):
                    title = String(localized: "\(sub.service) renews on \(date)")
                    body = String(localized: "\(Billing.money(sub.price, sub.currency)) will be charged")
                case (.trialEnd, false):
                    title = String(localized: "\(sub.service) free trial ends on \(date)")
                    body = String(localized: "Cancel before then, or you pay \(Billing.money(sub.price, sub.currency))")
                case (.renewal, true):
                    title = String(localized: "A subscription renews soon")
                    body = String(localized: "Open Sunset Vault to see which one")
                case (.trialEnd, true):
                    title = String(localized: "A free trial ends soon")
                    body = String(localized: "Open Sunset Vault to see which one")
                }
                return PlannedReminder(id: event.id, date: time, title: title, body: body)
            }
            .prefix(limit).map { $0 }
    }

    static func askPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }

    /// Also takes away reminders that are still showing in Notification Center.
    static func removeAll() {
        #if DEBUG
        if Gate.skipForDemo { return }
        #endif
        UNUserNotificationCenter.current().removeAllPendingNotificationRequests()
        UNUserNotificationCenter.current().removeAllDeliveredNotifications()
    }

    static func schedule(_ reminders: [PlannedReminder], calendar: Calendar = .current) {
        #if DEBUG
        if Gate.skipForDemo { return }
        #endif
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()
        for r in reminders {
            let content = UNMutableNotificationContent()
            content.title = r.title; content.body = r.body; content.sound = .default
            let when = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: r.date)
            center.add(UNNotificationRequest(identifier: r.id, content: content, trigger: UNCalendarNotificationTrigger(dateMatching: when, repeats: false)))
        }
    }
}
