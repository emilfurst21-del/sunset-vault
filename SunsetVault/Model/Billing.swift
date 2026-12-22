import Foundation

struct BillingEvent: Identifiable, Hashable {
    enum Kind { case renewal, trialEnd }
    let subscription: Subscription
    let date: Date
    let kind: Kind
    var id: String { "\(subscription.id)-\(kind)-\(date.timeIntervalSince1970)" }
}

enum Billing {
    static func isInTrial(_ sub: Subscription, now: Date = .now, calendar: Calendar = .current) -> Bool {
        guard let end = sub.trialEnds else { return false }
        return calendar.startOfDay(for: end) >= calendar.startOfDay(for: now)
    }

    /// The first renewal on or after today. Always counts from the original date, so the 31st
    /// becomes the 28th in February and the 31st again in March.
    static func nextRenewal(of sub: Subscription, from now: Date = .now, calendar: Calendar = .current) -> Date {
        renewals(of: sub, from: now, limit: 1, calendar: calendar)[0]
    }

    private static func renewals(of sub: Subscription, from now: Date, limit: Int, calendar: Calendar) -> [Date] {
        let anchor = calendar.startOfDay(for: sub.renewal), today = calendar.startOfDay(for: now)
        let step = sub.period.step
        // Jump close to today first, so an old date does not mean thousands of small steps.
        let passed = calendar.dateComponents([step.unit], from: anchor, to: today).value(for: step.unit) ?? 0
        var n = max(0, passed / step.count - 1)
        var found: [Date] = []
        while found.count < limit {
            let date = calendar.date(byAdding: step.unit, value: n * step.count, to: anchor)!
            if date >= today { found.append(date) }
            n += 1
        }
        return found
    }

    /// Renewals and trial ends from today through `days` days ahead, soonest first.
    static func events(_ subs: [Subscription], days: Int, from now: Date = .now, calendar: Calendar = .current) -> [BillingEvent] {
        let today = calendar.startOfDay(for: now)
        let last = calendar.date(byAdding: .day, value: days, to: today)!
        return subs.filter { $0.status == .active }.flatMap { sub -> [BillingEvent] in
            var events: [BillingEvent] = []
            var trialDay: Date?
            if isInTrial(sub, now: now, calendar: calendar), let end = sub.trialEnds {
                trialDay = calendar.startOfDay(for: end)
                if trialDay! <= last { events.append(.init(subscription: sub, date: trialDay!, kind: .trialEnd)) }
            }
            let most = days / (sub.period == .weekly ? 7 : 28) + 2
            for date in renewals(of: sub, from: now, limit: most, calendar: calendar) where date <= last {
                if let trialDay, date <= trialDay { continue }
                events.append(.init(subscription: sub, date: date, kind: .renewal))
            }
            return events
        }
        .sorted { ($0.date, $0.subscription.service) < ($1.date, $1.subscription.service) }
    }

    /// What is being paid for now: active, and past any free trial.
    static func paying(_ subs: [Subscription], now: Date = .now, calendar: Calendar = .current) -> [Subscription] {
        subs.filter { $0.status == .active && !isInTrial($0, now: now, calendar: calendar) }
    }

    static func yearly(_ sub: Subscription) -> Decimal { sub.price * sub.period.paymentsPerYear }

    /// Yearly cost per currency, largest first. There is no internet access, so currencies are never converted.
    static func yearlyTotals(_ subs: [Subscription], now: Date = .now, calendar: Calendar = .current) -> [(currency: String, amount: Decimal)] {
        Dictionary(grouping: paying(subs, now: now, calendar: calendar), by: \.currency)
            .map { (currency: $0.key, amount: $0.value.reduce(0) { $0 + yearly($1) }) }
            .sorted { ($0.currency == "SEK" ? 0 : 1, $1.amount, $0.currency) < ($1.currency == "SEK" ? 0 : 1, $0.amount, $1.currency) }
    }

    static func money(_ amount: Decimal, _ currency: String) -> String {
        let whole = amount == Decimal(NSDecimalNumber(decimal: amount).intValue)
        return amount.formatted(.currency(code: currency).precision(.fractionLength(whole ? 0 : 2)).presentation(.narrow))
    }
    /// Totals are rounded to whole units so every figure on a screen has one format.
    static func rounded(_ amount: Decimal, _ currency: String) -> String {
        amount.formatted(.currency(code: currency).precision(.fractionLength(0)).presentation(.narrow))
    }
}
